import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/app_state.dart';
import '../../core/audio_dsp.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/poster_exporter.dart';
import '../../core/project_store.dart';
import '../../core/theme.dart';
import '../../core/video_exporter.dart';
import '../../core/youtube_search.dart';
import '../painters/poster_painter.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';
import 'export_result_page.dart';
import 'media_gallery_dialog.dart';

class PosterEditorPage extends StatefulWidget {
  final AppState state;
  final PosterItem poster;

  const PosterEditorPage({super.key, required this.state, required this.poster});

  @override
  State<PosterEditorPage> createState() => _PosterEditorPageState();
}

class _PosterEditorPageState extends State<PosterEditorPage> with SingleTickerProviderStateMixin {
  final AudioPlayer _pa = AudioPlayer();
  bool _playing = false;
  bool _disposed = false;
  StreamSubscription<bool>? _playSub;
  StreamSubscription<ProcessingState>? _procSub;

  late Ticker _ticker;
  double _animTime = 0.0;
  DateTime _lastPaint = DateTime.now();

  // Bottom studio tabs: 'latar' | 'susun' | 'animasi' | 'kaca' | 'cahaya' | 'film' | 'teks' | 'stiker' | 'lagu' | 'musik'
  String _activeTab = 'susun';
  Timer? _saveDebounce;

  ui.Image? _mainCoverImg;
  ui.Image? _bgPhotoImg;
  ui.Image? _subjectPhotoImg;
  final Map<int, ui.Image> _cardImgs = {};

  int? _selectedStickerId;
  int? _draggingStickerId;
  int? _selectedTextId;
  int? _draggingTextId;
  double? _snapGuideX;
  double? _snapGuideY;
  Size _stageSize = Size.zero;

  bool get _isDragging => _draggingStickerId != null || _draggingTextId != null;

  late TextEditingController _wmCtrl;
  late TextEditingController _stickerCtrl;
  late TextEditingController _freeTextCtrl;
  final TextEditingController _ytCtrl = TextEditingController();
  List<YouTubeTrackResult> _ytResults = const [];
  final List<YouTubeTrackResult> _ytSelected = [];
  bool _ytLoading = false;
  String _ytStatus = '';
  bool _applyingMusic = false;
  bool _musicDirty = false;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    widget.state.mainPlayer.pause();
    _wmCtrl = TextEditingController(text: widget.poster.watermark);
    _stickerCtrl = TextEditingController(text: widget.poster.stickerLabel);
    _freeTextCtrl = TextEditingController();

    _playSub = _pa.playingStream.listen((on) {
      if (!mounted || _disposed) return;
      setState(() => _playing = on);
    });
    _procSub = _pa.processingStateStream.listen((st) {
      if (_disposed) return;
      if (st == ProcessingState.completed) {
        _pa.seek(Duration.zero);
        _pa.play();
      }
    });

    _ticker = createTicker((elapsed) {
      if (!mounted || _disposed || _exporting) return;
      final shouldTick = _playing || widget.poster.animStyle != 'diam';
      if (!shouldTick) return;
      final now = DateTime.now();
      final minMs = widget.state.settings.perfMode == 'low' ? 50 : 32;
      if (now.difference(_lastPaint).inMilliseconds >= minMs) {
        _lastPaint = now;
        setState(() => _animTime = elapsed.inMilliseconds / 1000.0);
      }
    })..start();

    _loadAssets();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveDebounce?.cancel();
    _playSub?.cancel();
    _procSub?.cancel();
    _ticker.dispose();
    _pa.dispose();
    _mainCoverImg?.dispose();
    _bgPhotoImg?.dispose();
    _subjectPhotoImg?.dispose();
    for (final img in _cardImgs.values) {
      img.dispose();
    }
    _cardImgs.clear();
    _wmCtrl.dispose();
    _stickerCtrl.dispose();
    _freeTextCtrl.dispose();
    _ytCtrl.dispose();
    super.dispose();
  }

  Future<ui.Image?> _decodeImg(String? path) async {
    if (path == null || path.isEmpty || !File(path).existsSync()) return null;
    try {
      final bytes = await File(path).readAsBytes();
      final targetW = widget.state.settings.perfMode == 'low' ? 540 : 960;
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: targetW);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadAssets() async {
    final p = widget.poster;
    final playTrack = p.activeTrack;
    if (playTrack != null && File(playTrack.wavPath).existsSync()) {
      try {
        await _pa.setFilePath(playTrack.wavPath);
      } catch (_) {}
    }
    final cov = await _decodeImg(p.coverPath);
    final bgP = await _decodeImg(p.bgPhotoPath);
    final subj = await _decodeImg(p.subjectPhotoPath);
    if (_disposed || !mounted) {
      cov?.dispose();
      bgP?.dispose();
      subj?.dispose();
      return;
    }
    _mainCoverImg?.dispose();
    _mainCoverImg = cov;
    _bgPhotoImg?.dispose();
    _bgPhotoImg = bgP;
    _subjectPhotoImg?.dispose();
    _subjectPhotoImg = subj;

    for (int i = 0; i < p.cards.length; i++) {
      final cp = p.cards[i].coverPath;
      if (cp != null) {
        final ci = await _decodeImg(cp);
        if (_disposed) {
          ci?.dispose();
          return;
        }
        _cardImgs[i]?.dispose();
        if (ci != null) _cardImgs[i] = ci;
      }
    }
    if (mounted && !_disposed) setState(() {});
  }

  void _schedSave() {
    widget.poster.updated = DateTime.now().millisecondsSinceEpoch;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 350), () {
      widget.state.savePosters();
    });
  }

  Future<void> _togglePlay() async {
    final playTrack = widget.poster.activeTrack;
    if (playTrack == null || !File(playTrack.wavPath).existsSync()) {
      widget.state.showToast('Tambahkan musik dulu di tab Musik (pilih audio atau ekstrak video).', err: true);
      return;
    }
    if (_playing) {
      await _pa.pause();
    } else {
      await _pa.play();
    }
  }

  Future<void> _resetPosterStyle() async {
    final p = widget.poster;
    final def = PosterItem(id: p.id, name: p.name, created: p.created, updated: p.updated);
    setState(() {
      p.preset = def.preset;
      p.layout = def.layout;
      p.animStyle = def.animStyle;
      p.animSpeed = def.animSpeed;
      p.bgMode = 'cover_fog';
      p.glassType = def.glassType;
      p.frost = def.frost;
      p.darkness = def.darkness;
      p.gloss = def.gloss;
      p.coverTint = def.coverTint;
      p.borderWidth = def.borderWidth;
      p.cornerRadius = def.cornerRadius;
      p.lensMm = def.lensMm;
      p.bgBlur = def.bgBlur;
      p.lightX = def.lightX;
      p.lightY = def.lightY;
      p.lightSpread = def.lightSpread;
      p.shadowDark = def.shadowDark;
      p.highlight = def.highlight;
      p.glowEdge = def.glowEdge;
      p.floorReflect = def.floorReflect;
      p.lightColor = def.lightColor;
      p.shadowTone = def.shadowTone;
      p.filmGrade = def.filmGrade;
      p.bloom = def.bloom;
      p.shine = def.shine;
      p.flare = def.flare;
      p.grain = def.grain;
      p.vignette = def.vignette;
    });
    _schedSave();
    widget.state.showToast('Tampilan poster direset ke bawaan.');
  }

  Future<String?> _renderPosterTempFile() async {
    final png = await renderPosterToPngBytes(
      poster: widget.poster,
      mainCover: _mainCoverImg,
      bgPhoto: _bgPhotoImg,
      subjectPhoto: _subjectPhotoImg,
      cardImages: _cardImgs,
    );
    if (png == null) return null;
    final tmp = await getTemporaryDirectory();
    final path = '${tmp.path}/resonia_poster_${DateTime.now().microsecondsSinceEpoch}.png';
    await File(path).writeAsBytes(png, flush: true);
    return path;
  }

  Future<void> _openExportDialog() async {
    if (_exporting) return;
    await _pa.pause();
    if (!mounted) return;
    final pal = ResoniaThemeScope.of(context);
    final p = widget.poster;
    final hasAudio = p.src != null && p.src!.duration > 0;

    String fmt = 'photo'; // 'photo' | 'live' | 'video'
    int q = widget.state.settings.expQ;
    int fps = widget.state.settings.expF;
    double dur = hasAudio ? 0.0 : 10.0; // 0.0 = ikuti lagu

    final choice = await showDialog<({String fmt, int q, int fps, double dur})>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.75),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => Dialog(
          backgroundColor: pal.surface,
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: BorderSide(color: pal.line),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Ekspor Poster', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.ink)),
                  const SizedBox(height: 12),
                  Text('Format hasil', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.muted)),
                  const SizedBox(height: 6),
                  ResoniaSeg<String>(
                    items: const ['photo', 'live', 'video'],
                    value: fmt,
                    label: (v) => const {'photo': 'Foto', 'live': 'Foto Live', 'video': 'Video MP4'}[v] ?? v,
                    onChanged: (v) {
                      setSt(() {
                        fmt = v;
                        if (v == 'live' && dur <= 0) dur = 5.0;
                      });
                    },
                  ),
                  if (fmt != 'photo') ...[
                    const SizedBox(height: 12),
                    Text('Kualitas', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.muted)),
                    const SizedBox(height: 6),
                    ResoniaSeg<int>(
                      items: const [480, 720, 1080],
                      value: q,
                      label: (v) => '${v}p',
                      onChanged: (v) => setSt(() => q = v),
                    ),
                    const SizedBox(height: 12),
                    Text('Frame rate', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.muted)),
                    const SizedBox(height: 6),
                    ResoniaSeg<int>(
                      items: exportFpsOptions,
                      value: fps,
                      label: (v) => '$v fps',
                      onChanged: (v) => setSt(() => fps = v),
                    ),
                    const SizedBox(height: 12),
                    Text('Durasi', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.muted)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (fmt == 'video' && hasAudio)
                          _pillBtn('Ikuti lagu', dur == 0.0, () => setSt(() => dur = 0.0), pal),
                        for (final d in const [5.0, 10.0, 15.0, 30.0])
                          _pillBtn('${d.round()} dtk', dur == d, () => setSt(() => dur = d), pal),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    Text(
                      'Menyimpan gambar PNG resolusi tinggi (${posterRatioFor(p.ratio).exportW}×${posterRatioFor(p.ratio).exportH}) ke galeri.',
                      style: TextStyle(fontSize: 13, color: pal.muted, height: 1.35),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: ResoniaButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ResoniaButton(
                          primary: true,
                          onPressed: () => Navigator.pop(ctx, (fmt: fmt, q: q, fps: fps, dur: dur)),
                          child: Text(fmt == 'photo' ? 'Simpan Foto' : 'Mulai Ekspor'),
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

    if (choice == null || !mounted) return;
    if (choice.fmt == 'photo') {
      await _savePosterPng();
      return;
    }
    await _exportPosterVideo(
      isLive: choice.fmt == 'live',
      qualityK: choice.q,
      fps: choice.fps,
      durSec: choice.dur,
    );
  }

  Future<void> _savePosterPng() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    widget.state.setMiniPop(true, 'Menyimpan poster…', 0.45);
    String? tmpPath;
    try {
      tmpPath = await _renderPosterTempFile();
      if (tmpPath == null) throw Exception('Gagal merender gambar');
      widget.state.setMiniPop(true, 'Menyimpan ke galeri…', 0.85);
      final clean = widget.poster.name.replaceAll(RegExp(r'[^\p{L}\p{N} ._()-]', unicode: true), '').trim();
      final fname = '${clean.isEmpty ? 'poster_resonia' : clean}_${DateTime.now().millisecondsSinceEpoch % 10000}.png';
      var mode = widget.state.settings.exportPathMode;
      if (mode == 'custom') {
        final st = await NativeBridge.getExportFolderState();
        if (st['valid'] != true) mode = 'dcim';
      }
      final res = await NativeBridge.saveFile(
        srcPath: tmpPath,
        filename: fname,
        mime: 'image/png',
        targetDir: mode,
      );
      if (res['saved'] == true) {
        widget.state.showToast('Poster tersimpan di ${res['path'] ?? 'DCIM/Resonia/$fname'}');
      } else {
        widget.state.showToast('Gagal menyimpan poster.', err: true);
      }
    } catch (e) {
      widget.state.showToast('Gagal menyimpan poster: $e', err: true);
    } finally {
      await AppStore.tryDeleteFile(tmpPath);
      widget.state.setMiniPop(false);
      if (mounted && !_disposed) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPosterVideo({
    required bool isLive,
    required int qualityK,
    required int fps,
    required double durSec,
  }) async {
    final ctrl = ExportController();
    final progNotifier = ValueNotifier<double>(0.0);
    setState(() => _exporting = true);
    if (!mounted) return;
    final pal = ResoniaThemeScope.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.78),
      builder: (ctx) => PopScope(
        canPop: false,
        child: ValueListenableBuilder<double>(
          valueListenable: progNotifier,
          builder: (_, val, __) => Dialog(
            backgroundColor: pal.surface,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: pal.line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isLive ? 'Mengekspor Foto Live…' : 'Mengekspor Video Poster…',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.ink),
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: val.clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: pal.surface2,
                      color: pal.accent,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('${(val * 100).round()}% · Tetap berjalan di latar belakang', style: TextStyle(fontSize: 13, color: pal.muted)),
                  const SizedBox(height: 14),
                  ResoniaButton(
                    onPressed: () => ctrl.cancel(),
                    child: const Text('Batalkan'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    try {
      widget.state.setMiniPop(true, 'Menyiapkan audio ekspor…', 0.1);
      if (!isLive && (_musicDirty || widget.poster.out == null) && widget.poster.src != null) {
        await _applyPosterMusicEditsIfNeeded();
      }
      widget.state.setMiniPop(false);

      final result = await PosterExporter.exportPosterVideo(
        state: widget.state,
        poster: widget.poster,
        qualityK: qualityK,
        fps: fps,
        durationSec: durSec,
        isLivePhoto: isLive,
        controller: ctrl,
        onProgress: (p) => progNotifier.value = p,
        mainCover: _mainCoverImg,
        bgPhoto: _bgPhotoImg,
        subjectPhoto: _subjectPhotoImg,
        cardImages: _cardImgs,
      );

      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      if (ctrl.cancelled || result == null) {
        widget.state.showToast('Ekspor dibatalkan.');
      } else if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ExportResultPage(state: widget.state, data: result)),
        );
      }
    } catch (e) {
      if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      widget.state.showToast('Gagal ekspor poster: $e', err: true);
    } finally {
      progNotifier.dispose();
      if (mounted && !_disposed) setState(() => _exporting = false);
    }
  }

  Future<void> _sharePoster() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    widget.state.setMiniPop(true, 'Menyiapkan poster…', 0.5);
    String? tmpPath;
    try {
      tmpPath = await _renderPosterTempFile();
      if (tmpPath == null) throw Exception('Gagal merender gambar');
      widget.state.setMiniPop(false);
      await NativeBridge.shareFile(path: tmpPath, mime: 'image/png', title: widget.poster.name);
    } catch (e) {
      widget.state.setMiniPop(false);
      widget.state.showToast('Gagal membagikan poster: $e', err: true);
    } finally {
      if (mounted && !_disposed) setState(() => _exporting = false);
    }
  }

  Future<void> _pickMusicForExport(String kind) async {
    final picked = await pickMediaWithGallery(
      context,
      widget.state,
      kind: kind,
      allowVideoInAudio: kind == 'audio',
      previewVideoBeforeConfirm: kind == 'video',
    );
    if (picked == null || !mounted || _disposed) return;
    final res = await widget.state.importMediaFile(picked.path, picked.name, addToPlaylist: false);
    if (res.track == null || !mounted || _disposed) return;
    TrackMedia finalTrack = res.track!;
    if (picked.trimStart != null &&
        picked.trimEnd != null &&
        finalTrack.duration > 0.25 &&
        (picked.trimStart! > 0.05 || picked.trimEnd! < finalTrack.duration - 0.05)) {
      final ts = picked.trimStart!.clamp(0.0, math.max(0.0, finalTrack.duration - 0.1)).toDouble();
      final te = picked.trimEnd!.clamp(math.min(finalTrack.duration, ts + 0.1), finalTrack.duration).toDouble();
      if (te - ts >= 0.1) {
        final dir = await AppStore.projectsDir();
        final trimmedPath = '${dir.path}/pmus_${DateTime.now().microsecondsSinceEpoch}.wav';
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
    await AppStore.tryDeleteFile(widget.poster.src?.wavPath);
    await AppStore.tryDeleteFile(widget.poster.out?.wavPath);
    final p = widget.poster;
    p.src = finalTrack;
    p.out = null;
    p.musicCutS = 0.0;
    p.musicCutE = finalTrack.duration;
    p.musicVol = 1.0;
    p.musicFadeIn = 0.0;
    p.musicFadeOut = 0.0;
    _musicDirty = false;
    if (res.coverPath != null && p.coverPath == null) {
      p.coverPath = res.coverPath;
    }
    await _loadAssets();
    await _pa.setFilePath(finalTrack.wavPath);
    _schedSave();
    setState(() => _activeTab = 'musik');
    widget.state.showToast(
      kind == 'video'
          ? 'Audio video diekstrak! Atur durasi & fade di bawah sebelum ekspor.'
          : 'Musik ekspor dipilih. Atur durasi & fade di bawah.',
    );
  }

  Future<void> _applyPosterMusicEditsIfNeeded({bool showToast = false}) async {
    final p = widget.poster;
    final src = p.src;
    if (src == null || !File(src.wavPath).existsSync()) return;
    final cutS = (p.musicCutS ?? 0.0).clamp(0.0, math.max<double>(0.0, src.duration - 0.5)).toDouble();
    final cutE = (p.musicCutE ?? src.duration).clamp(cutS + 0.5, src.duration).toDouble();
    final needsDsp = cutS > 0.05 ||
        (src.duration - cutE) > 0.05 ||
        (p.musicVol - 1.0).abs() > 0.02 ||
        p.musicFadeIn > 0.05 ||
        p.musicFadeOut > 0.05;

    if (!needsDsp) {
      await AppStore.tryDeleteFile(p.out?.wavPath);
      p.out = null;
      _musicDirty = false;
      await _pa.setFilePath(src.wavPath);
      _schedSave();
      if (showToast) widget.state.showToast('Audio asli siap dipakai ekspor.');
      return;
    }

    setState(() => _applyingMusic = true);
    try {
      await _pa.stop();
      final tmp = await getTemporaryDirectory();
      final rawOut = '${tmp.path}/resonia_pmus_${DateTime.now().microsecondsSinceEpoch}.wav';
      final fx = AudioFx(
        gain: (p.musicVol * 100).round(),
        fadeI: p.musicFadeIn,
        fadeO: p.musicFadeOut,
      );
      final wav = await AudioDsp.processRegionToWav(
        srcWavPath: src.wavPath,
        outWavPath: rawOut,
        cutS: cutS,
        cutE: cutE,
        fx: fx,
      );
      final saved = await AppStore.copyFileToProjectMedia(rawOut, 'pmus_${p.id}', 'wav');
      await AppStore.tryDeleteFile(rawOut);
      await AppStore.tryDeleteFile(p.out?.wavPath);
      p.out = TrackMedia(
        id: src.id,
        name: src.name,
        tag: src.tag,
        wavPath: saved,
        duration: wav.duration,
        sampleRate: wav.sampleRate,
        channels: wav.channels,
      );
      _musicDirty = false;
      await _pa.setFilePath(p.out!.wavPath);
      _schedSave();
      if (showToast && mounted) {
        widget.state.showToast('Durasi & fade musik (${fmtS(wav.duration)}) diterapkan!');
      }
    } catch (e) {
      if (mounted) widget.state.showToast('Gagal memproses musik: $e', err: true);
    } finally {
      if (mounted && !_disposed) setState(() => _applyingMusic = false);
    }
  }

  Future<void> _searchYouTube() async {
    final q = _ytCtrl.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _ytLoading = true;
      _ytSelected.clear();
      _ytStatus = 'Mencari di server YouTube…';
    });
    final list = await YouTubeSearchService.searchSongs(q);
    if (!mounted || _disposed) return;
    setState(() {
      _ytLoading = false;
      _ytResults = list;
      _ytStatus = list.isEmpty ? 'Tidak ada hasil atau jaringan sedang offline.' : '';
    });
  }

  void _toggleYtSelection(YouTubeTrackResult item) {
    setState(() {
      final idx = _ytSelected.indexWhere((x) => x.videoId == item.videoId);
      if (idx >= 0) {
        _ytSelected.removeAt(idx);
      } else {
        if (_ytSelected.length >= widget.poster.cards.length) {
          widget.state.showToast('Maksimal ${widget.poster.cards.length} lagu (sesuai jumlah kartu).');
          return;
        }
        _ytSelected.add(item);
      }
    });
  }

  Future<void> _applySelectedYouTubeTracks(List<YouTubeTrackResult> items, {int startCardIndex = 0}) async {
    if (items.isEmpty) return;
    widget.state.setMiniPop(true, 'Mengambil ${items.length} sampul YouTube…', 0.35);
    try {
      final tmp = await getTemporaryDirectory();
      final covPaths = await Future.wait(items.map((item) async {
        final bytes = await YouTubeSearchService.downloadThumbnail(item.thumbUrl);
        if (bytes == null || bytes.isEmpty) return null;
        final f = File('${tmp.path}/yt_cov_${item.videoId}_${DateTime.now().microsecondsSinceEpoch}.jpg');
        await f.writeAsBytes(bytes, flush: true);
        final saved = await AppStore.copyFileToProjectMedia(f.path, 'ytcov', 'jpg');
        await AppStore.tryDeleteFile(f.path);
        return saved;
      }));
      if (!mounted || _disposed) return;

      final p = widget.poster;
      for (int i = 0; i < items.length; i++) {
        final cardIdx = (startCardIndex + i) % p.cards.length;
        final item = items[i];
        p.cards[cardIdx].title = item.title;
        p.cards[cardIdx].artist = item.artist;
        final newCov = covPaths[i];
        if (newCov != null) {
          if (p.cards[cardIdx].coverPath != p.coverPath) {
            await AppStore.tryDeleteFile(p.cards[cardIdx].coverPath);
          }
          p.cards[cardIdx].coverPath = newCov;
        }
        if (cardIdx == 0) {
          p.title = item.title;
          p.artist = item.artist;
          if (newCov != null) {
            await AppStore.tryDeleteFile(p.coverPath);
            p.coverPath = newCov;
          }
        }
      }

      _ytSelected.clear();
      await _loadAssets();
      _schedSave();
      if (mounted) {
        widget.state.showToast('${items.length} lagu YouTube diterapkan ke kartu poster!');
      }
    } catch (e) {
      if (mounted) widget.state.showToast('Gagal mengambil lagu YouTube: $e', err: true);
    } finally {
      widget.state.setMiniPop(false);
    }
  }

  Future<void> _pickPhotoWithMode({bool isBg = false, bool removeBg = false, int? cardIndex}) async {
    final picked = await pickMediaWithGallery(context, widget.state, kind: 'image');
    if (picked == null || !mounted || _disposed) return;

    String finalPath = picked.path;
    if (removeBg) {
      widget.state.setMiniPop(true, 'Menghapus latar foto otomatis…', 0.5);
      final cutout = await NativeBridge.removeImageBg(picked.path);
      widget.state.setMiniPop(false);
      if (cutout != null && File(cutout).existsSync()) {
        finalPath = cutout;
      } else {
        widget.state.showToast('Gagal menghapus latar otomatis, memakai foto asli.', err: true);
      }
    }

    final ext = removeBg ? 'png' : 'jpg';
    final prefix = removeBg && cardIndex == null ? 'psubj' : (isBg ? 'pbg' : 'pcov');
    final saved = await AppStore.copyFileToProjectMedia(finalPath, prefix, ext);
    if (!mounted || _disposed) return;

    if (removeBg && cardIndex == null && !isBg) {
      await AppStore.tryDeleteFile(widget.poster.subjectPhotoPath);
      widget.poster.subjectPhotoPath = saved;
      widget.state.showToast('Foto biasa diterapkan & latar belakang dihapus!');
    } else if (isBg) {
      await AppStore.tryDeleteFile(widget.poster.bgPhotoPath);
      widget.poster.bgPhotoPath = saved;
      widget.poster.bgMode = 'photo';
      widget.state.showToast('Foto latar dipasang.');
    } else if (cardIndex != null) {
      await AppStore.tryDeleteFile(widget.poster.cards[cardIndex].coverPath);
      widget.poster.cards[cardIndex].coverPath = saved;
    } else {
      await AppStore.tryDeleteFile(widget.poster.coverPath);
      widget.poster.coverPath = saved;
    }
    await _loadAssets();
    _schedSave();
  }

  Future<void> _openCardEditorDialog(int cardIndex) async {
    final card = widget.poster.cards[cardIndex];
    final tCtrl = TextEditingController(text: card.title);
    final aCtrl = TextEditingController(text: card.artist);
    final pal = ResoniaThemeScope.of(context);

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: pal.line), left: BorderSide(color: pal.line), right: BorderSide(color: pal.line)),
          ),
          padding: EdgeInsets.fromLTRB(16, 14, 16, 18 + MediaQuery.of(ctx).padding.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ubah Kartu #${cardIndex + 1}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.ink)),
              const SizedBox(height: 12),
              TextField(
                controller: tCtrl,
                style: TextStyle(color: pal.ink),
                decoration: const InputDecoration(labelText: 'Judul kartu', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: aCtrl,
                style: TextStyle(color: pal.ink),
                decoration: const InputDecoration(labelText: 'Nama artis / subjudul', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _pickPhotoWithMode(cardIndex: cardIndex, removeBg: false);
                      },
                      child: const Text('Foto Biasa'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _pickPhotoWithMode(cardIndex: cardIndex, removeBg: true);
                      },
                      child: const Text('Hapus Latar'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      onPressed: () {
                        setState(() {
                          card.title = tCtrl.text.trim().isEmpty ? 'Judul Lagu' : tCtrl.text.trim();
                          card.artist = aCtrl.text.trim().isEmpty ? 'Resonia' : aCtrl.text.trim();
                          if (cardIndex == 0) {
                            widget.poster.title = card.title;
                            widget.poster.artist = card.artist;
                          }
                        });
                        _schedSave();
                        Navigator.pop(ctx);
                      },
                      child: const Text('Simpan'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    tCtrl.dispose();
    aCtrl.dispose();
  }

  void _addSticker(String type, String label) {
    final p = widget.poster;
    final id = DateTime.now().microsecondsSinceEpoch & 0x7FFFFFFF;
    final st = PosterStickerItem(
      id: id,
      type: type,
      label: label,
      x: 0.5,
      y: 0.12 + (p.stickers.length % 4) * 0.08,
    );
    setState(() {
      p.stickers.add(st);
      _selectedStickerId = id;
      _selectedTextId = null;
      _stickerCtrl.text = st.label;
    });
    _schedSave();
  }

  void _applyStickerLayoutPreset(String preset) {
    final p = widget.poster;
    if (p.stickers.isEmpty) {
      p.stickers.addAll([
        PosterStickerItem(id: (DateTime.now().microsecondsSinceEpoch & 0x7FFFFF00) + 1, type: 'live', label: 'Now Playing', x: 0.5, y: 0.11),
        PosterStickerItem(id: (DateTime.now().microsecondsSinceEpoch & 0x7FFFFF00) + 2, type: 'medsos', label: 'Dengar di', x: 0.5, y: 0.86),
      ]);
    }
    setState(() {
      final list = p.stickers;
      switch (preset) {
        case 'top_corners':
          for (int i = 0; i < list.length; i++) {
            list[i].x = i.isEven ? 0.24 : 0.76;
            list[i].y = 0.11 + (i ~/ 2) * 0.09;
          }
          break;
        case 'bottom_clean':
          final n = list.length;
          for (int i = 0; i < n; i++) {
            list[i].x = n == 1 ? 0.5 : (0.24 + (0.52 * i / (n - 1))).clamp(0.16, 0.84);
            list[i].y = 0.85 - (i ~/ 3) * 0.08;
          }
          break;
        case 'top_bottom':
          for (int i = 0; i < list.length; i++) {
            list[i].x = 0.5;
            list[i].y = i.isEven ? (0.11 + (i ~/ 2) * 0.08) : (0.86 - (i ~/ 2) * 0.08);
          }
          break;
        case 'diagonal':
          for (int i = 0; i < list.length; i++) {
            final t = list.length <= 1 ? 0.5 : i / (list.length - 1);
            list[i].x = 0.22 + t * 0.56;
            list[i].y = 0.13 + t * 0.72;
          }
          break;
        case 'center_row':
        default:
          final n = list.length;
          for (int i = 0; i < n; i++) {
            list[i].x = n == 1 ? 0.5 : (0.20 + (0.60 * i / (n - 1))).clamp(0.14, 0.86);
            list[i].y = 0.13;
          }
          break;
      }
      if (list.isNotEmpty) {
        _selectedStickerId = list.first.id;
        _stickerCtrl.text = list.first.label;
      }
    });
    _schedSave();
    widget.state.showToast('Tata letak stiker dirapikan! Masih bisa digeser bebas.');
  }

  Future<void> _openAddTextDialog() async {
    final pal = ResoniaThemeScope.of(context);
    final ctrl = TextEditingController();
    String style = 'clean';
    String colorHex = '#FFFFFF';
    const colors = ['#FFFFFF', '#FFE082', '#38E8FF', '#FF7EB3', '#B8FF9E', '#141418'];

    final added = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.75),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSt) => Dialog(
          backgroundColor: pal.surface,
          insetPadding: const EdgeInsets.all(18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: pal.line)),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Tambahkan Teks ke Poster', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.ink)),
                const SizedBox(height: 6),
                Text('Teks ini bebas digeser di kanvas dan tidak mengubah judul di kartu poster.', style: TextStyle(fontSize: 12.5, color: pal.muted)),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  style: TextStyle(color: pal.ink),
                  decoration: const InputDecoration(hintText: 'Tulis teks / kutipan / caption…', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final g in const [('clean', 'Bersih'), ('pill', 'Kapsul'), ('outline', 'Outline'), ('neon', 'Neon'), ('bold', 'Tebal')])
                      _pillBtn(g.$2, style == g.$1, () => setSt(() => style = g.$1), pal),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final hex in colors)
                      GestureDetector(
                        onTap: () => setSt(() => colorHex = hex),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
                            shape: BoxShape.circle,
                            border: Border.all(color: colorHex == hex ? pal.accent : Colors.white24, width: colorHex == hex ? 2.5 : 1),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ResoniaButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ResoniaButton(
                        primary: true,
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Tambahkan'),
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

    final raw = ctrl.text.trim();
    ctrl.dispose();
    if (added == true && raw.isNotEmpty && mounted) {
      final id = DateTime.now().microsecondsSinceEpoch & 0x7FFFFFFF;
      final item = PosterTextItem(
        id: id,
        text: raw,
        x: 0.5,
        y: 0.20 + (widget.poster.texts.length % 4) * 0.09,
        style: style,
        colorHex: colorHex,
      );
      setState(() {
        widget.poster.texts.add(item);
        _selectedTextId = id;
        _selectedStickerId = null;
        _freeTextCtrl.text = item.text;
      });
      _schedSave();
    }
  }

  PosterTextItem? get _selectedText {
    final id = _selectedTextId;
    if (id == null) return null;
    for (final t in widget.poster.texts) {
      if (t.id == id) return t;
    }
    return null;
  }

  PosterStickerItem? get _selectedSticker {
    final id = _selectedStickerId;
    if (id == null) return null;
    for (final s in widget.poster.stickers) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final pal = ResoniaThemeScope.of(context);
    final p = widget.poster;
    final ratio = posterRatioFor(p.ratio);
    final lowPerf = widget.state.settings.perfMode == 'low';
    final screenH = MediaQuery.of(context).size.height;

    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar matching screenshots: < Poster lagu | history | share | Simpan
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: ResoniaIcon(ResoniaIconType.back, size: 22, color: pal.ink),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () async {
                        final v = await showAskTextDialog(context, 'Nama poster', p.name);
                        if (v != null && mounted) {
                          await widget.state.renamePoster(p, v);
                          setState(() {});
                        }
                      },
                      child: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.ink),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _resetPosterStyle,
                    tooltip: 'Reset gaya',
                    icon: Icon(Icons.history_rounded, size: 22, color: pal.ink),
                  ),
                  IconButton(
                    onPressed: _sharePoster,
                    tooltip: 'Bagikan',
                    icon: ResoniaIcon(ResoniaIconType.share, size: 20, color: pal.ink),
                  ),
                  const SizedBox(width: 4),
                  ResoniaButton(
                    primary: true,
                    pill: true,
                    minHeight: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    onPressed: _exporting ? null : _openExportDialog,
                    child: const Text('Simpan', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),

            // Secondary Action Bar: Ratio selector | Acak | Play/Pause
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
              child: Row(
                children: [
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: pal.surface2,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: pal.line),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: p.ratio,
                        dropdownColor: pal.surface,
                        icon: Icon(Icons.unfold_more_rounded, size: 16, color: pal.ink),
                        style: TextStyle(color: pal.ink, fontSize: 13.5, fontWeight: FontWeight.w700),
                        items: posterRatioOptions
                            .map((r) => DropdownMenuItem(value: r.id, child: Text('📱 ${r.label}')))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => p.ratio = v);
                          _schedSave();
                        },
                      ),
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: () {
                      setState(() => p.seed += 1);
                      _schedSave();
                    },
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: pal.surface2,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: pal.line),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.shuffle_rounded, size: 16, color: pal.ink),
                          const SizedBox(width: 6),
                          Text('Acak', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.ink)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: _togglePlay,
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: pal.surface2, shape: BoxShape.circle, border: Border.all(color: pal.line)),
                      child: Center(
                        child: ResoniaIcon(_playing ? ResoniaIconType.pause : ResoniaIconType.play, size: 16, color: pal.ink),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Stage Poster Canvas (supports dragging stickers & free texts with magnetic snap + tapping cards!)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: ratio.logicalW / ratio.logicalH,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: RepaintBoundary(
                        child: LayoutBuilder(
                          builder: (_, box) {
                            _stageSize = Size(box.maxWidth, box.maxHeight);
                            return GestureDetector(
                              onTapUp: (d) {
                                final txId = hitTestPosterText(d.localPosition, _stageSize, p);
                                if (txId != null) {
                                  setState(() {
                                    _selectedTextId = txId;
                                    _selectedStickerId = null;
                                    final tx = _selectedText;
                                    if (tx != null) _freeTextCtrl.text = tx.text;
                                  });
                                  return;
                                }
                                final stId = hitTestPosterSticker(d.localPosition, _stageSize, p);
                                if (stId != null) {
                                  setState(() {
                                    _selectedStickerId = stId;
                                    _selectedTextId = null;
                                    final st = _selectedSticker;
                                    if (st != null) _stickerCtrl.text = st.label;
                                  });
                                  return;
                                }
                                if (_selectedStickerId != null || _selectedTextId != null) {
                                  setState(() {
                                    _selectedStickerId = null;
                                    _selectedTextId = null;
                                  });
                                }
                                final idx = hitTestPosterCard(d.localPosition, _stageSize, p);
                                if (idx != null) _openCardEditorDialog(idx);
                              },
                              onPanStart: (d) {
                                final txId = hitTestPosterText(d.localPosition, _stageSize, p);
                                if (txId != null) {
                                  setState(() {
                                    _draggingTextId = txId;
                                    _draggingStickerId = null;
                                    _selectedTextId = txId;
                                    _selectedStickerId = null;
                                    final tx = _selectedText;
                                    if (tx != null) _freeTextCtrl.text = tx.text;
                                  });
                                  return;
                                }
                                final stId = hitTestPosterSticker(d.localPosition, _stageSize, p);
                                if (stId != null) {
                                  setState(() {
                                    _draggingStickerId = stId;
                                    _draggingTextId = null;
                                    _selectedStickerId = stId;
                                    _selectedTextId = null;
                                    final st = _selectedSticker;
                                    if (st != null) _stickerCtrl.text = st.label;
                                  });
                                }
                              },
                              onPanUpdate: (d) {
                                final dragSt = _draggingStickerId;
                                final dragTx = _draggingTextId;
                                if ((dragSt == null && dragTx == null) ||
                                    _stageSize.width <= 0 ||
                                    _stageSize.height <= 0) {
                                  return;
                                }
                                final k = math.min(_stageSize.width / ratio.logicalW, _stageSize.height / ratio.logicalH);
                                final ox = (_stageSize.width - ratio.logicalW * k) / 2;
                                final oy = (_stageSize.height - ratio.logicalH * k) / 2;
                                final rawX = ((d.localPosition.dx - ox) / (ratio.logicalW * k)).clamp(0.05, 0.95);
                                final rawY = ((d.localPosition.dy - oy) / (ratio.logicalH * k)).clamp(0.05, 0.95);
                                final snap = snapPosterCoord(
                                  rawX,
                                  rawY,
                                  p,
                                  ignoreStickerId: dragSt,
                                  ignoreTextId: dragTx,
                                );
                                if ((snap.guideX != null && snap.guideX != _snapGuideX) ||
                                    (snap.guideY != null && snap.guideY != _snapGuideY)) {
                                  HapticFeedback.selectionClick();
                                }
                                setState(() {
                                  _snapGuideX = snap.guideX;
                                  _snapGuideY = snap.guideY;
                                  if (dragSt != null) {
                                    for (final s in p.stickers) {
                                      if (s.id == dragSt) {
                                        s.x = snap.x;
                                        s.y = snap.y;
                                      }
                                    }
                                  } else if (dragTx != null) {
                                    for (final t in p.texts) {
                                      if (t.id == dragTx) {
                                        t.x = snap.x;
                                        t.y = snap.y;
                                      }
                                    }
                                  }
                                });
                              },
                              onPanEnd: (_) {
                                if (_isDragging || _snapGuideX != null || _snapGuideY != null) {
                                  setState(() {
                                    _draggingStickerId = null;
                                    _draggingTextId = null;
                                    _snapGuideX = null;
                                    _snapGuideY = null;
                                  });
                                  _schedSave();
                                }
                              },
                              onPanCancel: () {
                                if (_isDragging || _snapGuideX != null || _snapGuideY != null) {
                                  setState(() {
                                    _draggingStickerId = null;
                                    _draggingTextId = null;
                                    _snapGuideX = null;
                                    _snapGuideY = null;
                                  });
                                }
                              },
                              child: CustomPaint(
                                painter: PosterPainter(
                                  poster: p,
                                  mainCover: _mainCoverImg,
                                  bgPhoto: _bgPhotoImg,
                                  subjectPhoto: _subjectPhotoImg,
                                  cardImages: _cardImgs,
                                  selectedStickerId: _selectedStickerId,
                                  selectedTextId: _selectedTextId,
                                  snapGuideX: _snapGuideX,
                                  snapGuideY: _snapGuideY,
                                  playing: _playing,
                                  animTime: _animTime,
                                  lowPerfMode: lowPerf || _isDragging,
                                ),
                                child: const SizedBox.expand(),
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

            // Scrollable Studio Panel
            Container(
              height: math.min(340.0, screenH * 0.40),
              decoration: BoxDecoration(
                color: pal.bg,
                border: Border(top: BorderSide(color: pal.line)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: _buildTabBody(pal, p),
              ),
            ),

            // Fixed Studio Bar at bottom (Latar, Susun, Animasi, Kaca, Cahaya, Film, Teks, Stiker, Lagu, Musik)
            Container(
              height: 62,
              decoration: BoxDecoration(
                color: pal.surface,
                border: Border(top: BorderSide(color: pal.line)),
              ),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                children: [
                  _tabItem('latar', 'Latar', Icons.photo_outlined, pal),
                  _tabItem('susun', 'Susun', Icons.grid_view_rounded, pal),
                  _tabItem('animasi', 'Animasi', Icons.animation_rounded, pal),
                  _tabItem('kaca', 'Kaca', Icons.layers_outlined, pal),
                  _tabItem('cahaya', 'Cahaya', Icons.wb_sunny_outlined, pal),
                  _tabItem('film', 'Film', Icons.contrast_rounded, pal),
                  _tabItem('teks', 'Teks', Icons.title_rounded, pal),
                  _tabItem('stiker', 'Stiker', Icons.sticky_note_2_outlined, pal),
                  _tabItem('lagu', 'Lagu', Icons.album_rounded, pal),
                  _tabItem('musik', 'Musik', Icons.library_music_rounded, pal),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabItem(String id, String label, IconData icon, ResoniaPalette pal) {
    final active = _activeTab == id;
    final col = active ? pal.ink : pal.muted;
    return InkWell(
      onTap: () => setState(() => _activeTab = id),
      child: SizedBox(
        width: 58,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: col),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: active ? FontWeight.w800 : FontWeight.w600, color: col)),
          ],
        ),
      ),
    );
  }

  Widget _slider(String label, String valText, double val, double min, double max, ValueChanged<double> onChanged, ResoniaPalette pal) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.ink))),
              Text(valText, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.muted)),
            ],
          ),
          ResoniaSlider(value: val.clamp(min, max), min: min, max: max, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _pillBtn(String label, bool selected, VoidCallback onTap, ResoniaPalette pal) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? pal.accent : pal.surface2,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: selected ? pal.accent : pal.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: selected ? pal.accentInk : pal.ink,
          ),
        ),
      ),
    );
  }

  Widget _buildTabBody(ResoniaPalette pal, PosterItem p) {
    switch (_activeTab) {
      case 'latar':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // BAGIAN 1: LATAR BELAKANG POSTER
            Text('Latar Belakang Poster', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ResoniaButton(
                  pill: true,
                  minHeight: 40,
                  onPressed: () => _pickPhotoWithMode(isBg: true, removeBg: false),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.photo_outlined, size: 18), SizedBox(width: 6), Text('Foto Latar')],
                  ),
                ),
                for (final m in const [
                  ('cover_fog', 'Kabut sampul'),
                  ('solid_dark', 'Hitam pekat'),
                  ('gradient', 'Gradien gelap'),
                  ('cover_tone', 'Warna sampul'),
                  ('photo', 'Foto latar'),
                ])
                  _pillBtn(m.$2, p.bgMode == m.$1, () {
                    setState(() => p.bgMode = m.$1);
                    _schedSave();
                  }, pal),
              ],
            ),
            const SizedBox(height: 12),
            _slider('Buram latar', '${p.bgBlur.round()}%', p.bgBlur, 0, 100, (v) {
              setState(() => p.bgBlur = v.roundToDouble());
              _schedSave();
            }, pal),

            const Divider(height: 20),

            // BAGIAN 2: FOTO LAPISAN DEPAN (MENUTUPI KARTU POSTER)
            Text('Foto Lapisan Depan (Hapus Latar)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 4),
            Text(
              'Foto biasa otomatis dihapus latarnya dan tampil di lapisan paling depan menutupi poster.',
              style: TextStyle(fontSize: 12.5, color: pal.muted),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ResoniaButton(
                  pill: true,
                  minHeight: 40,
                  primary: p.subjectPhotoPath != null,
                  onPressed: () => _pickPhotoWithMode(isBg: false, removeBg: true),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.person_outline_rounded, size: 18), SizedBox(width: 6), Text('Foto Biasa (Hapus Latar)')],
                  ),
                ),
                if (p.subjectPhotoPath != null)
                  ResoniaButton(
                    pill: true,
                    minHeight: 40,
                    onPressed: () async {
                      await AppStore.tryDeleteFile(p.subjectPhotoPath);
                      setState(() {
                        p.subjectPhotoPath = null;
                        _subjectPhotoImg?.dispose();
                        _subjectPhotoImg = null;
                      });
                      _schedSave();
                    },
                    child: const Text('Hapus Foto Depan'),
                  ),
              ],
            ),
            if (p.subjectPhotoPath != null) ...[
              const SizedBox(height: 10),
              SwitchListTile(
                value: p.subjectOnTop,
                contentPadding: EdgeInsets.zero,
                activeColor: pal.accentInk,
                activeTrackColor: pal.accent,
                title: Text('Tampil di lapisan paling depan', style: TextStyle(color: pal.ink, fontSize: 14, fontWeight: FontWeight.w700)),
                onChanged: (v) {
                  setState(() => p.subjectOnTop = v);
                  _schedSave();
                },
              ),
              _slider('Ukuran foto depan', '${(p.subjectScale * 100).round()}%', p.subjectScale * 100, 40, 180, (v) {
                setState(() => p.subjectScale = v / 100.0);
                _schedSave();
              }, pal),
              _slider('Posisi vertikal', '${(p.subjectY * 100).round()}%', p.subjectY * 100, -30, 40, (v) {
                setState(() => p.subjectY = v / 100.0);
                _schedSave();
              }, pal),
              _slider('Posisi horizontal', '${(p.subjectX * 100).round()}%', p.subjectX * 100, -35, 35, (v) {
                setState(() => p.subjectX = v / 100.0);
                _schedSave();
              }, pal),
            ],
          ],
        );

      case 'susun':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Gaya siap', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 10),
            SizedBox(
              height: 82,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: posterPresets.map((meta) {
                  final sel = p.preset == meta.id;
                  return Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          p.preset = meta.id;
                          p.layout = meta.layout;
                          p.filmGrade = meta.filmGrade;
                          p.shadowTone = meta.shadowTone;
                          if (meta.id == 'acak') p.seed += 1;
                        });
                        _schedSave();
                      },
                      child: Column(
                        children: [
                          Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: meta.chipBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: sel ? pal.accent : pal.line, width: sel ? 2.2 : 1),
                            ),
                            child: Center(
                              child: Icon(
                                meta.id == 'acak' ? Icons.shuffle_rounded : Icons.style_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(meta.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: sel ? pal.ink : pal.muted)),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 6),
            Text('Ketuk kartu di atas untuk mengubah foto & teksnya', style: TextStyle(fontSize: 12.5, color: pal.muted)),
            const SizedBox(height: 12),
            Text('Susunan', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [
                ('kisi', 'Kisi'),
                ('rak', 'Rak'),
                ('menara', 'Menara'),
                ('utama', 'Utama'),
                ('lingkar', 'Lingkar'),
                ('korsel', 'Korsel'),
              ]
                  .map((e) => _pillBtn(e.$2, p.layout == e.$1, () {
                        setState(() => p.layout = e.$1);
                        _schedSave();
                      }, pal))
                  .toList(),
            ),
          ],
        );

      case 'animasi':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Animasi Kartu Poster', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [
                ('diam', 'Diam'),
                ('mengambang', 'Mengambang'),
                ('ayun', 'Ayun'),
                ('napas', 'Napas'),
                ('putar', 'Orbit'),
                ('gelombang', 'Gelombang'),
              ]
                  .map((a) => _pillBtn(a.$2, p.animStyle == a.$1, () {
                        setState(() => p.animStyle = a.$1);
                        _schedSave();
                      }, pal))
                  .toList(),
            ),
            const SizedBox(height: 14),
            _slider('Kecepatan animasi', '${(p.animSpeed * 100).round()}%', p.animSpeed * 100, 30, 200, (v) {
              setState(() => p.animSpeed = v / 100.0);
              _schedSave();
            }, pal),
          ],
        );

      case 'kaca':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Jenis kaca', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [('es', 'Es'), ('bening', 'Bening'), ('asap', 'Asap'), ('neon', 'Neon')]
                  .map((g) => _pillBtn(g.$2, p.glassType == g.$1, () {
                        setState(() => p.glassType = g.$1);
                        _schedSave();
                      }, pal))
                  .toList(),
            ),
            const SizedBox(height: 14),
            _slider('Embun', '${p.frost.round()}%', p.frost, 0, 100, (v) {
              setState(() => p.frost = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Gelap', '${p.darkness.round()}%', p.darkness, 0, 100, (v) {
              setState(() => p.darkness = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Kilap', '${p.gloss.round()}%', p.gloss, 0, 100, (v) {
              setState(() => p.gloss = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Warna sampul', '${p.coverTint.round()}%', p.coverTint, 0, 100, (v) {
              setState(() => p.coverTint = v.roundToDouble());
              _schedSave();
            }, pal),
            Text('Bentuk', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 8),
            _slider('Tebal tepi', '${p.borderWidth.round()} px', p.borderWidth, 0, 24, (v) {
              setState(() => p.borderWidth = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Sudut', '${p.cornerRadius.round()} px', p.cornerRadius, 0, 72, (v) {
              setState(() => p.cornerRadius = v.roundToDouble());
              _schedSave();
            }, pal),
            Text('Lens', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 8),
            _slider('Lensa', '${p.lensMm.round()} mm', p.lensMm, 24, 85, (v) {
              setState(() => p.lensMm = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Buram latar', '${p.bgBlur.round()}%', p.bgBlur, 0, 100, (v) {
              setState(() => p.bgBlur = v.roundToDouble());
              _schedSave();
            }, pal),
            ResoniaButton(
              pill: true,
              minHeight: 40,
              onPressed: () {
                setState(() {
                  p.glassType = 'es';
                  p.frost = 83;
                  p.darkness = 25;
                  p.gloss = 50;
                  p.coverTint = 13;
                  p.borderWidth = 12;
                  p.cornerRadius = 51;
                  p.lensMm = 50;
                });
                _schedSave();
              },
              child: const Text('Pakai kaca awal'),
            ),
          ],
        );

      case 'cahaya':
        const swatches = ['#FF8A1D', '#FFAA4D', '#FFF2DB', '#CFE0FF', '#FFD2DB', '#EAD4FF', '#C2F0E2'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GestureDetector(
                  onPanDown: (d) => _updateLightPad(d.localPosition, p),
                  onPanUpdate: (d) => _updateLightPad(d.localPosition, p),
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      color: pal.surface2,
                      shape: BoxShape.circle,
                      border: Border.all(color: pal.line),
                    ),
                    child: CustomPaint(
                      painter: _LightPadPainter(p.lightX, p.lightY, pal.accent),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Geser titik untuk memindah cahaya. Potong latar akan menyesuaikannya.',
                        style: TextStyle(fontSize: 13, color: pal.muted, height: 1.35),
                      ),
                      const SizedBox(height: 8),
                      ResoniaButton(
                        pill: true,
                        minHeight: 36,
                        onPressed: () {
                          setState(() {
                            p.lightX = 0.78;
                            p.lightY = 0.25;
                            p.lightSpread = 60;
                            p.shadowDark = 50;
                            p.highlight = 20;
                            p.glowEdge = 33;
                            p.floorReflect = 50;
                            p.lightColor = 'auto';
                          });
                          _schedSave();
                        },
                        child: const Text('Pakai cahaya awal'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _slider('Luas cahaya', '${p.lightSpread.round()}%', p.lightSpread, 0, 100, (v) {
              setState(() => p.lightSpread = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Gelap bayangan', '${p.shadowDark.round()}%', p.shadowDark, 0, 100, (v) {
              setState(() => p.shadowDark = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Sorot', '${p.highlight.round()}%', p.highlight, 0, 100, (v) {
              setState(() => p.highlight = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Tepi bercahaya', '${p.glowEdge.round()}%', p.glowEdge, 0, 100, (v) {
              setState(() => p.glowEdge = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Pantulan di dasar', '${p.floorReflect.round()}%', p.floorReflect, 0, 100, (v) {
              setState(() => p.floorReflect = v.roundToDouble());
              _schedSave();
            }, pal),
            Text('Warna cahaya', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _pillBtn('Otomatis', p.lightColor == 'auto', () {
                  setState(() => p.lightColor = 'auto');
                  _schedSave();
                }, pal),
                for (final hex in swatches)
                  GestureDetector(
                    onTap: () {
                      setState(() => p.lightColor = hex);
                      _schedSave();
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: p.lightColor == hex ? pal.accent : Colors.white24,
                          width: p.lightColor == hex ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('Warna bayangan', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [('tinta', 'Tinta'), ('kuning', 'Kuning'), ('senja', 'Senja'), ('sampul', 'Sampul')]
                  .map((s) => _pillBtn(s.$2, p.shadowTone == s.$1, () {
                        setState(() => p.shadowTone = s.$1);
                        _schedSave();
                      }, pal))
                  .toList(),
            ),
          ],
        );

      case 'film':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Warna', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [
                ('alami', 'Alami'),
                ('jam_emas', 'Jam emas'),
                ('jam_biru', 'Jam biru'),
                ('cerah', 'Cerah'),
                ('pudar', 'Pudar'),
                ('bw', 'Hitam putih'),
              ]
                  .map((g) => _pillBtn(g.$2, p.filmGrade == g.$1, () {
                        setState(() => p.filmGrade = g.$1);
                        _schedSave();
                      }, pal))
                  .toList(),
            ),
            const SizedBox(height: 14),
            _slider('Pendar', '${p.bloom.round()}%', p.bloom, 0, 100, (v) {
              setState(() => p.bloom = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Kilau', '${p.shine.round()}%', p.shine, 0, 100, (v) {
              setState(() => p.shine = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Suar lensa', '${p.flare.round()}%', p.flare, 0, 100, (v) {
              setState(() => p.flare = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Butiran', '${p.grain.round()}%', p.grain, 0, 100, (v) {
              setState(() => p.grain = v.roundToDouble());
              _schedSave();
            }, pal),
            _slider('Tepi gelap', '${p.vignette.round()}%', p.vignette, 0, 100, (v) {
              setState(() => p.vignette = v.roundToDouble());
              _schedSave();
            }, pal),
          ],
        );

      case 'teks':
        final selTxt = _selectedText;
        const txtColors = ['#FFFFFF', '#FFE082', '#38E8FF', '#FF7EB3', '#B8FF9E', '#141418'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Teks Bebas di Poster', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.ink)),
                      Text(
                        'Tambah teks tanpa mengubah lagu kartu. Geser dengan magnet rapi!',
                        style: TextStyle(fontSize: 12, color: pal.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ResoniaButton(
                  primary: true,
                  pill: true,
                  minHeight: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onPressed: _openAddTextDialog,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.add_rounded, size: 18), SizedBox(width: 4), Text('Tambah Teks')],
                  ),
                ),
              ],
            ),
            if (selTxt != null) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _freeTextCtrl,
                style: TextStyle(color: pal.ink),
                decoration: const InputDecoration(labelText: 'Isi teks terpilih', border: OutlineInputBorder(), isDense: true),
                onChanged: (v) {
                  setState(() => selTxt.text = v);
                  _schedSave();
                },
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in const [('clean', 'Bersih'), ('pill', 'Kapsul'), ('outline', 'Outline'), ('neon', 'Neon'), ('bold', 'Tebal')])
                    _pillBtn(g.$2, selTxt.style == g.$1, () {
                      setState(() => selTxt.style = g.$1);
                      _schedSave();
                    }, pal),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final hex in txtColors)
                    GestureDetector(
                      onTap: () {
                        setState(() => selTxt.colorHex = hex);
                        _schedSave();
                      },
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selTxt.colorHex == hex ? pal.accent : Colors.white24,
                            width: selTxt.colorHex == hex ? 2.5 : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _slider('Ukuran teks', '${(selTxt.scale * 100).round()}%', selTxt.scale * 100, 50, 250, (v) {
                setState(() => selTxt.scale = v / 100.0);
                _schedSave();
              }, pal),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      minHeight: 38,
                      onPressed: () {
                        setState(() => selTxt.x = 0.5);
                        _schedSave();
                      },
                      child: const Text('Pusatkan Tengah'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      minHeight: 38,
                      onPressed: () {
                        setState(() {
                          p.texts.removeWhere((x) => x.id == selTxt.id);
                          _selectedTextId = null;
                        });
                        _schedSave();
                      },
                      child: Text('Hapus Teks', style: TextStyle(color: pal.signal)),
                    ),
                  ),
                ],
              ),
            ] else if (p.texts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: p.texts
                    .map(
                      (t) => GestureDetector(
                        onTap: () => setState(() {
                          _selectedTextId = t.id;
                          _freeTextCtrl.text = t.text;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: pal.surface2,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: pal.line),
                          ),
                          child: Text(t.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontSize: 13, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
            const Divider(height: 22),
            TextField(
              controller: _wmCtrl,
              style: TextStyle(color: pal.ink),
              decoration: const InputDecoration(labelText: 'Watermark bawah (kosongkan untuk sembunyikan)', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) {
                setState(() => p.watermark = v);
                _schedSave();
              },
            ),
          ],
        );

      case 'stiker':
        final selSt = _selectedSticker;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Template Tata Letak Stiker', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final lay in const [
                  ('top_corners', 'Pojok Atas'),
                  ('bottom_clean', 'Bawah Rapi'),
                  ('top_bottom', 'Atas & Bawah'),
                  ('diagonal', 'Diagonal'),
                  ('center_row', 'Baris Tengah'),
                ])
                  GestureDetector(
                    onTap: () => _applyStickerLayoutPreset(lay.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: pal.surface,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: pal.accent.withOpacity(0.55)),
                      ),
                      child: Text(lay.$2, style: TextStyle(color: pal.ink, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('Platform Medsos', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in const [
                  ('medsos', 'Platform Bar', 'Dengar di'),
                  ('sp', 'Spotify', 'Spotify'),
                  ('ytm', 'YT Music', 'YouTube Music'),
                  ('apple', 'Apple Music', 'Apple Music'),
                  ('tiktok', 'TikTok', 'TikTok'),
                  ('ig', 'Instagram', 'Instagram'),
                  ('sc', 'SoundCloud', 'SoundCloud'),
                ])
                  GestureDetector(
                    onTap: () => _addSticker(s.$1, s.$3),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: pal.surface2,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: pal.line),
                      ),
                      child: Text(s.$2, style: TextStyle(color: pal.ink, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('Stiker Musik & Gaya', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.ink)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in const [
                  ('vinyl', '◉ Vinyl', 'Vinyl Mix'),
                  ('wave', 'ılılı Gelombang', 'Now Playing'),
                  ('note', '♪ Nada', 'Musik'),
                  ('heart', '♥ Favorit', 'Favoritku'),
                  ('star', '✦ Estetik', 'Vibes'),
                  ('live', '● Live', 'Live Session'),
                  ('fire', '🔥 Trending', 'Trending'),
                  ('crown', '👑 Top Track', 'Top Hit'),
                  ('headphones', '🎧 Audio', 'Headphones'),
                  ('tape', '📼 Kaset', 'Retro Mix'),
                  ('text', 'Aa Teks', 'Resonia'),
                ])
                  GestureDetector(
                    onTap: () => _addSticker(s.$1, s.$3),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: pal.surface2,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: pal.line),
                      ),
                      child: Text(s.$2, style: TextStyle(color: pal.ink, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
            if (selSt != null) ...[
              const SizedBox(height: 14),
              Text('Edit stiker terpilih', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.ink)),
              const SizedBox(height: 8),
              TextField(
                controller: _stickerCtrl,
                style: TextStyle(color: pal.ink),
                decoration: const InputDecoration(labelText: 'Teks stiker', border: OutlineInputBorder(), isDense: true),
                onChanged: (v) {
                  setState(() => selSt.label = v);
                  _schedSave();
                },
              ),
              const SizedBox(height: 10),
              _slider('Ukuran stiker', '${(selSt.scale * 100).round()}%', selSt.scale * 100, 50, 220, (v) {
                setState(() => selSt.scale = v / 100.0);
                _schedSave();
              }, pal),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      minHeight: 38,
                      onPressed: () {
                        setState(() => selSt.x = 0.5);
                        _schedSave();
                      },
                      child: const Text('Pusatkan Tengah'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      minHeight: 38,
                      onPressed: () {
                        setState(() {
                          p.stickers.removeWhere((x) => x.id == selSt.id);
                          _selectedStickerId = null;
                        });
                        _schedSave();
                      },
                      child: Text('Hapus stiker', style: TextStyle(color: pal.signal)),
                    ),
                  ),
                ],
              ),
            ] else if (p.stickers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Stiker aktif: ${p.stickers.length} (geser bebas di kanvas dengan magnet)', style: TextStyle(fontSize: 12.5, color: pal.muted)),
            ],
          ],
        );

      case 'lagu':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Cari lagu YouTube (bisa pilih banyak sekaligus) untuk mengisi kartu poster. Musik ekspor diatur terpisah di tab Musik.',
              style: TextStyle(fontSize: 12, color: pal.muted, height: 1.3),
            ),
            const SizedBox(height: 8),
            // Multi-select YouTube Search (metadata + cover only)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ytCtrl,
                    style: TextStyle(color: pal.ink, fontSize: 14),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchYouTube(),
                    decoration: const InputDecoration(
                      hintText: 'Cari judul lagu / artis di YouTube…',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ResoniaButton(
                  primary: true,
                  minHeight: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onPressed: _ytLoading ? null : _searchYouTube,
                  child: _ytLoading
                      ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: pal.accentInk))
                      : const Text('Cari YT', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
            if (_ytStatus.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_ytStatus, style: TextStyle(fontSize: 12.5, color: pal.muted)),
              ),
            if (_ytResults.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ResoniaButton(
                    minHeight: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    onPressed: () {
                      setState(() {
                        _ytSelected
                          ..clear()
                          ..addAll(_ytResults.take(p.cards.length));
                      });
                    },
                    child: Text('Pilih ${math.min(_ytResults.length, p.cards.length)} Teratas', style: const TextStyle(fontSize: 12)),
                  ),
                  if (_ytSelected.isNotEmpty)
                    ResoniaButton(
                      minHeight: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      onPressed: () => setState(() => _ytSelected.clear()),
                      child: const Text('Bersihkan', style: TextStyle(fontSize: 12)),
                    ),
                  if (_ytSelected.isNotEmpty)
                    ResoniaButton(
                      primary: true,
                      minHeight: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      onPressed: () => _applySelectedYouTubeTracks(List.of(_ytSelected)),
                      child: Text('Terapkan (${_ytSelected.length}) ke Kartu', style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              for (final yt in _ytResults.take(10))
                Builder(
                  builder: (_) {
                    final selIdx = _ytSelected.indexWhere((x) => x.videoId == yt.videoId);
                    final isSel = selIdx >= 0;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 15,
                        backgroundColor: isSel ? pal.accent : pal.surface2,
                        child: isSel
                            ? Text('${selIdx + 1}', style: TextStyle(color: pal.accentInk, fontSize: 12, fontWeight: FontWeight.w800))
                            : Icon(Icons.add_rounded, size: 17, color: pal.ink),
                      ),
                      title: Text(yt.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                      subtitle: Text('${yt.artist}${yt.durationText.isNotEmpty ? ' · ${yt.durationText}' : ''}', style: TextStyle(color: pal.muted, fontSize: 12)),
                      trailing: Text(
                        isSel ? 'Dipilih' : 'Pilih',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: isSel ? pal.accent : pal.muted),
                      ),
                      onTap: () => _toggleYtSelection(yt),
                    );
                  },
                ),
            ],
            const Divider(height: 22),
            Row(
              children: [
                Expanded(
                  child: ResoniaButton(
                    pill: true,
                    minHeight: 40,
                    onPressed: () => _pickPhotoWithMode(isBg: false, removeBg: false),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [Icon(Icons.image_outlined, size: 18), SizedBox(width: 6), Text('Cover Utama')],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ResoniaButton(
                    pill: true,
                    minHeight: 40,
                    onPressed: () => setState(() => _activeTab = 'musik'),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [Icon(Icons.library_music_rounded, size: 18), SizedBox(width: 6), Text('Atur Musik Ekspor')],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              value: p.showControls,
              contentPadding: EdgeInsets.zero,
              activeColor: pal.accentInk,
              activeTrackColor: pal.accent,
              title: Text('Tampilkan tombol pemutar di kartu', style: TextStyle(color: pal.ink, fontSize: 14, fontWeight: FontWeight.w700)),
              onChanged: (v) {
                setState(() => p.showControls = v);
                _schedSave();
              },
            ),
            _slider('Ukuran teks di dalam kartu', '${(p.textScale * 100).round()}%', p.textScale, 0.75, 1.35, (v) {
              setState(() => p.textScale = v);
              _schedSave();
            }, pal),
            const SizedBox(height: 4),
            Text('Kartu di poster (${p.cards.length}) — ketuk untuk edit satuan:', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.ink)),
            for (int i = 0; i < p.cards.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: pal.surface2,
                  child: Text('${i + 1}', style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800, fontSize: 12)),
                ),
                title: Text(p.cards[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                subtitle: Text(p.cards[i].artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.muted, fontSize: 12)),
                trailing: Icon(Icons.edit_outlined, size: 18, color: pal.muted),
                onTap: () => _openCardEditorDialog(i),
              ),
          ],
        );

      case 'musik':
      default:
        final src = p.src;
        final cutS = src != null ? (p.musicCutS ?? 0.0).clamp(0.0, math.max<double>(0.0, src.duration - 0.5)).toDouble() : 0.0;
        final cutE = src != null ? (p.musicCutE ?? src.duration).clamp(cutS + 0.5, src.duration).toDouble() : 0.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Musik ini khusus untuk pratinjau & suara ekspor Video MP4 (terpisah dari daftar kartu lagu).',
              style: TextStyle(fontSize: 12, color: pal.muted, height: 1.3),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ResoniaButton(
                    pill: true,
                    minHeight: 42,
                    onPressed: () => _pickMusicForExport('audio'),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [Icon(Icons.audiotrack_rounded, size: 18), SizedBox(width: 6), Text('Pilih Audio')],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ResoniaButton(
                    pill: true,
                    primary: src == null,
                    minHeight: 42,
                    onPressed: () => _pickMusicForExport('video'),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [Icon(Icons.movie_outlined, size: 18), SizedBox(width: 6), Text('Ekstrak dari Video')],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (src == null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: pal.line),
                ),
                child: Text(
                  'Belum ada musik ekspor. Saat "Ekstrak dari Video", kamu bisa mendengarkan pratinjau video dulu sebelum memilih.',
                  style: TextStyle(fontSize: 13, color: pal.muted, height: 1.35),
                ),
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: pal.line),
                ),
                child: Row(
                  children: [
                    Icon(Icons.library_music_rounded, color: pal.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(src.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: pal.ink)),
                          Text(
                            'Terpilih: ${fmtS(cutE - cutS)} (dari ${fmtS(src.duration)})${_musicDirty ? ' · Belum diterapkan' : ' · Siap ekspor'}',
                            style: TextStyle(fontSize: 12, color: _musicDirty ? pal.accent : pal.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _togglePlay,
                      icon: ResoniaIcon(_playing ? ResoniaIconType.pause : ResoniaIconType.play, size: 20, color: pal.ink),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _slider(
                'Mulai musik',
                fmtS(cutS),
                cutS,
                0.0,
                math.max(0.5, src.duration - 0.5),
                (v) {
                  setState(() {
                    p.musicCutS = v;
                    if ((p.musicCutE ?? src.duration) <= v + 0.5) {
                      p.musicCutE = math.min(src.duration, v + 0.5);
                    }
                    _musicDirty = true;
                  });
                },
                pal,
              ),
              _slider(
                'Selesai musik',
                fmtS(cutE),
                cutE,
                math.min(src.duration, cutS + 0.5),
                math.max(0.5, src.duration),
                (v) {
                  setState(() {
                    p.musicCutE = v;
                    _musicDirty = true;
                  });
                },
                pal,
              ),
              _slider('Volume musik', '${(p.musicVol * 100).round()}%', p.musicVol * 100, 0, 150, (v) {
                setState(() {
                  p.musicVol = v / 100.0;
                  _musicDirty = true;
                });
              }, pal),
              _slider('Fade in awal', '${p.musicFadeIn.toStringAsFixed(1)} dtk', p.musicFadeIn, 0, 5.0, (v) {
                setState(() {
                  p.musicFadeIn = (v * 10).round() / 10.0;
                  _musicDirty = true;
                });
              }, pal),
              _slider('Fade out akhir', '${p.musicFadeOut.toStringAsFixed(1)} dtk', p.musicFadeOut, 0, 5.0, (v) {
                setState(() {
                  p.musicFadeOut = (v * 10).round() / 10.0;
                  _musicDirty = true;
                });
              }, pal),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      minHeight: 42,
                      onPressed: _applyingMusic ? null : () => _applyPosterMusicEditsIfNeeded(showToast: true),
                      child: _applyingMusic
                          ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: pal.accentInk))
                          : const Text('Terapkan Durasi & Fade'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ResoniaButton(
                    minHeight: 42,
                    onPressed: () async {
                      await _pa.stop();
                      await AppStore.tryDeleteFile(p.src?.wavPath);
                      await AppStore.tryDeleteFile(p.out?.wavPath);
                      setState(() {
                        p.src = null;
                        p.out = null;
                        _musicDirty = false;
                      });
                      _schedSave();
                    },
                    child: Text('Hapus', style: TextStyle(color: pal.signal)),
                  ),
                ],
              ),
            ],
          ],
        );
    }
  }

  void _updateLightPad(Offset localPos, PosterItem p) {
    const r = 56.0;
    final dx = ((localPos.dx - r) / r).clamp(-1.0, 1.0);
    final dy = ((localPos.dy - r) / r).clamp(-1.0, 1.0);
    setState(() {
      p.lightX = (0.5 + dx * 0.48).clamp(0.02, 0.98);
      p.lightY = (0.5 + dy * 0.48).clamp(0.02, 0.98);
    });
    _schedSave();
  }
}

class _LightPadPainter extends CustomPainter {
  final double lx;
  final double ly;
  final Color accent;

  _LightPadPainter(this.lx, this.ly, this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final lineP = Paint()
      ..color = Colors.white.withOpacity(0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(c, size.width * 0.34, lineP);
    canvas.drawCircle(c, size.width * 0.17, lineP);

    final pt = Offset(lx * size.width, ly * size.height);
    canvas.drawLine(
      c,
      pt,
      Paint()
        ..color = Colors.white.withOpacity(0.45)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pt, 9, Paint()..color = const Color(0xFFFF9838));
    canvas.drawCircle(
      pt,
      10,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _LightPadPainter oldDelegate) => oldDelegate.lx != lx || oldDelegate.ly != ly;
}
