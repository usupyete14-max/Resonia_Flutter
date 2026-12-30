import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../core/app_state.dart';
import '../../core/native_bridge.dart';
import '../../core/project_store.dart';
import '../../core/theme.dart';
import '../../core/video_exporter.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';

class ExportResultPage extends StatefulWidget {
  final AppState state;
  final ExportResultData data;
  final int? exportJobId;

  const ExportResultPage({
    super.key,
    required this.state,
    required this.data,
    this.exportJobId,
  });

  @override
  State<ExportResultPage> createState() => _ExportResultPageState();
}

class _ExportResultPageState extends State<ExportResultPage> {
  late VideoPlayerController _vc;
  bool _ready = false;
  bool _seeking = false;
  double _seekVal = 0.0;
  bool _saved = false;
  bool _shared = false;
  bool _armedClose = false;
  bool _busy = false;
  bool _fileMissing = false;
  String _metaText = '';
  ui.Image? _thumbImg;

  bool get _isQueuedJob =>
      widget.exportJobId != null || widget.state.isExportQueueFile(widget.data.mp4Path);

  @override
  void initState() {
    super.initState();
    _metaText = widget.data.size > 0 ? '${decComma(widget.data.size / 1048576, 1)} MB' : '';
    _loadThumb();
    _fileMissing = !File(widget.data.mp4Path).existsSync();
    _vc = VideoPlayerController.file(File(widget.data.mp4Path))
      ..addListener(_onPlayerTick);
    if (!_fileMissing) {
      _initVideo();
    } else {
      _metaText = 'File video tidak ada di penyimpanan — silakan ekspor ulang.';
    }
  }

  Future<void> _initVideo() async {
    try {
      await _vc.initialize();
      await _vc.seekTo(Duration.zero);
      if (mounted) setState(() => _ready = true);
    } catch (_) {}
  }

  Future<void> _loadThumb() async {
    final raw = widget.data.previewThumbRgba;
    if (raw == null || widget.data.thumbW <= 0 || widget.data.thumbH <= 0) return;
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(raw, widget.data.thumbW, widget.data.thumbH, ui.PixelFormat.rgba8888, (img) {
      c.complete(img);
    });
    final img = await c.future;
    if (mounted) {
      setState(() => _thumbImg = img);
    } else {
      img.dispose();
    }
  }

  void _onPlayerTick() {
    if (!mounted) return;
    if (!_vc.value.isPlaying &&
        _vc.value.isInitialized &&
        _vc.value.duration > Duration.zero &&
        _vc.value.position >= _vc.value.duration) {
      _vc.seekTo(Duration.zero);
    }
    setState(() {});
  }

  @override
  void dispose() {
    _vc.removeListener(_onPlayerTick);
    try {
      _vc.dispose();
    } catch (_) {}
    _thumbImg?.dispose();
    super.dispose();
  }

  Future<void> _saveVideo() async {
    if (_busy || _saved) return;
    setState(() {
      _busy = true;
      _armedClose = false;
    });
    try {
      var mode = widget.state.settings.exportPathMode;
      if (mode == 'custom') {
        final st = await NativeBridge.getExportFolderState();
        if (st['valid'] != true) {
          final picked = await NativeBridge.pickExportFolder();
          if (picked?['picked'] != true) {
            throw Exception('Folder belum dipilih');
          }
        }
      }
      final res = await NativeBridge.saveFile(
        srcPath: widget.data.mp4Path,
        filename: widget.data.name,
        mime: 'video/mp4',
        targetDir: mode,
      );
      if (res['saved'] == true) {
        widget.state.markExportSaved(
          jobId: widget.exportJobId,
          mp4Path: widget.data.mp4Path,
          savedUri: res['uri'] as String?,
        );
        setState(() {
          _saved = true;
          _metaText = 'Tersimpan di ${res['path'] ?? 'perangkat'}';
        });
      } else {
        throw Exception('Gagal menyimpan ke penyimpanan');
      }
    } catch (e) {
      widget.state.showToast('Gagal menyimpan: $e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareVideo() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _armedClose = false;
    });
    try {
      final fb = widget.state.savedUriForExport(
        jobId: widget.exportJobId,
        mp4Path: widget.data.mp4Path,
      );
      await NativeBridge.shareFile(
        path: widget.data.mp4Path,
        mime: 'video/mp4',
        title: 'Bagikan video',
        fallbackUri: fb,
      );
      setState(() => _shared = true);
    } catch (e) {
      widget.state.showToast('Gagal membuka menu bagikan: $e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareToTikTok() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _armedClose = false;
    });
    try {
      final fb = widget.state.savedUriForExport(
        jobId: widget.exportJobId,
        mp4Path: widget.data.mp4Path,
      );
      final launchedDirect = await NativeBridge.shareToTikTok(
        path: widget.data.mp4Path,
        title: 'Bagikan ke TikTok',
        fallbackUri: fb,
      );
      widget.state.markExportSharedToTikTok(
        jobId: widget.exportJobId,
        mp4Path: widget.data.mp4Path,
      );
      setState(() => _shared = true);
      if (!launchedDirect) {
        widget.state.showToast('TikTok tidak terdeteksi—pilih aplikasi tujuan di menu bagikan.');
      }
    } catch (e) {
      widget.state.showToast('Gagal membagikan ke TikTok: $e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    if (_busy) return;
    if (!_isQueuedJob && !_saved && !_shared && !_armedClose) {
      setState(() => _armedClose = true);
      return;
    }
    if (_ready) {
      try {
        await _vc.pause().timeout(const Duration(milliseconds: 250));
      } catch (_) {}
    }
    if (!_isQueuedJob) {
      await AppStore.tryDeleteFile(widget.data.mp4Path);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final durSec = _ready ? _vc.value.duration.inMilliseconds / 1000.0 : 0.0;
    final curSec = _ready ? _vc.value.position.inMilliseconds / 1000.0 : 0.0;
    final sliderVal = _seeking ? _seekVal : (durSec > 0 ? (curSec / durSec).clamp(0.0, 1.0) : 0.0);
    final playing = _ready && _vc.value.isPlaying;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    'Ekspor selesai',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink),
                  ),
                ),
                const SizedBox(height: 12),

                // Video preview stage — NO ugly WebView grey circle play icon!
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: widget.data.landscape ? 16 / 9 : 9 / 16,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: p.line),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: GestureDetector(
                            onTap: () {
                              if (!_ready) return;
                              playing ? _vc.pause() : _vc.play();
                            },
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (_thumbImg != null)
                                  RawImage(image: _thumbImg, fit: BoxFit.contain),
                                if (_ready)
                                  VideoPlayer(_vc),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Playback bar
                Row(
                  children: [
                    IconButton(
                      onPressed: _ready ? () => (playing ? _vc.pause() : _vc.play()) : null,
                      icon: ResoniaIcon(playing ? ResoniaIconType.pause : ResoniaIconType.play, size: 22, color: p.ink),
                    ),
                    Expanded(
                      child: ResoniaSlider(
                        value: sliderVal,
                        min: 0,
                        max: 1,
                        onChanged: _ready
                            ? (v) => setState(() {
                                  _seeking = true;
                                  _seekVal = v;
                                })
                            : null,
                        onChangeEnd: _ready
                            ? (v) {
                                setState(() => _seeking = false);
                                _vc.seekTo(Duration(milliseconds: (v * durSec * 1000).round()));
                              }
                            : null,
                      ),
                    ),
                    Text(
                      fmtS(_seeking ? _seekVal * durSec : curSec),
                      style: TextStyle(fontSize: 14, color: p.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Info
                Text(
                  widget.data.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.ink),
                ),
                if (_metaText.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(_metaText, style: TextStyle(fontSize: 13, color: p.muted)),
                ],
                const SizedBox(height: 12),

                // Actions
                Row(
                  children: [
                    Expanded(
                      child: ResoniaButton(
                        minHeight: 52,
                        onPressed: (_busy || _saved) ? null : _saveVideo,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ResoniaIcon(ResoniaIconType.down, size: 20, color: p.ink),
                            const SizedBox(width: 8),
                            Text(_saved ? 'Tersimpan ✓' : (_busy ? 'Menyimpan…' : 'Simpan')),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ResoniaButton(
                        minHeight: 52,
                        onPressed: _busy ? null : _shareVideo,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ResoniaIcon(ResoniaIconType.share, size: 20, color: p.ink),
                            const SizedBox(width: 8),
                            const Text('Bagikan'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ResoniaButton(
                  primary: true,
                  minHeight: 48,
                  onPressed: _busy ? null : _shareToTikTok,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.music_note_rounded, size: 20),
                      SizedBox(width: 8),
                      Text('Bagikan ke TikTok', style: TextStyle(fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: _close,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    child: Text(
                      _armedClose ? 'BELUM DISIMPAN · KETUK LAGI UNTUK TUTUP' : 'TUTUP',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: p.muted,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
