import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';

/// Opens Resonia's full-screen MediaStore gallery (video, photo/cover, live photo, or audio),
/// displaying real visual thumbnails for videos & photos plus search and "Folder Lain...".
/// When [previewVideoBeforeConfirm] is true and [kind] == 'video', displays a live
/// aspect-preserved audio+video preview modal with start/end duration trim before confirming.
Future<({String path, String name, double? trimStart, double? trimEnd})?> pickMediaWithGallery(
  BuildContext context,
  AppState state, {
  required String kind, // 'audio' | 'video' | 'image' | 'live'
  bool allowVideoInAudio = false,
  bool previewVideoBeforeConfirm = false,
}) async {
  final items = await NativeBridge.listMedia(kind);

  while (context.mounted) {
    ({String path, String name})? stagedRes;
    if (items == null) {
      stagedRes = await _openFallbackPicker(kind, allowVideoInAudio);
    } else {
      if (!context.mounted) return null;
      final picked = await Navigator.of(context, rootNavigator: true).push<dynamic>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => _FullMediaGalleryPage(kind: kind, items: items),
        ),
      );
      if (picked == 'browse') {
        stagedRes = await _openFallbackPicker(kind, allowVideoInAudio);
      } else if (picked is NativeMediaItem) {
        state.setMiniPop(true, 'Membuka ${picked.name}…', 0.4);
        try {
          final staged = await NativeBridge.stageMedia(picked.uri);
          if (staged != null && staged['path'] != null) {
            stagedRes = (
              path: staged['path'] as String,
              name: (staged['name'] as String?) ?? picked.name,
            );
          } else {
            state.showToast('Gagal membaca file dari galeri.', err: true);
          }
        } finally {
          state.setMiniPop(false);
        }
      }
    }

    if (stagedRes == null || !context.mounted) return null;

    // Enforce strict file type matching when picking Foto Live or Video
    if (kind == 'live') {
      final prep = await NativeBridge.prepareLivePhoto(stagedRes.path);
      if (prep == null || prep['ok'] != true) {
        state.showToast(
          (prep?['reason'] as String?) ?? 'File ini bukan Foto Live (pilih GIF, WebP gerak, atau Motion Photo).',
          err: true,
        );
        if (items == null) return null;
        continue;
      }
    } else if (kind == 'video') {
      final meta = await NativeBridge.getVideoMetadata(stagedRes.path);
      if (meta == null) {
        state.showToast('Pilih file Video MP4/MOV/MKV yang valid.', err: true);
        if (items == null) return null;
        continue;
      }
    }

    if (!previewVideoBeforeConfirm || kind != 'video') {
      return (path: stagedRes.path, name: stagedRes.name, trimStart: null, trimEnd: null);
    }

    final action = await showDialog<({bool useVideo, double? start, double? end})>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.84),
      builder: (_) => _VideoPreviewConfirmDialog(
        filePath: stagedRes!.path,
        fileName: stagedRes.name,
      ),
    );
    if (action == null) {
      return null;
    }
    if (action.useVideo) {
      return (
        path: stagedRes.path,
        name: stagedRes.name,
        trimStart: action.start,
        trimEnd: action.end,
      );
    }
    // action.useVideo == false -> user tapped "Pilih Lain", loop re-opens gallery
    if (items == null) return null;
  }
  return null;
}

Future<({String path, String name})?> _openFallbackPicker(String kind, bool allowVideo) async {
  final res = await NativeBridge.pickSystemFile(kind: kind, allowVideo: allowVideo);
  if (res == null || res['path'] == null) return null;
  return (path: res['path'] as String, name: (res['name'] as String?) ?? 'media');
}

class _FullMediaGalleryPage extends StatefulWidget {
  final String kind;
  final List<NativeMediaItem> items;
  const _FullMediaGalleryPage({required this.kind, required this.items});

  @override
  State<_FullMediaGalleryPage> createState() => _FullMediaGalleryPageState();
}

class _FullMediaGalleryPageState extends State<_FullMediaGalleryPage> {
  String _query = '';
  String _folder = 'Semua';

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final isGrid = widget.kind == 'video' || widget.kind == 'image' || widget.kind == 'live';
    final folders = <String>{'Semua', ...widget.items.map((e) => e.folder)}.take(20).toList();
    final q = _query.trim().toLowerCase();
    final filtered = widget.items
        .where((it) =>
            (_folder == 'Semua' || it.folder == _folder) &&
            (q.isEmpty || it.name.toLowerCase().contains(q) || it.folder.toLowerCase().contains(q)))
        .take(240)
        .toList();

    final title = switch (widget.kind) {
      'video' => 'Pilih Video',
      'image' => 'Pilih Foto / Cover',
      'live' => 'Pilih Foto Live',
      _ => 'Pilih Lagu & Audio',
    };

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          children: [
            // Full-screen Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  InkWell(
                    onTap: () => Navigator.pop(context, null),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.line),
                      ),
                      child: Center(child: ResoniaIcon(ResoniaIconType.back, size: 22, color: p.ink)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink),
                        ),
                        Text(
                          '${filtered.length} item tersedia',
                          style: TextStyle(fontSize: 12.5, color: p.muted),
                        ),
                      ],
                    ),
                  ),
                  ResoniaButton(
                    minHeight: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onPressed: () => Navigator.pop(context, 'browse'),
                    child: const Text('Folder Lain…', style: TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),

            // Search bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(color: p.ink, fontSize: 14.5),
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded, color: p.muted, size: 20),
                  hintText: 'Cari nama file atau folder…',
                  hintStyle: TextStyle(color: p.muted),
                  filled: true,
                  fillColor: p.surface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.line),
                  ),
                ),
              ),
            ),

            if (folders.length > 2)
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
                  itemCount: folders.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final f = folders[i];
                    final sel = _folder == f;
                    return GestureDetector(
                      onTap: () => setState(() => _folder = f),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: sel ? p.accent : p.surface,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: sel ? p.accent : p.line),
                        ),
                        child: Text(
                          f,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: sel ? p.accentInk : p.ink,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),

            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.kind == 'live'
                              ? 'Tidak ada Foto Live (GIF gerak / WebP gerak / Motion Photo) ditemukan di galeri. Ketuk Folder Lain… untuk memilih manual.'
                              : 'Tidak ada file ditemukan.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.muted, fontSize: 14.5),
                        ),
                      ),
                    )
                  : isGrid
                      ? GridView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                            childAspectRatio: 0.78,
                          ),
                          itemCount: filtered.length,
                          itemBuilder: (_, i) => _MediaThumbTile(
                            item: filtered[i],
                            onTap: () => Navigator.pop(context, filtered[i]),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final it = filtered[i];
                            final durTxt = it.durationMs > 0
                                ? fmtS(it.durationMs / 1000.0)
                                : (it.size > 0 ? '${decComma(it.size / 1048576, 1)} MB' : '');
                            return InkWell(
                              onTap: () => Navigator.pop(context, it),
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: p.line),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: p.accent,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: ResoniaIcon(ResoniaIconType.note, size: 20, color: p.accentInk),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            it.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                                          ),
                                          Text(
                                            '${it.folder}${durTxt.isNotEmpty ? ' · $durTxt' : ''}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 12.5, color: p.muted),
                                          ),
                                        ],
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
    );
  }
}

class _MediaThumbTile extends StatefulWidget {
  final NativeMediaItem item;
  final VoidCallback onTap;

  const _MediaThumbTile({required this.item, required this.onTap});

  @override
  State<_MediaThumbTile> createState() => _MediaThumbTileState();
}

class _MediaThumbTileState extends State<_MediaThumbTile> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _loadThumb();
  }

  @override
  void didUpdateWidget(covariant _MediaThumbTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.uri != widget.item.uri) {
      _bytes = null;
      _loadThumb();
    }
  }

  Future<void> _loadThumb() async {
    final uri = widget.item.uri;
    final b = await NativeBridge.getMediaThumbnail(uri, size: 240);
    if (!mounted || widget.item.uri != uri) return;
    if (b != null) setState(() => _bytes = b);
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final it = widget.item;
    final durTxt = it.durationMs > 0 ? fmtS(it.durationMs / 1000.0) : '';

    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_bytes != null)
              Image.memory(_bytes!, fit: BoxFit.cover, gaplessPlayback: true)
            else
              Container(
                color: p.surface2,
                child: Center(
                  child: ResoniaIcon(
                    it.isVideo ? ResoniaIconType.film : ResoniaIconType.img,
                    size: 28,
                    color: p.muted,
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 16, 6, 5),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC000000)],
                  ),
                ),
                child: Text(
                  it.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            if (it.isVideo && durTxt.isNotEmpty)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.72),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    durTxt,
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VideoPreviewConfirmDialog extends StatefulWidget {
  final String filePath;
  final String fileName;

  const _VideoPreviewConfirmDialog({required this.filePath, required this.fileName});

  @override
  State<_VideoPreviewConfirmDialog> createState() => _VideoPreviewConfirmDialogState();
}

class _VideoPreviewConfirmDialogState extends State<_VideoPreviewConfirmDialog> {
  VideoPlayerController? _ctrl;
  bool _ready = false;
  bool _failed = false;
  double _posSec = 0.0;
  double _durSec = 1.0;
  double _trimStart = 0.0;
  double _trimEnd = 1.0;
  double _nativeAr = 0.0;
  bool _seekingRange = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      final meta = await NativeBridge.getVideoMetadata(widget.filePath);
      if (meta != null) {
        final mw = (meta['width'] as num?)?.toDouble() ?? 0.0;
        final mh = (meta['height'] as num?)?.toDouble() ?? 0.0;
        if (mw > 0 && mh > 0) _nativeAr = mw / mh;
      }
      final c = VideoPlayerController.file(File(widget.filePath));
      _ctrl = c;
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(1.0);
      final d = (c.value.duration.inMilliseconds / 1000.0).clamp(0.2, 86400.0);
      _durSec = d;
      _trimStart = 0.0;
      _trimEnd = d;
      c.addListener(() {
        if (!mounted || _ctrl == null) return;
        final v = _ctrl!.value;
        final pos = v.position.inMilliseconds / 1000.0;
        if (v.isPlaying && !_seekingRange && pos >= _trimEnd - 0.06) {
          c.seekTo(Duration(milliseconds: (_trimStart * 1000).round()));
        }
        setState(() {
          _posSec = pos;
          _durSec = (v.duration.inMilliseconds / 1000.0).clamp(0.2, 86400.0);
        });
      });
      await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _ctrl?.pause();
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final playing = _ctrl?.value.isPlaying ?? false;
    final ctrlAr = (_ctrl != null && _ctrl!.value.size.width > 0 && _ctrl!.value.size.height > 0)
        ? (_ctrl!.value.size.width / _ctrl!.value.size.height)
        : 0.0;
    final aspectRatio = _nativeAr > 0 ? _nativeAr : (ctrlAr > 0 ? ctrlAr : 16 / 9);
    final maxPreviewH = MediaQuery.of(context).size.height * 0.34;
    final trimmedLen = (_trimEnd - _trimStart).clamp(0.0, _durSec);

    return Dialog(
      backgroundColor: p.surface,
      insetPadding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: p.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pratinjau & Pilih Durasi',
                          style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: p.ink),
                        ),
                        Text(
                          widget.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: p.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, null),
                    icon: Icon(Icons.close_rounded, size: 22, color: p.muted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                height: maxPreviewH.clamp(160.0, 260.0),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: _failed
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            'Pratinjau video tidak didukung, tetapi audio tetap bisa dicoba ekstrak.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ),
                      )
                    : !_ready || _ctrl == null
                        ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                        : Center(
                            child: AspectRatio(
                              aspectRatio: aspectRatio,
                              child: GestureDetector(
                                onTap: () {
                                  if (playing) {
                                    _ctrl!.pause();
                                  } else {
                                    if (_posSec < _trimStart || _posSec >= _trimEnd) {
                                      _ctrl!.seekTo(Duration(milliseconds: (_trimStart * 1000).round()));
                                    }
                                    _ctrl!.play();
                                  }
                                },
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    VideoPlayer(_ctrl!),
                                    if (!playing)
                                      Container(
                                        color: Colors.black.withOpacity(0.32),
                                        child: Center(
                                          child: Container(
                                            width: 52,
                                            height: 52,
                                            decoration: BoxDecoration(
                                              color: Colors.black.withOpacity(0.65),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Center(
                                              child: ResoniaIcon(ResoniaIconType.play, size: 22, color: Colors.white),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
              ),
              if (_ready && _ctrl != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton(
                      onPressed: () {
                        if (playing) {
                          _ctrl!.pause();
                        } else {
                          if (_posSec < _trimStart || _posSec >= _trimEnd) {
                            _ctrl!.seekTo(Duration(milliseconds: (_trimStart * 1000).round()));
                          }
                          _ctrl!.play();
                        }
                      },
                      icon: ResoniaIcon(
                        playing ? ResoniaIconType.pause : ResoniaIconType.play,
                        size: 20,
                        color: p.ink,
                      ),
                    ),
                    Text(fmtS(_posSec), style: TextStyle(fontSize: 12, color: p.muted, fontFeatures: const [FontFeature.tabularFigures()])),
                    Expanded(
                      child: Slider(
                        value: _posSec.clamp(0.0, _durSec),
                        min: 0.0,
                        max: _durSec,
                        activeColor: p.accent,
                        onChanged: (v) {
                          _ctrl!.seekTo(Duration(milliseconds: (v * 1000).round()));
                        },
                      ),
                    ),
                    Text(fmtS(_durSec), style: TextStyle(fontSize: 12, color: p.muted, fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
                // Range selector bar for Start & End duration
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  decoration: BoxDecoration(
                    color: p.surface2,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Mulai: ${fmtS(_trimStart)}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.ink)),
                          Text('Diambil: ${fmtS(trimmedLen)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.accent)),
                          Text('Akhir: ${fmtS(_trimEnd)}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.ink)),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          activeTrackColor: p.accent,
                          inactiveTrackColor: p.line,
                          thumbColor: p.accent,
                          overlayColor: p.accent.withOpacity(0.18),
                        ),
                        child: RangeSlider(
                          values: RangeValues(
                            _trimStart.clamp(0.0, math.max(0.0, _durSec - 0.5)),
                            _trimEnd.clamp(math.min(_durSec, _trimStart + 0.5), _durSec),
                          ),
                          min: 0.0,
                          max: _durSec,
                          onChangeStart: (_) => _seekingRange = true,
                          onChanged: (rv) {
                            final prevStart = _trimStart;
                            double s = rv.start;
                            double e = rv.end;
                            if (e - s < 0.5) {
                              if ((s - prevStart).abs() > 0.01) {
                                s = (e - 0.5).clamp(0.0, _durSec);
                              } else {
                                e = (s + 0.5).clamp(0.0, _durSec);
                              }
                            }
                            setState(() {
                              _trimStart = s;
                              _trimEnd = e;
                            });
                            final targetSec = (s - prevStart).abs() > 0.02 ? s : math.max(s, e - 1.5);
                            _ctrl!.seekTo(Duration(milliseconds: (targetSec * 1000).round()));
                          },
                          onChangeEnd: (_) {
                            _seekingRange = false;
                            _ctrl!.seekTo(Duration(milliseconds: (_trimStart * 1000).round()));
                            _ctrl!.play();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ] else
                const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => Navigator.pop(context, (useVideo: false, start: null, end: null)),
                      child: const Text('Pilih Lain'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      onPressed: () {
                        final isFull = _trimStart <= 0.1 && (_durSec - _trimEnd).abs() <= 0.15;
                        Navigator.pop(
                          context,
                          (
                            useVideo: true,
                            start: isFull ? null : _trimStart,
                            end: isFull ? null : _trimEnd,
                          ),
                        );
                      },
                      child: const Text('Pakai Bagian Ini'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
