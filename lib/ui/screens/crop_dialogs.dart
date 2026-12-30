import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/project_store.dart';
import '../../core/theme.dart';
import '../widgets/resonia_widgets.dart';

Future<String?> showCoverCropperDialog(BuildContext context, String imagePath) async {
  final bytes = await File(imagePath).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  if (!context.mounted) {
    img.dispose();
    return null;
  }
  final outPath = await showDialog<String>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.78),
    builder: (_) => _CoverCropDialog(image: img),
  );
  img.dispose();
  return outPath;
}

class _CoverCropDialog extends StatefulWidget {
  final ui.Image image;
  const _CoverCropDialog({required this.image});

  @override
  State<_CoverCropDialog> createState() => _CoverCropDialogState();
}

class _CoverCropDialogState extends State<_CoverCropDialog> {
  late double _bs;
  double _z = 1.0;
  double _x = 0.0;
  double _y = 0.0;

  @override
  void initState() {
    super.initState();
    final iw = widget.image.width.toDouble();
    final ih = widget.image.height.toDouble();
    _bs = math.max(640.0 / iw, 640.0 / ih);
    _x = (640.0 - iw * _bs) / 2;
    _y = (640.0 - ih * _bs) / 2;
  }

  void _clamp() {
    final w = widget.image.width * _bs * _z;
    final h = widget.image.height * _bs * _z;
    _x = _x.clamp(640.0 - w, 0.0);
    _y = _y.clamp(640.0 - h, 0.0);
  }

  Future<void> _apply() async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec, const Rect.fromLTWH(0, 0, 640, 640));
    c.drawRect(const Rect.fromLTWH(0, 0, 640, 640), Paint()..color = Colors.black);
    final iw = widget.image.width.toDouble();
    final ih = widget.image.height.toDouble();
    c.drawImageRect(
      widget.image,
      Rect.fromLTWH(0, 0, iw, ih),
      Rect.fromLTWH(_x, _y, iw * _bs * _z, ih * _bs * _z),
      Paint()..filterQuality = FilterQuality.high,
    );
    final pic = rec.endRecording();
    final outImg = await pic.toImage(640, 640);
    final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
    pic.dispose();
    outImg.dispose();
    if (bd == null) {
      if (mounted) Navigator.pop(context, null);
      return;
    }
    final dir = await AppStore.projectsDir();
    final file = File('${dir.path}/cov_${DateTime.now().microsecondsSinceEpoch}.png');
    await file.writeAsBytes(bd.buffer.asUint8List(), flush: true);
    if (mounted) Navigator.pop(context, file.path);
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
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
              Text('Atur cover', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.ink)),
              const SizedBox(height: 12),
              AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (_, box) {
                    final k = 640.0 / box.maxWidth;
                    return GestureDetector(
                      onPanUpdate: (d) {
                        setState(() {
                          _x += d.delta.dx * k;
                          _y += d.delta.dy * k;
                          _clamp();
                        });
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: CustomPaint(
                          painter: _CoverCropPainter(widget.image, _bs, _z, _x, _y),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              ResoniaSlider(
                value: _z,
                min: 1.0,
                max: 4.0,
                onChanged: (nz) {
                  setState(() {
                    final iw = widget.image.width.toDouble();
                    final ih = widget.image.height.toDouble();
                    final w0 = iw * _bs * _z;
                    final h0 = ih * _bs * _z;
                    final rx = (320.0 - _x) / w0;
                    final ry = (320.0 - _y) / h0;
                    _z = nz;
                    _x = 320.0 - rx * iw * _bs * _z;
                    _y = 320.0 - ry * ih * _bs * _z;
                    _clamp();
                  });
                },
              ),
              Text('Geser gambar dan atur zoom.', style: TextStyle(fontSize: 13, color: p.muted)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => Navigator.pop(context, null),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      onPressed: _apply,
                      child: const Text('Pakai'),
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

class _CoverCropPainter extends CustomPainter {
  final ui.Image image;
  final double bs, z, x, y;
  _CoverCropPainter(this.image, this.bs, this.z, this.x, this.y);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 640.0;
    canvas.save();
    canvas.scale(s, s);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 640, 640), Paint()..color = Colors.black);
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, iw, ih),
      Rect.fromLTWH(x, y, iw * bs * z, ih * bs * z),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final gridP = Paint()
      ..color = Colors.white.withOpacity(0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final v in [213.0, 427.0]) {
      canvas.drawLine(Offset(v, 0), Offset(v, 640), gridP);
      canvas.drawLine(Offset(0, v), Offset(640, v), gridP);
    }
    canvas.drawRect(const Rect.fromLTWH(1, 1, 638, 638), gridP);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CoverCropPainter old) => true;
}

Future<BgCrop?> showBgVideoCropperDialog(
  BuildContext context,
  String videoPath,
  BgCrop? initialCrop,
) async {
  return showDialog<BgCrop>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.78),
    builder: (_) => _BgVideoCropDialog(videoPath: videoPath, initialCrop: initialCrop),
  );
}

class _BgVideoCropDialog extends StatefulWidget {
  final String videoPath;
  final BgCrop? initialCrop;
  const _BgVideoCropDialog({required this.videoPath, this.initialCrop});

  @override
  State<_BgVideoCropDialog> createState() => _BgVideoCropDialogState();
}

class _BgVideoCropDialogState extends State<_BgVideoCropDialog> {
  late VideoPlayerController _vc;
  late BgCrop _cr;
  bool _ready = false;
  double _frameFrac = 0.0;

  @override
  void initState() {
    super.initState();
    _cr = widget.initialCrop?.copy() ?? BgCrop();
    _vc = VideoPlayerController.file(File(widget.videoPath))
      ..setVolume(0)
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _ready = true);
      });
  }

  @override
  void dispose() {
    _vc.dispose();
    super.dispose();
  }

  ({double dw, double dh, double dx, double dy}) _rect(double vw, double vh, double W, double H) {
    final z = math.max(1.0, _cr.z);
    final sc = math.max(W / vw, H / vh) * z;
    final dw = vw * sc;
    final dh = vh * sc;
    return (dw: dw, dh: dh, dx: (W - dw) * _cr.x, dy: (H - dh) * _cr.y);
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    const W = 360.0, H = 640.0;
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
              Text('Crop video latar', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.ink)),
              const SizedBox(height: 10),
              Center(
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.44,
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: LayoutBuilder(
                      builder: (_, box) {
                        final k = W / box.maxWidth;
                        return GestureDetector(
                          onPanUpdate: (d) {
                            if (!_ready) return;
                            final sz = _vc.value.size;
                            if (sz.width <= 0 || sz.height <= 0) return;
                            final r = _rect(sz.width, sz.height, W, H);
                            setState(() {
                              if (W - r.dw != 0) _cr.x = ((r.dx + d.delta.dx * k) / (W - r.dw)).clamp(0.0, 1.0);
                              if (H - r.dh != 0) _cr.y = ((r.dy + d.delta.dy * k) / (H - r.dh)).clamp(0.0, 1.0);
                            });
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              color: Colors.black,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (_ready && _vc.value.size.width > 0)
                                    Builder(builder: (_) {
                                      final sz = _vc.value.size;
                                      final r = _rect(sz.width, sz.height, box.maxWidth, box.maxHeight);
                                      return Positioned(
                                        left: r.dx,
                                        top: r.dy,
                                        width: r.dw,
                                        height: r.dh,
                                        child: VideoPlayer(_vc),
                                      );
                                    }),
                                  IgnorePointer(
                                    child: CustomPaint(painter: _GridGuidePainter()),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Zoom', style: TextStyle(fontWeight: FontWeight.w700, color: p.ink)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaSlider(
                      value: _cr.z,
                      min: 1.0,
                      max: 4.0,
                      onChanged: (nz) {
                        if (!_ready) {
                          setState(() => _cr.z = nz);
                          return;
                        }
                        final sz = _vc.value.size;
                        if (sz.width <= 0) return;
                        final a = _rect(sz.width, sz.height, W, H);
                        final fx = (W / 2 - a.dx) / a.dw;
                        final fy = (H / 2 - a.dy) / a.dh;
                        setState(() {
                          _cr.z = nz;
                          final b = _rect(sz.width, sz.height, W, H);
                          final nx = W / 2 - fx * b.dw;
                          final ny = H / 2 - fy * b.dh;
                          _cr.x = (W - b.dw) != 0 ? (nx / (W - b.dw)).clamp(0.0, 1.0) : 0.5;
                          _cr.y = (H - b.dh) != 0 ? (ny / (H - b.dh)).clamp(0.0, 1.0) : 0.5;
                        });
                      },
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Text('Frame', style: TextStyle(fontWeight: FontWeight.w700, color: p.ink)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaSlider(
                      value: _frameFrac,
                      min: 0.0,
                      max: 1.0,
                      onChanged: (v) {
                        setState(() => _frameFrac = v);
                        if (_ready) {
                          final ms = (_vc.value.duration.inMilliseconds * v).round();
                          _vc.seekTo(Duration(milliseconds: ms));
                        }
                      },
                    ),
                  ),
                ],
              ),
              Text(
                'Geser untuk memilih bagian video yang dipakai. Bingkai selalu mengikuti ukuran proyek 9:16.',
                style: TextStyle(fontSize: 12.5, color: p.muted),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => setState(() => _cr = BgCrop()),
                      child: const Text('Reset'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => Navigator.pop(context, null),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      onPressed: () => Navigator.pop(context, _cr),
                      child: const Text('Pakai'),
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

class _GridGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withOpacity(0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (int i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
    canvas.drawRect(Rect.fromLTWH(1, 1, size.width - 2, size.height - 2), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Square 1:1 cropper for animated Foto Live (GIF/WebP or extracted Motion Photo) and Video covers.
/// Keeps true media aspect ratio inside the square cover frame so it never stretches ("gepeng").
Future<BgCrop?> showCoverMotionCropperDialog(
  BuildContext context, {
  required String path,
  required bool isVideo,
  BgCrop? initialCrop,
}) {
  return showDialog<BgCrop>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.80),
    builder: (_) => _CoverMotionCropDialog(path: path, isVideo: isVideo, initialCrop: initialCrop),
  );
}

class _CoverMotionCropDialog extends StatefulWidget {
  final String path;
  final bool isVideo;
  final BgCrop? initialCrop;
  const _CoverMotionCropDialog({
    required this.path,
    required this.isVideo,
    this.initialCrop,
  });

  @override
  State<_CoverMotionCropDialog> createState() => _CoverMotionCropDialogState();
}

class _CoverMotionCropDialogState extends State<_CoverMotionCropDialog> {
  VideoPlayerController? _vc;
  bool _ready = false;
  double _mediaW = 1.0;
  double _mediaH = 1.0;
  late BgCrop _cr;

  @override
  void initState() {
    super.initState();
    _cr = widget.initialCrop?.copy() ?? BgCrop();
    _init();
  }

  Future<void> _init() async {
    if (widget.isVideo) {
      final meta = await NativeBridge.getVideoMetadata(widget.path);
      final mw = (meta?['width'] as num?)?.toDouble() ?? 0.0;
      final mh = (meta?['height'] as num?)?.toDouble() ?? 0.0;
      final vc = VideoPlayerController.file(File(widget.path));
      _vc = vc;
      await vc.setVolume(0);
      await vc.setLooping(true);
      try {
        await vc.initialize();
        final vs = vc.value.size;
        _mediaW = mw > 0 ? mw : (vs.width > 0 ? vs.width : 1.0);
        _mediaH = mh > 0 ? mh : (vs.height > 0 ? vs.height : 1.0);
        await vc.play();
        if (mounted) setState(() => _ready = true);
      } catch (_) {}
    } else {
      try {
        final bytes = await File(widget.path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final f = await codec.getNextFrame();
        _mediaW = f.image.width.toDouble().clamp(1.0, 10000.0);
        _mediaH = f.image.height.toDouble().clamp(1.0, 10000.0);
        f.image.dispose();
        codec.dispose();
      } catch (_) {}
      if (mounted) setState(() => _ready = true);
    }
  }

  @override
  void dispose() {
    _vc?.dispose();
    super.dispose();
  }

  ({double dw, double dh, double dx, double dy}) _rect(double boxW, double boxH) {
    final z = math.max(1.0, _cr.z);
    final sc = math.max(boxW / _mediaW, boxH / _mediaH) * z;
    final dw = _mediaW * sc;
    final dh = _mediaH * sc;
    return (dw: dw, dh: dh, dx: (boxW - dw) * _cr.x, dy: (boxH - dh) * _cr.y);
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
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
              Text(
                widget.isVideo ? 'Potong Video Cover (1:1)' : 'Potong Foto Live (1:1)',
                style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w800, color: p.ink),
              ),
              const SizedBox(height: 12),
              AspectRatio(
                aspectRatio: 1.0,
                child: LayoutBuilder(
                  builder: (_, box) {
                    final side = box.maxWidth;
                    final r = _rect(side, side);
                    return GestureDetector(
                      onPanUpdate: (d) {
                        if (!_ready) return;
                        setState(() {
                          if (side - r.dw != 0) _cr.x = ((r.dx + d.delta.dx) / (side - r.dw)).clamp(0.0, 1.0);
                          if (side - r.dh != 0) _cr.y = ((r.dy + d.delta.dy) / (side - r.dh)).clamp(0.0, 1.0);
                        });
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          color: Colors.black,
                          child: !_ready
                              ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                              : Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Positioned(
                                      left: r.dx,
                                      top: r.dy,
                                      width: r.dw,
                                      height: r.dh,
                                      child: widget.isVideo && _vc != null
                                          ? VideoPlayer(_vc!)
                                          : Image.file(File(widget.path), fit: BoxFit.fill, gaplessPlayback: true),
                                    ),
                                    IgnorePointer(child: CustomPaint(painter: _GridGuidePainter())),
                                  ],
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text('Zoom', style: TextStyle(fontWeight: FontWeight.w700, color: p.ink)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaSlider(
                      value: _cr.z,
                      min: 1.0,
                      max: 4.0,
                      onChanged: (nz) => setState(() => _cr.z = nz),
                    ),
                  ),
                ],
              ),
              Text(
                'Geser dan zoom agar pas di bingkai cover 1:1 tanpa gepeng.',
                style: TextStyle(fontSize: 12.5, color: p.muted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => setState(() => _cr = BgCrop()),
                      child: const Text('Reset'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => Navigator.pop(context, null),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      onPressed: () => Navigator.pop(context, _cr),
                      child: const Text('Pakai'),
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
