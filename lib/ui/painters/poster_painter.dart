import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/models.dart';

class PosterRatioOption {
  final String id;
  final String label;
  final double logicalW;
  final double logicalH;
  final int exportW;
  final int exportH;

  const PosterRatioOption({
    required this.id,
    required this.label,
    required this.logicalW,
    required this.logicalH,
    required this.exportW,
    required this.exportH,
  });
}

const posterRatioOptions = [
  PosterRatioOption(id: '9:16', label: '9:16 Story', logicalW: 540, logicalH: 960, exportW: 1080, exportH: 1920),
  PosterRatioOption(id: '4:5', label: '4:5 Feed', logicalW: 540, logicalH: 675, exportW: 1080, exportH: 1350),
  PosterRatioOption(id: '1:1', label: '1:1 Persegi', logicalW: 540, logicalH: 540, exportW: 1080, exportH: 1080),
  PosterRatioOption(id: '16:9', label: '16:9 Lebar', logicalW: 960, logicalH: 540, exportW: 1920, exportH: 1080),
];

PosterRatioOption posterRatioFor(String id) =>
    posterRatioOptions.firstWhere((r) => r.id == id, orElse: () => posterRatioOptions.first);

class PosterPresetMeta {
  final String id;
  final String label;
  final Color chipBg;
  final Color glowColor;
  final String layout;
  final String filmGrade;
  final String shadowTone;

  const PosterPresetMeta({
    required this.id,
    required this.label,
    required this.chipBg,
    required this.glowColor,
    required this.layout,
    required this.filmGrade,
    required this.shadowTone,
  });
}

const posterPresets = [
  PosterPresetMeta(
    id: 'acak',
    label: 'Acak',
    chipBg: Color(0xFF23262C),
    glowColor: Color(0xFFFFB25C),
    layout: 'utama',
    filmGrade: 'alami',
    shadowTone: 'tinta',
  ),
  PosterPresetMeta(
    id: 'konser',
    label: 'Konser',
    chipBg: Color(0xFF26262C),
    glowColor: Color(0xFF7FA8FF),
    layout: 'korsel',
    filmGrade: 'jam_biru',
    shadowTone: 'tinta',
  ),
  PosterPresetMeta(
    id: 'kamar',
    label: 'Kamar',
    chipBg: Color(0xFF6B3A0E),
    glowColor: Color(0xFFE0A458),
    layout: 'utama',
    filmGrade: 'pudar',
    shadowTone: 'kuning',
  ),
  PosterPresetMeta(
    id: 'hujan',
    label: 'Hujan',
    chipBg: Color(0xFF1F304D),
    glowColor: Color(0xFF8AB4FF),
    layout: 'menara',
    filmGrade: 'jam_biru',
    shadowTone: 'tinta',
  ),
  PosterPresetMeta(
    id: 'kota',
    label: 'Kota',
    chipBg: Color(0xFF422129),
    glowColor: Color(0xFFFF8EA8),
    layout: 'lingkar',
    filmGrade: 'cerah',
    shadowTone: 'senja',
  ),
  PosterPresetMeta(
    id: 'senja',
    label: 'Senja',
    chipBg: Color(0xFF663810),
    glowColor: Color(0xFFFFB070),
    layout: 'rak',
    filmGrade: 'jam_emas',
    shadowTone: 'senja',
  ),
  PosterPresetMeta(
    id: 'galeri',
    label: 'Galeri',
    chipBg: Color(0xFF23262A),
    glowColor: Color(0xFFDDE3EC),
    layout: 'kisi',
    filmGrade: 'bw',
    shadowTone: 'sampul',
  ),
];

class _CardSlotTransform {
  final int cardIndex;
  final Offset center;
  final double width;
  final double height;
  final double angleRad;
  final double depth; // 0 (back) .. 1 (front)

  const _CardSlotTransform({
    required this.cardIndex,
    required this.center,
    required this.width,
    required this.height,
    required this.angleRad,
    required this.depth,
  });
}

List<_CardSlotTransform> _computeCardSlots(PosterItem p, double w, double h, double animTime, bool playing) {
  final rng = math.Random(p.seed * 7919 + p.layout.hashCode);
  final lensScale = 0.84 + ((p.lensMm - 24.0) / 61.0) * 0.30;
  final baseCardW = math.min(w, h) * 0.41 * lensScale;
  final baseCardH = baseCardW * 1.48;
  final cx = w * 0.5;
  final cy = h * 0.51;
  final breathe = playing ? math.sin(animTime * 1.6) * 3.0 : 0.0;

  double j(double mag) => (rng.nextDouble() - 0.5) * 2.0 * mag;

  final list = <_CardSlotTransform>[];
  switch (p.layout) {
    case 'kisi':
      final cols = w > h ? 3 : 2;
      final rows = w > h ? 2 : 3;
      final cw = math.min(w / (cols + 0.55), h / (rows + 1.1) / 1.38);
      final ch = cw * 1.38;
      final startX = cx - ((cols - 1) * cw * 1.09) / 2;
      final startY = cy - ((rows - 1) * ch * 1.08) / 2;
      int idx = 0;
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          if (idx >= 6) break;
          list.add(_CardSlotTransform(
            cardIndex: idx,
            center: Offset(startX + c * cw * 1.09 + j(4), startY + r * ch * 1.08 + j(4)),
            width: cw,
            height: ch,
            angleRad: j(0.045),
            depth: idx == 0 ? 1.0 : 0.72 + (idx % 2) * 0.1,
          ));
          idx++;
        }
      }
      break;

    case 'rak':
      final cw = math.min(w, h) * 0.27 * lensScale;
      final ch = cw * 1.52;
      for (int i = 0; i < 5; i++) {
        final norm = i - 2;
        list.add(_CardSlotTransform(
          cardIndex: i,
          center: Offset(cx + norm * cw * 0.68, cy + (i.isEven ? -8.0 : 10.0) + j(4) + breathe * (norm.abs() * 0.3)),
          width: cw,
          height: ch,
          angleRad: norm * 0.03 + j(0.03),
          depth: 1.0 - norm.abs() * 0.15,
        ));
      }
      break;

    case 'menara':
      final cw = math.min(w, h) * 0.36 * lensScale;
      final ch = cw * 1.36;
      for (int i = 5; i >= 0; i--) {
        final norm = i - 2.5;
        list.add(_CardSlotTransform(
          cardIndex: i,
          center: Offset(cx + math.sin(norm * 0.9 + p.seed) * cw * 0.38, cy + norm * ch * 0.34),
          width: cw * (1.0 - i * 0.03),
          height: ch * (1.0 - i * 0.03),
          angleRad: (i.isEven ? -0.10 : 0.09) + j(0.04),
          depth: 1.0 - i * 0.11,
        ));
      }
      break;

    case 'lingkar':
      final cw = math.min(w, h) * 0.33 * lensScale;
      final ch = cw * 1.44;
      final radX = math.min(w, h) * 0.25;
      final radY = math.min(w, h) * 0.23;
      for (int i = 1; i <= 5; i++) {
        final a = -math.pi / 2 + (i - 1) * (2 * math.pi / 5) + j(0.08);
        list.add(_CardSlotTransform(
          cardIndex: i,
          center: Offset(cx + math.cos(a) * radX, cy + math.sin(a) * radY),
          width: cw * 0.88,
          height: ch * 0.88,
          angleRad: math.cos(a) * 0.18,
          depth: 0.55 + (i % 3) * 0.08,
        ));
      }
      list.add(_CardSlotTransform(
        cardIndex: 0,
        center: Offset(cx, cy + breathe),
        width: cw * 1.08,
        height: ch * 1.08,
        angleRad: 0.0,
        depth: 1.0,
      ));
      break;

    case 'korsel':
      final cw = math.min(w, h) * 0.37 * lensScale;
      final ch = cw * 1.46;
      const order = [4, 3, 2, 1, 0];
      for (final idx in order) {
        final side = idx == 0 ? 0.0 : (idx.isOdd ? -1.0 : 1.0) * ((idx + 1) ~/ 2);
        final sc = 1.0 - side.abs() * 0.14;
        list.add(_CardSlotTransform(
          cardIndex: idx,
          center: Offset(cx + side * cw * 0.56, cy + side.abs() * 14 + (idx == 0 ? breathe : 0)),
          width: cw * sc,
          height: ch * sc,
          angleRad: side * 0.11,
          depth: 1.0 - side.abs() * 0.22,
        ));
      }
      break;

    case 'utama':
    default:
      // Signature 6-card fanned glass cluster matching the uploaded screenshots
      final backSpecs = [
        (idx: 5, dx: -0.58, dy: -0.18, rot: -0.24, sc: 0.82, d: 0.42),
        (idx: 4, dx: 0.48, dy: -0.24, rot: 0.22, sc: 0.84, d: 0.48),
        (idx: 3, dx: -0.04, dy: -0.34, rot: -0.04, sc: 0.88, d: 0.58),
        (idx: 2, dx: 0.44, dy: 0.24, rot: 0.12, sc: 0.90, d: 0.68),
        (idx: 1, dx: -0.42, dy: 0.18, rot: -0.10, sc: 0.92, d: 0.78),
      ];
      for (final b in backSpecs) {
        list.add(_CardSlotTransform(
          cardIndex: b.idx,
          center: Offset(
            cx + b.dx * baseCardW * 0.96 + j(10),
            cy + b.dy * baseCardH * 0.78 + j(10),
          ),
          width: baseCardW * b.sc,
          height: baseCardH * b.sc,
          angleRad: b.rot + j(0.06),
          depth: b.d,
        ));
      }
      list.add(_CardSlotTransform(
        cardIndex: 0,
        center: Offset(cx + j(4), cy + breathe),
        width: baseCardW * 1.04,
        height: baseCardH * 1.04,
        angleRad: j(0.03),
        depth: 1.0,
      ));
      break;
  }

  // Apply continuous card animations (mengambang | ayun | napas | putar | gelombang)
  if (p.animStyle != 'diam') {
    final t = animTime * p.animSpeed.clamp(0.25, 2.5);
    return list.map((s) {
      final ph = s.cardIndex * 0.95;
      double dx = 0, dy = 0, dRot = 0, dSc = 1.0;
      switch (p.animStyle) {
        case 'mengambang':
          dx = math.sin(t * 1.2 + ph) * 6.5;
          dy = math.cos(t * 1.5 + ph * 1.3) * 9.0;
          dRot = math.sin(t * 0.9 + ph) * 0.025;
          break;
        case 'ayun':
          dRot = math.sin(t * 1.6 + ph) * 0.075;
          dx = math.sin(t * 1.6 + ph) * 8.0;
          break;
        case 'napas':
          dSc = 1.0 + math.sin(t * 1.8 + ph * 0.6) * 0.055;
          break;
        case 'putar':
          dRot = math.sin(t * 1.1 + ph) * 0.12;
          dx = math.cos(t * 1.1 + ph) * 10.0;
          dy = math.sin(t * 1.1 + ph) * 10.0;
          break;
        case 'gelombang':
          dy = math.sin(t * 2.2 - s.cardIndex * 0.7) * 13.0;
          dSc = 1.0 + math.cos(t * 2.2 - s.cardIndex * 0.7) * 0.035;
          break;
      }
      return _CardSlotTransform(
        cardIndex: s.cardIndex,
        center: s.center + Offset(dx, dy),
        width: s.width * dSc,
        height: s.height * dSc,
        angleRad: s.angleRad + dRot,
        depth: s.depth,
      );
    }).toList();
  }
  return list;
}

({double x, double y, double? guideX, double? guideY}) snapPosterCoord(
  double rawX,
  double rawY,
  PosterItem poster, {
  int? ignoreStickerId,
  int? ignoreTextId,
}) {
  const tol = 0.024;
  final xAnchors = <double>[
    0.5,
    0.14,
    0.86,
    for (final s in poster.stickers)
      if (s.id != ignoreStickerId) s.x,
    for (final t in poster.texts)
      if (t.id != ignoreTextId) t.x,
  ];
  final yAnchors = <double>[
    0.5,
    0.12,
    0.25,
    0.75,
    0.86,
    for (final s in poster.stickers)
      if (s.id != ignoreStickerId) s.y,
    for (final t in poster.texts)
      if (t.id != ignoreTextId) t.y,
  ];

  double bestX = rawX.clamp(0.05, 0.95);
  double bestDx = tol + 1.0;
  double? guideX;
  for (final a in xAnchors) {
    final d = (rawX - a).abs();
    if (d <= tol && d < bestDx) {
      bestDx = d;
      bestX = a;
      guideX = a;
    }
  }

  double bestY = rawY.clamp(0.05, 0.95);
  double bestDy = tol + 1.0;
  double? guideY;
  for (final a in yAnchors) {
    final d = (rawY - a).abs();
    if (d <= tol && d < bestDy) {
      bestDy = d;
      bestY = a;
      guideY = a;
    }
  }

  return (x: bestX.clamp(0.05, 0.95), y: bestY.clamp(0.05, 0.95), guideX: guideX, guideY: guideY);
}

int? hitTestPosterSticker(Offset localPos, Size boxSize, PosterItem poster) {
  final ratio = posterRatioFor(poster.ratio);
  final k = math.min(boxSize.width / ratio.logicalW, boxSize.height / ratio.logicalH);
  final ox = (boxSize.width - ratio.logicalW * k) / 2;
  final oy = (boxSize.height - ratio.logicalH * k) / 2;
  final pt = Offset((localPos.dx - ox) / k, (localPos.dy - oy) / k);
  for (int i = poster.stickers.length - 1; i >= 0; i--) {
    final s = poster.stickers[i];
    final sc = Offset(s.x * ratio.logicalW, s.y * ratio.logicalH);
    final halfW = (s.type == 'medsos' ? 128.0 : 94.0) * s.scale;
    final halfH = 28.0 * s.scale;
    if ((pt.dx - sc.dx).abs() <= halfW && (pt.dy - sc.dy).abs() <= halfH) {
      return s.id;
    }
  }
  return null;
}

int? hitTestPosterText(Offset localPos, Size boxSize, PosterItem poster) {
  final ratio = posterRatioFor(poster.ratio);
  final k = math.min(boxSize.width / ratio.logicalW, boxSize.height / ratio.logicalH);
  final ox = (boxSize.width - ratio.logicalW * k) / 2;
  final oy = (boxSize.height - ratio.logicalH * k) / 2;
  final pt = Offset((localPos.dx - ox) / k, (localPos.dy - oy) / k);
  for (int i = poster.texts.length - 1; i >= 0; i--) {
    final t = poster.texts[i];
    final tc = Offset(t.x * ratio.logicalW, t.y * ratio.logicalH);
    final estW = math.max(58.0, math.min(220.0, t.text.length * 7.5 + 28.0)) * t.scale;
    final halfH = 28.0 * t.scale;
    if ((pt.dx - tc.dx).abs() <= estW && (pt.dy - tc.dy).abs() <= halfH) {
      return t.id;
    }
  }
  return null;
}

int? hitTestPosterCard(Offset localPos, Size boxSize, PosterItem poster) {
  final ratio = posterRatioFor(poster.ratio);
  final k = math.min(boxSize.width / ratio.logicalW, boxSize.height / ratio.logicalH);
  final ox = (boxSize.width - ratio.logicalW * k) / 2;
  final oy = (boxSize.height - ratio.logicalH * k) / 2;
  final pt = Offset((localPos.dx - ox) / k, (localPos.dy - oy) / k);
  final slots = _computeCardSlots(poster, ratio.logicalW, ratio.logicalH, 0.0, false);
  for (int i = slots.length - 1; i >= 0; i--) {
    final s = slots[i];
    final d = pt - s.center;
    final ca = math.cos(-s.angleRad);
    final sa = math.sin(-s.angleRad);
    final lx = d.dx * ca - d.dy * sa;
    final ly = d.dx * sa + d.dy * ca;
    if (lx.abs() <= s.width * 0.5 && ly.abs() <= s.height * 0.5) {
      return s.cardIndex;
    }
  }
  return null;
}

class PosterPainter extends CustomPainter {
  final PosterItem poster;
  final ui.Image? mainCover;
  final ui.Image? bgPhoto;
  final ui.Image? subjectPhoto;
  final Map<int, ui.Image> cardImages;
  final int? selectedStickerId;
  final int? selectedTextId;
  final double? snapGuideX;
  final double? snapGuideY;
  final bool playing;
  final double animTime;
  final bool lowPerfMode;

  PosterPainter({
    required this.poster,
    this.mainCover,
    this.bgPhoto,
    this.subjectPhoto,
    this.cardImages = const {},
    this.selectedStickerId,
    this.selectedTextId,
    this.snapGuideX,
    this.snapGuideY,
    this.playing = false,
    this.animTime = 0.0,
    this.lowPerfMode = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final ratio = posterRatioFor(poster.ratio);
    final s = math.min(size.width / ratio.logicalW, size.height / ratio.logicalH);
    canvas.save();
    canvas.translate((size.width - ratio.logicalW * s) / 2, (size.height - ratio.logicalH * s) / 2);
    canvas.scale(s, s);
    paintPosterOnLogicalCanvas(
      canvas: canvas,
      w: ratio.logicalW,
      h: ratio.logicalH,
      poster: poster,
      mainCover: mainCover,
      bgPhoto: bgPhoto,
      subjectPhoto: subjectPhoto,
      cardImages: cardImages,
      selectedStickerId: selectedStickerId,
      selectedTextId: selectedTextId,
      snapGuideX: snapGuideX,
      snapGuideY: snapGuideY,
      playing: playing,
      animTime: animTime,
      lowPerfMode: lowPerfMode,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PosterPainter oldDelegate) => true;
}

Color _resolveLightColor(PosterItem p) {
  if (p.lightColor != 'auto') {
    final hex = int.tryParse(p.lightColor.replaceFirst('#', ''), radix: 16);
    if (hex != null) return Color(0xFF000000 | hex);
  }
  return posterPresets.firstWhere((e) => e.id == p.preset, orElse: () => posterPresets[2]).glowColor;
}

Color _resolveShadowTint(PosterItem p) {
  return switch (p.shadowTone) {
    'kuning' => const Color(0xFF1F1609),
    'senja' => const Color(0xFF241114),
    'sampul' => const Color(0xFF171A20),
    _ => const Color(0xFF050608),
  };
}

List<double>? _filmColorMatrix(String grade) {
  switch (grade) {
    case 'bw':
      return const <double>[
        0.299, 0.587, 0.114, 0, 0,
        0.299, 0.587, 0.114, 0, 0,
        0.299, 0.587, 0.114, 0, 0,
        0,     0,     0,     1, 0,
      ];
    case 'pudar':
      return const <double>[
        0.84, 0.12, 0.04, 0, 10,
        0.08, 0.80, 0.08, 0, 8,
        0.06, 0.10, 0.72, 0, 4,
        0,    0,    0,    1, 0,
      ];
    case 'jam_emas':
      return const <double>[
        1.10, 0.06, 0.00, 0, 8,
        0.04, 1.00, 0.00, 0, 2,
        0.00, 0.02, 0.82, 0, -6,
        0,    0,    0,    1, 0,
      ];
    case 'jam_biru':
      return const <double>[
        0.88, 0.04, 0.06, 0, -4,
        0.02, 0.94, 0.08, 0, 0,
        0.04, 0.08, 1.12, 0, 10,
        0,    0,    0,    1, 0,
      ];
    case 'cerah':
      return const <double>[
        1.12, 0, 0, 0, 4,
        0, 1.10, 0, 0, 4,
        0, 0, 1.10, 0, 4,
        0, 0, 0, 1, 0,
      ];
    default:
      return null;
  }
}

final Map<String, List<Offset>> _grainCache = {};

List<Offset> _getGrainPoints(int seed, double w, double h, bool lowPerfMode) {
  final key = '$seed|${w.round()}|${h.round()}|$lowPerfMode';
  final existing = _grainCache[key];
  if (existing != null) return existing;
  if (_grainCache.length > 16) _grainCache.clear();
  final step = lowPerfMode ? 11.0 : 7.0;
  final gRng = math.Random(seed * 31 + 17);
  final pts = <Offset>[];
  for (double y = 0; y < h; y += step * 2.2) {
    for (double x = 0; x < w; x += step * 2.2) {
      if (gRng.nextBool()) {
        pts.add(Offset(x + gRng.nextDouble() * step, y + gRng.nextDouble() * step));
      }
    }
  }
  _grainCache[key] = pts;
  return pts;
}

void _paintSubjectCutout(
  Canvas canvas,
  double w,
  double h,
  PosterItem poster,
  ui.Image subjectPhoto,
  double animTime,
) {
  final sw = subjectPhoto.width.toDouble();
  final sh = subjectPhoto.height.toDouble();
  if (sw <= 0 || sh <= 0) return;
  final baseSc = math.min((w * 0.84) / sw, (h * 0.74) / sh) * poster.subjectScale.clamp(0.4, 1.8);
  final dw = sw * baseSc;
  final dh = sh * baseSc;
  final floatY = poster.animStyle != 'diam' ? math.sin(animTime * poster.animSpeed) * 4.5 : 0.0;
  final cx = w * 0.5 + poster.subjectX * w;
  final topY = h * (0.18 + poster.subjectY) + floatY;
  final dst = Rect.fromLTWH(cx - dw / 2, topY, dw, dh);
  canvas.drawImageRect(
    subjectPhoto,
    Rect.fromLTWH(0, 0, sw, sh),
    dst,
    Paint()..filterQuality = FilterQuality.medium,
  );
}

void paintPosterOnLogicalCanvas({
  required Canvas canvas,
  required double w,
  required double h,
  required PosterItem poster,
  ui.Image? mainCover,
  ui.Image? bgPhoto,
  ui.Image? subjectPhoto,
  Map<int, ui.Image> cardImages = const {},
  int? selectedStickerId,
  int? selectedTextId,
  double? snapGuideX,
  double? snapGuideY,
  bool playing = false,
  double animTime = 0.0,
  bool lowPerfMode = false,
}) {
  final rect = Rect.fromLTWH(0, 0, w, h);
  final lightCol = _resolveLightColor(poster);
  final shadowBase = _resolveShadowTint(poster);
  final gradeMatrix = _filmColorMatrix(poster.filmGrade);

  canvas.save();
  canvas.clipRect(rect);

  if (gradeMatrix != null) {
    canvas.saveLayer(rect, Paint()..colorFilter = ColorFilter.matrix(gradeMatrix));
  }

  // 1. Background Base
  canvas.drawRect(rect, Paint()..color = const Color(0xFF0E0E10));

  final ui.Image? activeBgImg = poster.bgMode == 'photo' ? (bgPhoto ?? mainCover) : mainCover;
  if (poster.bgMode == 'gradient') {
    final g = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.lerp(const Color(0xFF141418), lightCol, 0.24)!,
        const Color(0xFF101014),
        Color.lerp(const Color(0xFF0B0B0D), shadowBase, 0.8)!,
      ],
    );
    canvas.drawRect(rect, Paint()..shader = g.createShader(rect));
  } else if (poster.bgMode == 'cover_tone') {
    canvas.drawRect(
      rect,
      Paint()..color = Color.lerp(const Color(0xFF181715), lightCol, 0.20)!,
    );
  } else if (poster.bgMode != 'solid_dark' && activeBgImg != null) {
    final iw = activeBgImg.width.toDouble();
    final ih = activeBgImg.height.toDouble();
    final sc = math.max(w / iw, h / ih) * 1.18;
    final dw = iw * sc;
    final dh = ih * sc;
    final dst = Rect.fromLTWH((w - dw) / 2, (h - dh) / 2, dw, dh);
    final blurSigma = lowPerfMode ? (poster.bgBlur * 0.30) : (poster.bgBlur * 0.75 + 4.0);
    final imgPaint = Paint()..filterQuality = FilterQuality.low;
    if (!lowPerfMode && blurSigma > 2.0) {
      imgPaint.imageFilter = ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma);
      canvas.saveLayer(rect, Paint());
      canvas.drawImageRect(activeBgImg, Rect.fromLTWH(0, 0, iw, ih), dst, imgPaint);
      canvas.restore();
    } else {
      canvas.drawImageRect(activeBgImg, Rect.fromLTWH(0, 0, iw, ih), dst, imgPaint);
    }
    canvas.drawRect(rect, Paint()..color = Colors.black.withOpacity(poster.bgMode == 'photo' ? 0.45 : 0.62));
  } else if (poster.bgMode == 'cover_fog') {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, -0.15),
          radius: 1.05,
          colors: [
            Color.lerp(const Color(0xFF2C2721), lightCol, 0.18)!,
            const Color(0xFF141312),
            const Color(0xFF09090B),
          ],
        ).createShader(rect),
    );
  }

  // 2. Directional Spotlight Glow
  final lx = poster.lightX.clamp(0.0, 1.0) * w;
  final ly = poster.lightY.clamp(0.0, 1.0) * h;
  final spreadR = math.max(w, h) * (0.45 + (poster.lightSpread / 100.0) * 0.65);
  final glowAlpha = (0.12 + (poster.lightSpread / 100.0) * 0.28 + (poster.bloom / 100.0) * 0.16).clamp(0.0, 0.55);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: Alignment((lx / w) * 2 - 1, (ly / h) * 2 - 1),
        radius: spreadR / math.min(w, h),
        colors: [
          lightCol.withOpacity(glowAlpha),
          lightCol.withOpacity(glowAlpha * 0.25),
          Colors.transparent,
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(rect),
  );

  // 3. Floor reflection base (Pantulan di dasar)
  if (poster.floorReflect > 2) {
    final rfAlpha = (poster.floorReflect / 100.0) * 0.24;
    final floorRect = Rect.fromLTWH(0, h * 0.72, w, h * 0.28);
    canvas.drawRect(
      floorRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            lightCol.withOpacity(rfAlpha * 0.45),
            const Color(0xFF060608).withOpacity(0.85),
          ],
        ).createShader(floorRect),
    );
  }

  // 3b. Subject Cutout behind cards (when subjectOnTop == false)
  if (subjectPhoto != null && !poster.subjectOnTop) {
    _paintSubjectCutout(canvas, w, h, poster, subjectPhoto, animTime);
  }

  // 4. Layered Glass Music Cards
  final slots = _computeCardSlots(poster, w, h, animTime, playing);
  final lightVec = Offset(poster.lightX - 0.5, poster.lightY - 0.5);

  for (final slot in slots) {
    final cardData = poster.cards[slot.cardIndex % poster.cards.length];
    final cardImg = cardImages[slot.cardIndex] ?? mainCover;
    _paintGlassPosterCard(
      canvas: canvas,
      poster: poster,
      slot: slot,
      data: cardData,
      coverImg: cardImg,
      lightVec: lightVec,
      lightColor: lightCol,
      shadowBase: shadowBase,
      playing: playing,
      lowPerfMode: lowPerfMode,
    );
  }

  // 4b. Foreground Cutout Overlay ("Foto Biasa" on top layer covering poster cards)
  if (subjectPhoto != null && poster.subjectOnTop) {
    _paintSubjectCutout(canvas, w, h, poster, subjectPhoto, animTime);
  }

  // 5. Draggable Stickers & Social Badges (+ legacy single sticker fallback)
  if (poster.stickers.isNotEmpty) {
    for (final st in poster.stickers) {
      _paintFreeSticker(canvas, w, h, st, lightCol, st.id == selectedStickerId);
    }
  } else if (poster.sticker != 'none') {
    _paintFreeSticker(
      canvas,
      w,
      h,
      PosterStickerItem(id: 0, type: poster.sticker, label: poster.stickerLabel, x: 0.5, y: 0.125),
      lightCol,
      false,
    );
  }

  // 5b. Draggable Free Text Overlays (separate from poster card texts!)
  for (final txt in poster.texts) {
    _paintFreeText(canvas, w, h, txt, lightCol, txt.id == selectedTextId);
  }

  // 5c. Magnetic Snap Alignment Guides while dragging
  if (snapGuideX != null || snapGuideY != null) {
    final gp = Paint()
      ..color = const Color(0xFF38E8FF).withOpacity(0.85)
      ..strokeWidth = 1.4;
    if (snapGuideX != null) {
      final gx = snapGuideX * w;
      for (double yy = 12; yy < h - 12; yy += 14) {
        canvas.drawLine(Offset(gx, yy), Offset(gx, math.min(h - 12, yy + 8)), gp);
      }
    }
    if (snapGuideY != null) {
      final gy = snapGuideY * h;
      for (double xx = 12; xx < w - 12; xx += 14) {
        canvas.drawLine(Offset(xx, gy), Offset(math.min(w - 12, xx + 8), gy), gp);
      }
    }
  }

  // 6. Watermark Footer ("Resonia" / custom)
  if (poster.watermark.trim().isNotEmpty) {
    _paintWatermark(canvas, w, h, poster.watermark.trim());
  }

  // 7. Film Finishings: Shine, Lens Flare, Grain, Vignette
  if (poster.shine > 1) {
    final shA = (poster.shine / 100.0) * 0.14;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment((poster.lightX * 2 - 1), (poster.lightY * 2 - 1)),
          end: Alignment(-(poster.lightX * 2 - 1), -(poster.lightY * 2 - 1)),
          colors: [
            lightCol.withOpacity(shA),
            Colors.white.withOpacity(shA * 0.4),
            Colors.transparent,
          ],
          stops: const [0.0, 0.3, 0.72],
        ).createShader(rect),
    );
  }

  if (poster.flare > 1) {
    final fa = (poster.flare / 100.0) * 0.35;
    final dir = Offset(w * 0.5 - lx, h * 0.5 - ly);
    for (final t in const [0.35, 0.65, 1.15]) {
      final p = Offset(lx + dir.dx * t, ly + dir.dy * t);
      final r = (w * 0.05) / t;
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              lightCol.withOpacity(fa),
              Colors.white.withOpacity(fa * 0.4),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: p, radius: r)),
      );
    }
  }

  if (poster.vignette > 1) {
    final va = (poster.vignette / 100.0) * 0.82;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.92,
          colors: [
            Colors.transparent,
            Colors.black.withOpacity(va * 0.35),
            Colors.black.withOpacity(va),
          ],
          stops: const [0.45, 0.78, 1.0],
        ).createShader(rect),
    );
  }

  if (poster.grain > 2) {
    final ga = (poster.grain / 100.0) * 0.12;
    final pts = _getGrainPoints(poster.seed, w, h, lowPerfMode);
    canvas.drawPoints(
      ui.PointMode.points,
      pts,
      Paint()
        ..color = Colors.white.withOpacity(ga)
        ..strokeWidth = 1.1,
    );
  }

  if (gradeMatrix != null) {
    canvas.restore();
  }
  canvas.restore();
}

void _paintGlassPosterCard({
  required Canvas canvas,
  required PosterItem poster,
  required _CardSlotTransform slot,
  required PosterCardData data,
  required ui.Image? coverImg,
  required Offset lightVec,
  required Color lightColor,
  required Color shadowBase,
  required bool playing,
  required bool lowPerfMode,
}) {
  final cw = slot.width;
  final ch = slot.height;
  final rad = (poster.cornerRadius * 0.42).clamp(4.0, cw * 0.25);
  final cardRect = Rect.fromLTWH(-cw / 2, -ch / 2, cw, ch);
  final rrect = RRect.fromRectAndRadius(cardRect, Radius.circular(rad));

  canvas.save();
  canvas.translate(slot.center.dx, slot.center.dy);
  canvas.rotate(slot.angleRad);

  // Drop Shadow (cast away from light source)
  final shOpacity = ((poster.shadowDark / 100.0) * (0.45 + slot.depth * 0.32)).clamp(0.0, 0.9);
  if (shOpacity > 0.02) {
    final shOff = Offset(-lightVec.dx * 22.0, -lightVec.dy * 22.0 + 10.0);
    canvas.drawRRect(
      rrect.shift(shOff),
      Paint()
        ..color = shadowBase.withOpacity(shOpacity)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, lowPerfMode ? 12.0 : 22.0),
    );
  }

  // Card Base Surface & Glass Type
  final darkAlpha = (0.36 + (poster.darkness / 100.0) * 0.48).clamp(0.22, 0.88);
  final frostAlpha = (poster.frost / 100.0) * 0.22;
  final tintAmt = (poster.coverTint / 100.0) * 0.42;
  final glassFill = Color.lerp(const Color(0xFF1F2024), lightColor, tintAmt)!;
  final opacityMult = poster.glassType == 'bening'
      ? 0.56
      : (poster.glassType == 'asap' ? 0.92 : 0.80);

  canvas.save();
  canvas.clipRRect(rrect);

  // Cover background tint inside card
  if (coverImg != null) {
    final iw = coverImg.width.toDouble();
    final ih = coverImg.height.toDouble();
    final sc = math.max(cw / iw, ch / ih);
    final dw = iw * sc;
    final dh = ih * sc;
    final blurAmt = poster.glassType == 'bening' ? 4.0 : (8.0 + (poster.frost / 100.0) * 16.0);
    final bgP = Paint()..filterQuality = FilterQuality.low;
    if (!lowPerfMode && blurAmt > 2) {
      bgP.imageFilter = ui.ImageFilter.blur(sigmaX: blurAmt, sigmaY: blurAmt);
    }
    canvas.drawImageRect(
      coverImg,
      Rect.fromLTWH(0, 0, iw, ih),
      Rect.fromLTWH(-dw / 2, -dh / 2, dw, dh),
      bgP,
    );
    canvas.drawRect(cardRect, Paint()..color = glassFill.withOpacity((darkAlpha * opacityMult).clamp(0.25, 0.90)));
  } else {
    canvas.drawRect(
      cardRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(const Color(0xFF393732), lightColor, tintAmt + 0.08)!.withOpacity(0.92),
            glassFill.withOpacity(darkAlpha),
            const Color(0xFF121215).withOpacity(0.95),
          ],
        ).createShader(cardRect),
    );
  }

  // Gloss & Frost specular diagonal sheen
  final glossA = ((poster.gloss / 100.0) * 0.24 + frostAlpha * 0.35 + (poster.highlight / 100.0) * 0.18).clamp(0.0, 0.55);
  canvas.drawRect(
    cardRect,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment(lightVec.dx * 1.8 - 0.4, lightVec.dy * 1.8 - 0.8),
        end: Alignment(-lightVec.dx * 1.4 + 0.4, -lightVec.dy * 1.4 + 0.8),
        colors: [
          Colors.white.withOpacity(glossA),
          Colors.white.withOpacity(glossA * 0.25),
          Colors.transparent,
        ],
        stops: const [0.0, 0.42, 0.85],
      ).createShader(cardRect),
  );

  // Inner Artwork Square
  final pad = cw * 0.095;
  final artW = cw - pad * 2;
  final artH = artW * 0.86;
  final artRect = Rect.fromLTWH(-cw / 2 + pad, -ch / 2 + pad, artW, artH);
  final artRRect = RRect.fromRectAndRadius(artRect, Radius.circular(math.max(6.0, rad * 0.55)));
  canvas.save();
  canvas.clipRRect(artRRect);
  if (coverImg != null) {
    final iw = coverImg.width.toDouble();
    final ih = coverImg.height.toDouble();
    final sc = math.max(artW / iw, artH / ih);
    final dw = iw * sc;
    final dh = ih * sc;
    canvas.drawImageRect(
      coverImg,
      Rect.fromLTWH(0, 0, iw, ih),
      Rect.fromLTWH(artRect.center.dx - dw / 2, artRect.center.dy - dh / 2, dw, dh),
      Paint()..filterQuality = FilterQuality.medium,
    );
  } else {
    canvas.drawRect(
      artRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(const Color(0xFF47484E), lightColor, 0.26)!,
            const Color(0xFF212228),
          ],
        ).createShader(artRect),
    );
    // Subtle music note watermark inside placeholder cover
    final np = Paint()..color = Colors.white.withOpacity(0.28);
    canvas.drawCircle(Offset(artRect.center.dx - artW * 0.06, artRect.center.dy + artH * 0.12), artW * 0.075, np);
    canvas.drawRect(Rect.fromLTWH(artRect.center.dx, artRect.center.dy - artH * 0.14, artW * 0.04, artH * 0.26), np);
  }
  canvas.restore();

  // Title + Artist
  final titleTop = artRect.bottom + ch * 0.045;
  final tScale = poster.textScale.clamp(0.75, 1.35);
  final titleTp = TextPainter(
    text: TextSpan(
      text: data.title,
      style: TextStyle(
        color: Colors.white.withOpacity(0.95),
        fontSize: math.max(8.5, cw * 0.088 * tScale),
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
      ),
    ),
    maxLines: 1,
    ellipsis: '…',
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: artW);
  titleTp.paint(canvas, Offset(-cw / 2 + pad, titleTop));

  final artTp = TextPainter(
    text: TextSpan(
      text: data.artist,
      style: TextStyle(
        color: Colors.white.withOpacity(0.68),
        fontSize: math.max(7.0, cw * 0.060 * tScale),
        fontWeight: FontWeight.w600,
      ),
    ),
    maxLines: 1,
    ellipsis: '…',
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: artW);
  artTp.paint(canvas, Offset(-cw / 2 + pad, titleTop + titleTp.height + 2));

  // Mini Player Controls inside Card
  if (poster.showControls) {
    final barY = ch / 2 - ch * 0.175;
    final barL = -cw / 2 + pad;
    final barR = cw / 2 - pad;
    canvas.drawLine(
      Offset(barL, barY),
      Offset(barR, barY),
      Paint()
        ..color = Colors.white.withOpacity(0.28)
        ..strokeWidth = math.max(1.5, cw * 0.013)
        ..strokeCap = StrokeCap.round,
    );
    final prog = 0.22 + (slot.cardIndex % 4) * 0.14;
    canvas.drawLine(
      Offset(barL, barY),
      Offset(barL + (barR - barL) * prog, barY),
      Paint()
        ..color = Colors.white.withOpacity(0.90)
        ..strokeWidth = math.max(1.5, cw * 0.014)
        ..strokeCap = StrokeCap.round,
    );

    final ctrlY = ch / 2 - ch * 0.092;
    final cp = Paint()..color = Colors.white.withOpacity(0.90);
    final s = cw * 0.042;
    // Play/Pause glyph in center
    if (playing && slot.cardIndex == 0) {
      canvas.drawRect(Rect.fromLTWH(-s * 0.65, ctrlY - s * 0.85, s * 0.42, s * 1.7), cp);
      canvas.drawRect(Rect.fromLTWH(s * 0.22, ctrlY - s * 0.85, s * 0.42, s * 1.7), cp);
    } else {
      canvas.drawRect(Rect.fromLTWH(-s * 0.65, ctrlY - s * 0.85, s * 0.42, s * 1.7), cp);
      canvas.drawRect(Rect.fromLTWH(s * 0.22, ctrlY - s * 0.85, s * 0.42, s * 1.7), cp);
    }
    // Prev & Next double triangles
    for (final dir in const [-1.0, 1.0]) {
      final bx = dir * cw * 0.19;
      final tri = Path()
        ..moveTo(bx + dir * s * 0.85, ctrlY)
        ..lineTo(bx - dir * s * 0.35, ctrlY - s * 0.68)
        ..lineTo(bx - dir * s * 0.35, ctrlY + s * 0.68)
        ..close();
      canvas.drawPath(tri, cp);
    }
  }

  canvas.restore();

  // Glowing Glass Border Rim
  final rimWidth = (poster.borderWidth * 0.16).clamp(0.6, 4.0);
  final glowA = (0.18 + (poster.glowEdge / 100.0) * 0.58 + (poster.glassType == 'neon' ? 0.25 : 0.0)).clamp(0.0, 0.95);
  final borderCol = poster.glassType == 'neon' ? lightColor : Color.lerp(Colors.white, lightColor, 0.45)!;
  canvas.drawRRect(
    rrect,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = rimWidth
      ..shader = LinearGradient(
        begin: Alignment(lightVec.dx * 2, lightVec.dy * 2),
        end: Alignment(-lightVec.dx * 2, -lightVec.dy * 2),
        colors: [
          borderCol.withOpacity(glowA),
          Colors.white.withOpacity(glowA * 0.35),
          borderCol.withOpacity(glowA * 0.55),
        ],
      ).createShader(cardRect),
  );

  canvas.restore();
}

void _drawSocialGlyph(Canvas canvas, Offset c, String type) {
  switch (type) {
    case 'sp':
      canvas.drawCircle(c, 9.5, Paint()..color = const Color(0xFF1DB954));
      final arcP = Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(Rect.fromCircle(center: c + const Offset(0, 2.0), radius: 6.2), -2.4, 1.7, false, arcP);
      canvas.drawArc(Rect.fromCircle(center: c + const Offset(0, 3.0), radius: 4.5), -2.35, 1.6, false, arcP..strokeWidth = 1.4);
      canvas.drawArc(Rect.fromCircle(center: c + const Offset(0, 4.0), radius: 2.8), -2.3, 1.5, false, arcP..strokeWidth = 1.2);
      break;
    case 'ytm':
      canvas.drawCircle(c, 9.5, Paint()..color = const Color(0xFFFF0033));
      canvas.drawCircle(
        c,
        5.8,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      final tri = Path()
        ..moveTo(c.dx - 1.8, c.dy - 3.0)
        ..lineTo(c.dx + 3.2, c.dy)
        ..lineTo(c.dx - 1.8, c.dy + 3.0)
        ..close();
      canvas.drawPath(tri, Paint()..color = Colors.white);
      break;
    case 'apple':
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 18, height: 18), const Radius.circular(5)),
        Paint()..color = const Color(0xFFFA2D48),
      );
      final ap = Paint()..color = Colors.white;
      canvas.drawCircle(c + const Offset(-2.6, 3.0), 2.2, ap);
      canvas.drawCircle(c + const Offset(2.8, 2.2), 2.2, ap);
      canvas.drawRect(Rect.fromLTWH(c.dx - 1.4, c.dy - 4.8, 1.6, 7.8), ap);
      canvas.drawRect(Rect.fromLTWH(c.dx + 3.8, c.dy - 5.6, 1.6, 7.8), ap);
      canvas.drawRect(Rect.fromLTWH(c.dx - 1.4, c.dy - 5.6, 6.8, 1.9), ap);
      break;
    case 'tiktok':
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 18, height: 18), const Radius.circular(5)),
        Paint()..color = const Color(0xFF111216),
      );
      for (final off in [
        (dx: -0.9, col: const Color(0xFF25F4EE)),
        (dx: 0.9, col: const Color(0xFFFE2C55)),
        (dx: 0.0, col: Colors.white),
      ]) {
        final np = Paint()..color = off.col;
        canvas.drawCircle(c + Offset(-1.5 + off.dx, 3.2), 2.5, np);
        canvas.drawRect(Rect.fromLTWH(c.dx - 0.2 + off.dx, c.dy - 5.0, 1.8, 8.2), np);
        canvas.drawArc(
          Rect.fromCircle(center: c + Offset(3.4 + off.dx, -4.4), radius: 3.4),
          1.6,
          1.4,
          false,
          Paint()
            ..color = off.col
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7,
        );
      }
      break;
    case 'ig':
      final igRect = Rect.fromCenter(center: c, width: 18, height: 18);
      canvas.drawRRect(
        RRect.fromRectAndRadius(igRect, const Radius.circular(5.5)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [Color(0xFFFEDA75), Color(0xFFFA7E1E), Color(0xFFD62976), Color(0xFF4F5BD5)],
          ).createShader(igRect),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 11.5, height: 11.5), const Radius.circular(3.5)),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      canvas.drawCircle(
        c,
        2.8,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      canvas.drawCircle(c + const Offset(3.5, -3.5), 0.9, Paint()..color = Colors.white);
      break;
    case 'sc':
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 18, height: 18), const Radius.circular(5)),
        Paint()..color = const Color(0xFFFF5500),
      );
      final wp = Paint()
        ..color = Colors.white
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      for (final b in const [(-4.8, 2.8), (-2.4, 5.2), (0.0, 6.2), (2.4, 4.6), (4.8, 3.0)]) {
        canvas.drawLine(Offset(c.dx + b.$1, c.dy + 3.5), Offset(c.dx + b.$1, c.dy + 3.5 - b.$2), wp);
      }
      break;
  }
}

void _paintFreeSticker(
  Canvas canvas,
  double w,
  double h,
  PosterStickerItem st,
  Color accent,
  bool selected,
) {
  final cx = st.x.clamp(0.05, 0.95) * w;
  final cy = st.y.clamp(0.05, 0.95) * h;

  if (st.type == 'medsos') {
    final label = st.label.trim().isEmpty ? 'Tersedia di' : st.label.trim();
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final bw = tp.width + 114.0;
    const bh = 36.0;
    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(st.scale, st.scale);
    final rr = RRect.fromRectAndRadius(Rect.fromLTWH(-bw / 2, -bh / 2, bw, bh), const Radius.circular(99));
    canvas.drawRRect(rr, Paint()..color = Colors.black.withOpacity(0.62));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 2.2 : 1.0
        ..color = selected ? Colors.white : Colors.white.withOpacity(0.28),
    );
    tp.paint(canvas, Offset(-bw / 2 + 13, -tp.height / 2));
    final startX = -bw / 2 + 13 + tp.width + 18;
    const platforms = ['sp', 'ytm', 'apple', 'tiktok'];
    for (int i = 0; i < platforms.length; i++) {
      _drawSocialGlyph(canvas, Offset(startX + i * 22.0, 0), platforms[i]);
    }
    canvas.restore();
    return;
  }

  final isSocial = const {'sp', 'ytm', 'apple', 'tiktok', 'ig', 'sc'}.contains(st.type);
  final iconTxt = isSocial
      ? ''
      : switch (st.type) {
          'vinyl' => '◉',
          'wave' => 'ılılı',
          'note' => '♪',
          'heart' => '♥',
          'star' => '✦',
          'live' => '●',
          'fire' => '🔥',
          'crown' => '👑',
          'headphones' => '🎧',
          'tape' => '📼',
          'text' => '',
          _ => '♪',
        };
  final label = st.label.trim().isEmpty ? 'Resonia' : st.label.trim();
  final txt = iconTxt.isEmpty ? label : '$iconTxt  $label';
  final tp = TextPainter(
    text: TextSpan(
      text: txt,
      style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final bw = tp.width + (isSocial ? 48.0 : 26.0);
  const bh = 34.0;

  canvas.save();
  canvas.translate(cx, cy);
  canvas.scale(st.scale, st.scale);
  final rect = Rect.fromLTWH(-bw / 2, -bh / 2, bw, bh);
  final rr = RRect.fromRectAndRadius(rect, const Radius.circular(99));
  canvas.drawRRect(rr, Paint()..color = Colors.black.withOpacity(0.58));
  canvas.drawRRect(
    rr,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2.2 : 1.0
      ..color = selected ? Colors.white : accent.withOpacity(0.60),
  );
  if (isSocial) {
    _drawSocialGlyph(canvas, Offset(-bw / 2 + 18, 0), st.type);
    tp.paint(canvas, Offset(-bw / 2 + 34, -tp.height / 2));
  } else {
    tp.paint(canvas, Offset(-bw / 2 + 13, -tp.height / 2));
  }
  canvas.restore();
}

void _paintFreeText(
  Canvas canvas,
  double w,
  double h,
  PosterTextItem item,
  Color accent,
  bool selected,
) {
  final raw = item.text.trim().isEmpty ? 'Teks' : item.text.trim();
  Color col = Colors.white;
  final hex = int.tryParse(item.colorHex.replaceFirst('#', ''), radix: 16);
  if (hex != null) col = Color(0xFF000000 | hex);

  final baseSize = item.style == 'bold' ? 24.0 : 20.0;
  final fw = item.style == 'bold' ? FontWeight.w900 : FontWeight.w800;
  final tp = TextPainter(
    text: TextSpan(
      text: raw,
      style: TextStyle(
        color: col,
        fontSize: baseSize,
        fontWeight: fw,
        letterSpacing: item.style == 'bold' ? -0.4 : 0.0,
        shadows: item.style == 'neon'
            ? [
                Shadow(color: col.withOpacity(0.85), blurRadius: 14),
                Shadow(color: accent.withOpacity(0.70), blurRadius: 24),
              ]
            : [
                Shadow(color: Colors.black.withOpacity(0.65), offset: const Offset(0, 2), blurRadius: 8),
              ],
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: w * 0.85);

  final cx = item.x.clamp(0.05, 0.95) * w;
  final cy = item.y.clamp(0.05, 0.95) * h;

  canvas.save();
  canvas.translate(cx, cy);
  canvas.scale(item.scale, item.scale);
  final padX = item.style == 'pill' || item.style == 'outline' ? 16.0 : 8.0;
  final padY = item.style == 'pill' || item.style == 'outline' ? 8.0 : 4.0;
  final box = Rect.fromCenter(center: Offset.zero, width: tp.width + padX * 2, height: tp.height + padY * 2);
  final rr = RRect.fromRectAndRadius(box, const Radius.circular(14));

  if (item.style == 'pill') {
    canvas.drawRRect(rr, Paint()..color = Colors.black.withOpacity(0.56));
  } else if (item.style == 'outline') {
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = col.withOpacity(0.85),
    );
  }

  tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));

  if (selected) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(box.inflate(4), const Radius.circular(12)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFF38E8FF),
    );
  }
  canvas.restore();
}

void _paintWatermark(Canvas canvas, double w, double h, String text) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: Colors.white.withOpacity(0.86), fontSize: 14, fontWeight: FontWeight.w700),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final totalW = tp.width + 20;
  final x0 = w * 0.5 - totalW / 2;
  final y0 = h - 42.0;
  // Small Resonia emblem circle on left of watermark (like Auvalys in the photo)
  final c = Offset(x0 + 7, y0 + tp.height / 2);
  canvas.drawCircle(
    c,
    7.5,
    Paint()..color = Colors.white.withOpacity(0.18),
  );
  canvas.drawCircle(
    c,
    5.5,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withOpacity(0.82),
  );
  tp.paint(canvas, Offset(x0 + 20, y0));
}

Future<Uint8List?> renderPosterToPngBytes({
  required PosterItem poster,
  ui.Image? mainCover,
  ui.Image? bgPhoto,
  ui.Image? subjectPhoto,
  Map<int, ui.Image> cardImages = const {},
}) async {
  final ratio = posterRatioFor(poster.ratio);
  final ew = ratio.exportW;
  final eh = ratio.exportH;
  final fk = ew / ratio.logicalW;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, ew.toDouble(), eh.toDouble()));
  canvas.scale(fk, fk);
  paintPosterOnLogicalCanvas(
    canvas: canvas,
    w: ratio.logicalW,
    h: ratio.logicalH,
    poster: poster,
    mainCover: mainCover,
    bgPhoto: bgPhoto,
    subjectPhoto: subjectPhoto,
    cardImages: cardImages,
    playing: false,
    animTime: 0.0,
    lowPerfMode: false,
  );
  final pic = rec.endRecording();
  final img = await pic.toImage(ew, eh);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  pic.dispose();
  img.dispose();
  return bd?.buffer.asUint8List();
}
