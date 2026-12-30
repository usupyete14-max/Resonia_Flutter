import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';
import '../../core/app_state.dart';
import '../../core/audio_dsp.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/project_store.dart';
import '../../core/theme.dart';
import '../../core/lyrics_service.dart';
import '../../core/video_exporter.dart';
import '../painters/template_painter.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';
import 'crop_dialogs.dart';
import 'export_result_page.dart';
import 'media_gallery_dialog.dart';

class ProjectEditorPage extends StatefulWidget {
  final AppState state;
  final ProjectItem project;

  const ProjectEditorPage({super.key, required this.state, required this.project});

  @override
  State<ProjectEditorPage> createState() => _ProjectEditorPageState();
}

class _ProjectEditorPageState extends State<ProjectEditorPage> with SingleTickerProviderStateMixin {
  final AudioPlayer _pa = AudioPlayer();
  VideoPlayerController? _bgVc;
  bool _bgVcReady = false;
  ui.Image? _coverImg;
  final List<({ui.Image image, int durMs})> _liveFrames = [];
  int _liveTotalMs = 0;
  ui.Image? _covVidImg;
  bool _covVidOpen = false;
  int _covVidW = 360;
  int _covVidH = 360;
  bool _fetchingCovFrame = false;
  DateTime _lastCovFetch = DateTime.now();

  late Ticker _ticker;
  late final ValueNotifier<double> _renderTick = ValueNotifier<double>(0.0);
  double _animTime = 0.0;
  double _particleTime = 0.0;
  DateTime _lastTickStep = DateTime.now();
  DateTime _lastPaint = DateTime.now();
  bool _draggingLyrics = false;
  bool _lyricsGenerating = false;
  String _lyricsNote = '';

  bool _playing = false;
  double _posSec = 0.0;
  double _durSec = 0.0;
  bool _seeking = false;
  double _seekVal = 0.0;
  String? _loadedAudioPath;
  final ScrollController _toolbarScrollCtrl = ScrollController();

  // Bottom sheet tool panel id:
  // 'cut' | 'tempo' | 'eq' | 'volfade' | 'template' | 'zoom' | 'bg' | 'style' | 'beat' | 'text' | 'bar' | 'sway' | 'fade'
  String? _openPanel;
  String _hint = '';

  late TextEditingController _titleCtrl;
  late TextEditingController _artCtrl;

  // Separated project audio editing state (auto-applies without needing "Selesai"!)
  late AudioFx _fx;
  double _cutS = 0.0;
  double _cutE = 0.0;
  bool _audioDirty = false;
  bool _audioProcessing = false;
  Future<void>? _activeAudioFuture;
  int _audioEditGen = 0;
  Timer? _audioDebounce;
  Float32List? _peaks;
  String _peaksKey = '';
  String? _dragMode;
  double _dragAnchor = 0.0;

  bool _exporting = false;
  double _exportProgress = 0.0;
  Timer? _saveDebounce;
  bool _disposed = false;
  StreamSubscription<bool>? _playSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<ProcessingState>? _procSub;

  bool _lastAnalysisReady = false;

  @override
  void initState() {
    super.initState();
    widget.state.mainPlayer.pause();
    widget.state.addListener(_onAppStateAnalysisChanged);
    _titleCtrl = TextEditingController(text: widget.project.title);
    _artCtrl = TextEditingController(text: widget.project.artist);
    _syncAudioStateFromProject();

    _playSub = _pa.playingStream.listen((on) {
      if (!mounted || _disposed) return;
      setState(() => _playing = on);
      _syncBgVideo();
    });
    _posSub = _pa.positionStream.listen((pos) {
      if (!mounted || _disposed) return;
      setState(() => _posSec = pos.inMilliseconds / 1000.0);
    });
    _durSub = _pa.durationStream.listen((dur) {
      if (!mounted || _disposed || dur == null) return;
      setState(() => _durSec = dur.inMilliseconds / 1000.0);
    });
    _procSub = _pa.processingStateStream.listen((st) async {
      if (_disposed) return;
      if (st == ProcessingState.completed) {
        await _pa.pause();
        await _pa.seek(Duration.zero);
        if (mounted && !_disposed) {
          setState(() => _posSec = 0.0);
        }
        _syncBgVideo();
      }
    });

    _loadProjectMedia();
    _ticker = createTicker((elapsed) {
      if (!mounted || _exporting) return;
      final now = DateTime.now();
      final dt = (now.difference(_lastTickStep).inMicroseconds / 1000000.0).clamp(0.0, 0.08);
      _lastTickStep = now;
      final p = widget.project;
      final hasLiveCover = (p.coverMode == 'live' && (_liveFrames.length > 1 || _covVidOpen)) ||
          (p.coverMode == 'video' && _covVidOpen);
      final hasMotion = _playing ||
          hasLiveCover ||
          p.coverRimGlow ||
          p.coverGlare > 0.02 ||
          p.particleType != 'none';
      final effectiveReduceMotion = widget.state.settings.reduceMotion;
      final fps = widget.state.settings.perfMode == 'low'
          ? 20
          : (widget.state.settings.perfMode == 'high' ? 60 : widget.state.settings.previewFps);
      final minIntervalMs = hasMotion && !effectiveReduceMotion ? (1000 ~/ fps) : 140;
      if (now.difference(_lastPaint).inMilliseconds >= minIntervalMs) {
        final stepDt = (now.difference(_lastPaint).inMicroseconds / 1000000.0).clamp(0.0, 0.12);
        _lastPaint = now;
        if (p.particleType != 'none') {
          double speed = 1.0;
          if (p.particleBass && _playing) {
            final tr = p.activeTrack;
            final lv = widget.state.spectrumAt(tr?.wavPath, _posSec, true);
            final bass = lv.isNotEmpty ? (lv[0] + (lv.length > 1 ? lv[1] : lv[0])) * 0.5 : 0.0;
            speed += bass.clamp(0.0, 1.0) * 2.4;
          }
          _particleTime += stepDt * speed;
        }
        if ((_playing || p.coverMode == 'live') &&
            _covVidOpen &&
            !_fetchingCovFrame &&
            now.difference(_lastCovFetch).inMilliseconds >= (p.coverMode == 'live' ? 75 : 85)) {
          _fetchCoverVideoFrame(
            forceTime: p.coverMode == 'live' && !_playing ? (elapsed.inMilliseconds / 1000.0) : null,
          );
        }
        _animTime = elapsed.inMilliseconds / 1000.0;
        if (_particleTime == 0.0 && dt > 0 && p.particleType != 'none') {
          _particleTime += dt;
        }
        // Only repaint canvas & playback bar on ticker — avoid rebuilding entire editor & bottom sheet!
        _renderTick.value = _animTime;
      }
    })..start();
  }

  void _syncAudioStateFromProject() {
    final p = widget.project;
    _fx = p.fx?.copy() ?? AudioFx(norm: widget.state.settings.defaultNormalize);
    _fx.kOn = false;
    final src = p.src;
    if (src != null) {
      final d = math.max(0.0, src.duration);
      if (p.cutS != null && p.cutE != null && p.cutE! > p.cutS! && d > 0.05) {
        _cutS = p.cutS!.clamp(0.0, math.max(0.0, d - 0.05));
        _cutE = p.cutE!.clamp(math.min(d, _cutS + 0.05), d);
      } else {
        _cutS = 0.0;
        _cutE = d;
      }
    } else {
      _cutS = 0.0;
      _cutE = 0.0;
    }
    _audioDirty = false;
  }

  Future<void> _loadProjectMedia() async {
    final tr = widget.project.activeTrack;
    if (tr != null && File(tr.wavPath).existsSync()) {
      widget.state.ensureTrackAnalyzed(tr.wavPath, priority: true);
      try {
        await _pa.setFilePath(tr.wavPath);
        _loadedAudioPath = tr.wavPath;
        _durSec = tr.duration;
      } catch (_) {}
    } else {
      _hint = 'Proyek kosong. Ketuk Audio atau Dari Video untuk menambah lagu.';
    }
    if (widget.project.src != null) {
      _loadPeaks();
    }
    await _reloadCover();
    await _reloadCoverVideo();
    await _reloadBgVideo();
    if (mounted) setState(() {});
  }

  void _onAppStateAnalysisChanged() {
    if (!mounted || _disposed) return;
    final path = widget.project.activeTrack?.wavPath;
    final ready = widget.state.hasAnalysisFor(path);
    if (ready != _lastAnalysisReady) {
      _lastAnalysisReady = ready;
      setState(() {});
    }
  }

  Future<void> _reloadCoverVideo() async {
    if (_covVidOpen) {
      await NativeBridge.covVideoClose();
      _covVidOpen = false;
    }
    _covVidImg?.dispose();
    _covVidImg = null;
    final p = widget.project;
    if ((p.coverMode == 'video' || p.coverMode == 'live') &&
        p.coverVidPath != null &&
        File(p.coverVidPath!).existsSync()) {
      try {
        int tw = 360;
        int th = 360;
        final meta = await NativeBridge.getVideoMetadata(p.coverVidPath!);
        final vw = (meta?['width'] as num?)?.toInt() ?? 0;
        final vh = (meta?['height'] as num?)?.toInt() ?? 0;
        if (vw > 0 && vh > 0) {
          const maxSide = 360;
          if (vw >= vh) {
            tw = maxSide;
            th = math.max(64, ((maxSide * vh) / vw).round() & ~1);
          } else {
            th = maxSide;
            tw = math.max(64, ((maxSide * vw) / vh).round() & ~1);
          }
        }
        _covVidW = tw;
        _covVidH = th;
        await NativeBridge.covVideoOpen(p.coverVidPath!, tw, th);
        _covVidOpen = true;
        await _fetchCoverVideoFrame(forceTime: _posSec);
      } catch (_) {
        _covVidOpen = false;
      }
    }
  }

  Future<void> _fetchCoverVideoFrame({double? forceTime}) async {
    if (_disposed || !_covVidOpen || _fetchingCovFrame) return;
    _fetchingCovFrame = true;
    _lastCovFetch = DateTime.now();
    try {
      final w = _covVidW;
      final h = _covVidH;
      final bytes = await NativeBridge.covVideoFrameAt(forceTime ?? _posSec);
      if (_disposed || bytes == null || bytes.length < w * h * 4) return;
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(bytes, w, h, ui.PixelFormat.rgba8888, c.complete);
      final img = await c.future;
      if (_disposed || !mounted) {
        img.dispose();
        return;
      }
      _covVidImg?.dispose();
      setState(() => _covVidImg = img);
    } catch (_) {
    } finally {
      _fetchingCovFrame = false;
    }
  }

  void _clearLiveFrames() {
    for (final f in _liveFrames) {
      f.image.dispose();
    }
    _liveFrames.clear();
    _liveTotalMs = 0;
  }

  ui.Image? _activeCoverImage() {
    if (widget.project.coverMode == 'live' && _liveFrames.length > 1 && _liveTotalMs > 0) {
      final targetMs = (_animTime * 1000).round() % _liveTotalMs;
      int acc = 0;
      for (final f in _liveFrames) {
        acc += f.durMs;
        if (targetMs < acc) return f.image;
      }
      return _liveFrames.last.image;
    }
    return _coverImg;
  }

  Future<void> _loadPeaks({int width = 280}) async {
    final src = widget.project.src;
    if (src == null || !File(src.wavPath).existsSync()) {
      if (mounted) setState(() => _peaks = null);
      return;
    }
    final key = '${src.id}:${src.wavPath}:$width';
    if (_peaksKey == key && _peaks != null) return;
    _peaksKey = key;
    if (src.peaksCache != null && src.peaksCacheWidth == width) {
      if (mounted) setState(() => _peaks = src.peaksCache);
      return;
    }
    try {
      final pk = await AudioDsp.computePeaks(src.wavPath, width);
      src.peaksCache = pk;
      src.peaksCacheWidth = width;
      if (mounted && _peaksKey == key) setState(() => _peaks = pk);
    } catch (_) {}
  }

  Future<void> _reloadCover() async {
    _coverImg?.dispose();
    _coverImg = null;
    _clearLiveFrames();
    final cp = widget.project.coverPath;
    if (cp != null && File(cp).existsSync()) {
      try {
        final bytes = await File(cp).readAsBytes();
        final targetW = widget.state.settings.perfMode == 'low'
            ? 400
            : (widget.state.settings.perfMode == 'high' ? 960 : 640);
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: targetW);
        final first = await codec.getNextFrame();
        if (widget.project.coverMode == 'live' && codec.frameCount > 1) {
          final maxFrames = math.min(codec.frameCount, 90);
          final firstDur = first.duration.inMilliseconds <= 0 ? 80 : first.duration.inMilliseconds;
          final loaded = <({ui.Image image, int durMs})>[(image: first.image, durMs: firstDur)];
          int total = firstDur;
          for (int i = 1; i < maxFrames; i++) {
            final fi = await codec.getNextFrame();
            final d = fi.duration.inMilliseconds <= 0 ? 80 : fi.duration.inMilliseconds;
            loaded.add((image: fi.image, durMs: d));
            total += d;
          }
          codec.dispose();
          if (mounted && !_disposed) {
            setState(() {
              _liveFrames.addAll(loaded);
              _liveTotalMs = total;
              _coverImg = null;
            });
          } else {
            for (final f in loaded) {
              f.image.dispose();
            }
          }
        } else {
          codec.dispose();
          if (mounted && !_disposed) {
            setState(() => _coverImg = first.image);
          } else {
            first.image.dispose();
          }
        }
      } catch (_) {}
    }
  }

  Future<void> _reloadBgVideo() async {
    final old = _bgVc;
    _bgVc = null;
    _bgVcReady = false;
    await old?.dispose();

    final bp = widget.project.bgVidPath;
    if (bp != null && File(bp).existsSync()) {
      final vc = VideoPlayerController.file(File(bp));
      _bgVc = vc;
      await vc.setVolume(0);
      await vc.setLooping(true);
      try {
        await vc.initialize();
        if (mounted && _bgVc == vc) {
          setState(() => _bgVcReady = true);
          _syncBgVideo();
        }
      } catch (_) {}
    }
  }

  void _syncBgVideo() {
    final vc = _bgVc;
    if (vc == null || !_bgVcReady || !vc.value.isInitialized) return;
    final durMs = vc.value.duration.inMilliseconds;
    if (durMs <= 0) return;
    final wantMs = (_posSec * 1000).round() % durMs;
    if (_playing) {
      if (!vc.value.isPlaying) vc.play();
      final diff = (vc.value.position.inMilliseconds - wantMs).abs();
      if (diff > 450 && (durMs - diff) > 450) {
        vc.seekTo(Duration(milliseconds: wantMs));
      }
    } else {
      if (vc.value.isPlaying) vc.pause();
      if ((vc.value.position.inMilliseconds - wantMs).abs() > 60) {
        vc.seekTo(Duration(milliseconds: wantMs));
      }
    }
  }

  void _schedSave() {
    widget.project.updated = DateTime.now().millisecondsSinceEpoch;
    if (!widget.state.settings.autoSaveProject) return;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 350), () {
      widget.state.saveProjects();
    });
  }

  void _markAudioDirty({bool debounce = true, int delayMs = 280}) {
    _audioDirty = true;
    _audioEditGen++;
    _audioDebounce?.cancel();
    if (debounce) {
      _audioDebounce = Timer(Duration(milliseconds: delayMs), () {
        if (mounted && !_disposed && _audioDirty && !_audioProcessing) {
          _applyAudioEditsIfNeeded();
        }
      });
    }
  }

  bool _isDefaultAudio(TrackMedia src) {
    final fullRegion = _cutS <= 0.02 && (_cutE - src.duration).abs() <= 0.06;
    return fullRegion &&
        _fx.tempo == 100 &&
        _fx.pitch == 0 &&
        _fx.eqB == 0 &&
        _fx.eqM == 0 &&
        _fx.eqT == 0 &&
        _fx.fxRev == 0 &&
        _fx.fxEcho == 0 &&
        _fx.gain == 100 &&
        _fx.fadeI == 0 &&
        _fx.fadeO == 0 &&
        !_fx.norm;
  }

  Future<void> _applyAudioEditsIfNeeded({bool showProgress = false}) {
    if (_audioProcessing && _activeAudioFuture != null) {
      return _activeAudioFuture!;
    }
    final fut = _applyAudioEditsCore(showProgress: showProgress);
    _activeAudioFuture = fut;
    return fut;
  }

  Future<void> _startPlaybackClean() async {
    final tr = widget.project.activeTrack;
    if (_disposed || tr == null || !File(tr.wavPath).existsSync()) return;
    widget.state.ensureTrackAnalyzed(tr.wavPath, priority: true);
    await widget.state.mainPlayer.pause();
    if (_pa.audioSource == null || _loadedAudioPath != tr.wavPath) {
      final safePos = _posSec >= math.max(0.0, _durSec - 0.15) ? 0.0 : math.max(0.0, _posSec);
      await _pa.setFilePath(
        tr.wavPath,
        initialPosition: Duration(milliseconds: (safePos * 1000).round()),
      );
      _loadedAudioPath = tr.wavPath;
      _posSec = safePos;
      if (_durSec <= 0) _durSec = tr.duration;
    } else if (_pa.processingState == ProcessingState.completed ||
        (_durSec > 0.2 && _posSec >= _durSec - 0.12)) {
      await _pa.seek(Duration.zero);
      if (mounted && !_disposed) setState(() => _posSec = 0.0);
    }
    await _pa.setVolume(1.0);
    // Do NOT await _pa.play() because just_audio completes play() only when paused/finished!
    unawaited(
      _pa.play().catchError((e) {
        if (mounted && !_disposed) {
          widget.state.showToast('Gagal memutar audio: $e', err: true);
        }
      }),
    );
  }

  Future<void> _applyAudioEditsCore({bool showProgress = false}) async {
    final p = widget.project;
    final src = p.src;
    if (!_audioDirty || src == null || _audioProcessing) return;
    _audioDebounce?.cancel();
    final gen = _audioEditGen;
    final resumePos = _posSec;
    setState(() => _audioProcessing = true);
    bool shouldAutoPlay = false;

    try {
      if (_isDefaultAudio(src)) {
        _audioDirty = false;
        final oldOutPath = p.out?.wavPath;
        if (_disposed) return;
        await _pa.stop();
        _loadedAudioPath = null;
        widget.state.evictTrackCache(oldOutPath);
        await AppStore.tryDeleteFile(oldOutPath);
        p.out = null;
        p.cutS = null;
        p.cutE = null;
        p.fx = _fx.copy();
        if (!_disposed && File(src.wavPath).existsSync()) {
          widget.state.ensureTrackAnalyzed(src.wavPath, priority: true);
          _durSec = src.duration;
          final targetPos = resumePos >= math.max(0.0, _durSec - 0.25)
              ? 0.0
              : resumePos.clamp(0.0, math.max(0.0, _durSec - 0.1)).toDouble();
          await _pa.setFilePath(
            src.wavPath,
            initialPosition: Duration(milliseconds: (targetPos * 1000).round()),
          );
          _loadedAudioPath = src.wavPath;
          await _pa.setVolume(1.0);
          _posSec = targetPos;
          shouldAutoPlay = widget.state.settings.autoPlayOnAudioEdit;
        }
        p.updated = DateTime.now().millisecondsSinceEpoch;
        await widget.state.saveProjects();
        if (mounted && !_disposed) setState(() {});
        return;
      }

      if (showProgress && mounted && !_disposed) {
        widget.state.setMiniPop(true, 'Menyiapkan audio…', 0.15);
      }

      final cutS = _cutS;
      final cutE = _cutE;
      final fxSnap = _fx.copy();
      widget.state.tid++;
      final dir = await AppStore.projectsDir();
      final outPath = '${dir.path}/out_${widget.state.tid}.wav';

      final wav = await AudioDsp.processRegionToWav(
        srcWavPath: src.wavPath,
        outWavPath: outPath,
        cutS: cutS,
        cutE: cutE,
        fx: fxSnap,
        onProgress: showProgress
            ? (prog) {
                if (!_disposed) {
                  widget.state.setMiniPop(true, 'Menyiapkan ${(prog * 100).round()}%', math.max(0.15, prog));
                }
              }
            : null,
      );

      final outTrack = TrackMedia(
        id: widget.state.tid,
        name: '${src.name} (edit)',
        tag: 'Proyek',
        wavPath: outPath,
        duration: wav.duration,
        sampleRate: wav.sampleRate,
        channels: wav.channels,
      );

      final oldOutPath = p.out?.wavPath;
      if (!_disposed) {
        await _pa.stop();
        _loadedAudioPath = null;
      }
      widget.state.evictTrackCache(oldOutPath);
      await AppStore.tryDeleteFile(oldOutPath);
      p.out = outTrack;
      p.cutS = cutS;
      p.cutE = cutE;
      p.fx = fxSnap;
      p.updated = DateTime.now().millisecondsSinceEpoch;
      widget.state.ensureTrackAnalyzed(outPath, priority: true);
      if (!_disposed && File(outPath).existsSync()) {
        _durSec = outTrack.duration;
        final targetPos = resumePos >= math.max(0.0, _durSec - 0.25)
            ? 0.0
            : resumePos.clamp(0.0, math.max(0.0, _durSec - 0.1)).toDouble();
        await _pa.setFilePath(
          outPath,
          initialPosition: Duration(milliseconds: (targetPos * 1000).round()),
        );
        _loadedAudioPath = outPath;
        await _pa.setVolume(1.0);
        _posSec = targetPos;
        shouldAutoPlay = widget.state.settings.autoPlayOnAudioEdit;
      }
      await widget.state.saveProjects();

      if (gen == _audioEditGen) {
        _audioDirty = false;
      }
      if (mounted && !_disposed) setState(() {});
    } catch (e) {
      if (mounted && !_disposed) {
        widget.state.showToast('Gagal memproses audio: $e', err: true);
      }
    } finally {
      _audioProcessing = false;
      _activeAudioFuture = null;
      if (showProgress) widget.state.setMiniPop(false);
      if (mounted && !_disposed) setState(() {});
      // If user kept dragging while processing, process latest edits cleanly
      if (mounted && !_disposed && _audioDirty && _audioEditGen != gen) {
        _applyAudioEditsIfNeeded(showProgress: showProgress);
      } else if (shouldAutoPlay && mounted && !_disposed) {
        _startPlaybackClean();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _saveDebounce?.cancel();
    _audioDebounce?.cancel();
    _playSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _procSub?.cancel();
    _ticker.dispose();
    _toolbarScrollCtrl.dispose();
    widget.state.removeListener(_onAppStateAnalysisChanged);
    _renderTick.dispose();
    _pa.dispose();
    _bgVc?.dispose();
    _coverImg?.dispose();
    _clearLiveFrames();
    _covVidImg?.dispose();
    if (_covVidOpen) NativeBridge.covVideoClose();
    _titleCtrl.dispose();
    _artCtrl.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    final tr = widget.project.activeTrack;
    if (tr == null) {
      widget.state.showToast('Tambahkan lagu dulu lewat Audio atau Dari Video.', err: true);
      return;
    }
    _audioDebounce?.cancel();
    while (_audioProcessing || _audioDirty) {
      await _applyAudioEditsIfNeeded(showProgress: false);
    }
    await widget.state.mainPlayer.pause();
    if (_pa.playing || _playing) {
      await _pa.pause();
    } else {
      await _startPlaybackClean();
    }
  }

  Future<void> _pickAudioOrVideo(String kind) async {
    final picked = await pickMediaWithGallery(
      context,
      widget.state,
      kind: kind,
      allowVideoInAudio: kind == 'audio',
      previewVideoBeforeConfirm: kind == 'video',
    );
    if (picked == null || !mounted) return;
    final p = widget.project;
    final res = await widget.state.importMediaFile(
      picked.path,
      picked.name,
      addToPlaylist: false,
      say: (m, e) {
        if (mounted) setState(() => _hint = m);
        if (e) widget.state.showToast(m, err: true);
      },
    );
    if (res.track == null || !mounted) return;

    TrackMedia finalTrack = res.track!;
    if (picked.trimStart != null &&
        picked.trimEnd != null &&
        finalTrack.duration > 0.25 &&
        (picked.trimStart! > 0.05 || picked.trimEnd! < finalTrack.duration - 0.05)) {
      final ts = picked.trimStart!.clamp(0.0, math.max(0.0, finalTrack.duration - 0.1)).toDouble();
      final te = picked.trimEnd!.clamp(math.min(finalTrack.duration, ts + 0.1), finalTrack.duration).toDouble();
      if (te - ts >= 0.1) {
        final dir = await AppStore.projectsDir();
        final trimmedPath = '${dir.path}/src_${DateTime.now().microsecondsSinceEpoch}.wav';
        final wav = await AudioDsp.processRegionToWav(
          srcWavPath: finalTrack.wavPath,
          outWavPath: trimmedPath,
          cutS: ts,
          cutE: te,
          fx: AudioFx(),
        );
        await AppStore.tryDeleteFile(finalTrack.wavPath);
        finalTrack = TrackMedia(
          id: finalTrack.id,
          name: finalTrack.name,
          tag: finalTrack.tag,
          wavPath: trimmedPath,
          duration: wav.duration,
          sampleRate: wav.sampleRate,
          channels: wav.channels,
        );
      }
    }

    await _pa.stop();
    await AppStore.tryDeleteFile(p.src?.wavPath);
    await AppStore.tryDeleteFile(p.out?.wavPath);
    p.src = finalTrack;
    p.out = null;
    p.fx = null;
    p.cutS = null;
    p.cutE = null;
    if (!p.tEdited) {
      p.title = finalTrack.name;
      _titleCtrl.text = p.title;
    }
    if (res.coverPath != null && p.coverPath == null) {
      p.coverPath = res.coverPath;
      await _reloadCover();
    }
    p.updated = DateTime.now().millisecondsSinceEpoch;
    _hint = '';
    _syncAudioStateFromProject();
    _loadPeaks();
    widget.state.ensureTrackAnalyzed(finalTrack.wavPath, priority: true);
    await _pa.setFilePath(finalTrack.wavPath);
    _loadedAudioPath = finalTrack.wavPath;
    _durSec = finalTrack.duration;
    _posSec = 0;
    await widget.state.saveProjects();
    if (mounted) setState(() {});
    widget.state.showToast('Lagu ditambahkan ke proyek.');
  }

  Future<void> _pickCoverPhoto(bool liveMode) async {
    if (!liveMode) {
      final picked = await pickMediaWithGallery(context, widget.state, kind: 'image');
      if (picked == null || !mounted) return;
      final cropped = await showCoverCropperDialog(context, picked.path);
      if (cropped != null && mounted) {
        await AppStore.tryDeleteFile(widget.project.coverPath);
        await AppStore.tryDeleteFile(widget.project.coverVidPath);
        widget.project.coverVidPath = null;
        widget.project.coverVidName = null;
        widget.project.coverCrop = null;
        widget.project.coverPath = cropped;
        widget.project.coverMode = 'image';
        widget.project.updated = DateTime.now().millisecondsSinceEpoch;
        await _reloadCover();
        await _reloadCoverVideo();
        await widget.state.saveProjects();
        if (mounted) setState(() {});
      }
      return;
    }

    final picked = await pickMediaWithGallery(context, widget.state, kind: 'live');
    if (picked == null || !mounted) return;
    setState(() => _hint = 'Memeriksa foto live…');
    final prep = await NativeBridge.prepareLivePhoto(picked.path);
    if (!mounted) return;
    setState(() => _hint = '');
    if (prep == null || prep['valid'] != true) {
      widget.state.showToast(
        (prep?['reason'] as String?) ?? 'File ini bukan Foto Live bergerak (GIF/WebP/Motion Photo).',
        err: true,
      );
      return;
    }

    final prepKind = prep['kind'] as String? ?? 'animated_image';
    final prepPath = (prep['path'] as String?) ?? picked.path;
    final crop = await showCoverMotionCropperDialog(
      context,
      path: prepPath,
      isVideo: prepKind == 'video',
      initialCrop: widget.project.coverCrop,
    );
    if (crop == null || !mounted) return;

    if (prepKind == 'video') {
      final savedVid = await AppStore.copyFileToProjectMedia(prepPath, 'covlive', 'mp4');
      await AppStore.tryDeleteFile(widget.project.coverVidPath);
      widget.project.coverVidPath = savedVid;
      widget.project.coverVidName = picked.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      widget.project.coverCrop = crop;
      widget.project.coverMode = 'live';
      final rawThumb = await NativeBridge.extractVideoCover(savedVid);
      if (rawThumb != null) {
        await AppStore.tryDeleteFile(widget.project.coverPath);
        widget.project.coverPath = await AppStore.copyFileToProjectMedia(rawThumb, 'cov', 'jpg');
        await AppStore.tryDeleteFile(rawThumb);
      }
      await _reloadCover();
      await _reloadCoverVideo();
    } else {
      final ext = picked.name.contains('.') ? picked.name.split('.').last.toLowerCase() : 'gif';
      final savedImg = await AppStore.copyFileToProjectMedia(prepPath, 'covlive', ext);
      await AppStore.tryDeleteFile(widget.project.coverPath);
      await AppStore.tryDeleteFile(widget.project.coverVidPath);
      widget.project.coverVidPath = null;
      widget.project.coverVidName = null;
      widget.project.coverCrop = crop;
      widget.project.coverPath = savedImg;
      widget.project.coverMode = 'live';
      await _reloadCover();
      await _reloadCoverVideo();
    }
    widget.project.updated = DateTime.now().millisecondsSinceEpoch;
    await widget.state.saveProjects();
    if (mounted) setState(() {});
    widget.state.showToast('Foto Live cover dipasang & bergerak otomatis.');
  }

  Future<void> _pickCoverVideo() async {
    final picked = await pickMediaWithGallery(context, widget.state, kind: 'video');
    if (picked == null || !mounted) return;
    setState(() => _hint = 'Memeriksa video cover…');
    final meta = await NativeBridge.getVideoMetadata(picked.path);
    if (!mounted) return;
    setState(() => _hint = '');
    if (meta == null) {
      widget.state.showToast('Video tidak bisa dibaca untuk cover. Coba MP4 lain.', err: true);
      return;
    }
    final crop = await showCoverMotionCropperDialog(
      context,
      path: picked.path,
      isVideo: true,
      initialCrop: widget.project.coverCrop,
    );
    if (crop == null || !mounted) return;
    final savedPath = await AppStore.copyFileToProjectMedia(
      picked.path,
      'covvid',
      picked.name.split('.').last,
    );
    await AppStore.tryDeleteFile(widget.project.coverVidPath);
    widget.project.coverVidPath = savedPath;
    widget.project.coverVidName = picked.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    widget.project.coverCrop = crop;
    widget.project.coverMode = 'video';
    final rawThumb = await NativeBridge.extractVideoCover(savedPath);
    if (rawThumb != null) {
      await AppStore.tryDeleteFile(widget.project.coverPath);
      widget.project.coverPath = await AppStore.copyFileToProjectMedia(rawThumb, 'cov', 'jpg');
      await AppStore.tryDeleteFile(rawThumb);
      await _reloadCover();
    }
    await _reloadCoverVideo();
    await widget.state.saveProjects();
    if (mounted) setState(() {});
    widget.state.showToast('Video cover dipasang.');
  }

  Future<void> _pickBgVideo() async {
    final picked = await pickMediaWithGallery(context, widget.state, kind: 'video');
    if (picked == null || !mounted) return;
    setState(() => _hint = 'Memeriksa video latar…');
    final meta = await NativeBridge.getVideoMetadata(picked.path);
    if (!mounted) return;
    setState(() => _hint = '');
    if (meta == null) {
      widget.state.showToast('Video ini tidak bisa dibaca/diputar. Coba format MP4 (H.264).', err: true);
      return;
    }
    final savedPath = await AppStore.copyFileToProjectMedia(
      picked.path,
      'bgvid',
      picked.name.split('.').last,
    );
    await AppStore.tryDeleteFile(widget.project.bgVidPath);
    widget.project.bgVidPath = savedPath;
    widget.project.bgVidName = picked.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    widget.project.bgCrop = BgCrop();
    widget.project.bg = 0;
    widget.project.updated = DateTime.now().millisecondsSinceEpoch;
    await _reloadBgVideo();
    await widget.state.saveProjects();
    widget.state.showToast('Video latar dipasang. Ketuk Crop untuk geser/zoom.');
  }

  Future<void> _showImportPresetDialog() async {
    final others = widget.state.projects.where((p) => p.id != widget.project.id).toList();
    if (others.isEmpty) {
      widget.state.showToast('Belum ada proyek lain untuk diimpor preset-nya.');
      return;
    }

    final selected = await showModalBottomSheet<ProjectItem>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        final pal = ResoniaThemeScope.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.65),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: pal.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: pal.line, borderRadius: BorderRadius.circular(99)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Impor Preset dari Proyek Lain',
                    style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: pal.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Mengambil semua pengaturan template, efek, posisi, partikel & latar dari proyek terpilih (cover, musik & teks proyek ini tidak diubah).',
                    style: TextStyle(fontSize: 12.2, color: pal.muted, height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: others.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final item = others[idx];
                        final tplTitle = allTemplates
                            .firstWhere((t) => t.id == item.tpl, orElse: () => allTemplates.first)
                            .title;
                        return InkWell(
                          onTap: () => Navigator.pop(ctx, item),
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: pal.surface2,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: pal.line),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$tplTitle · ${item.landscape ? "16:9 Landscape" : "9:16 Potrait"} · ${item.particleType == "none" ? "Tanpa partikel" : "Partikel"}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12, color: pal.muted, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ResoniaIcon(ResoniaIconType.chev, size: 18, color: pal.muted),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  ResoniaButton(
                    minHeight: 42,
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Batal'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted || _disposed) return;

    final proj = widget.project;
    final oldBgVidPath = proj.bgVidPath;
    await widget.state.importPresetFromProject(proj, selected);
    if (oldBgVidPath != null &&
        oldBgVidPath != proj.bgVidPath &&
        !widget.state.protectedPaths().contains(oldBgVidPath)) {
      await AppStore.tryDeleteFile(oldBgVidPath);
    }

    _fx = proj.fx?.copy() ?? AudioFx(norm: widget.state.settings.defaultNormalize);
    _fx.kOn = false;
    await _reloadBgVideo();
    if (proj.src != null) {
      _audioDirty = true;
      await _applyAudioEditsIfNeeded(showProgress: true);
    }
    _renderTick.value = _animTime + 0.0001;
    if (mounted) {
      setState(() {});
      widget.state.showToast('Preset dari "${selected.name}" diterapkan (cover, musik & teks tetap aman).');
    }
  }

  Future<void> _startExport() async {
    if (_audioProcessing || _audioDirty) {
      await _applyAudioEditsIfNeeded(showProgress: true);
      if (_audioDirty) await _applyAudioEditsIfNeeded(showProgress: true);
    }
    final tr = widget.project.activeTrack;
    if (tr == null) {
      widget.state.showToast('Tambahkan lagu dulu lewat Audio atau Dari Video.', err: true);
      return;
    }
    await _pa.pause();
    await _bgVc?.pause();

    if (!mounted) return;
    final choice = await _showExportOptionsDialog(tr);
    if (choice == null || !mounted) return;

    if (widget.state.settings.exportPathMode == 'custom') {
      final st = await NativeBridge.getExportFolderState();
      if (st['valid'] != true) {
        final picked = await NativeBridge.pickExportFolder();
        if (picked?['picked'] != true) {
          widget.state.showToast('Pilih folder tujuan dulu di Pengaturan.', err: true);
          return;
        }
      }
    }

    if (choice.queue || widget.state.isExportQueueRunning) {
      widget.state.enqueueVideoExport(
        widget.project,
        qualityK: choice.q,
        fps: choice.f,
        silent: true,
      );
      widget.state.showToast(
        widget.state.isExportQueueRunning && !choice.queue
            ? 'Ekspor lain sedang berjalan; "${widget.project.name}" dimasukkan ke Tab Ekspor.'
            : '"${widget.project.name}" masuk Tab Ekspor! Silakan keluar atau kerjakan video lain.',
      );
      return;
    }

    final ctrl = ExportController();
    setState(() {
      _exporting = true;
      _exportProgress = 0.0;
    });

    final progNotifier = ValueNotifier<double>(0.0);
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.78),
      builder: (ctx) => _ExportProgressDialog(
        progress: progNotifier,
        onCancel: () => ctrl.cancel(),
      ),
    );

    if (_covVidOpen) {
      await NativeBridge.covVideoClose();
      _covVidOpen = false;
    }

    try {
      final result = await VideoExporter.exportProject(
        state: widget.state,
        project: widget.project,
        qualityK: choice.q,
        fps: choice.f,
        controller: ctrl,
        onProgress: (p) {
          progNotifier.value = p;
          if (mounted) setState(() => _exportProgress = p);
        },
      );

      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      if (ctrl.cancelled || result == null) {
        widget.state.showToast('Ekspor dibatalkan.');
      } else if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ExportResultPage(state: widget.state, data: result),
          ),
        );
      }
    } catch (e) {
      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      if (ctrl.cancelled) {
        widget.state.showToast('Ekspor dibatalkan.');
      } else {
        widget.state.showToast('Gagal ekspor: $e', err: true);
      }
    } finally {
      progNotifier.dispose();
      _reloadCoverVideo();
      if (mounted) {
        setState(() {
          _exporting = false;
          _exportProgress = 0.0;
        });
      }
    }
  }

  Future<({int q, int f, bool queue})?> _showExportOptionsDialog(TrackMedia track) {
    int q = widget.state.settings.expQ;
    int f = widget.state.settings.expF;
    if (!exportQualityOptions.any((e) => e.k == q)) q = 720;
    if (!exportFpsOptions.contains(f)) f = 30;

    return showDialog<({int q, int f, bool queue})>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.78),
      builder: (ctx) {
        final p = ResoniaThemeScope.of(context);
        return StatefulBuilder(
          builder: (_, setLocal) {
            final qOpt = exportQualityOptions.firstWhere((e) => e.k == q);
            final ew = widget.project.landscape ? qOpt.h : qOpt.w;
            final eh = widget.project.landscape ? qOpt.w : qOpt.h;
            final mb = exportBitrate(ew, eh, f) * track.duration / 8.0 / 1048576.0;
            String warn = '';
            if (q >= 1080 && f >= 60) {
              warn = ' Kombinasi 1080p 60fps butuh proses lebih lama di HP; hasil video tetap mulus tanpa lag.';
            } else if (track.duration > 180) {
              warn = ' Durasi lagu cukup panjang (${fmtS(track.duration)}); biarkan layar menyala selama proses.';
            }
            if (widget.project.bgVidPath != null && widget.project.bg == 0) {
              warn += ' Video latar memperlambat proses render.';
            }
            final info =
                '${qOpt.d} · $ew×$eh · $f fps · perkiraan ${mb < 10 ? decComma(mb, 1) : mb.round()} MB.$warn';

            return Dialog(
              backgroundColor: p.surface,
              insetPadding: const EdgeInsets.all(16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
                side: BorderSide(color: p.line),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Ekspor video', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.ink)),
                      const SizedBox(height: 12),
                      Text('Kualitas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.muted)),
                      const SizedBox(height: 6),
                      ResoniaSeg<int>(
                        items: exportQualityOptions.map((e) => e.k).toList(),
                        value: q,
                        label: (v) => exportQualityOptions.firstWhere((e) => e.k == v).n,
                        onChanged: (v) => setLocal(() => q = v),
                      ),
                      const SizedBox(height: 12),
                      Text('Frame rate', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.muted)),
                      const SizedBox(height: 6),
                      ResoniaSeg<int>(
                        items: exportFpsOptions,
                        value: f,
                        label: (v) => '$v fps',
                        onChanged: (v) => setLocal(() => f = v),
                      ),
                      const SizedBox(height: 10),
                      Text(info, style: TextStyle(fontSize: 13, color: p.muted)),
                      const SizedBox(height: 14),
                      ResoniaButton(
                        primary: true,
                        onPressed: () => Navigator.pop(ctx, (q: q, f: f, queue: false)),
                        child: const Text('Ekspor Sekarang'),
                      ),
                      const SizedBox(height: 8),
                      ResoniaButton(
                        onPressed: () => Navigator.pop(ctx, (q: q, f: f, queue: true)),
                        child: const Text('Masukkan ke Antrean (Tab Ekspor)'),
                      ),
                      const SizedBox(height: 8),
                      ResoniaButton(
                        onPressed: () => Navigator.pop(ctx, null),
                        child: const Text('Batal'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _handleCanvasTap(Offset localPos, Size boxSize) {
    final tr = widget.project.activeTrack;
    if (tr == null) return;
    if (widget.project.landscape) {
      _togglePlay();
      return;
    }
    final k = math.min(boxSize.width / 540.0, boxSize.height / 960.0);
    final ox = (boxSize.width - 540.0 * k) / 2;
    final oy = (boxSize.height - 960.0 * k) / 2;
    double x = (localPos.dx - ox) / k;
    double y = (localPos.dy - oy) / k;
    final z = widget.project.zoom;
    x = 270.0 + (x - 270.0 - widget.project.cardX * 540.0) / z;
    y = 480.0 + (y - 480.0 - widget.project.cardY * 960.0) / z;
    final d = _durSec > 0 ? _durSec : tr.duration;

    if (widget.project.tpl == 'wide') {
      const tx = 36.0 + 22 + 176 + 22;
      const rx = 36.0 + 468.0 - 26;
      const by = 309.0 + 130;
      const cy = 309.0 + 184;
      if ((y - by).abs() < 18 && x > tx - 8 && x < rx + 8 && d > 0) {
        _pa.seek(Duration(milliseconds: ((x - tx) / (rx - tx) * d * 1000).clamp(0, d * 1000).round()));
      } else if ((y - cy).abs() < 28) {
        if (x > tx + 8 && x < tx + 79) {
          _pa.seek(Duration(milliseconds: math.max(0, (_posSec - 10) * 1000).round()));
        } else if ((x - (tx + 109)).abs() <= 30) {
          _togglePlay();
        } else if (x > tx + 139 && x < tx + 210) {
          _pa.seek(Duration(milliseconds: math.min(d * 1000, (_posSec + 10) * 1000).round()));
        }
      }
    } else if (widget.project.tpl == 'control') {
      if ((y - 448).abs() < 20 && x > 62 && x < 478 && d > 0) {
        _pa.seek(Duration(milliseconds: ((x - 62) / 416 * d * 1000).clamp(0, d * 1000).round()));
      } else if ((y - 396).abs() < 28 && x > 200) {
        if (x < 290) {
          _pa.seek(Duration(milliseconds: math.max(0, (_posSec - 10) * 1000).round()));
        } else if (x < 395) {
          _togglePlay();
        } else {
          _pa.seek(Duration(milliseconds: math.min(d * 1000, (_posSec + 10) * 1000).round()));
        }
      }
    } else if (widget.project.tpl == 'classic') {
      if (y > 620 && y < 672 && x > 52 && x < 488 && d > 0) {
        _pa.seek(Duration(milliseconds: ((x - 52) / 436 * d * 1000).clamp(0, d * 1000).round()));
      } else if (y > 685 && y < 795) {
        if (x > 128 && x < 226) {
          _pa.seek(Duration(milliseconds: math.max(0, (_posSec - 10) * 1000).round()));
        } else if (x >= 226 && x <= 314) {
          _togglePlay();
        } else if (x > 314 && x < 412) {
          _pa.seek(Duration(milliseconds: math.min(d * 1000, (_posSec + 10) * 1000).round()));
        }
      }
    } else {
      _togglePlay();
    }
  }

  Future<void> _openToolPanel(String id) async {
    if ((id == 'cut' || id == 'tempo' || id == 'eq' || id == 'volfade') && widget.project.src == null) {
      widget.state.showToast('Tambahkan lagu dulu lewat Audio atau Dari Video.', err: true);
      return;
    }
    if (id == 'cut') _loadPeaks();
    setState(() {
      _hint = '';
      _openPanel = _openPanel == id ? null : id;
    });
  }

  Future<void> _closePanel() async {
    setState(() => _openPanel = null);
    if (_audioDirty && !_audioProcessing) {
      // Trigger non-blocking background update immediately without locking the UI
      _applyAudioEditsIfNeeded(showProgress: false);
    }
  }

  Future<void> _exitProject() async {
    if (_openPanel != null) {
      await _closePanel();
      return;
    }
    if (_audioProcessing || _audioDirty) {
      await _applyAudioEditsIfNeeded(showProgress: false);
      if (_audioDirty) await _applyAudioEditsIfNeeded(showProgress: false);
    }
    await _pa.pause();
    await _bgVc?.pause();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pal = ResoniaThemeScope.of(context);
    final proj = widget.project;
    final tr = proj.activeTrack;
    final dur = _durSec > 0 ? _durSec : (tr?.duration ?? 0.0);
    final cur = _seeking ? _seekVal * dur : _posSec;
    final liveBgVid = _bgVcReady && _bgVc != null && proj.bg == 0 && proj.bgVidPath != null;
    final lowPerf = widget.state.settings.perfMode == 'low';
    final reduceMotion = widget.state.settings.reduceMotion;
    final sheetOpen = _openPanel != null;
    final screenH = MediaQuery.of(context).size.height;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitProject();
      },
      child: Scaffold(
        backgroundColor: pal.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top bar
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                child: Row(
                  children: [
                    InkWell(
                      onTap: _exitProject,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: pal.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: pal.line),
                        ),
                        child: Center(child: ResoniaIcon(ResoniaIconType.back, size: 22, color: pal.ink)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        onTap: () async {
                          final v = await showAskTextDialog(context, 'Ganti nama proyek', proj.name);
                          if (v != null) {
                            await widget.state.renameProject(proj, v);
                            if (mounted) setState(() {});
                          }
                        },
                        child: Text(
                          proj.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.ink),
                        ),
                      ),
                    ),
                    if (_audioProcessing)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: pal.accent),
                        ),
                      ),
                    IconButton(
                      onPressed: () async {
                        final v = await showAskTextDialog(context, 'Ganti nama proyek', proj.name);
                        if (v != null) {
                          await widget.state.renameProject(proj, v);
                          if (mounted) setState(() {});
                        }
                      },
                      icon: ResoniaIcon(ResoniaIconType.edit, size: 22, color: pal.ink),
                    ),
                    ResoniaButton(
                      primary: true,
                      minHeight: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      onPressed: _exporting ? null : _startExport,
                      child: Text(
                        _exporting ? '${(_exportProgress * 100).round()}%' : 'Ekspor',
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),

              // Stage (smoothly shares space with bottom-half sheet)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: reduceMotion ? 0 : 240),
                      curve: Curves.easeOutCubic,
                      child: AspectRatio(
                        aspectRatio: proj.landscape ? 16 / 9 : 9 / 16,
                        child: Hero(
                          tag: 'resonia_stage_${proj.id}',
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: pal.line),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(17),
                              child: RepaintBoundary(
                                child: LayoutBuilder(
                                  builder: (_, box) {
                                    final boxSize = Size(box.maxWidth, box.maxHeight);
                                    final cW = proj.landscape ? 960.0 : 540.0;
                                    final cH = proj.landscape ? 540.0 : 960.0;
                                    final scaleK = math.min(boxSize.width / cW, boxSize.height / cH);
                                    return GestureDetector(
                                      onTapUp: (d) => _handleCanvasTap(d.localPosition, boxSize),
                                      onPanStart: (d) {
                                        _draggingLyrics = hitTestProjectLyrics(d.localPosition, boxSize, proj);
                                      },
                                      onPanUpdate: (d) {
                                        if (!_draggingLyrics || scaleK <= 0) return;
                                        setState(() {
                                          proj.lyricsOffsetX = (proj.lyricsOffsetX + d.delta.dx / (cW * scaleK)).clamp(-0.5, 0.5);
                                          proj.lyricsOffsetY = (proj.lyricsOffsetY + d.delta.dy / (cH * scaleK)).clamp(-0.5, 0.5);
                                        });
                                        _schedSave();
                                      },
                                      onPanEnd: (_) => _draggingLyrics = false,
                                      onPanCancel: () => _draggingLyrics = false,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            if (liveBgVid)
                                              _LiveBgVideoLayer(
                                                controller: _bgVc!,
                                                crop: proj.bgCrop,
                                                blur: proj.blur,
                                                lowPerf: lowPerf || widget.state.settings.reduceBlur,
                                                boxSize: boxSize,
                                              ),
                                            ValueListenableBuilder<double>(
                                              valueListenable: _renderTick,
                                              builder: (_, animT, __) {
                                                final curT = _seeking ? _seekVal * dur : _posSec;
                                                final lv = widget.state.spectrumAt(tr?.wavPath, curT, _playing);
                                                final bs = widget.state.beatScaleFor(proj, curT, _playing);
                                                return CustomPaint(
                                                  painter: TemplatePainter(
                                                    project: proj,
                                                    t: curT,
                                                    duration: dur,
                                                    playing: _playing,
                                                    levels: lv,
                                                    beatScale: bs,
                                                    animTime: animT,
                                                    particleTime: _particleTime,
                                                    coverImage: _activeCoverImage(),
                                                    coverVideoImage: _covVidImg,
                                                    hasLiveBgVideo: liveBgVid,
                                                    lowPerfMode: lowPerf,
                                                    reduceBlur: widget.state.settings.reduceBlur,
                                                  ),
                                                  child: const SizedBox.expand(),
                                                );
                                              },
                                            ),
                                          ],
                                        ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Playback bar
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 14, 2),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: tr == null
                          ? null
                          : () {
                              _pa.seek(Duration(milliseconds: math.max(0, (_posSec - 10) * 1000).round()));
                              _syncBgVideo();
                            },
                      icon: ResoniaIcon(ResoniaIconType.back10, size: 26, color: pal.ink, strokeWidth: 1.9),
                    ),
                    GestureDetector(
                      onTap: _togglePlay,
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: pal.accent,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: pal.edge, offset: const Offset(0, 3), blurRadius: 0)],
                        ),
                        child: Center(
                          child: ResoniaIcon(
                            _playing ? ResoniaIconType.pause : ResoniaIconType.play,
                            size: 24,
                            color: pal.accentInk,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: tr == null
                          ? null
                          : () {
                              _pa.seek(Duration(milliseconds: math.min(dur * 1000, (_posSec + 10) * 1000).round()));
                              _syncBgVideo();
                            },
                      icon: ResoniaIcon(ResoniaIconType.fwd10, size: 26, color: pal.ink, strokeWidth: 1.9),
                    ),
                    Text(fmtS(cur), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.ink)),
                    Expanded(
                      child: ResoniaSlider(
                        value: dur > 0 ? (cur / dur).clamp(0.0, 1.0) : 0.0,
                        min: 0,
                        max: 1,
                        onChanged: tr == null
                            ? null
                            : (v) {
                                setState(() {
                                  _seeking = true;
                                  _seekVal = v;
                                });
                              },
                        onChangeEnd: tr == null
                            ? null
                            : (v) {
                                setState(() => _seeking = false);
                                _pa.seek(Duration(milliseconds: (v * dur * 1000).round()));
                                _syncBgVideo();
                              },
                      ),
                    ),
                    Text(fmtS(dur), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.ink)),
                  ],
                ),
              ),

              // Compact status + Putar Otomatis (ON/OFF) toggle
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _hint.isNotEmpty && !sheetOpen
                            ? _hint
                            : (_audioProcessing ? 'Memproses perubahan audio…' : ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: pal.muted),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () {
                        final next = !widget.state.settings.autoPlayOnAudioEdit;
                        setState(() => widget.state.settings.autoPlayOnAudioEdit = next);
                        widget.state.updateSettings((s) => s.autoPlayOnAudioEdit = next);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          color: widget.state.settings.autoPlayOnAudioEdit ? pal.accent : pal.surface2,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: widget.state.settings.autoPlayOnAudioEdit ? pal.accent : pal.line,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.state.settings.autoPlayOnAudioEdit
                                  ? Icons.play_circle_filled_rounded
                                  : Icons.pause_circle_outline_rounded,
                              size: 14,
                              color: widget.state.settings.autoPlayOnAudioEdit ? pal.accentInk : pal.muted,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Putar Otomatis: ${widget.state.settings.autoPlayOnAudioEdit ? 'ON' : 'OFF'}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: widget.state.settings.autoPlayOnAudioEdit ? pal.accentInk : pal.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Persistent horizontal toolbar (preserves exact scroll position across sheet opens!)
              Visibility(
                visible: !sheetOpen,
                maintainState: true,
                child: Container(
                  height: 86,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: ListView(
                    key: const PageStorageKey<String>('proj_toolbar_scroll'),
                    controller: _toolbarScrollCtrl,
                    scrollDirection: Axis.horizontal,
                    children: [
                      _ToolBtn(icon: ResoniaIconType.note, label: 'Audio', onTap: () => _pickAudioOrVideo('audio')),
                      _ToolBtn(icon: ResoniaIconType.film, label: 'Dari Video', onTap: () => _pickAudioOrVideo('video')),
                      _ToolBtn(icon: ResoniaIconType.cut, label: 'Potong', onTap: () => _openToolPanel('cut')),
                      _ToolBtn(icon: ResoniaIconType.beat, label: 'Tempo', onTap: () => _openToolPanel('tempo')),
                      _ToolBtn(icon: ResoniaIconType.sliders, label: 'EQ & Efek', onTap: () => _openToolPanel('eq')),
                      _ToolBtn(icon: ResoniaIconType.vol, label: 'Vol & Fade', onTap: () => _openToolPanel('volfade')),
                      _ToolBtn(icon: ResoniaIconType.img, label: 'Cover', onTap: () => _openToolPanel('cover')),
                      _ToolBtn(icon: ResoniaIconType.film, label: 'Template', onTap: () => _openToolPanel('template')),
                      _ToolBtn(icon: ResoniaIconType.save, label: 'Impor Preset', onTap: _showImportPresetDialog),
                      _ToolBtn(icon: ResoniaIconType.zoom, label: 'Zoom', onTap: () => _openToolPanel('zoom')),
                      _ToolBtn(icon: ResoniaIconType.sliders, label: 'Latar', onTap: () => _openToolPanel('bg')),
                      if (proj.tpl == 'classic' || proj.tpl == 'control')
                        _ToolBtn(icon: ResoniaIconType.drop, label: 'Gaya', onTap: () => _openToolPanel('style')),
                      _ToolBtn(icon: ResoniaIconType.beat, label: 'Gerak & Bar', onTap: () => _openToolPanel('motion')),
                      _ToolBtn(icon: ResoniaIconType.drop, label: 'Partikel', onTap: () => _openToolPanel('particles')),
                      _ToolBtn(icon: ResoniaIconType.note, label: 'Lirik', onTap: () => _openToolPanel('lyrics')),
                      _ToolBtn(icon: ResoniaIconType.save, label: 'Teks', onTap: () => _openToolPanel('text')),
                      _ToolBtn(icon: ResoniaIconType.sliders, label: 'Fade', onTap: () => _openToolPanel('fade')),
                    ],
                  ),
                ),
              ),

              // Bottom-half animated CapCut-style sheet
              AnimatedSwitcher(
                duration: Duration(milliseconds: reduceMotion ? 0 : 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) {
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.16),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: sheetOpen
                    ? _buildBottomHalfSheet(pal, proj, tr, screenH)
                    : const SizedBox.shrink(key: ValueKey('no_sheet')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _panelTitle(String id) => switch (id) {
        'cut' => 'Potong audio',
        'tempo' => 'Tempo dan nada',
        'eq' => 'Equalizer dan efek',
        'volfade' => 'Volume dan fade',
        'cover' => 'Cover & silau',
        'template' => 'Template & orientasi',
        'zoom' => 'Zoom & posisi',
        'bg' => 'Latar belakang',
        'style' => 'Gaya kartu',
        'motion' => 'Gerak, beat & bar',
        'particles' => 'Efek partikel',
        'lyrics' => 'Lirik otomatis',
        'text' => 'Teks lagu',
        'fade' => 'Fade & zoom video',
        _ => 'Pengaturan',
      };

  Widget _buildBottomHalfSheet(ResoniaPalette pal, ProjectItem proj, TrackMedia? tr, double screenH) {
    final id = _openPanel!;
    return Container(
      key: ValueKey('sheet_$id'),
      constraints: BoxConstraints(maxHeight: screenH * 0.44),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: pal.line),
          left: BorderSide(color: pal.line),
          right: BorderSide(color: pal.line),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: Title on left + Crisp pill "Selesai" on right (matching reference photo!)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _panelTitle(id),
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.ink),
                  ),
                ),
                InkWell(
                  onTap: _closePanel,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    decoration: BoxDecoration(
                      color: pal.accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Selesai',
                      style: TextStyle(
                        color: pal.accentInk,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: _buildSheetContent(id, pal, proj, tr),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetRowCard(ResoniaPalette pal, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: pal.surface2,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }

  Widget _sheetSliderCard(
    ResoniaPalette pal, {
    required ResoniaIconType icon,
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double>? onChanged,
    ValueChanged<double>? onChangeEnd,
  }) {
    return _sheetRowCard(
      pal,
      Column(
        children: [
          Row(
            children: [
              ResoniaIcon(icon, size: 18, color: pal.ink),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.ink)),
              ),
              Text(valueText, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.muted)),
            ],
          ),
          ResoniaSlider(
            value: value,
            min: min,
            max: max,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ],
      ),
    );
  }

  Widget _buildSheetContent(String id, ResoniaPalette pal, ProjectItem proj, TrackMedia? tr) {
    String sg(int v) => '${v > 0 ? '+' : ''}$v';
    switch (id) {
      case 'cut':
        final src = proj.src;
        final srcDur = src?.duration ?? 0.0;
        final outDur = math.max(0.0, _cutE - _cutS) / (_fx.tempo / 100.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      height: 110,
                      color: pal.bg,
                      child: LayoutBuilder(
                        builder: (_, box) {
                          final w = box.maxWidth;
                          return GestureDetector(
                            onPanDown: (d) {
                              if (src == null || srcDur <= 0) return;
                              final x = d.localPosition.dx.clamp(0.0, w);
                              final tt = (x / w * srcDur).clamp(0.0, srcDur);
                              final xs = _cutS / srcDur * w;
                              final xe = _cutE / srcDur * w;
                              final hs = (x - xs).abs() < 20;
                              final he = (x - xe).abs() < 20;
                              setState(() {
                                _dragMode = (hs && he) ? (x < (xs + xe) / 2 ? 's' : 'e') : hs ? 's' : he ? 'e' : 'new';
                                if (_dragMode == 'new') {
                                  _dragAnchor = tt;
                                  _cutS = tt;
                                  _cutE = tt;
                                }
                              });
                            },
                            onPanUpdate: (d) {
                              if (_dragMode == null || src == null || srcDur <= 0) return;
                              final tt = (d.localPosition.dx / w * srcDur).clamp(0.0, srcDur);
                              final gap = math.min(0.05, srcDur / 2);
                              setState(() {
                                if (_dragMode == 's') {
                                  _cutS = math.min(tt, _cutE - gap);
                                } else if (_dragMode == 'e') {
                                  _cutE = math.max(tt, _cutS + gap);
                                } else {
                                  _cutS = math.min(_dragAnchor, tt);
                                  _cutE = math.max(_dragAnchor, tt);
                                }
                              });
                            },
                            onPanEnd: (_) {
                              if (_dragMode == null) return;
                              setState(() {
                                if (src != null && _cutE - _cutS < 0.05) {
                                  _cutS = 0;
                                  _cutE = srcDur;
                                }
                                _dragMode = null;
                              });
                              _markAudioDirty();
                            },
                            onPanCancel: () {
                              if (_dragMode != null) setState(() => _dragMode = null);
                            },
                            child: CustomPaint(
                              painter: _CutWavePainter(
                                palette: pal,
                                duration: srcDur,
                                peaks: _peaks,
                                s: _cutS,
                                e: _cutE,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Mulai: ${fmtP(_cutS)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.muted)),
                      Text('Hasil: ${fmtP(outDur)}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.ink)),
                      Text('Selesai: ${fmtP(_cutE)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.muted)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ResoniaButton(
                    minHeight: 40,
                    onPressed: src == null
                        ? null
                        : () {
                            setState(() {
                              _cutS = 0.0;
                              _cutE = srcDur;
                            });
                            _markAudioDirty();
                          },
                    child: const Text('Pilih semua'),
                  ),
                ],
              ),
            ),
          ],
        );

      case 'tempo':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              SwitchListTile(
                value: _fx.lockPitch,
                contentPadding: EdgeInsets.zero,
                activeColor: pal.accentInk,
                activeTrackColor: pal.accent,
                title: Text('Kunci nada asli', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: pal.ink)),
                subtitle: Text(
                  _fx.lockPitch
                      ? 'Aktif · Ubah tempo tanpa merusak nada (anti fals)'
                      : 'Nonaktif · Tempo ikut menurunkan/menaikkan nada',
                  style: TextStyle(fontSize: 12, color: pal.muted),
                ),
                onChanged: (v) {
                  setState(() => _fx.lockPitch = v);
                  _markAudioDirty(delayMs: 40);
                },
              ),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.beat,
              label: 'Tempo',
              valueText: '${_fx.tempo.round()}%',
              value: _fx.tempo,
              min: 50,
              max: 150,
              onChanged: (v) {
                setState(() => _fx.tempo = v.roundToDouble());
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.note,
              label: 'Nada',
              valueText: '${sg(_fx.pitch)} st',
              value: _fx.pitch.toDouble(),
              min: -12,
              max: 12,
              onChanged: (v) {
                setState(() => _fx.pitch = v.round());
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
          ],
        );

      case 'eq':
        return Column(
          children: [
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.sliders,
              label: 'Bass',
              valueText: '${sg(_fx.eqB)} dB',
              value: _fx.eqB.toDouble(),
              min: -12,
              max: 12,
              onChanged: (v) {
                setState(() => _fx.eqB = v.round());
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.sliders,
              label: 'Mid',
              valueText: '${sg(_fx.eqM)} dB',
              value: _fx.eqM.toDouble(),
              min: -12,
              max: 12,
              onChanged: (v) {
                setState(() => _fx.eqM = v.round());
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.sliders,
              label: 'Treble',
              valueText: '${sg(_fx.eqT)} dB',
              value: _fx.eqT.toDouble(),
              min: -12,
              max: 12,
              onChanged: (v) {
                setState(() => _fx.eqT = v.round());
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.drop,
              label: 'Reverb',
              valueText: '${_fx.fxRev}%',
              value: _fx.fxRev.toDouble(),
              min: 0,
              max: 100,
              onChanged: (v) {
                setState(() => _fx.fxRev = v.round());
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.drop,
              label: 'Echo',
              valueText: '${_fx.fxEcho}%',
              value: _fx.fxEcho.toDouble(),
              min: 0,
              max: 100,
              onChanged: (v) {
                setState(() => _fx.fxEcho = v.round());
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
          ],
        );

      case 'volfade':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.vol,
              label: 'Volume',
              valueText: '${_fx.gain}%',
              value: _fx.gain.toDouble(),
              min: 0,
              max: 200,
              onChanged: (v) {
                setState(() => _fx.gain = v.round());
                _pa.setVolume((_fx.gain / 100.0).clamp(0.0, 1.0));
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.sliders,
              label: 'Fade in audio',
              valueText: '${decComma(_fx.fadeI)} dtk',
              value: _fx.fadeI,
              min: 0,
              max: 10,
              onChanged: (v) {
                setState(() => _fx.fadeI = (v * 10).round() / 10.0);
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.sliders,
              label: 'Fade out audio',
              valueText: '${decComma(_fx.fadeO)} dtk',
              value: _fx.fadeO,
              min: 0,
              max: 10,
              onChanged: (v) {
                setState(() => _fx.fadeO = (v * 10).round() / 10.0);
                _markAudioDirty(delayMs: 320);
              },
              onChangeEnd: (_) => _markAudioDirty(delayMs: 40),
            ),
            _sheetRowCard(
              pal,
              CheckboxListTile(
                value: _fx.norm,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: pal.accent,
                checkColor: pal.accentInk,
                title: Text('Normalisasi puncak maksimum', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: pal.ink)),
                onChanged: (v) {
                  setState(() => _fx.norm = v == true);
                  _markAudioDirty(delayMs: 40);
                },
              ),
            ),
            ResoniaButton(
              minHeight: 42,
              onPressed: () {
                setState(() {
                  _fx = AudioFx();
                  if (proj.src != null) {
                    _cutS = 0.0;
                    _cutE = proj.src!.duration;
                  }
                });
                _markAudioDirty(debounce: false);
                _applyAudioEditsIfNeeded(showProgress: false);
              },
              child: const Text('Setel ulang semua audio'),
            ),
          ],
        );

      case 'cover':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sumber Cover', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          primary: proj.coverMode == 'image',
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: () => _pickCoverPhoto(false),
                          child: const Text('Foto Biasa', style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          primary: proj.coverMode == 'live',
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: () => _pickCoverPhoto(true),
                          child: const Text('Foto Live', style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          primary: proj.coverMode == 'video',
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: _pickCoverVideo,
                          child: const Text('Video', style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                    ],
                  ),
                  if (proj.coverMode == 'live' || proj.coverMode == 'video') ...[
                    const SizedBox(height: 12),
                    Text('Transisi Cover', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: const [
                        ('fade', 'Fade'),
                        ('zoom', 'Zoom'),
                        ('slide', 'Geser'),
                        ('flash', 'Kilat'),
                        ('none', 'Tanpa'),
                      ].map((trOpt) {
                        final sel = proj.coverTransition == trOpt.$1;
                        return GestureDetector(
                          onTap: () {
                            setState(() => proj.coverTransition = trOpt.$1);
                            _schedSave();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: sel ? pal.accent : pal.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: sel ? pal.accent : pal.line),
                            ),
                            child: Text(
                              trOpt.$2,
                              style: TextStyle(
                                color: sel ? pal.accentInk : pal.ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.drop,
              label: 'Silau gerak di cover',
              valueText: '${(proj.coverGlare * 100).round()}%',
              value: proj.coverGlare * 100,
              min: 0,
              max: 100,
              onChanged: (v) {
                setState(() => proj.coverGlare = v / 100.0);
                _schedSave();
              },
            ),
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    value: proj.coverRimGlow,
                    contentPadding: EdgeInsets.zero,
                    activeColor: pal.accentInk,
                    activeTrackColor: pal.accent,
                    title: Text('Garis cahaya keliling cover', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: pal.ink)),
                    subtitle: Text('Garis sinar tipis berputar mengelilingi tepi cover', style: TextStyle(fontSize: 12, color: pal.muted)),
                    onChanged: (v) {
                      setState(() => proj.coverRimGlow = v);
                      _schedSave();
                    },
                  ),
                  if (proj.coverRimGlow) ...[
                    const SizedBox(height: 6),
                    Text('Warna garis cahaya', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.muted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        0xFFFFFFFF,
                        0xFF60EFFF,
                        0xFFFF7AD9,
                        0xFFFFD166,
                        0xFF80FF72,
                        0xFFA78BFA,
                      ].map((hex) {
                        final sel = proj.coverRimColor == hex;
                        return GestureDetector(
                          onTap: () {
                            setState(() => proj.coverRimColor = hex);
                            _schedSave();
                          },
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Color(hex),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: sel ? pal.accent : pal.line,
                                width: sel ? 3 : 1.5,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );

      case 'template':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Impor dari proyek lain', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                        Text(
                          'Salin semua preset tanpa mengubah cover, musik & teks',
                          style: TextStyle(fontSize: 11.5, color: pal.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ResoniaButton(
                    minHeight: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onPressed: _showImportPresetDialog,
                    child: const Text('Pilih Proyek', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Orientasi', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(height: 8),
                  ResoniaSeg<bool>(
                    items: const [false, true],
                    value: proj.landscape,
                    label: (isLand) => isLand ? 'Landscape (16:9)' : 'Potrait (9:16)',
                    onChanged: (isLand) {
                      setState(() => proj.landscape = isLand);
                      widget.state.saveProjects();
                    },
                  ),
                ],
              ),
            ),
            if (proj.tpl == 'wide')
              _sheetRowCard(
                pal,
                SwitchListTile(
                  value: proj.waterReflect,
                  contentPadding: EdgeInsets.zero,
                  activeColor: pal.accentInk,
                  activeTrackColor: pal.accent,
                  title: Text('Efek bayangan air', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: pal.ink)),
                  subtitle: Text('Matikan agar template Lebar lebih ringan tanpa lag', style: TextStyle(fontSize: 12, color: pal.muted)),
                  onChanged: (v) {
                    setState(() => proj.waterReflect = v);
                    _schedSave();
                  },
                ),
              ),
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pilih template (${allTemplates.length})', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: proj.landscape ? 94 : 122,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: allTemplates.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, idx) {
                        final meta = allTemplates[idx];
                        final active = proj.tpl == meta.id;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              proj.tpl = meta.id;
                              if (meta.id == 'wide' || meta.id == 'showcase') {
                                proj.zoom = 1.0;
                              } else if (proj.zoom == 1.0) {
                                proj.zoom = 0.88;
                              }
                            });
                            widget.state.saveProjects();
                          },
                          child: Container(
                            width: proj.landscape ? 116 : 74,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: active ? pal.accent.withOpacity(0.18) : pal.bg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: active ? pal.accent : pal.line, width: active ? 2 : 1),
                            ),
                            child: Column(
                              children: [
                                Expanded(
                                  child: AspectRatio(
                                    aspectRatio: proj.landscape ? 16 / 9 : 9 / 16,
                                    child: _TemplateWireframe(tplId: meta.id, landscape: proj.landscape),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  meta.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: active ? pal.accent : pal.ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

      case 'fade':
        return Column(
          children: [
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.sliders,
              label: 'Muncul halus di awal',
              valueText: '${decComma(proj.vidFadeIn)} dtk',
              value: proj.vidFadeIn,
              min: 0.0,
              max: 5.0,
              onChanged: (v) {
                setState(() => proj.vidFadeIn = (v * 10).round() / 10.0);
                _schedSave();
              },
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.sliders,
              label: 'Memudar di akhir',
              valueText: '${decComma(proj.vidFadeOut)} dtk',
              value: proj.vidFadeOut,
              min: 0.0,
              max: 5.0,
              onChanged: (v) {
                setState(() => proj.vidFadeOut = (v * 10).round() / 10.0);
                _schedSave();
              },
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.zoom,
              label: 'Zoom In kartu di awal',
              valueText: '${decComma(proj.cardZoomIn)} dtk',
              value: proj.cardZoomIn,
              min: 0.0,
              max: 4.0,
              onChanged: (v) {
                setState(() => proj.cardZoomIn = (v * 10).round() / 10.0);
                _schedSave();
              },
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.zoom,
              label: 'Zoom Out kartu di akhir',
              valueText: '${decComma(proj.cardZoomOut)} dtk',
              value: proj.cardZoomOut,
              min: 0.0,
              max: 4.0,
              onChanged: (v) {
                setState(() => proj.cardZoomOut = (v * 10).round() / 10.0);
                _schedSave();
              },
            ),
          ],
        );

      case 'text':
        return _sheetRowCard(
          pal,
          Column(
            children: [
              TextField(
                controller: _titleCtrl,
                onChanged: (v) {
                  setState(() {
                    proj.title = v;
                    proj.tEdited = true;
                  });
                  _schedSave();
                },
                style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600),
                decoration: _panelInputDeco(pal, 'Judul lagu'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _artCtrl,
                onChanged: (v) {
                  setState(() => proj.artist = v);
                  _schedSave();
                },
                style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600),
                decoration: _panelInputDeco(pal, 'Nama artis'),
              ),
            ],
          ),
        );

      case 'zoom':
        String pctOff(double v) {
          final r = (v * 100).round();
          return r > 0 ? '+$r%' : '$r%';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ResoniaIcon(ResoniaIconType.zoom, size: 18, color: pal.ink),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Zoom kartu', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.ink)),
                      ),
                      Text('${(proj.zoom * 100).round()}%', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.muted)),
                      const SizedBox(width: 10),
                      InkWell(
                        onTap: () {
                          setState(() {
                            proj.zoom = (proj.tpl == 'wide' || proj.tpl == 'showcase') ? 1.0 : 0.88;
                            proj.cardX = 0.0;
                            proj.cardY = 0.0;
                            proj.vizX = 0.0;
                            proj.vizY = 0.0;
                          });
                          _schedSave();
                          widget.state.showToast('Zoom & posisi dikembalikan ke awal.');
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: pal.line),
                          ),
                          child: Text('Reset', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.ink)),
                        ),
                      ),
                    ],
                  ),
                  ResoniaSlider(
                    value: proj.zoom * 100,
                    min: 60,
                    max: 110,
                    onChanged: (v) {
                      setState(() => proj.zoom = v / 100.0);
                      _schedSave();
                    },
                  ),
                ],
              ),
            ),
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Posisi Kartu Player', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.ink)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: Text('Kiri / Kanan', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.ink))),
                      Text(pctOff(proj.cardX), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.muted)),
                    ],
                  ),
                  ResoniaSlider(
                    value: proj.cardX.clamp(-0.5, 0.5),
                    min: -0.5,
                    max: 0.5,
                    onChanged: (v) {
                      setState(() => proj.cardX = (v * 100).round() / 100.0);
                      _schedSave();
                    },
                  ),
                  Row(
                    children: [
                      Expanded(child: Text('Atas / Bawah', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.ink))),
                      Text(pctOff(proj.cardY), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.muted)),
                    ],
                  ),
                  ResoniaSlider(
                    value: proj.cardY.clamp(-0.5, 0.5),
                    min: -0.5,
                    max: 0.5,
                    onChanged: (v) {
                      setState(() => proj.cardY = (v * 100).round() / 100.0);
                      _schedSave();
                    },
                  ),
                ],
              ),
            ),
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Posisi Frekuensi (Visualizer)', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.ink)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: Text('Kiri / Kanan', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.ink))),
                      Text(pctOff(proj.vizX), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.muted)),
                    ],
                  ),
                  ResoniaSlider(
                    value: proj.vizX.clamp(-0.5, 0.5),
                    min: -0.5,
                    max: 0.5,
                    onChanged: (v) {
                      setState(() => proj.vizX = (v * 100).round() / 100.0);
                      _schedSave();
                    },
                  ),
                  Row(
                    children: [
                      Expanded(child: Text('Atas / Bawah', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.ink))),
                      Text(pctOff(proj.vizY), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.muted)),
                    ],
                  ),
                  ResoniaSlider(
                    value: proj.vizY.clamp(-0.5, 0.5),
                    min: -0.5,
                    max: 0.5,
                    onChanged: (v) {
                      setState(() => proj.vizY = (v * 100).round() / 100.0);
                      _schedSave();
                    },
                  ),
                ],
              ),
            ),
          ],
        );

      case 'style':
        return _sheetRowCard(
          pal,
          Row(
            children: [
              Text('Gaya', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
              const SizedBox(width: 12),
              Expanded(
                child: ResoniaSeg<String>(
                  items: const ['glass', 'flat'],
                  value: proj.style,
                  label: (s) => s == 'glass' ? 'Liquid glass' : 'Flat',
                  onChanged: (s) {
                    setState(() => proj.style = s);
                    widget.state.saveProjects();
                  },
                ),
              ),
            ],
          ),
        );

      case 'bg':
        final hasVid = proj.bgVidPath != null && File(proj.bgVidPath!).existsSync();
        final used = hasVid && proj.bg == 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Warna / Sumber Latar', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(height: 8),
                  ResoniaSeg<int>(
                    items: const [0, 1, 2, 3, 4],
                    value: proj.bg,
                    label: (i) => bgNames[i],
                    swatchColor: (i) => i > 0 ? bgColors[i] : null,
                    onChanged: (i) {
                      setState(() => proj.bg = i);
                      widget.state.saveProjects();
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: _pickBgVideo,
                          child: Text(hasVid ? 'Ganti video' : 'Video latar', style: const TextStyle(fontSize: 13)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: !hasVid
                              ? null
                              : () async {
                                  final res = await showBgVideoCropperDialog(context, proj.bgVidPath!, proj.bgCrop);
                                  if (res != null && mounted) {
                                    setState(() => proj.bgCrop = res);
                                    await widget.state.saveProjects();
                                    widget.state.showToast('Crop video latar disimpan.');
                                  }
                                },
                          child: const Text('Crop', style: TextStyle(fontSize: 13)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: !hasVid
                              ? null
                              : () async {
                                  await AppStore.tryDeleteFile(proj.bgVidPath);
                                  proj.bgVidPath = null;
                                  proj.bgVidName = null;
                                  proj.bgCrop = null;
                                  await _reloadBgVideo();
                                  await widget.state.saveProjects();
                                  widget.state.showToast('Video latar dihapus.');
                                },
                          child: const Text('Hapus', style: TextStyle(fontSize: 13)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hasVid
                        ? 'Video: ${proj.bgVidName ?? 'latar'}${used ? '' : ' (pilih "Otomatis" di atas)'}'
                        : 'Tanpa video, latar memakai cover.',
                    style: TextStyle(fontSize: 12, color: pal.muted),
                  ),
                ],
              ),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.drop,
              label: 'Blur latar',
              valueText: '${proj.blur.round()}',
              value: proj.blur,
              min: 0,
              max: 80,
              onChanged: (v) {
                setState(() => proj.blur = v);
                _schedSave();
              },
            ),
          ],
        );

      case 'motion':
        return Column(
          children: [
            _sheetRowCard(
              pal,
              Row(
                children: [
                  Text('Ikuti beat bass', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ResoniaSeg<bool>(
                      items: const [false, true],
                      value: proj.beat,
                      label: (b) => b ? 'Nyala' : 'Mati',
                      onChanged: (b) {
                        if (b && tr == null) {
                          widget.state.showToast('Tambahkan lagu dulu lewat Audio atau Dari Video.', err: true);
                          return;
                        }
                        setState(() => proj.beat = b);
                        if (b && tr != null) widget.state.ensureTrackAnalyzed(tr.wavPath);
                        _schedSave();
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (proj.beat)
              _sheetSliderCard(
                pal,
                icon: ResoniaIconType.beat,
                label: 'Kekuatan denyut beat',
                valueText: '${(proj.beatAmt * 100).round()}',
                value: proj.beatAmt * 100,
                min: 10,
                max: 100,
                onChanged: (v) {
                  setState(() => proj.beatAmt = v / 100.0);
                  _schedSave();
                },
              ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.gauge,
              label: 'Tebal bar progres',
              valueText: '${proj.effectiveBarH.round()}',
              value: proj.effectiveBarH,
              min: 4,
              max: 24,
              onChanged: (v) {
                setState(() => proj.barH = v.roundToDouble());
                _schedSave();
              },
            ),
            _sheetRowCard(
              pal,
              Row(
                children: [
                  Text('Ombang-ambing', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ResoniaSeg<bool>(
                      items: const [false, true],
                      value: proj.sway,
                      label: (b) => b ? 'Nyala' : 'Mati',
                      onChanged: (b) {
                        setState(() => proj.sway = b);
                        _schedSave();
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (proj.sway)
              _sheetSliderCard(
                pal,
                icon: ResoniaIconType.drop,
                label: 'Kekuatan ombang-ambing',
                valueText: '${(proj.swayAmt * 100).round()}',
                value: proj.swayAmt * 100,
                min: 10,
                max: 100,
                onChanged: (v) {
                  setState(() => proj.swayAmt = v / 100.0);
                  _schedSave();
                },
              ),
          ],
        );

      case 'particles':
        const particleOpts = [
          ('none', 'Tanpa'),
          ('snow', 'Salju'),
          ('bubbles', 'Gelembung'),
          ('stars', 'Bintang'),
          ('hearts', 'Hati'),
          ('leaves', 'Daun'),
          ('sparks', 'Percikan'),
          ('bokeh', 'Bokeh'),
          ('notes', 'Nada ♪'),
          ('petals', 'Kelopak'),
        ];
        const dirOpts = [
          ('up', 'Atas'),
          ('down', 'Bawah'),
          ('left', 'Kiri'),
          ('right', 'Kanan'),
          ('diagonal', 'Diagonal'),
          ('spread', 'Menyebar'),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Jenis partikel', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: particleOpts.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final pt = particleOpts[idx];
                        final sel = proj.particleType == pt.$1;
                        return GestureDetector(
                          onTap: () {
                            setState(() => proj.particleType = pt.$1);
                            _schedSave();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: sel ? pal.accent : pal.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: sel ? pal.accent : pal.line),
                            ),
                            child: Center(
                              child: Text(
                                pt.$2,
                                style: TextStyle(
                                  color: sel ? pal.accentInk : pal.ink,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (proj.particleType != 'none') ...[
              _sheetRowCard(
                pal,
                SwitchListTile(
                  value: proj.particleBass,
                  contentPadding: EdgeInsets.zero,
                  activeColor: pal.accentInk,
                  activeTrackColor: pal.accent,
                  title: Text('Ikuti Bass', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: pal.ink)),
                  subtitle: Text('Kecepatan partikel ikut berdenyut mengikuti kekuatan bass', style: TextStyle(fontSize: 12, color: pal.muted)),
                  onChanged: (v) {
                    setState(() => proj.particleBass = v);
                    _schedSave();
                  },
                ),
              ),
              _sheetRowCard(
                pal,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Arah gerak partikel', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: dirOpts.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final dOpt = dirOpts[idx];
                          final sel = proj.particleDir == dOpt.$1;
                          return GestureDetector(
                            onTap: () {
                              setState(() => proj.particleDir = dOpt.$1);
                              _schedSave();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                              decoration: BoxDecoration(
                                color: sel ? pal.accent : pal.bg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: sel ? pal.accent : pal.line),
                              ),
                              child: Center(
                                child: Text(
                                  dOpt.$2,
                                  style: TextStyle(
                                    color: sel ? pal.accentInk : pal.ink,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              _sheetSliderCard(
                pal,
                icon: ResoniaIconType.drop,
                label: 'Kepadatan partikel',
                valueText: '${(proj.particleAmt * 100).round()}%',
                value: proj.particleAmt * 100,
                min: 15,
                max: 100,
                onChanged: (v) {
                  setState(() => proj.particleAmt = v / 100.0);
                  _schedSave();
                },
              ),
            ],
          ],
        );

      case 'lyrics':
        const animOpts = [
          ('fade', 'Fade'),
          ('slide_up', 'Geser naik'),
          ('typing', 'Mengetik'),
          ('pop', 'Pop'),
          ('karaoke', 'Karaoke'),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetRowCard(
              pal,
              SwitchListTile(
                value: proj.lyricsOn,
                contentPadding: EdgeInsets.zero,
                activeColor: pal.accentInk,
                activeTrackColor: pal.accent,
                title: Text('Tampilkan Lirik di Video', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: pal.ink)),
                subtitle: Text(
                  proj.lyrics.isEmpty
                      ? 'Belum ada lirik · ketuk Buat Otomatis atau Tempel'
                      : '${proj.lyrics.length} baris · seret lirik langsung di video',
                  style: TextStyle(fontSize: 12, color: pal.muted),
                ),
                onChanged: (v) {
                  setState(() => proj.lyricsOn = v);
                  _schedSave();
                },
              ),
            ),
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ResoniaButton(
                          primary: true,
                          minHeight: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: _lyricsGenerating ? null : _autoGenerateLyrics,
                          child: Text(
                            _lyricsGenerating ? 'Memproses…' : 'Buat Otomatis',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: _showPasteLyricsDialog,
                          child: const Text('Tempel Lirik', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ResoniaButton(
                          minHeight: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: proj.lyrics.isEmpty ? null : _showEditLyricsDialog,
                          child: const Text('Edit Waktu', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ResoniaSeg<String>(
                          items: const ['groq', 'gemini', 'lrclib'],
                          value: widget.state.settings.aiLyricsProvider,
                          label: (v) => const {'groq': 'Groq AI', 'gemini': 'Gemini AI', 'lrclib': 'LRCLIB'}[v] ?? v,
                          onChanged: (v) async {
                            await widget.state.updateSettings((cfg) => cfg.aiLyricsProvider = v);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ResoniaButton(
                        minHeight: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: _showAiKeySetupDialog,
                        child: Text(
                          (widget.state.settings.groqApiKey.trim().isNotEmpty ||
                                  widget.state.settings.geminiApiKey.trim().isNotEmpty)
                              ? 'API Key ✓'
                              : 'Atur API Key',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  if (_lyricsNote.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_lyricsNote, style: TextStyle(fontSize: 11.5, color: pal.muted)),
                  ],
                ],
              ),
            ),
            _sheetRowCard(
              pal,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Animasi lirik', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: animOpts.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final opt = animOpts[idx];
                        final sel = proj.lyricsAnim == opt.$1;
                        return GestureDetector(
                          onTap: () {
                            setState(() => proj.lyricsAnim = opt.$1);
                            _schedSave();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                            decoration: BoxDecoration(
                              color: sel ? pal.accent : pal.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: sel ? pal.accent : pal.line),
                            ),
                            child: Center(
                              child: Text(
                                opt.$2,
                                style: TextStyle(
                                  color: sel ? pal.accentInk : pal.ink,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: Text('Warna & Ukuran', style: TextStyle(fontWeight: FontWeight.w700, color: pal.ink))),
                      InkWell(
                        onTap: () {
                          setState(() {
                            proj.lyricsOffsetX = 0.0;
                            proj.lyricsOffsetY = 0.0;
                          });
                          _schedSave();
                          widget.state.showToast('Posisi lirik dikembalikan mengikuti template.');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: pal.line),
                          ),
                          child: Text('Reset Posisi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.ink)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [0xFFFFFFFF, 0xFFFFE066, 0xFF72EFDD, 0xFFFF99C8, 0xFFBDB2FF].map((hex) {
                      final sel = proj.lyricsColor == hex;
                      return GestureDetector(
                        onTap: () {
                          setState(() => proj.lyricsColor = hex);
                          _schedSave();
                        },
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Color(hex),
                            shape: BoxShape.circle,
                            border: Border.all(color: sel ? pal.accent : pal.line, width: sel ? 3 : 1.5),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            _sheetSliderCard(
              pal,
              icon: ResoniaIconType.zoom,
              label: 'Ukuran lirik',
              valueText: '${(proj.lyricsScale * 100).round()}%',
              value: proj.lyricsScale * 100,
              min: 70,
              max: 160,
              onChanged: (v) {
                setState(() => proj.lyricsScale = v / 100.0);
                _schedSave();
              },
            ),
          ],
        );

      default:
        return const SizedBox.shrink();
    }
  }

  Future<void> _autoGenerateLyrics() async {
    final p = widget.project;
    final tr = p.activeTrack;
    if (tr == null) {
      widget.state.showToast('Tambahkan lagu terlebih dahulu untuk membuat lirik.', err: true);
      return;
    }
    final s = widget.state.settings;
    final usingAi = s.aiLyricsProvider != 'lrclib';
    final hasKey = s.groqApiKey.trim().isNotEmpty || s.geminiApiKey.trim().isNotEmpty;
    setState(() {
      _lyricsGenerating = true;
      _lyricsNote = usingAi && hasKey
          ? 'Mengonversi & mendengarkan suara lagu lewat ${s.aiLyricsProvider == 'gemini' ? 'Gemini AI' : 'Groq Whisper'}…'
          : 'Mencari lirik sinkron (LRCLIB gratis) & menganalisis vokal…';
    });
    try {
      final res = await LyricsService.autoGenerateFromAudio(
        wavPath: tr.wavPath,
        title: p.title,
        artist: p.artist,
        duration: _durSec > 0 ? _durSec : tr.duration,
        aiProvider: s.aiLyricsProvider,
        groqApiKey: s.groqApiKey,
        geminiApiKey: s.geminiApiKey,
      );
      if (!mounted) return;
      setState(() {
        if (res.lines.isNotEmpty) {
          p.lyrics = res.lines;
          p.lyricsOn = true;
        }
        _lyricsNote = res.note;
        _lyricsGenerating = false;
      });
      await widget.state.saveProjects();
      if (res.lines.isEmpty) {
        widget.state.showToast('Tidak terdeteksi segmen vokal. Gunakan Tempel Lirik manual.', err: true);
      } else if (res.needsApiKey) {
        widget.state.showToast('Ketuk Atur API Key (Groq/Gemini gratis) agar AI mendengarkan langsung suara lagunya.');
      } else {
        widget.state.showToast(
          res.syncedFromDatabase
              ? '${res.lines.length} baris lirik berhasil dibuat & disinkronkan!'
              : '${res.lines.length} segmen waktu dibuat (ketuk Edit Waktu atau Atur API Key).',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _lyricsGenerating = false;
          _lyricsNote = 'Gagal membuat lirik otomatis: $e';
        });
      }
    }
  }

  Future<void> _showAiKeySetupDialog() async {
    final pal = ResoniaThemeScope.of(context);
    final s = widget.state.settings;
    String prov = s.aiLyricsProvider;
    final groqCtrl = TextEditingController(text: s.groqApiKey);
    final gemCtrl = TextEditingController(text: s.geminiApiKey);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: pal.surface,
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: pal.line),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('AI Dengar Lagu Otomatis (Gratis)', style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: pal.ink)),
                  const SizedBox(height: 6),
                  Text(
                    'Buat API key gratis di console.groq.com (Groq Whisper — rekomendasi cepat & akurat) atau aistudio.google.com (Gemini), lalu tempel salah satu di bawah ini.',
                    style: TextStyle(fontSize: 12, color: pal.muted),
                  ),
                  const SizedBox(height: 10),
                  ResoniaSeg<String>(
                    items: const ['groq', 'gemini', 'lrclib'],
                    value: prov,
                    label: (v) => const {'groq': 'Groq Whisper', 'gemini': 'Gemini AI', 'lrclib': 'LRCLIB'}[v] ?? v,
                    onChanged: (v) => setLocal(() => prov = v),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: groqCtrl,
                    obscureText: true,
                    style: TextStyle(color: pal.ink, fontSize: 13),
                    decoration: _panelInputDeco(pal, 'Groq API Key (gsk_...)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: gemCtrl,
                    obscureText: true,
                    style: TextStyle(color: pal.ink, fontSize: 13),
                    decoration: _panelInputDeco(pal, 'Gemini API Key (AIza...)'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ResoniaButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Batal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ResoniaButton(
                          primary: true,
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Simpan'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final gKey = groqCtrl.text.trim();
    final gemKey = gemCtrl.text.trim();
    groqCtrl.dispose();
    gemCtrl.dispose();
    if (saved == true && mounted) {
      await widget.state.updateSettings((cfg) {
        cfg.aiLyricsProvider = prov;
        cfg.groqApiKey = gKey;
        cfg.geminiApiKey = gemKey;
      });
      setState(() {});
      widget.state.showToast('Pengaturan API Key AI lirik disimpan.');
    }
  }

  Future<void> _showPasteLyricsDialog() async {
    final p = widget.project;
    final pal = ResoniaThemeScope.of(context);
    final rawText = p.lyrics.isEmpty
        ? ''
        : p.lyrics.map((l) => '[${fmtP(l.start)}] ${l.text}').join('\n');
    final ctrl = TextEditingController(text: rawText);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: pal.surface,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: pal.line),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Tempel Lirik Manual', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: pal.ink)),
                const SizedBox(height: 6),
                Text(
                  'Mendukung format LRC [00:12.50] Teks atau lirik biasa per baris (otomatis diselaraskan ke vokal lagu).',
                  style: TextStyle(fontSize: 12, color: pal.muted),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  minLines: 6,
                  maxLines: 10,
                  style: TextStyle(color: pal.ink, fontSize: 13.5),
                  decoration: _panelInputDeco(pal, '[00:05.00] Baris lirik pertama\nBaris lirik kedua'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ResoniaButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ResoniaButton(
                        primary: true,
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Terapkan'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final pasted = ctrl.text;
    ctrl.dispose();
    if (accepted != true || pasted.trim().isEmpty) return;
    final tr = p.activeTrack;
    final dur = _durSec > 0 ? _durSec : (tr?.duration ?? 30.0);
    final segs = (tr != null && File(tr.wavPath).existsSync())
        ? await AudioDsp.detectVocalSegments(tr.wavPath)
        : <({double start, double end})>[];
    final parsed = LyricsService.alignPlainLyricsToSegments(pasted, segs, dur);
    if (!mounted) return;
    setState(() {
      p.lyrics = parsed;
      p.lyricsOn = true;
      _lyricsNote = '${parsed.length} baris lirik manual diterapkan.';
    });
    await widget.state.saveProjects();
    widget.state.showToast('Lirik manual diterapkan.');
  }

  Future<void> _showEditLyricsDialog() async {
    final p = widget.project;
    final pal = ResoniaThemeScope.of(context);
    final draft = p.lyrics.map((e) => e.copy()).toList();
    final dur = _durSec > 0 ? _durSec : (p.activeTrack?.duration ?? 300.0);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: pal.surface,
          insetPadding: const EdgeInsets.all(14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: pal.line),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.of(ctx).size.height * 0.78),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Edit Teks & Waktu Lirik', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: pal.ink))),
                      TextButton(
                        onPressed: () {
                          final lastEnd = draft.isEmpty ? 0.0 : draft.last.end;
                          setLocal(() {
                            draft.add(LyricLine(
                              start: lastEnd.clamp(0.0, math.max(0.0, dur - 1.0)),
                              end: math.min(dur, lastEnd + 3.0),
                              text: 'Baris baru',
                            ));
                          });
                        },
                        child: Text('+ Baris', style: TextStyle(color: pal.accent, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      itemCount: draft.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final item = draft[i];
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: pal.bg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: pal.line),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      initialValue: item.text,
                                      onChanged: (v) => item.text = v,
                                      style: TextStyle(color: pal.ink, fontSize: 13.5, fontWeight: FontWeight.w600),
                                      decoration: _panelInputDeco(pal, 'Teks baris ${i + 1}'),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    icon: ResoniaIcon(ResoniaIconType.trash, size: 18, color: pal.muted),
                                    onPressed: () => setLocal(() => draft.removeAt(i)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Text('Mulai: ${decComma(item.start, 1)}d', style: TextStyle(fontSize: 11.5, color: pal.muted)),
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline, size: 18),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    color: pal.ink,
                                    onPressed: () => setLocal(() {
                                      item.start = (item.start - 0.5).clamp(0.0, math.max(0.0, item.end - 0.3));
                                    }),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline, size: 18),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    color: pal.ink,
                                    onPressed: () => setLocal(() {
                                      item.start = (item.start + 0.5).clamp(0.0, math.max(0.0, item.end - 0.3));
                                    }),
                                  ),
                                  const Spacer(),
                                  Text('Akhir: ${decComma(item.end, 1)}d', style: TextStyle(fontSize: 11.5, color: pal.muted)),
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline, size: 18),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    color: pal.ink,
                                    onPressed: () => setLocal(() {
                                      item.end = (item.end - 0.5).clamp(item.start + 0.3, dur);
                                    }),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline, size: 18),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    color: pal.ink,
                                    onPressed: () => setLocal(() {
                                      item.end = (item.end + 0.5).clamp(item.start + 0.3, dur);
                                    }),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ResoniaButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Batal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ResoniaButton(
                          primary: true,
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Simpan'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        p.lyrics = draft.where((e) => e.text.trim().isNotEmpty).toList();
      });
      await widget.state.saveProjects();
      widget.state.showToast('Perubahan lirik disimpan.');
    }
  }

  InputDecoration _panelInputDeco(ResoniaPalette pal, String hint) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: pal.muted),
        filled: true,
        fillColor: pal.bg,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.line)),
      );
}

class _CutWavePainter extends CustomPainter {
  final ResoniaPalette palette;
  final double duration;
  final Float32List? peaks;
  final double s;
  final double e;

  _CutWavePainter({
    required this.palette,
    required this.duration,
    required this.peaks,
    required this.s,
    required this.e,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final mid = h / 2;
    if (duration <= 0) return;

    if (peaks != null && peaks!.isNotEmpty) {
      final count = peaks!.length ~/ 2;
      final bw = w / count;
      final pBar = Paint()..color = palette.accent;
      for (int i = 0; i < count; i++) {
        final mn = peaks![i * 2];
        final mx = peaks![i * 2 + 1];
        final y1 = mid - mx * mid * 0.92;
        final y2 = mid - mn * mid * 0.92;
        canvas.drawRect(Rect.fromLTWH(i * bw, y1, math.max(1.0, bw), math.max(1.0, y2 - y1)), pBar);
      }
    }

    final xs = (s / duration) * w;
    final xe = (e / duration) * w;
    final dimP = Paint()..color = palette.dim;
    canvas.drawRect(Rect.fromLTWH(0, 0, xs, h), dimP);
    canvas.drawRect(Rect.fromLTWH(xe, 0, w - xe, h), dimP);

    final sigP = Paint()..color = palette.signal;
    canvas.drawRect(Rect.fromLTWH(xs - 1, 0, 2, h), sigP);
    canvas.drawRect(Rect.fromLTWH(xe - 1, 0, 2, h), sigP);

    const hh = 28.0;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(xs - 1, mid - hh / 2, 6, hh), const Radius.circular(3)), sigP);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(xe - 5, mid - hh / 2, 6, hh), const Radius.circular(3)), sigP);
  }

  @override
  bool shouldRepaint(covariant _CutWavePainter oldDelegate) => true;
}

class _LiveBgVideoLayer extends StatelessWidget {
  final VideoPlayerController controller;
  final BgCrop? crop;
  final double blur;
  final bool lowPerf;
  final Size boxSize;

  const _LiveBgVideoLayer({
    required this.controller,
    required this.crop,
    required this.blur,
    required this.lowPerf,
    required this.boxSize,
  });

  @override
  Widget build(BuildContext context) {
    final vs = controller.value.size;
    if (vs.width <= 0 || vs.height <= 0) return const SizedBox.shrink();
    final z = math.max(1.0, crop?.z ?? 1.0);
    final px = crop?.x ?? 0.5;
    final py = crop?.y ?? 0.5;
    final sc = math.max(boxSize.width / vs.width, boxSize.height / vs.height) * z;
    final dw = vs.width * sc;
    final dh = vs.height * sc;
    final dx = (boxSize.width - dw) * px;
    final dy = (boxSize.height - dh) * py;
    final effBlur = (lowPerf ? blur * 0.45 : blur) * 0.45;

    final vid = Positioned(
      left: dx,
      top: dy,
      width: dw,
      height: dh,
      child: VideoPlayer(controller),
    );
    if (effBlur >= 1.0) {
      return ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: effBlur, sigmaY: effBlur, tileMode: TileMode.clamp),
        child: Stack(fit: StackFit.expand, children: [vid]),
      );
    }
    return Stack(fit: StackFit.expand, children: [vid]);
  }
}

class _ToolBtn extends StatelessWidget {
  final ResoniaIconType icon;
  final String label;
  final VoidCallback onTap;

  const _ToolBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 62,
          child: Column(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.line),
                ),
                child: Center(
                  child: ResoniaIcon(icon, size: 22, color: p.ink),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExportProgressDialog extends StatelessWidget {
  final ValueNotifier<double> progress;
  final VoidCallback onCancel;

  const _ExportProgressDialog({required this.progress, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: p.surface,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: p.line),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (_, val, __) {
                final pct = (val.clamp(0.0, 1.0) * 100).round();
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Mengekspor video…', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.ink)),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: val.clamp(0.0, 1.0),
                        minHeight: 10,
                        backgroundColor: p.rng,
                        color: p.accent,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text('$pct%', style: TextStyle(fontSize: 13.5, color: p.muted)),
                    const SizedBox(height: 6),
                    Text('Biarkan layar tetap terbuka sampai selesai.', style: TextStyle(fontSize: 13, color: p.muted)),
                    const SizedBox(height: 12),
                    ResoniaButton(
                      onPressed: onCancel,
                      child: const Text('Batalkan'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Ultra-lightweight static schematic wireframe preview for template cards (no cover/audio/animation).
class _TemplateWireframe extends StatelessWidget {
  final String tplId;
  final bool landscape;

  const _TemplateWireframe({required this.tplId, required this.landscape});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _TemplateWireframePainter(tplId: tplId, landscape: landscape),
      child: const SizedBox.expand(),
    );
  }
}

class _TemplateWireframePainter extends CustomPainter {
  final String tplId;
  final bool landscape;

  const _TemplateWireframePainter({required this.tplId, required this.landscape});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bgP = Paint()..color = const Color(0xFF26262A);
    final cardP = Paint()..color = const Color(0xFF3E3E44);
    final blockP = Paint()..color = const Color(0xFF6B6B74);
    final lineP = Paint()..color = const Color(0xFF8C8C96);

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(8)),
      bgP,
    );

    if (tplId == 'wide') {
      final cy = h * 0.36;
      final ch = h * 0.36;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.08, cy, w * 0.84, ch), const Radius.circular(5)), cardP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.13, cy + ch * 0.18, ch * 0.64, ch * 0.64), const Radius.circular(3)), blockP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.44, cy + ch * 0.24, w * 0.38, ch * 0.14), const Radius.circular(2)), lineP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.44, cy + ch * 0.48, w * 0.26, ch * 0.10), const Radius.circular(2)), blockP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.18, h * 0.80, w * 0.64, h * 0.05), const Radius.circular(2)), blockP);
      return;
    }

    if (tplId == 'control') {
      final cw = landscape ? w * 0.56 : w * 0.84;
      final ch = landscape ? h * 0.72 : h * 0.40;
      final cx = (w - cw) / 2;
      final cy = (h - ch) / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(5)), cardP);
      final covS = math.min(cw * 0.32, ch * 0.46);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.08, cy + ch * 0.14, covS, covS), const Radius.circular(3)), blockP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.46, cy + ch * 0.18, cw * 0.42, ch * 0.12), const Radius.circular(2)), lineP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.10, cy + ch * 0.72, cw * 0.80, ch * 0.08), const Radius.circular(2)), blockP);
      return;
    }

    if (tplId == 'showcase') {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.06, h * 0.20, w * 0.88, h * 0.60), const Radius.circular(5)), cardP);
      final cs = math.min(w, h) * 0.28;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.11, h * 0.36, cs, cs), const Radius.circular(3)), blockP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.44, h * 0.32, w * 0.42, h * 0.08), const Radius.circular(2)), lineP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.44, h * 0.56, w * 0.36, h * 0.07), const Radius.circular(2)), blockP);
      return;
    }

    if (tplId == 'drip') {
      final cw = landscape ? w * 0.50 : w * 0.78;
      final ch = landscape ? h * 0.78 : h * 0.48;
      final cx = (w - cw) / 2;
      final cy = (h - ch) / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(5)), cardP);
      canvas.drawCircle(Offset(cx + cw * 0.66, cy + ch * 0.30), math.min(cw, ch) * 0.18, blockP);
      final cs = math.min(cw, ch) * 0.42;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.18, cy + ch * 0.12, cs, cs), const Radius.circular(3)), lineP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.16, cy + ch * 0.74, cw * 0.68, ch * 0.07), const Radius.circular(2)), blockP);
      return;
    }

    if (tplId == 'cassette') {
      final cw = landscape ? w * 0.62 : w * 0.84;
      final ch = landscape ? h * 0.70 : h * 0.38;
      final cx = (w - cw) / 2;
      final cy = (h - ch) / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(5)), cardP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.10, cy + ch * 0.14, cw * 0.80, ch * 0.44), const Radius.circular(3)), blockP);
      canvas.drawCircle(Offset(cx + cw * 0.34, cy + ch * 0.36), math.min(cw, ch) * 0.12, lineP);
      canvas.drawCircle(Offset(cx + cw * 0.66, cy + ch * 0.36), math.min(cw, ch) * 0.12, lineP);
      return;
    }

    if (tplId == 'neon') {
      final r = math.min(w, h) * 0.28;
      final c = Offset(w / 2, h * 0.44);
      canvas.drawCircle(c, r, cardP);
      canvas.drawCircle(c, r * 0.68, blockP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.20, h * 0.80, w * 0.60, h * 0.06), const Radius.circular(2)), lineP);
      return;
    }

    if (tplId == 'polaroid') {
      final cw = landscape ? w * 0.46 : w * 0.76;
      final ch = landscape ? h * 0.82 : h * 0.66;
      final cx = (w - cw) / 2;
      final cy = (h - ch) / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(4)), cardP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.10, cy + ch * 0.10, cw * 0.80, ch * 0.64), const Radius.circular(2)), blockP);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.16, cy + ch * 0.82, cw * 0.68, ch * 0.07), const Radius.circular(2)), lineP);
      return;
    }

    // Default ('classic')
    final cw = landscape ? w * 0.46 : w * 0.78;
    final ch = landscape ? h * 0.82 : h * 0.66;
    final cx = (w - cw) / 2;
    final cy = (h - ch) / 2;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(5)), cardP);
    final cs = math.min(cw * 0.76, ch * 0.48);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + (cw - cs) / 2, cy + ch * 0.08, cs, cs), const Radius.circular(3)), blockP);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.14, cy + ch * 0.64, cw * 0.72, ch * 0.06), const Radius.circular(2)), lineP);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + cw * 0.14, cy + ch * 0.76, cw * 0.72, ch * 0.05), const Radius.circular(2)), blockP);
  }

  @override
  bool shouldRepaint(covariant _TemplateWireframePainter oldDelegate) =>
      oldDelegate.tplId != tplId || oldDelegate.landscape != landscape;
}
