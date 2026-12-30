import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'audio_dsp.dart';
import 'export_queue.dart';
import 'models.dart';
import 'native_bridge.dart';
import 'project_store.dart';
import 'video_exporter.dart';

class AppState extends ChangeNotifier {
  AppSettings settings = AppSettings();
  final List<TrackMedia> tracks = [];
  final List<ProjectItem> projects = [];
  final List<PosterItem> posters = [];
  int pid = 0;
  int tid = 0;
  int posterPid = 0;

  int currentTrackIndex = -1;
  bool repeatAll = false;
  double playerVolume = 0.85;

  final AudioPlayer mainPlayer = AudioPlayer();
  bool isPlayingMain = false;
  Duration mainPosition = Duration.zero;
  Duration mainDuration = Duration.zero;

  final Map<String, Float32List> _beatCache = {};
  final Map<String, Uint8List> _specCache = {};
  final Set<String> _analyzingPaths = {};
  Future<void> _analysisQueue = Future.value();
  static const int _maxAnalyzeCacheEntries = 24;

  bool hasAnalysisFor(String? wavPath) =>
      wavPath != null &&
      wavPath.isNotEmpty &&
      _specCache.containsKey(wavPath) &&
      _beatCache.containsKey(wavPath);

  String? toastText;
  bool toastError = false;
  Timer? _toastTimer;

  // Mini processing overlay
  bool miniPopVisible = false;
  String miniPopText = 'Memproses audio…';
  double miniPopProgress = 0.12;

  // Global background export queue (supports exporting outside/inside projects & batch multi-video)
  final List<ExportJobItem> exportQueue = [];
  int _exportJobSeq = 0;
  bool _exportQueueRunning = false;
  DateTime _lastExportNotify = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _exportSaveChain = Future.value();

  String deviceTier = 'balanced'; // 'low' | 'balanced' | 'high'
  double deviceTotalRamMb = 0.0;
  int deviceCpuCores = 0;
  bool deviceIsLowRam = false;

  bool get isExportQueueRunning => _exportQueueRunning;
  bool get hasActiveExports => exportQueue.any((e) => e.isActive);
  int get activeExportCount => exportQueue.where((e) => e.isActive).length;

  AppState() {
    mainPlayer.playingStream.listen((playing) {
      isPlayingMain = playing;
      notifyListeners();
    });
    mainPlayer.positionStream.listen((pos) {
      mainPosition = pos;
      notifyListeners();
    });
    mainPlayer.durationStream.listen((dur) {
      if (dur != null) {
        mainDuration = dur;
        notifyListeners();
      }
    });
    mainPlayer.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _onTrackEnded();
      }
    });
  }

  Future<void> init() async {
    settings = await AppStore.loadSettings();
    final loaded = await AppStore.loadProjects();
    projects
      ..clear()
      ..addAll(loaded.projects);
    pid = loaded.pid;
    tid = loaded.tid;
    final loadedPosters = await AppStore.loadPosters();
    posters
      ..clear()
      ..addAll(loadedPosters.posters);
    posterPid = loadedPosters.posterPid;

    final loadedQueue = await AppStore.loadExportQueue();
    _exportJobSeq = loadedQueue.seq;
    bool hasQueuedToResume = false;
    int interruptedCount = 0;
    exportQueue.clear();
    for (final job in loadedQueue.jobs) {
      if (job.status == ExportJobStatus.running) {
        final prevPct = (job.progress * 100).round();
        job.status = ExportJobStatus.queued;
        job.wasInterrupted = true;
        job.progress = 0.0;
        job.statusText = prevPct > 0
            ? 'Melanjutkan ekspor (terhenti di $prevPct%)…'
            : 'Melanjutkan ekspor yang terhenti…';
        interruptedCount++;
      }
      if (job.status == ExportJobStatus.queued) {
        hasQueuedToResume = true;
      }
      exportQueue.add(job);
    }

    applyRuntimeCaches();
    unawaited(calibrateHardwarePerformance());
    notifyListeners();
    if (hasQueuedToResume) {
      if (interruptedCount > 0) {
        showToast('Melanjutkan $interruptedCount ekspor yang terhenti sebelumnya.');
      }
      _scheduleSaveExportQueue();
      unawaited(_pumpExportQueue());
    }
  }

  void _scheduleSaveExportQueue() {
    final snapshot = exportQueue.toList(growable: false);
    final seq = _exportJobSeq;
    _exportSaveChain = _exportSaveChain
        .then((_) => AppStore.saveExportQueue(snapshot, seq))
        .catchError((_) {});
  }

  Future<void> flushPersistence() async {
    await saveProjects();
    await savePosters();
    _scheduleSaveExportQueue();
    await _exportSaveChain;
  }

  /// Tunes Flutter ImageCache & analysis cache limits for smooth RAM/GPU performance.
  void applyRuntimeCaches() {
    try {
      final cache = PaintingBinding.instance.imageCache;
      if (settings.perfMode == 'low') {
        cache.maximumSize = 36;
        cache.maximumSizeBytes = 24 << 20; // 24 MB
      } else if (settings.perfMode == 'high') {
        cache.maximumSize = 96;
        cache.maximumSizeBytes = 84 << 20; // 84 MB
      } else {
        cache.maximumSize = 60;
        cache.maximumSizeBytes = 48 << 20; // 48 MB
      }
    } catch (_) {}
  }

  /// Reads device RAM/CPU/Low-RAM tier from Android and tunes preview/blur/cache automatically.
  Future<void> calibrateHardwarePerformance({bool forceApply = false, bool showFeedback = false}) async {
    final st = await NativeBridge.getPerfStats();
    if (st != null) {
      deviceTotalRamMb = (st['totalSysRamMb'] as num?)?.toDouble() ?? 0.0;
      deviceCpuCores = (st['cpuCores'] as num?)?.toInt() ?? 0;
      deviceIsLowRam = st['isLowRam'] == true;
      deviceTier = (st['recommendedPerf'] as String?) ?? 'balanced';
    }
    if (settings.autoOptimizeByHardware || forceApply) {
      final tier = deviceTier;
      if (tier == 'low') {
        settings.perfMode = 'low';
        settings.previewFps = 20;
        settings.reduceBlur = true;
      } else if (tier == 'high') {
        settings.perfMode = 'high';
        settings.previewFps = 60;
        settings.reduceBlur = false;
      } else {
        settings.perfMode = 'balanced';
        settings.previewFps = 30;
        settings.reduceBlur = deviceTotalRamMb > 0 && deviceTotalRamMb <= 4200;
      }
      await AppStore.saveSettings(settings);
    }
    applyRuntimeCaches();
    // Trim extra analysis entries when memory-constrained
    final cap = settings.perfMode == 'low' ? 10 : _maxAnalyzeCacheEntries;
    while (_beatCache.length > cap) {
      _beatCache.remove(_beatCache.keys.first);
    }
    while (_specCache.length > cap) {
      _specCache.remove(_specCache.keys.first);
    }
    if (showFeedback) {
      final label = const {'low': 'Hemat (RAM/GPU ringan)', 'balanced': 'Seimbang', 'high': 'Maksimal'}[settings.perfMode] ?? settings.perfMode;
      showToast('Dioptimalkan otomatis ($label · ${settings.previewFps} fps).');
    }
    notifyListeners();
  }

  Future<int> optimizeMemoryNow() async {
    try {
      PaintingBinding.instance.imageCache.clearLiveImages();
      PaintingBinding.instance.imageCache.clear();
    } catch (_) {}
    while (_beatCache.length > 4) {
      _beatCache.remove(_beatCache.keys.first);
    }
    while (_specCache.length > 4) {
      _specCache.remove(_specCache.keys.first);
    }
    final freed = await NativeBridge.clearCache(keep: protectedPaths());
    await calibrateHardwarePerformance(forceApply: settings.autoOptimizeByHardware);
    return freed;
  }

  void showToast(String msg, {bool err = false}) {
    toastText = msg;
    toastError = err;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 3400), () {
      toastText = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void setMiniPop(bool visible, [String text = 'Memproses audio…', double progress = 0.12]) {
    miniPopVisible = visible;
    miniPopText = text;
    miniPopProgress = progress.clamp(0.0, 1.0);
    notifyListeners();
  }

  Future<void> updateSettings(void Function(AppSettings s) mutator) async {
    mutator(settings);
    await AppStore.saveSettings(settings);
    notifyListeners();
  }

  Future<void> syncSystemBars(Brightness platformBrightness) async {
    final dark = settings.theme == 'dark' ||
        (settings.theme == 'auto' && platformBrightness == Brightness.dark);
    await NativeBridge.setSystemBars(dark);
  }

  TrackMedia? get currentTrack =>
      (currentTrackIndex >= 0 && currentTrackIndex < tracks.length)
          ? tracks[currentTrackIndex]
          : null;

  Future<void> playTrackAt(int idx) async {
    if (idx < 0 || idx >= tracks.length) return;
    final t = tracks[idx];
    final same = idx == currentTrackIndex && mainPlayer.audioSource != null;
    currentTrackIndex = idx;
    try {
      if (!same) {
        await mainPlayer.setFilePath(t.wavPath);
        await mainPlayer.setVolume(playerVolume);
      }
      await mainPlayer.play();
      ensureTrackAnalyzed(t.wavPath);
    } catch (_) {
      showToast('Tidak bisa memutar lagu ini.', err: true);
    }
    notifyListeners();
  }

  Future<void> toggleMainPlay() async {
    if (tracks.isEmpty) return;
    if (currentTrackIndex < 0) {
      await playTrackAt(0);
      return;
    }
    if (mainPlayer.playing) {
      await mainPlayer.pause();
    } else {
      await playTrackAt(currentTrackIndex);
    }
  }

  Future<void> prevTrack() async {
    if (tracks.isEmpty) return;
    if (mainPosition.inMilliseconds > 3000) {
      await mainPlayer.seek(Duration.zero);
    } else {
      final n = tracks.length;
      final i = currentTrackIndex < 0 ? 0 : (currentTrackIndex - 1 + n) % n;
      await playTrackAt(i);
    }
  }

  Future<void> nextTrack() async {
    if (tracks.isEmpty) return;
    final n = tracks.length;
    final i = currentTrackIndex < 0 ? 0 : (currentTrackIndex + 1) % n;
    await playTrackAt(i);
  }

  void _onTrackEnded() {
    if (tracks.isEmpty) return;
    if (!settings.autoPlayNext) {
      mainPlayer.seek(Duration.zero);
      mainPlayer.pause();
      return;
    }
    if (currentTrackIndex < tracks.length - 1) {
      playTrackAt(currentTrackIndex + 1);
    } else if (repeatAll) {
      playTrackAt(0);
    } else {
      mainPlayer.seek(Duration.zero);
      mainPlayer.pause();
    }
  }

  void toggleRepeatAll() {
    repeatAll = !repeatAll;
    notifyListeners();
  }

  Future<void> setVolume(double v) async {
    playerVolume = v.clamp(0.0, 1.0);
    await mainPlayer.setVolume(playerVolume);
    notifyListeners();
  }

  Future<void> removeTrack(int idx) async {
    if (idx < 0 || idx >= tracks.length) return;
    final removed = tracks[idx];
    if (idx == currentTrackIndex) {
      await mainPlayer.stop();
      currentTrackIndex = -1;
    } else if (idx < currentTrackIndex) {
      currentTrackIndex--;
    }
    tracks.removeAt(idx);
    evictTrackCache(removed.wavPath);
    await AppStore.tryDeleteFile(removed.wavPath);
    if (currentTrackIndex < 0 && tracks.isNotEmpty) {
      currentTrackIndex = idx.clamp(0, tracks.length - 1);
      await mainPlayer.setFilePath(tracks[currentTrackIndex].wavPath);
    }
    notifyListeners();
  }

  Future<TrackMedia> addTrackFromWav({
    required String wavPath,
    required String name,
    required String tag,
    required double duration,
    required int sampleRate,
    required int channels,
    bool addToPlaylist = true,
  }) async {
    tid++;
    final dir = await AppStore.tracksDir();
    final dstPath = '${dir.path}/trk_$tid.wav';
    if (wavPath != dstPath) {
      await File(wavPath).copy(dstPath);
    }
    final t = TrackMedia(
      id: tid,
      name: name,
      tag: tag,
      wavPath: dstPath,
      duration: duration,
      sampleRate: sampleRate,
      channels: channels,
    );
    if (addToPlaylist) {
      tracks.add(t);
      if (currentTrackIndex < 0) {
        currentTrackIndex = tracks.length - 1;
        await mainPlayer.setFilePath(t.wavPath);
      }
      notifyListeners();
    }
    ensureTrackAnalyzed(dstPath);
    return t;
  }

  Future<({TrackMedia? track, String? coverPath})> importMediaFile(
    String filePath,
    String displayName, {
    bool addToPlaylist = true,
    void Function(String msg, bool err)? say,
  }) async {
    final reporter = say ?? (m, e) => showToast(m, err: e);
    final cleanName = displayName.replaceAll(RegExp(r'\.[^.]+$'), '');
    final isVid = RegExp(r'\.(mp4|mov|mkv|webm|3gp|m4v)$', caseSensitive: false).hasMatch(displayName);
    reporter('Membaca "$displayName". Mohon tunggu…', false);
    try {
      final dec = await NativeBridge.decodeToWav(filePath);
      final wavPath = dec['wavPath'] as String;
      final sr = (dec['sampleRate'] as num).toInt();
      final ch = (dec['channels'] as num).toInt();
      final dur = (dec['duration'] as num).toDouble();

      TrackMedia t;
      if (addToPlaylist) {
        t = await addTrackFromWav(
          wavPath: wavPath,
          name: cleanName,
          tag: isVid ? 'Dari video' : 'Audio',
          duration: dur,
          sampleRate: sr,
          channels: ch,
          addToPlaylist: true,
        );
        await AppStore.tryDeleteFile(wavPath);
      } else {
        tid++;
        final savedPath = await AppStore.copyFileToProjectMedia(wavPath, 'src_$tid', 'wav');
        await AppStore.tryDeleteFile(wavPath);
        t = TrackMedia(
          id: tid,
          name: cleanName,
          tag: isVid ? 'Dari video' : 'Audio',
          wavPath: savedPath,
          duration: dur,
          sampleRate: sr,
          channels: ch,
        );
        ensureTrackAnalyzed(savedPath);
      }

      String? coverPath;
      if (isVid) {
        reporter('Mengambil cover dari video…', false);
        final rawCov = await NativeBridge.extractVideoCover(filePath);
        if (rawCov != null) {
          coverPath = await AppStore.copyFileToProjectMedia(rawCov, 'cov', 'jpg');
          await AppStore.tryDeleteFile(rawCov);
        }
      }
      return (track: t, coverPath: coverPath);
    } catch (e) {
      reporter('Audio tidak bisa dibaca dari file ini ($e).', true);
      return (track: null, coverPath: null);
    }
  }

  void evictTrackCache(String? wavPath) {
    if (wavPath == null || wavPath.isEmpty) return;
    _beatCache.remove(wavPath);
    _specCache.remove(wavPath);
  }

  void _storeAnalysisCaches(String wavPath, Float32List beat, Uint8List spec) {
    _beatCache[wavPath] = beat;
    _specCache[wavPath] = spec;
    while (_beatCache.length > _maxAnalyzeCacheEntries) {
      _beatCache.remove(_beatCache.keys.first);
    }
    while (_specCache.length > _maxAnalyzeCacheEntries) {
      _specCache.remove(_specCache.keys.first);
    }
  }

  Future<void> _analyzeTrackFile(String wavPath) async {
    try {
      if (!File(wavPath).existsSync()) return;
      if (!_beatCache.containsKey(wavPath) || !_specCache.containsKey(wavPath)) {
        final both = await AudioDsp.computeBeatAndSpectrum(wavPath, hz: 30);
        _storeAnalysisCaches(wavPath, both.beat, both.spec);
      }
    } catch (_) {
    } finally {
      _analyzingPaths.remove(wavPath);
      notifyListeners();
    }
  }

  void ensureTrackAnalyzed(String wavPath, {bool priority = false}) {
    if (wavPath.isEmpty || _analyzingPaths.contains(wavPath)) return;
    if (_beatCache.containsKey(wavPath) && _specCache.containsKey(wavPath)) return;
    _analyzingPaths.add(wavPath);
    if (priority) {
      unawaited(_analyzeTrackFile(wavPath));
      return;
    }
    _analysisQueue = _analysisQueue.then((_) => _analyzeTrackFile(wavPath));
  }

  Future<Float32List?> getOrComputeBeatEnv(String wavPath) async {
    if (_beatCache.containsKey(wavPath)) return _beatCache[wavPath];
    final both = await AudioDsp.computeBeatAndSpectrum(wavPath, hz: 30);
    _storeAnalysisCaches(wavPath, both.beat, both.spec);
    return both.beat;
  }

  Future<Uint8List?> getOrComputeSpectrum(String wavPath) async {
    if (_specCache.containsKey(wavPath)) return _specCache[wavPath];
    final both = await AudioDsp.computeBeatAndSpectrum(wavPath, hz: 30);
    _storeAnalysisCaches(wavPath, both.beat, both.spec);
    return both.spec;
  }

  List<double> spectrumAt(String? wavPath, double tSec, bool playing) {
    if (!playing || wavPath == null || wavPath.isEmpty) return const [0, 0, 0, 0, 0, 0, 0, 0, 0];
    final spec = _specCache[wavPath];
    if (spec == null || spec.isEmpty) {
      if (!_analyzingPaths.contains(wavPath)) {
        Future.microtask(() => ensureTrackAnalyzed(wavPath, priority: true));
      }
      return const [0, 0, 0, 0, 0, 0, 0, 0, 0];
    }
    final maxFrame = (spec.length ~/ 9) - 1;
    if (maxFrame < 0) return const [0, 0, 0, 0, 0, 0, 0, 0, 0];
    final frame = (tSec * 30).floor().clamp(0, maxFrame);
    final off = frame * 9;
    return List<double>.generate(9, (i) => spec[off + i] / 255.0);
  }

  double beatScaleFor(ProjectItem p, double tSec, bool playing) {
    if (!p.beat || !playing) return 1.0;
    final tr = p.activeTrack;
    if (tr == null) return 1.0;
    final env = _beatCache[tr.wavPath];
    if (env == null || env.isEmpty) {
      if (!_analyzingPaths.contains(tr.wavPath)) {
        Future.microtask(() => ensureTrackAnalyzed(tr.wavPath, priority: true));
      }
      return 1.0;
    }
    final idx = (tSec.clamp(0.0, double.infinity)) * 60.0;
    final i0 = idx.floor().clamp(0, env.length - 1);
    final i1 = (i0 + 1).clamp(0, env.length - 1);
    final f = idx - idx.floor();
    final val = env[i0] * (1.0 - f) + env[i1] * f;
    return 1.0 + p.beatAmt * 0.08 * val;
  }

  // Projects CRUD
  String nextProjectName() {
    final used = <int>{};
    for (final p in projects) {
      final m = RegExp(r'^Proyek (\d+)$').firstMatch(p.name);
      if (m != null) used.add(int.parse(m.group(1)!));
    }
    int k = 1;
    while (used.contains(k)) {
      k++;
    }
    return 'Proyek $k';
  }

  Future<ProjectItem> createProject(String tpl) async {
    pid++;
    final now = DateTime.now().millisecondsSinceEpoch;
    final p = ProjectItem(
      id: pid,
      name: nextProjectName(),
      created: now,
      updated: now,
      tpl: tpl,
      zoom: (tpl == 'wide' || tpl == 'showcase') ? 1.0 : 0.88,
      blur: 34,
    );
    projects.insert(0, p);
    await saveProjects();
    notifyListeners();
    return p;
  }

  Future<void> saveProjects() async {
    await AppStore.saveProjects(projects, pid, tid);
  }

  Future<void> deleteProject(int id) async {
    final idx = projects.indexWhere((x) => x.id == id);
    if (idx < 0) return;
    final p = projects.removeAt(idx);
    evictTrackCache(p.src?.wavPath);
    evictTrackCache(p.out?.wavPath);
    Future<void> safeDel(String? path) async {
      if (path == null || path.isEmpty) return;
      if (_isPathUsedByActiveQueue(path)) return;
      await AppStore.tryDeleteFile(path);
    }

    await safeDel(p.src?.wavPath);
    await safeDel(p.out?.wavPath);
    await safeDel(p.coverPath);
    await safeDel(p.coverVidPath);
    await safeDel(p.bgVidPath);
    await saveProjects();
    showToast('Proyek dihapus.');
    notifyListeners();
  }

  Future<ProjectItem> duplicateProject(ProjectItem source) async {
    pid++;
    final now = DateTime.now().millisecondsSinceEpoch;
    final jsonMap = source.toJson();
    jsonMap['id'] = pid;
    jsonMap['created'] = now;
    jsonMap['updated'] = now;

    // Pick unique copy title
    final existingNames = projects.map((e) => e.name).toSet();
    final baseName = source.name.replaceAll(RegExp(r'\s*\(Salinan(?:\s+\d+)?\)$'), '').trim();
    String candidate = '$baseName (Salinan)';
    int n = 2;
    while (existingNames.contains(candidate)) {
      candidate = '$baseName (Salinan $n)';
      n++;
    }
    jsonMap['name'] = candidate;

    final copy = ProjectItem.fromJson(jsonMap);

    Future<String?> cloneFile(String? srcPath, String prefix, String fallbackExt) async {
      if (srcPath == null || srcPath.isEmpty || !File(srcPath).existsSync()) return null;
      final dot = srcPath.lastIndexOf('.');
      final ext = dot >= 0 && dot < srcPath.length - 1 ? srcPath.substring(dot + 1) : fallbackExt;
      return await AppStore.copyFileToProjectMedia(srcPath, prefix, ext);
    }

    if (copy.src != null) {
      tid++;
      final clonedSrc = await cloneFile(copy.src!.wavPath, 'src_$tid', 'wav');
      if (clonedSrc != null) {
        copy.src = TrackMedia(
          id: tid,
          name: copy.src!.name,
          tag: copy.src!.tag,
          wavPath: clonedSrc,
          duration: copy.src!.duration,
          sampleRate: copy.src!.sampleRate,
          channels: copy.src!.channels,
        );
        ensureTrackAnalyzed(clonedSrc);
      }
    }
    if (copy.out != null) {
      tid++;
      final clonedOut = await cloneFile(copy.out!.wavPath, 'out_$tid', 'wav');
      if (clonedOut != null) {
        copy.out = TrackMedia(
          id: tid,
          name: copy.out!.name,
          tag: copy.out!.tag,
          wavPath: clonedOut,
          duration: copy.out!.duration,
          sampleRate: copy.out!.sampleRate,
          channels: copy.out!.channels,
        );
        ensureTrackAnalyzed(clonedOut);
      }
    }
    copy.coverPath = await cloneFile(copy.coverPath, 'cov', 'jpg');
    copy.coverVidPath = await cloneFile(copy.coverVidPath, 'covvid', 'mp4');
    copy.bgVidPath = await cloneFile(copy.bgVidPath, 'bgvid', 'mp4');

    final idx = projects.indexWhere((x) => x.id == source.id);
    if (idx >= 0) {
      projects.insert(idx + 1, copy);
    } else {
      projects.insert(0, copy);
    }
    notifyListeners();
    await saveProjects();
    showToast('Proyek diduplikat menjadi "${copy.name}".');
    return copy;
  }

  /// Imports all saved styling, template, positioning, effects & background settings
  /// from [source] into [target] EXCEPT cover media, music/tracks, and text/lyrics content.
  Future<void> importPresetFromProject(ProjectItem target, ProjectItem source) async {
    target.tpl = source.tpl;
    target.style = source.style;
    target.landscape = source.landscape;

    target.zoom = source.zoom;
    target.cardX = source.cardX;
    target.cardY = source.cardY;
    target.vizX = source.vizX;
    target.vizY = source.vizY;

    target.vidFadeIn = source.vidFadeIn;
    target.vidFadeOut = source.vidFadeOut;
    target.cardZoomIn = source.cardZoomIn;
    target.cardZoomOut = source.cardZoomOut;

    target.beat = source.beat;
    target.beatAmt = source.beatAmt;
    target.barH = source.barH;
    target.sway = source.sway;
    target.swayAmt = source.swayAmt;

    target.coverTransition = source.coverTransition;
    target.coverGlare = source.coverGlare;
    target.coverRimGlow = source.coverRimGlow;
    target.coverRimColor = source.coverRimColor;
    target.waterReflect = source.waterReflect;

    target.particleType = source.particleType;
    target.particleAmt = source.particleAmt;
    target.particleBass = source.particleBass;
    target.particleDir = source.particleDir;

    // Preserve target's text (`title`, `artist`, `tEdited`, `lyrics`, `lyricsOn`),
    // only copy visual styling/placement for lyrics.
    target.lyricsAnim = source.lyricsAnim;
    target.lyricsOffsetX = source.lyricsOffsetX;
    target.lyricsOffsetY = source.lyricsOffsetY;
    target.lyricsScale = source.lyricsScale;
    target.lyricsColor = source.lyricsColor;

    // Audio effects preset (keeps target's music `src`, `out`, `cutS`, `cutE`)
    target.fx = source.fx?.copy() ?? AudioFx(norm: settings.defaultNormalize);

    // Background styling & video background (cloned safely)
    target.bg = source.bg;
    target.blur = source.blur;
    if (source.bgVidPath != null && source.bgVidPath!.isNotEmpty && File(source.bgVidPath!).existsSync()) {
      final dot = source.bgVidPath!.lastIndexOf('.');
      final ext = dot >= 0 && dot < source.bgVidPath!.length - 1 ? source.bgVidPath!.substring(dot + 1) : 'mp4';
      target.bgVidPath = await AppStore.copyFileToProjectMedia(source.bgVidPath!, 'bgvid', ext);
      target.bgVidName = source.bgVidName;
      target.bgCrop = source.bgCrop != null ? BgCrop.fromJson(source.bgCrop!.toJson()) : null;
    } else {
      target.bgVidPath = null;
      target.bgVidName = null;
      target.bgCrop = null;
    }

    target.updated = DateTime.now().millisecondsSinceEpoch;
    await saveProjects();
    notifyListeners();
  }

  bool _isPathUsedByActiveQueue(String path) {
    for (final job in exportQueue) {
      if (!job.isActive) continue;
      final p = job.projectSnapshot;
      if (p.src?.wavPath == path ||
          p.out?.wavPath == path ||
          p.coverPath == path ||
          p.coverVidPath == path ||
          p.bgVidPath == path) {
        return true;
      }
    }
    return false;
  }

  ExportJobItem enqueueVideoExport(
    ProjectItem project, {
    int? qualityK,
    int? fps,
    bool silent = false,
  }) {
    final q = qualityK ?? settings.expQ;
    final f = fps ?? settings.expF;
    final snap = ProjectItem.fromJson(project.toJson());
    _exportJobSeq++;
    final job = ExportJobItem(
      id: _exportJobSeq,
      projectId: project.id,
      projectName: project.name,
      projectSnapshot: snap,
      qualityK: q,
      fps: f,
      landscape: snap.landscape,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    exportQueue.insert(0, job);
    _scheduleSaveExportQueue();
    notifyListeners();
    if (!silent) {
      showToast('"${project.name}" dimasukkan ke antrean tab Ekspor.');
    }
    unawaited(_pumpExportQueue());
    return job;
  }

  int enqueueBatchVideoExports(
    List<ProjectItem> selectedProjects, {
    required int qualityK,
    required int fps,
  }) {
    int added = 0;
    for (final p in selectedProjects) {
      if (p.activeTrack == null) continue;
      enqueueVideoExport(p, qualityK: qualityK, fps: fps, silent: true);
      added++;
    }
    if (added > 0) {
      showToast('$added video dimasukkan ke antrean tab Ekspor.');
    }
    return added;
  }

  void cancelExportJob(int jobId) {
    final idx = exportQueue.indexWhere((e) => e.id == jobId);
    if (idx < 0) return;
    final job = exportQueue[idx];
    if (job.status == ExportJobStatus.queued) {
      job.status = ExportJobStatus.cancelled;
      job.statusText = 'Dibatalkan';
      _scheduleSaveExportQueue();
      notifyListeners();
    } else if (job.status == ExportJobStatus.running) {
      job.controller?.cancel();
      job.status = ExportJobStatus.cancelled;
      job.statusText = 'Membatalkan…';
      _scheduleSaveExportQueue();
      notifyListeners();
    }
  }

  void retryExportJob(int jobId) {
    final idx = exportQueue.indexWhere((e) => e.id == jobId);
    if (idx < 0) return;
    final job = exportQueue[idx];
    if (job.isActive) return;
    job.status = ExportJobStatus.queued;
    job.wasInterrupted = false;
    job.progress = 0.0;
    job.errorMessage = null;
    job.statusText = 'Menunggu antrean…';
    _scheduleSaveExportQueue();
    notifyListeners();
    unawaited(_pumpExportQueue());
  }

  void resumeAllPendingExports() {
    bool any = false;
    for (final job in exportQueue) {
      if (job.status == ExportJobStatus.error || job.status == ExportJobStatus.cancelled) {
        job.status = ExportJobStatus.queued;
        job.wasInterrupted = false;
        job.progress = 0.0;
        job.errorMessage = null;
        job.statusText = 'Menunggu antrean…';
        any = true;
      }
    }
    if (!any) return;
    _scheduleSaveExportQueue();
    notifyListeners();
    unawaited(_pumpExportQueue());
  }

  Future<void> removeExportJob(int jobId) async {
    final idx = exportQueue.indexWhere((e) => e.id == jobId);
    if (idx < 0) return;
    final job = exportQueue[idx];
    if (job.status == ExportJobStatus.running) {
      cancelExportJob(jobId);
      return;
    }
    exportQueue.removeAt(idx);
    await AppStore.tryDeleteFile(job.result?.mp4Path);
    _scheduleSaveExportQueue();
    notifyListeners();
  }

  Future<void> clearFinishedExportJobs() async {
    final toRemove = exportQueue.where((e) => !e.isActive).toList();
    if (toRemove.isEmpty) return;
    exportQueue.removeWhere((e) => !e.isActive);
    for (final j in toRemove) {
      await AppStore.tryDeleteFile(j.result?.mp4Path);
    }
    _scheduleSaveExportQueue();
    notifyListeners();
  }

  bool isExportQueueFile(String? path) {
    if (path == null || path.isEmpty) return false;
    return exportQueue.any((e) => e.result?.mp4Path == path);
  }

  String? savedUriForExport({int? jobId, String? mp4Path}) {
    for (final job in exportQueue) {
      if ((jobId != null && job.id == jobId) ||
          (mp4Path != null && mp4Path.isNotEmpty && job.result?.mp4Path == mp4Path)) {
        if (job.savedUri != null && job.savedUri!.isNotEmpty) return job.savedUri;
      }
    }
    return null;
  }

  void markExportSaved({int? jobId, String? mp4Path, String? savedUri}) {
    bool changed = false;
    for (final job in exportQueue) {
      if ((jobId != null && job.id == jobId) ||
          (mp4Path != null && mp4Path.isNotEmpty && job.result?.mp4Path == mp4Path)) {
        job.savedToDevice = true;
        if (savedUri != null && savedUri.isNotEmpty) {
          job.savedUri = savedUri;
        }
        changed = true;
      }
    }
    if (changed) {
      _scheduleSaveExportQueue();
      notifyListeners();
    }
  }

  void markExportSharedToTikTok({int? jobId, String? mp4Path}) {
    bool changed = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final job in exportQueue) {
      if ((jobId != null && job.id == jobId) ||
          (mp4Path != null && mp4Path.isNotEmpty && job.result?.mp4Path == mp4Path)) {
        job.sharedToTikTok = true;
        job.sharedToTikTokAt = now;
        changed = true;
      }
    }
    if (changed) {
      _scheduleSaveExportQueue();
      notifyListeners();
    }
  }

  void toggleExportSharedToTikTok(int jobId) {
    final idx = exportQueue.indexWhere((e) => e.id == jobId);
    if (idx < 0) return;
    final job = exportQueue[idx];
    job.sharedToTikTok = !job.sharedToTikTok;
    job.sharedToTikTokAt = job.sharedToTikTok ? DateTime.now().millisecondsSinceEpoch : null;
    _scheduleSaveExportQueue();
    notifyListeners();
  }

  Future<void> _pumpExportQueue() async {
    if (_exportQueueRunning) return;
    _exportQueueRunning = true;
    try {
      while (true) {
        final nextIdx = exportQueue.lastIndexWhere((e) => e.status == ExportJobStatus.queued);
        if (nextIdx < 0) break;
        final job = exportQueue[nextIdx];
        final tr = job.projectSnapshot.activeTrack;
        if (tr == null) {
          job.status = ExportJobStatus.error;
          job.statusText = 'Audio belum ada';
          job.errorMessage = 'Proyek tidak memiliki audio.';
          _scheduleSaveExportQueue();
          notifyListeners();
          continue;
        }

        final ctrl = ExportController();
        job.controller = ctrl;
        job.status = ExportJobStatus.running;
        job.wasInterrupted = false;
        job.progress = 0.0;
        job.statusText = 'Menyiapkan ekspor…';
        _scheduleSaveExportQueue();
        notifyListeners();

        int lastSavedPctBucket = -1;
        try {
          final res = await VideoExporter.exportProject(
            state: this,
            project: job.projectSnapshot,
            qualityK: job.qualityK,
            fps: job.fps,
            controller: ctrl,
            captureThumb: false,
            persistentOutput: true,
            onProgress: (prog) {
              job.progress = prog;
              final pct = (prog * 100).round();
              job.statusText = 'Mengekspor $pct%';
              final bucket = pct ~/ 20;
              if (bucket != lastSavedPctBucket) {
                lastSavedPctBucket = bucket;
                _scheduleSaveExportQueue();
              }
              final now = DateTime.now();
              if (now.difference(_lastExportNotify).inMilliseconds >= 180 || prog >= 0.99) {
                _lastExportNotify = now;
                notifyListeners();
              }
            },
          );
          if (ctrl.cancelled || res == null || job.status == ExportJobStatus.cancelled) {
            job.status = ExportJobStatus.cancelled;
            job.statusText = 'Dibatalkan';
          } else {
            job.result = res;
            job.progress = 1.0;
            job.status = ExportJobStatus.done;
            job.statusText = 'Selesai · ${fmtBytesShort(res.size)}';
            showToast('Ekspor "${job.projectName}" selesai!');
          }
        } catch (e) {
          if (ctrl.cancelled) {
            job.status = ExportJobStatus.cancelled;
            job.statusText = 'Dibatalkan';
          } else {
            job.status = ExportJobStatus.error;
            job.statusText = 'Gagal ekspor';
            job.errorMessage = '$e';
          }
        } finally {
          job.controller = null;
          _scheduleSaveExportQueue();
          notifyListeners();
        }
      }
    } finally {
      _exportQueueRunning = false;
      notifyListeners();
    }
  }

  static String fmtBytesShort(int n) {
    if (n >= 1073741824) return '${(n / 1073741824).toStringAsFixed(2).replaceAll('.', ',')} GB';
    if (n >= 1048576) return '${(n / 1048576).toStringAsFixed(1).replaceAll('.', ',')} MB';
    return '${(n / 1024).round().clamp(0, 999999)} KB';
  }

  Future<void> renameProject(ProjectItem p, String newName) async {
    final n = newName.trim();
    if (n.isEmpty) {
      showToast('Nama proyek tidak boleh kosong.', err: true);
      return;
    }
    p.name = n;
    p.updated = DateTime.now().millisecondsSinceEpoch;
    await saveProjects();
    showToast('Nama proyek diganti.');
    notifyListeners();
  }

  // Posters CRUD
  String nextPosterName() {
    final used = <int>{};
    for (final p in posters) {
      final m = RegExp(r'^Poster (\d+)$').firstMatch(p.name);
      if (m != null) used.add(int.parse(m.group(1)!));
    }
    int k = 1;
    while (used.contains(k)) {
      k++;
    }
    return 'Poster $k';
  }

  Future<PosterItem> createPoster() async {
    posterPid++;
    final now = DateTime.now().millisecondsSinceEpoch;
    final p = PosterItem(
      id: posterPid,
      name: nextPosterName(),
      created: now,
      updated: now,
    );
    posters.insert(0, p);
    await savePosters();
    notifyListeners();
    return p;
  }

  Future<void> savePosters() async {
    await AppStore.savePosters(posters, posterPid);
  }

  Future<void> deletePoster(int id) async {
    final idx = posters.indexWhere((x) => x.id == id);
    if (idx < 0) return;
    final p = posters.removeAt(idx);
    evictTrackCache(p.src?.wavPath);
    evictTrackCache(p.out?.wavPath);
    await AppStore.tryDeleteFile(p.src?.wavPath);
    await AppStore.tryDeleteFile(p.out?.wavPath);
    await AppStore.tryDeleteFile(p.coverPath);
    await AppStore.tryDeleteFile(p.subjectPhotoPath);
    await AppStore.tryDeleteFile(p.bgPhotoPath);
    await AppStore.tryDeleteFile(p.bgVideoPath);
    for (final c in p.cards) {
      await AppStore.tryDeleteFile(c.coverPath);
    }
    await savePosters();
    showToast('Poster dihapus.');
    notifyListeners();
  }

  Future<void> renamePoster(PosterItem p, String newName) async {
    final n = newName.trim();
    if (n.isEmpty) {
      showToast('Nama poster tidak boleh kosong.', err: true);
      return;
    }
    p.name = n;
    p.updated = DateTime.now().millisecondsSinceEpoch;
    await savePosters();
    showToast('Nama poster diganti.');
    notifyListeners();
  }

  List<String> protectedPaths() {
    final out = <String>[];
    for (final t in tracks) {
      out.add(t.wavPath);
    }
    for (final p in projects) {
      if (p.src != null) out.add(p.src!.wavPath);
      if (p.out != null) out.add(p.out!.wavPath);
      if (p.coverPath != null) out.add(p.coverPath!);
      if (p.coverVidPath != null) out.add(p.coverVidPath!);
      if (p.bgVidPath != null) out.add(p.bgVidPath!);
    }
    for (final p in posters) {
      if (p.src != null) out.add(p.src!.wavPath);
      if (p.out != null) out.add(p.out!.wavPath);
      if (p.coverPath != null) out.add(p.coverPath!);
      if (p.subjectPhotoPath != null) out.add(p.subjectPhotoPath!);
      if (p.bgPhotoPath != null) out.add(p.bgPhotoPath!);
      if (p.bgVideoPath != null) out.add(p.bgVideoPath!);
      for (final c in p.cards) {
        if (c.coverPath != null) out.add(c.coverPath!);
      }
    }
    for (final job in exportQueue) {
      final p = job.projectSnapshot;
      if (p.src != null) out.add(p.src!.wavPath);
      if (p.out != null) out.add(p.out!.wavPath);
      if (p.coverPath != null) out.add(p.coverPath!);
      if (p.coverVidPath != null) out.add(p.coverVidPath!);
      if (p.bgVidPath != null) out.add(p.bgVidPath!);
      if (job.result != null) out.add(job.result!.mp4Path);
    }
    return out;
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    mainPlayer.dispose();
    super.dispose();
  }
}
