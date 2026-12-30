import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/theme.dart';

class TemplateMeta {
  final String id;
  final String title;
  final String subtitle;
  const TemplateMeta(this.id, this.title, this.subtitle);
}

const List<TemplateMeta> allTemplates = [
  TemplateMeta('classic', 'Biasa', 'Pemutar vertikal liquid glass'),
  TemplateMeta('wide', 'Lebar', 'Kartu lebar, spektrum, dan pantulan air'),
  TemplateMeta('control', 'Kontrol', 'Kartu pusat kontrol dengan volume & perangkat'),
  TemplateMeta('showcase', 'Showcase', 'Banner 16:9 dengan gelombang suara & lencana'),
  TemplateMeta('drip', 'Vinyl Drip', 'Kartu gelap, piringan hitam berputar & lelehan'),
  TemplateMeta('cassette', 'Kaset Retro', 'Kaset analog klasik dengan gulungan pita berputar'),
  TemplateMeta('neon', 'Neon Pulse', 'Cincin spektrum bercahaya neon futuristik'),
  TemplateMeta('polaroid', 'Polaroid', 'Bingkai foto instan dengan selotip & teks bersih'),
];

class TemplatePainter extends CustomPainter {
  final ProjectItem project;
  final double t;
  final double duration;
  final bool playing;
  final List<double> levels;
  final double beatScale;
  final double animTime;
  final double particleTime;
  final ui.Image? coverImage;
  final ui.Image? bgVideoImage;
  final ui.Image? coverVideoImage;
  final bool lowPerfMode;
  final bool reduceBlur;
  final bool hasLiveBgVideo;

  TemplatePainter({
    required this.project,
    required this.t,
    required this.duration,
    required this.playing,
    required this.levels,
    required this.beatScale,
    required this.animTime,
    this.particleTime = -1.0,
    this.coverImage,
    this.bgVideoImage,
    this.coverVideoImage,
    this.lowPerfMode = false,
    this.reduceBlur = false,
    this.hasLiveBgVideo = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final logicalW = project.landscape ? 960.0 : 540.0;
    final logicalH = project.landscape ? 540.0 : 960.0;
    final fk = size.width / logicalW;
    canvas.save();
    canvas.scale(fk, size.height / logicalH);
    paintTemplateOn540x960(
      canvas: canvas,
      project: project,
      t: t,
      duration: duration,
      playing: playing,
      levels: levels,
      beatScale: beatScale,
      animTime: animTime,
      particleTime: particleTime,
      fk: fk,
      coverImage: coverImage,
      bgVideoImage: bgVideoImage,
      coverVideoImage: coverVideoImage,
      lowPerfMode: lowPerfMode || reduceBlur,
      hasLiveBgVideo: hasLiveBgVideo,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TemplatePainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.duration != duration ||
      oldDelegate.playing != playing ||
      oldDelegate.beatScale != beatScale ||
      oldDelegate.animTime != animTime ||
      oldDelegate.particleTime != particleTime ||
      oldDelegate.coverImage != coverImage ||
      oldDelegate.bgVideoImage != bgVideoImage ||
      oldDelegate.coverVideoImage != coverVideoImage ||
      oldDelegate.lowPerfMode != lowPerfMode ||
      oldDelegate.reduceBlur != reduceBlur ||
      oldDelegate.hasLiveBgVideo != hasLiveBgVideo ||
      oldDelegate.project.tpl != project.tpl ||
      oldDelegate.project.landscape != project.landscape ||
      oldDelegate.project.zoom != project.zoom ||
      oldDelegate.project.updated != project.updated;
}

Offset defaultLyricsCenterForTemplate(String tpl, bool landscape) {
  if (landscape) {
    return switch (tpl) {
      'wide' => const Offset(480, 102),
      'showcase' => const Offset(480, 472),
      _ => const Offset(480, 478),
    };
  }
  return switch (tpl) {
    'wide' => const Offset(270, 214),
    'control' => const Offset(270, 774),
    'showcase' => const Offset(270, 710),
    'drip' => const Offset(270, 738),
    'cassette' => const Offset(270, 766),
    'neon' => const Offset(270, 868),
    'polaroid' => const Offset(270, 824),
    'classic' => const Offset(270, 882),
    _ => const Offset(270, 830),
  };
}

bool hitTestProjectLyrics(Offset localPos, Size boxSize, ProjectItem p) {
  if (!p.lyricsOn || p.lyrics.isEmpty || boxSize.width <= 0 || boxSize.height <= 0) {
    return false;
  }
  final cW = p.landscape ? 960.0 : 540.0;
  final cH = p.landscape ? 540.0 : 960.0;
  final k = math.min(boxSize.width / cW, boxSize.height / cH);
  final ox = (boxSize.width - cW * k) / 2;
  final oy = (boxSize.height - cH * k) / 2;
  final pt = Offset((localPos.dx - ox) / k, (localPos.dy - oy) / k);
  final def = defaultLyricsCenterForTemplate(p.tpl, p.landscape);
  final center = Offset(def.dx + p.lyricsOffsetX * cW, def.dy + p.lyricsOffsetY * cH);
  return (pt.dx - center.dx).abs() <= 210 * p.lyricsScale && (pt.dy - center.dy).abs() <= 68 * p.lyricsScale;
}

double _cardZoomFadeScale(ProjectItem p, double t, double dur) {
  double s = 1.0;
  if (p.cardZoomIn > 0.02 && t < p.cardZoomIn) {
    final u = (t / p.cardZoomIn).clamp(0.0, 1.0);
    final ease = 1.0 - math.pow(1.0 - u, 3).toDouble();
    s *= 0.70 + 0.30 * ease;
  }
  if (p.cardZoomOut > 0.02 && dur > 0.0 && (dur - t) < p.cardZoomOut) {
    final u = ((dur - t) / p.cardZoomOut).clamp(0.0, 1.0);
    final ease = 1.0 - math.pow(1.0 - u, 3).toDouble();
    s *= 0.70 + 0.30 * ease;
  }
  return s;
}

/// Renders any template into a logical 540x960 (portrait) or 960x540 (landscape) canvas.
/// Shared identically between Live Editor Preview and Hardware MP4 Export.
void paintTemplateOn540x960({
  required Canvas canvas,
  required ProjectItem project,
  required double t,
  required double duration,
  required bool playing,
  required List<double> levels,
  required double beatScale,
  required double animTime,
  double particleTime = -1.0,
  required double fk,
  ui.Image? coverImage,
  ui.Image? bgVideoImage,
  ui.Image? coverVideoImage,
  bool lowPerfMode = false,
  bool hasLiveBgVideo = false,
}) {
  final isLand = project.landscape;
  final cW = isLand ? 960.0 : 540.0;
  final cH = isLand ? 540.0 : 960.0;

  if (isLand) {
    // Draw full 960x540 landscape outer background first without portrait clipping
    final bg = project.bg.clamp(0, bgColors.length - 1);
    final blr = project.blur;
    if (!hasLiveBgVideo || bg != 0) {
      final baseColor = (project.tpl == 'wide' || project.tpl == 'showcase')
          ? (bg > 0 ? bgColors[bg] : const Color(0xFF050506))
          : bgColors[bg];
      canvas.drawRect(const Rect.fromLTWH(0, 0, 960, 540), Paint()..color = baseColor);
      if (bg == 0 && project.tpl != 'showcase') {
        final img = bgVideoImage ?? coverVideoImage ?? coverImage;
        if (img != null && !(project.tpl == 'classic' && project.style == 'flat' && bgVideoImage == null)) {
          _drawImageBlurredFull(canvas, img, project.bgCrop, blr, 0.78, 1.3, const Rect.fromLTWH(0, 0, 960, 540), lowPerfMode);
        }
      }
      if (project.tpl == 'wide') {
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 960, 540),
          Paint()
            ..shader = ui.Gradient.linear(
              const Offset(0, 0),
              const Offset(0, 540),
              const [Color(0x40000000), Color(0x8C000000), Color(0xF2000000)],
              const [0.0, 0.55, 1.0],
            ),
        );
      } else if (project.tpl != 'showcase') {
        canvas.drawRect(const Rect.fromLTWH(0, 0, 960, 540), Paint()..color = const Color(0x36000000));
      }
    }
    // Transform foreground card cleanly into 960x540 landscape stage
    canvas.save();
    final scale = switch (project.tpl) {
      'classic' => 0.56,
      'wide' => 0.88,
      'control' => 1.05,
      'showcase' => 1.778,
      'drip' => 1.06,
      'cassette' => 1.06,
      'neon' => 0.82,
      'polaroid' => 0.78,
      _ => 0.58,
    };
    final yOffset = project.tpl == 'wide' ? 42.0 : 0.0;
    canvas.translate(
      480 + project.cardX * 960.0,
      270 + yOffset + project.cardY * 540.0,
    );
    canvas.scale(scale, scale);
    canvas.translate(-270, -480);
  }

  final skipOuter = isLand || hasLiveBgVideo;
  final covFrame = (project.coverMode == 'video' || project.coverMode == 'live')
      ? (coverVideoImage ?? coverImage)
      : coverImage;
  final effBeatScale = beatScale * _cardZoomFadeScale(project, t, duration);
  switch (project.tpl) {
    case 'wide':
      _paintWide(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
    case 'control':
      _paintControl(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
    case 'showcase':
      _paintShowcase(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
    case 'drip':
      _paintDrip(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
    case 'cassette':
      _paintCassette(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
    case 'neon':
      _paintNeon(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
    case 'polaroid':
      _paintPolaroid(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
    case 'classic':
    default:
      _paintClassic(canvas, project, t, duration, playing, levels, effBeatScale, animTime, fk, covFrame, bgVideoImage, lowPerfMode, skipOuter);
      break;
  }

  if (isLand) {
    canvas.restore();
  }

  // Particle layer across full viewport
  if (project.particleType != 'none') {
    final pt = particleTime >= 0 ? particleTime : animTime;
    _paintParticles(canvas, project, cW, cH, pt, animTime, playing, levels, lowPerfMode);
  }

  // Automatic / Editable Lyrics layer (initial position follows template, freely draggable)
  if (project.lyricsOn && project.lyrics.isNotEmpty) {
    _paintLyrics(canvas, project, t, cW, cH, animTime);
  }

  // Video Fade In / Fade Out overlay
  double fadeAlpha = 0.0;
  if (project.vidFadeIn > 0 && t < project.vidFadeIn) {
    fadeAlpha = (1.0 - (t / project.vidFadeIn)).clamp(0.0, 1.0);
  }
  if (project.vidFadeOut > 0 && duration > 0 && (duration - t) < project.vidFadeOut) {
    fadeAlpha = math.max(fadeAlpha, (1.0 - ((duration - t) / project.vidFadeOut)).clamp(0.0, 1.0));
  }
  if (fadeAlpha > 0.002) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, cW, cH),
      Paint()..color = Color.fromRGBO(0, 0, 0, fadeAlpha),
    );
  }
}

void _drawImageBlurredFull(
  Canvas c,
  ui.Image img,
  BgCrop? crop,
  double blur,
  double brightness,
  double saturation,
  Rect target,
  bool lowPerfMode,
) {
  final iw = img.width.toDouble();
  final ih = img.height.toDouble();
  if (iw <= 0 || ih <= 0) return;
  c.save();
  c.clipRect(target);
  final z = math.max(1.0, crop?.z ?? 1.0);
  final px = crop?.x ?? 0.5;
  final py = crop?.y ?? 0.5;
  final sc = math.max(target.width / iw, target.height / ih) * z;
  final dw = iw * sc;
  final dh = ih * sc;
  final drawRect = Rect.fromLTWH(
    target.left + (target.width - dw) * px,
    target.top + (target.height - dh) * py,
    dw,
    dh,
  );
  final effectiveBlur = lowPerfMode ? blur * 0.45 : blur;
  final p = Paint()..filterQuality = lowPerfMode ? FilterQuality.low : FilterQuality.medium;
  if (effectiveBlur >= 1.0) {
    p.imageFilter = ui.ImageFilter.blur(
      sigmaX: effectiveBlur * 0.65,
      sigmaY: effectiveBlur * 0.65,
      tileMode: TileMode.clamp,
    );
  }
  p.colorFilter = ColorFilter.matrix(_satBrightMatrix(saturation, brightness));
  c.drawImageRect(img, Rect.fromLTWH(0, 0, iw, ih), drawRect, p);
  c.restore();
}

void _drawImageCover(Canvas c, ui.Image im, Rect dst, {Paint? paint, BgCrop? crop}) {
  final iw = im.width.toDouble();
  final ih = im.height.toDouble();
  if (iw <= 0 || ih <= 0) return;
  final z = math.max(1.0, crop?.z ?? 1.0);
  final px = crop?.x ?? 0.5;
  final py = crop?.y ?? 0.5;
  final s = math.max(dst.width / iw, dst.height / ih) * z;
  final dw = iw * s;
  final dh = ih * s;
  final dx = dst.left + (dst.width - dw) * px;
  final dy = dst.top + (dst.height - dh) * py;
  c.drawImageRect(
    im,
    Rect.fromLTWH(0, 0, iw, ih),
    Rect.fromLTWH(dx, dy, dw, dh),
    paint ?? (Paint()..filterQuality = FilterQuality.medium),
  );
}

/// Draws cover media with cropped aspect-preserved Live/Video framing, transitions, moving glare, and rotating rim light.
void _drawCoverMedia(
  Canvas c,
  ProjectItem p,
  Rect covRect,
  RRect? covRR,
  ui.Image? cover,
  double mt,
  double iconSize,
  double labelSize,
  bool flat,
) {
  c.save();
  if (covRR != null) {
    c.clipRRect(covRR);
  } else {
    c.clipRect(covRect);
  }

  if (cover == null) {
    _drawPlaceholderCover(c, covRect, iconSize, labelSize, flat);
  } else {
    double extraZoom = 1.0;
    double tx = 0.0;
    double ty = 0.0;
    double fadeOp = 1.0;
    double flashOp = 0.0;

    if (p.coverMode == 'video' || p.coverMode == 'live') {
      final cyclePos = (mt % 6.0);
      if (cyclePos < 0.55 && p.coverTransition != 'none') {
        final u = (cyclePos / 0.55).clamp(0.0, 1.0);
        switch (p.coverTransition) {
          case 'zoom':
            extraZoom *= (1.18 - u * 0.18);
            break;
          case 'slide':
            tx += (1.0 - u) * covRect.width * 0.14;
            break;
          case 'flash':
            flashOp = (1.0 - u) * 0.55;
            break;
          case 'fade':
          default:
            fadeOp = (0.35 + u * 0.65).clamp(0.0, 1.0);
            break;
        }
      }
    }

    c.save();
    c.translate(covRect.center.dx + tx, covRect.center.dy + ty);
    c.scale(extraZoom, extraZoom);
    c.translate(-covRect.center.dx, -covRect.center.dy);
    final imgP = Paint()..filterQuality = FilterQuality.medium;
    if (fadeOp < 0.99) imgP.color = Color.fromRGBO(255, 255, 255, fadeOp);
    _drawImageCover(c, cover, covRect, paint: imgP, crop: p.coverCrop);
    c.restore();

    if (flashOp > 0.01) {
      c.drawRect(covRect, Paint()..color = Colors.white.withOpacity(flashOp));
    }
  }

  // Animated moving specular glare ("silau gerak") across cover art
  if (p.coverGlare > 0.02) {
    final g = p.coverGlare.clamp(0.0, 1.0);
    final sweep = ((mt * 0.45) % 1.8) - 0.4;
    final x0 = covRect.left + covRect.width * sweep;
    final y0 = covRect.top + covRect.height * (sweep * 0.7);
    final span = math.max(covRect.width, covRect.height) * 0.48;
    c.drawRect(
      covRect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x0 - span, y0 - span),
          Offset(x0 + span, y0 + span),
          [
            Colors.transparent,
            Colors.white.withOpacity(0.14 * g),
            Colors.white.withOpacity(0.46 * g),
            Colors.white.withOpacity(0.14 * g),
            Colors.transparent,
          ],
          const [0.0, 0.34, 0.50, 0.66, 1.0],
        ),
    );
  }
  c.restore();

  // Thin rotating glowing light border orbiting the cover edge
  if (p.coverRimGlow) {
    final rimCol = Color(p.coverRimColor);
    final glowShape = covRR ?? RRect.fromRectAndRadius(covRect, Radius.zero);
    final shader = SweepGradient(
      center: Alignment.center,
      colors: [
        Colors.transparent,
        rimCol.withOpacity(0.22),
        rimCol,
        Colors.white,
        rimCol.withOpacity(0.22),
        Colors.transparent,
        Colors.transparent,
      ],
      stops: const [0.0, 0.14, 0.24, 0.28, 0.34, 0.45, 1.0],
      transform: GradientRotation(mt * 2.4),
    ).createShader(covRect);
    c.drawRRect(
      glowShape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..shader = shader,
    );
  }
}

void _drawHeart(Canvas c, Offset center, double r, Paint p) {
  final path = Path()
    ..moveTo(center.dx, center.dy + r * 0.85)
    ..cubicTo(
      center.dx - r * 1.4,
      center.dy + r * 0.1,
      center.dx - r * 0.9,
      center.dy - r * 0.95,
      center.dx,
      center.dy - r * 0.3,
    )
    ..cubicTo(
      center.dx + r * 0.9,
      center.dy - r * 0.95,
      center.dx + r * 1.4,
      center.dy + r * 0.1,
      center.dx,
      center.dy + r * 0.85,
    )
    ..close();
  c.drawPath(path, p);
}

void _paintParticles(
  Canvas c,
  ProjectItem p,
  double cW,
  double cH,
  double pt,
  double mt,
  bool playing,
  List<double> lv,
  bool lowPerfMode,
) {
  final baseCount = switch (p.particleType) {
    'bokeh' => 16,
    'notes' => 18,
    'bubbles' => 22,
    _ => 28,
  };
  final count = (baseCount * p.particleAmt * (lowPerfMode ? 0.55 : 1.0)).round().clamp(4, 42);
  final rng = math.Random(1337 + p.particleType.hashCode);
  final bassVal = (playing && lv.isNotEmpty) ? lv[0] : 0.0;
  final bassPulse = p.particleBass ? bassVal * 0.55 : 0.0;

  for (int i = 0; i < count; i++) {
    final x0 = rng.nextDouble();
    final y0 = rng.nextDouble();
    final ang = rng.nextDouble() * math.pi * 2;
    final spd = 0.05 + rng.nextDouble() * 0.10;
    final sz = (2.2 + rng.nextDouble() * 4.5) * (1.0 + bassPulse * 0.35);
    final phase = (y0 + pt * spd) % 1.0;
    final wobble = math.sin(mt * 1.5 + i) * 14.0;

    late double px;
    late double py;
    switch (p.particleDir) {
      case 'up':
        px = x0 * cW + wobble;
        py = (1.0 - phase) * cH;
        break;
      case 'left':
        px = (1.0 - phase) * cW;
        py = x0 * cH + wobble;
        break;
      case 'right':
        px = phase * cW;
        py = x0 * cH + wobble;
        break;
      case 'diagonal':
        px = ((x0 + pt * spd * 0.75) % 1.0) * cW;
        py = phase * cH;
        break;
      case 'spread':
        final rad = phase * math.max(cW, cH) * 0.62;
        px = cW * 0.5 + math.cos(ang) * rad;
        py = cH * 0.5 + math.sin(ang) * rad;
        break;
      case 'down':
      default:
        px = x0 * cW + wobble;
        py = phase * cH;
        break;
    }

    px = (px % cW + cW) % cW;
    py = (py % cH + cH) % cH;
    final alpha = (math.sin(phase * math.pi) * (0.38 + p.particleAmt * 0.44 + bassPulse * 0.28)).clamp(0.05, 0.90);

    switch (p.particleType) {
      case 'snow':
        c.drawCircle(Offset(px, py), sz, Paint()..color = Colors.white.withOpacity(alpha));
        break;
      case 'bubbles':
        final r = sz * 1.9;
        c.drawCircle(
          Offset(px, py),
          r,
          Paint()
            ..color = Colors.white.withOpacity(alpha * 0.16),
        );
        c.drawCircle(
          Offset(px, py),
          r,
          Paint()
            ..color = const Color(0xFFBCEBFF).withOpacity(alpha * 0.78)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        c.drawCircle(Offset(px - r * 0.35, py - r * 0.35), r * 0.22, Paint()..color = Colors.white.withOpacity(alpha * 0.85));
        break;
      case 'stars':
        final col = i.isEven ? const Color(0xFFFFE57F) : Colors.white;
        _drawStar(c, px, py, sz * 1.6, col.withOpacity(alpha));
        break;
      case 'hearts':
        final col = i % 3 == 0 ? const Color(0xFFFF6B9D) : const Color(0xFFFFB3C6);
        _drawHeart(c, Offset(px, py), sz * 1.5, Paint()..color = col.withOpacity(alpha));
        break;
      case 'leaves':
        c.save();
        c.translate(px, py);
        c.rotate(mt * 1.4 + i);
        final leaf = Path()
          ..moveTo(-sz * 1.5, 0)
          ..quadraticBezierTo(0, -sz * 1.2, sz * 1.5, 0)
          ..quadraticBezierTo(0, sz * 1.2, -sz * 1.5, 0)
          ..close();
        c.drawPath(leaf, Paint()..color = (i.isEven ? const Color(0xFF7BE08B) : const Color(0xFFBCEB8A)).withOpacity(alpha));
        c.restore();
        break;
      case 'sparks':
        final col = i.isEven ? const Color(0xFFFFB24D) : const Color(0xFFFFE09E);
        c.drawCircle(Offset(px, py), sz * 0.9, Paint()..color = col.withOpacity(alpha));
        break;
      case 'bokeh':
        final r = 10.0 + sz * 4.0;
        final col = i % 3 == 0 ? const Color(0xFF9AC5FF) : (i % 3 == 1 ? const Color(0xFFFFCBA4) : Colors.white);
        c.drawCircle(Offset(px, py), r, Paint()..color = col.withOpacity(alpha * 0.28));
        break;
      case 'notes':
        final sym = i.isEven ? '♪' : '♫';
        _drawText(
          c,
          sym,
          Offset(px, py),
          TextStyle(color: Colors.white.withOpacity(alpha), fontSize: 13 + sz * 1.5, fontWeight: FontWeight.w700),
        );
        break;
      case 'petals':
        c.save();
        c.translate(px, py);
        c.rotate(mt * 1.6 + i);
        c.drawOval(
          Rect.fromCenter(center: Offset.zero, width: sz * 2.2, height: sz * 1.15),
          Paint()..color = const Color(0xFFFFB7CE).withOpacity(alpha),
        );
        c.restore();
        break;
    }
  }
}

void _paintLyrics(
  Canvas c,
  ProjectItem p,
  double t,
  double cW,
  double cH,
  double mt,
) {
  LyricLine? active;
  for (final l in p.lyrics) {
    if (t >= l.start && t <= l.end && l.text.trim().isNotEmpty) {
      active = l;
      break;
    }
  }
  if (active == null) return;

  final dur = math.max(0.2, active.end - active.start);
  final elapsed = (t - active.start).clamp(0.0, dur);
  final rem = (active.end - t).clamp(0.0, dur);
  final u = (elapsed / dur).clamp(0.0, 1.0);

  double op = 1.0;
  double dy = 0.0;
  double sc = p.lyricsScale.clamp(0.6, 1.8);
  String displayText = active.text.trim();

  final fadeIn = (elapsed / 0.24).clamp(0.0, 1.0);
  final fadeOut = (rem / 0.22).clamp(0.0, 1.0);
  final envAlpha = math.min(fadeIn, fadeOut);

  switch (p.lyricsAnim) {
    case 'fade':
      op = envAlpha;
      break;
    case 'slide_up':
      op = envAlpha;
      final ease = 1.0 - math.pow(1.0 - fadeIn, 3).toDouble();
      dy = (1.0 - ease) * 22.0;
      break;
    case 'typing':
      op = fadeOut;
      final count = (displayText.length * (u / 0.80).clamp(0.0, 1.0)).ceil().clamp(1, displayText.length);
      displayText = displayText.substring(0, count);
      break;
    case 'pop':
      op = envAlpha;
      final popU = (elapsed / 0.26).clamp(0.0, 1.0);
      final overshoot = popU < 0.6
          ? (0.65 + (popU / 0.6) * 0.47)
          : (1.12 - ((popU - 0.6) / 0.4) * 0.12);
      sc *= overshoot;
      break;
    case 'karaoke':
    default:
      op = envAlpha;
      break;
  }

  final def = defaultLyricsCenterForTemplate(p.tpl, p.landscape);
  final center = Offset(def.dx + p.lyricsOffsetX * cW, def.dy + p.lyricsOffsetY * cH + dy);
  final baseColor = Color(p.lyricsColor).withOpacity(op.clamp(0.0, 1.0));
  final fontSize = p.landscape ? 22.0 : 25.0;
  const shadows = [Shadow(color: Color(0xCC000000), offset: Offset(0, 2), blurRadius: 10)];

  late TextSpan span;
  if (p.lyricsAnim == 'karaoke') {
    final words = displayText.split(RegExp(r'\s+'));
    final activeWordIdx = (u * words.length).floor().clamp(0, math.max(0, words.length - 1));
    final children = <InlineSpan>[];
    for (int i = 0; i < words.length; i++) {
      final lit = i <= activeWordIdx;
      final isCur = i == activeWordIdx;
      children.add(TextSpan(
        text: i == 0 ? words[i] : ' ${words[i]}',
        style: TextStyle(
          color: lit
              ? (isCur ? const Color(0xFFFFE066).withOpacity(op) : baseColor)
              : baseColor.withOpacity((op * 0.42).clamp(0.0, 1.0)),
          fontSize: isCur ? fontSize * 1.06 : fontSize,
          fontWeight: FontWeight.w800,
          shadows: shadows,
        ),
      ));
    }
    span = TextSpan(children: children);
  } else {
    span = TextSpan(
      text: displayText,
      style: TextStyle(
        color: baseColor,
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        shadows: shadows,
      ),
    );
  }

  final tp = TextPainter(
    text: span,
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    maxLines: 3,
  )..layout(maxWidth: cW * 0.84 / sc);

  c.save();
  c.translate(center.dx, center.dy);
  c.scale(sc, sc);
  final pillRect = Rect.fromCenter(center: Offset.zero, width: tp.width + 28, height: tp.height + 16);
  c.drawRRect(
    RRect.fromRectAndRadius(pillRect, const Radius.circular(14)),
    Paint()..color = Colors.black.withOpacity((0.42 * op).clamp(0.0, 0.5)),
  );
  tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
  c.restore();
}

void _drawBgVideoOrCover(
  Canvas c,
  ui.Image? bgv,
  ui.Image? cover,
  BgCrop? crop,
  double blur,
  double brightness,
  double saturation,
  double extraScale,
  Rect target,
  bool lowPerfMode,
) {
  final img = bgv ?? cover;
  if (img == null) return;
  final iw = img.width.toDouble();
  final ih = img.height.toDouble();
  if (iw <= 0 || ih <= 0) return;

  c.save();
  c.clipRect(target);
  if (extraScale != 1.0) {
    c.translate(270, 480);
    c.scale(extraScale, extraScale);
    c.translate(-270, -480);
  }

  Rect drawRect;
  if (bgv != null) {
    final z = math.max(1.0, crop?.z ?? 1.0);
    final px = crop?.x ?? 0.5;
    final py = crop?.y ?? 0.5;
    final sc = math.max(540.0 / iw, 960.0 / ih) * z;
    final dw = iw * sc;
    final dh = ih * sc;
    drawRect = Rect.fromLTWH((540.0 - dw) * px, (960.0 - dh) * py, dw, dh);
  } else {
    final expand = 60.0;
    const dst = Rect.fromLTWH(-60, -60, 660, 1080);
    final s = math.max(dst.width / iw, dst.height / ih);
    final dw = iw * s;
    final dh = ih * s;
    drawRect = Rect.fromLTWH(
      dst.left + (dst.width - dw) / 2 - (expand * 0),
      dst.top + (dst.height - dh) / 2,
      dw,
      dh,
    );
  }

  final effectiveBlur = lowPerfMode ? blur * 0.45 : blur;
  final p = Paint()..filterQuality = lowPerfMode ? FilterQuality.low : FilterQuality.medium;
  if (effectiveBlur >= 1.0) {
    p.imageFilter = ui.ImageFilter.blur(
      sigmaX: effectiveBlur * 0.65,
      sigmaY: effectiveBlur * 0.65,
      tileMode: TileMode.clamp,
    );
  }
  p.colorFilter = ColorFilter.matrix(_satBrightMatrix(saturation, brightness));
  c.drawImageRect(img, Rect.fromLTWH(0, 0, iw, ih), drawRect, p);
  c.restore();
}

List<double> _satBrightMatrix(double sat, double bright) {
  final invSat = 1.0 - sat;
  const rWeight = 0.2126;
  const gWeight = 0.7152;
  const bWeight = 0.0722;
  final r = rWeight * invSat;
  final g = gWeight * invSat;
  final b = bWeight * invSat;
  return [
    (r + sat) * bright, g * bright, b * bright, 0, 0,
    r * bright, (g + sat) * bright, b * bright, 0, 0,
    r * bright, g * bright, (b + sat) * bright, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

void _swayXf(Canvas c, ProjectItem p, double t, double cx, double cy) {
  if (!p.sway) return;
  final a = p.swayAmt;
  final w = t;
  final dx = (math.sin(w * 1.15) * 0.7 + math.sin(w * 2.3 + 1.3) * 0.3) * 16 * a;
  final dy = (math.sin(w * 0.85 + 1.9) * 0.7 + math.sin(w * 1.9 + 0.4) * 0.3) * 12 * a;
  final rot = (math.sin(w * 0.95 + 0.6) * 0.7 + math.sin(w * 2.1) * 0.3) * 0.04 * a;
  c.translate(cx + dx, cy + dy);
  c.rotate(rot);
  c.translate(-cx, -cy);
}

void _drawMarqueeText(
  Canvas c,
  String text,
  double x,
  double yBaseline,
  double maxW,
  double mt,
  TextStyle style, {
  List<Shadow>? shadows,
}) {
  final effectiveStyle = shadows != null ? style.copyWith(shadows: shadows) : style;
  final tp = TextPainter(
    text: TextSpan(text: text, style: effectiveStyle),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final yTop = yBaseline - tp.height * 0.82;
  if (tp.width <= maxW) {
    tp.paint(c, Offset(x, yTop));
    return;
  }
  const gap = 64.0;
  const speed = 46.0;
  const hold = 1.4;
  final cycle = tp.width + gap;
  final per = cycle / speed + hold;
  final ph = mt % per;
  final off = ph < hold ? 0.0 : (ph - hold) * speed;
  c.save();
  c.clipRect(Rect.fromLTWH(x - 2, yTop - 6, maxW + 4, tp.height + 14));
  tp.paint(c, Offset(x - off, yTop));
  tp.paint(c, Offset(x - off + cycle, yTop));
  c.restore();
}

void _drawText(
  Canvas c,
  String text,
  Offset pos,
  TextStyle style, {
  TextAlign align = TextAlign.left,
  double? maxWidth,
}) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textAlign: align,
    maxLines: 1,
    ellipsis: maxWidth != null ? '…' : null,
  )..layout(maxWidth: maxWidth ?? double.infinity);
  double dx = pos.dx;
  if (align == TextAlign.center) dx -= tp.width / 2;
  if (align == TextAlign.right) dx -= tp.width;
  tp.paint(c, Offset(dx, pos.dy - tp.height * 0.82));
}

void _drawTransportIcon(Canvas c, String kind, double x, double y, double s, Color color) {
  final pFill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  final pStroke = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(3.5, s * 0.14)
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  if (kind == 'pause') {
    for (final o in [-0.4, 0.14]) {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x + s * o, y - s * 0.5, s * 0.26, s), Radius.circular(s * 0.12)),
        pFill,
      );
    }
    return;
  }
  final path = Path();
  if (kind == 'play') {
    path
      ..moveTo(x - s * 0.34, y - s * 0.5)
      ..lineTo(x + s * 0.52, y)
      ..lineTo(x - s * 0.34, y + s * 0.5)
      ..close();
  } else {
    final w = s * 0.5;
    final h = s * 0.42;
    final dir = kind == 'prev' ? -1.0 : 1.0;
    for (int i = 0; i < 2; i++) {
      final tip = dir < 0 ? x - s * 0.5 + i * w : x + i * w;
      final base = tip - dir * w;
      path
        ..moveTo(tip, y)
        ..lineTo(base, y - h)
        ..lineTo(base, y + h)
        ..close();
    }
  }
  c.drawPath(path, pFill);
  c.drawPath(path, pStroke);
}

void _drawSkipControlIcon(Canvas c, String kind, double x, double y, double s, Color color) {
  // Single-bar |◀ or ▶| style like iOS Control Center (Foto 1)
  final pFill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  if (kind == 'pause') {
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x - s * 0.36, y - s * 0.48, s * 0.24, s * 0.96), Radius.circular(s * 0.08)),
      pFill,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x + s * 0.12, y - s * 0.48, s * 0.24, s * 0.96), Radius.circular(s * 0.08)),
      pFill,
    );
    return;
  }
  if (kind == 'play') {
    final p = Path()
      ..moveTo(x - s * 0.34, y - s * 0.5)
      ..lineTo(x + s * 0.5, y)
      ..lineTo(x - s * 0.34, y + s * 0.5)
      ..close();
    c.drawPath(p, pFill);
    return;
  }
  final dir = kind == 'prev' ? -1.0 : 1.0;
  final barX = dir < 0 ? x - s * 0.42 : x + s * 0.28;
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(barX, y - s * 0.38, s * 0.14, s * 0.76), Radius.circular(s * 0.05)),
    pFill,
  );
  final tip = dir < 0 ? x - s * 0.28 : x + s * 0.28;
  final base = dir < 0 ? x + s * 0.38 : x - s * 0.38;
  final p = Path()
    ..moveTo(tip, y)
    ..lineTo(base, y - s * 0.38)
    ..lineTo(base, y + s * 0.38)
    ..close();
  c.drawPath(p, pFill);
}

void _drawSpeaker(Canvas c, double x, double y, bool waves, Color color) {
  final pFill = Paint()..color = color;
  final pStroke = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round;
  final path = Path()
    ..moveTo(x - 8, y - 4)
    ..lineTo(x - 3, y - 4)
    ..lineTo(x + 4, y - 10)
    ..lineTo(x + 4, y + 10)
    ..lineTo(x - 3, y + 4)
    ..lineTo(x - 8, y + 4)
    ..close();
  c.drawPath(path, pFill);
  if (waves) {
    c.drawArc(Rect.fromCircle(center: Offset(x + 4, y), radius: 8), -0.9, 1.8, false, pStroke);
    c.drawArc(Rect.fromCircle(center: Offset(x + 4, y), radius: 14), -0.9, 1.8, false, pStroke);
  }
}

void _drawStar(Canvas c, double x, double y, double r, Color color) {
  final path = Path();
  for (int i = 0; i < 10; i++) {
    final a = -math.pi / 2 + i * math.pi / 5;
    final q = i % 2 == 1 ? r * 0.45 : r;
    final px = x + math.cos(a) * q;
    final py = y + math.sin(a) * q;
    if (i == 0) path.moveTo(px, py);
    else path.lineTo(px, py);
  }
  path.close();
  c.drawPath(path, Paint()..color = color);
}

void _drawResoniaPill(Canvas c, double cx, double cy, double s) {
  c.save();
  c.translate(cx - 270 * s, cy - 863 * s);
  c.scale(s, s);
  final pillRR = RRect.fromRectAndRadius(const Rect.fromLTWH(185, 838, 170, 50), const Radius.circular(25));
  c.drawRRect(pillRR, Paint()..color = const Color(0x29FFFFFF));
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(185.5, 838.5, 169, 49), const Radius.circular(24.5)),
    Paint()
      ..color = const Color(0x59FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
  final st = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5
    ..strokeCap = StrokeCap.round;
  c.drawArc(Rect.fromCircle(center: const Offset(220, 861), radius: 13), 3.65, 2.12, false, st);
  c.drawArc(Rect.fromCircle(center: const Offset(220, 861), radius: 7), 3.65, 2.12, false, st);
  final tri = Path()
    ..moveTo(212, 874)
    ..lineTo(228, 874)
    ..lineTo(220, 864)
    ..close();
  c.drawPath(tri, Paint()..color = Colors.white);
  _drawText(
    c,
    'Resonia',
    const Offset(244, 869),
    const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
  );
  c.restore();
}

void _drawPlaceholderCover(Canvas c, Rect r, double iconSize, double labelSize, bool flat) {
  final p = Paint();
  if (flat) {
    p.color = const Color(0xFF4A5CF0);
  } else {
    p.shader = ui.Gradient.linear(r.topLeft, r.bottomRight, const [Color(0xFF8C9BFF), Color(0xFF2B45F5)]);
  }
  c.drawRect(r, p);
  _drawText(
    c,
    '♪',
    Offset(r.center.dx, r.center.dy + iconSize * 0.25),
    TextStyle(color: Colors.white.withOpacity(0.9), fontSize: iconSize, fontWeight: FontWeight.w700),
    align: TextAlign.center,
  );
  _drawText(
    c,
    'Tambah cover',
    Offset(r.center.dx, r.center.dy + iconSize * 0.62),
    TextStyle(color: Colors.white.withOpacity(0.9), fontSize: labelSize, fontWeight: FontWeight.w600),
    align: TextAlign.center,
  );
}

double _cardDx(ProjectItem p) => p.landscape ? 0.0 : p.cardX * 540.0;
double _cardDy(ProjectItem p) => p.landscape ? 0.0 : p.cardY * 960.0;
double _vizDx(ProjectItem p) => p.vizX * 360.0;
double _vizDy(ProjectItem p) => p.vizY * 480.0;

/* ==================== 1. TEMPLATE KLASIK ("Biasa") ==================== */
void _paintClassic(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool hasLiveBgVideo,
) {
  final flat = p.style == 'flat';
  const cx = 24.0, cy = 48.0, cw = 492.0, ch = 864.0, m = 28.0;
  const s = cw - 2 * m, l = cx + m, r = l + s;
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;

  if (!hasLiveBgVideo || bg != 0) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bgColors[bg]);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr, flat ? 0.9 : 0.8, 1.3, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      } else if (cover != null && !flat) {
        _drawBgVideoOrCover(c, null, cover, null, blr, 0.8, 1.3, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      }
    }
    if (!flat) {
      c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = const Color(0x33000000));
    }
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt * bs, zt * bs);
  c.translate(-270, -480);
  _swayXf(c, p, t, 270, 480);

  final cardRect = const Rect.fromLTWH(cx, cy, cw, ch);
  final cardRR = RRect.fromRectAndRadius(cardRect, const Radius.circular(64));

  if (!flat) {
    c.drawRRect(
      cardRR.shift(const Offset(0, 26)),
      Paint()
        ..color = const Color(0x73000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 35),
    );
    c.save();
    c.clipRRect(cardRR);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr * 0.53, 1.05, 1.5, 1.12, cardRect, lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr * 0.53, 1.05, 1.5, 1.12, cardRect, lowPerfMode);
      }
    } else {
      c.drawRect(cardRect, Paint()..color = bgColors[bg].withOpacity(0.75));
    }
    c.drawRect(cardRect, Paint()..color = const Color(0x661C1E26));
    c.drawRect(
      cardRect,
      Paint()
        ..shader = ui.Gradient.linear(
          cardRect.topLeft,
          cardRect.bottomRight,
          const [Color(0x42FFFFFF), Color(0x0AFFFFFF), Color(0x24FFFFFF)],
          const [0.0, 0.5, 1.0],
        ),
    );
    c.drawRect(
      cardRect,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(120, 80),
          320,
          const [Color(0x4DFFFFFF), Color(0x00FFFFFF)],
        ),
    );
    c.restore();

    c.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(cx + 1, cy + 1, cw - 2, ch - 2), const Radius.circular(63)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..shader = ui.Gradient.linear(
          cardRect.topLeft,
          cardRect.bottomRight,
          const [Color(0xD9FFFFFF), Color(0x1FFFFFFF), Color(0x14FFFFFF), Color(0x8CFFFFFF)],
          const [0.0, 0.35, 0.65, 1.0],
        ),
    );
  } else {
    c.drawRRect(cardRR, Paint()..color = const Color(0x1AFFFFFF));
    c.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(cx + 1, cy + 1, cw - 2, ch - 2), const Radius.circular(63)),
      Paint()
        ..color = const Color(0x29FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  // Cover art
  const yCov = cy + m;
  final covRect = const Rect.fromLTWH(l, yCov, s, s);
  final covRR = RRect.fromRectAndRadius(covRect, const Radius.circular(30));
  if (!flat) {
    c.drawRRect(
      covRR.shift(const Offset(0, 14)),
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
  }
  _drawCoverMedia(c, p, covRect, covRR, cover, mt, 150, 20, flat);

  // Title + Artist Marquee
  final txtShadow = flat ? null : const [Shadow(color: Color(0x4D000000), blurRadius: 8)];
  _drawMarqueeText(
    c,
    p.title,
    l,
    566,
    s - 110,
    mt,
    const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700),
    shadows: txtShadow,
  );
  _drawMarqueeText(
    c,
    p.artist,
    l,
    602,
    s - 110,
    mt,
    const TextStyle(color: Color(0x9EFFFFFF), fontSize: 22, fontWeight: FontWeight.w600),
    shadows: txtShadow,
  );

  // 9 spectrum bars
  c.save();
  c.translate(_vizDx(p), _vizDy(p));
  final barPaint = Paint()..color = const Color(0xD9FFFFFF);
  for (int i = 0; i < 9; i++) {
    final v = playing && i < lv.length ? lv[i] : 0.0;
    final h = 4.0 + v * 30.0;
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(r - 63 + i * 7.0, 570 - h, 4, h), const Radius.circular(2)),
      barPaint,
    );
  }
  c.restore();

  // Progress bar
  final f = d > 0 ? (t / d).clamp(0.0, 1.0) : 0.0;
  final bh = p.effectiveBarH;
  final by = 645.0 - bh / 2;
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(l, by, s, bh), Radius.circular(bh / 2)),
    Paint()..color = const Color(0x47FFFFFF),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(l, by, math.max(bh, s * f), bh), Radius.circular(bh / 2)),
    Paint()..color = Colors.white,
  );

  // Timestamps
  _drawText(
    c,
    fmtS(t),
    const Offset(l, 682),
    const TextStyle(color: Color(0xB3FFFFFF), fontSize: 15, fontWeight: FontWeight.w600),
  );
  _drawText(
    c,
    '-${fmtS(math.max(0.0, d - t))}',
    const Offset(r, 682),
    const TextStyle(color: Color(0xB3FFFFFF), fontSize: 15, fontWeight: FontWeight.w600),
    align: TextAlign.right,
  );

  // Star + Play circle + Prev/Next
  _drawStar(c, l + 34, 740, 17, const Color(0x8CFFFFFF));
  if (!flat) {
    c.drawCircle(
      const Offset(270, 748),
      48,
      Paint()
        ..color = const Color(0x4D000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }
  c.drawCircle(
    const Offset(270, 740),
    48,
    Paint()
      ..shader = flat
          ? null
          : ui.Gradient.linear(const Offset(220, 690), const Offset(320, 790), const [Color(0x57FFFFFF), Color(0x1AFFFFFF)])
      ..color = flat ? const Color(0x33FFFFFF) : Colors.white,
  );
  if (!flat) {
    c.drawCircle(
      const Offset(270, 740),
      47,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = ui.Gradient.linear(
          const Offset(222, 692),
          const Offset(318, 788),
          const [Color(0xD9FFFFFF), Color(0x1FFFFFFF), Color(0x80FFFFFF)],
          const [0.0, 0.5, 1.0],
        ),
    );
  }
  _drawTransportIcon(c, playing ? 'pause' : 'play', 272, 740, 38, Colors.white);
  _drawTransportIcon(c, 'prev', 174, 740, 44, Colors.white);
  _drawTransportIcon(c, 'next', 366, 740, 44, Colors.white);

  // Volume row
  _drawSpeaker(c, l + 14, 800, false, const Color(0xB3FFFFFF));
  _drawSpeaker(c, r - 22, 800, true, const Color(0xB3FFFFFF));
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(l + 44, 796, s - 100, 8), const Radius.circular(4)),
    Paint()..color = const Color(0x47FFFFFF),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(l + 44, 796, (s - 100) * 0.72, 8), const Radius.circular(4)),
    Paint()..color = Colors.white,
  );

  // Resonia Pill
  _drawResoniaPill(c, 270, 863, 1.0);
  c.restore();
}

/* ==================== 2. TEMPLATE LEBAR ("Wide") ==================== */
void _paintWide(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool hasLiveBgVideo,
) {
  const x = 36.0, w = 468.0, y = 309.0, h = 262.0, r = 56.0, cs = 176.0;
  const tx = x + 22 + cs + 22, rx = x + w - 26, by = y + 130, cy = y + 184;
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;

  if (!hasLiveBgVideo || bg != 0) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bg > 0 ? bgColors[bg] : const Color(0xFF050506));
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr, 0.55, 1.25, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr, 0.6, 1.35, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      }
    }
    c.drawRect(
      const Rect.fromLTWH(0, 0, 540, 960),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          const Offset(0, 960),
          const [Color(0x40000000), Color(0x8C000000), Color(0xF2000000)],
          const [0.0, 0.55, 1.0],
        ),
    );
  }

  void drawGroup(Canvas g, {bool forReflection = false}) {
    // 22 standing spectrum bars above card
    const nb = 22, bw = 6.0, gp = 5.0;
    final bx0 = 270.0 - (nb * (bw + gp) - gp) / 2;
    final specPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, y - 48),
        const Offset(0, y),
        const [Color(0x29FFFFFF), Color(0xB8FFFFFF)],
      );
    g.save();
    g.translate(_vizDx(p), _vizDy(p));
    for (int i = 0; i < nb; i++) {
      final u = i / (nb - 1) * 8;
      final i0 = u.floor();
      final i1 = math.min(8, i0 + 1);
      final f = u - i0;
      final lvv = playing && lv.length > i1 ? lv[i0] * (1 - f) + lv[i1] * f : 0.0;
      final bh = playing ? 5.0 + lvv * 36.0 * (0.65 + 0.35 * math.sin(i * 2.1 + mt * 6)) : 5.0 + 9.0 * math.sin(i * 1.3 + 0.4).abs();
      g.drawRect(Rect.fromLTWH(bx0 + i * (bw + gp), y - bh + 1, bw, bh), specPaint);
    }
    g.restore();

    const cardRect = Rect.fromLTWH(x, y, w, h);
    final cardRR = RRect.fromRectAndRadius(cardRect, const Radius.circular(r));
    if (!forReflection) {
      g.drawRRect(
        cardRR.shift(const Offset(0, 14)),
        Paint()
          ..color = const Color(0x80000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
      );
    }
    g.save();
    g.clipRRect(cardRR);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(g, bgv, null, p.bgCrop, blr * 0.45, 0.9, 1.5, 1.05, cardRect, lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(g, null, cover, null, blr * 0.45, 0.9, 1.5, 1.05, cardRect, lowPerfMode);
      }
    }
    g.drawRect(cardRect, Paint()..color = const Color(0x5C080608));
    g.drawRect(
      cardRect,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(x + 80, y + 20),
          300,
          const [Color(0x38FFFFFF), Color(0x00FFFFFF)],
        ),
    );
    g.restore();

    g.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(x + 1, y + 1, w - 2, h - 2), const Radius.circular(r - 1)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..shader = ui.Gradient.linear(
          cardRect.topLeft,
          cardRect.bottomRight,
          const [Color(0xE6FFFFFF), Color(0x24FFFFFF), Color(0x0FFFFFFF), Color(0x99FFFFFF)],
          const [0.0, 0.3, 0.7, 1.0],
        ),
    );

    const cx = x + 22, covY = y + (h - cs) / 2;
    const covRect = Rect.fromLTWH(cx, covY, cs, cs);
    final covRR = RRect.fromRectAndRadius(covRect, const Radius.circular(26));
    _drawCoverMedia(g, p, covRect, covRR, cover, mt, 84, 14, false);

    // Glowing cyan dot on cover bottom-right
    final gx = cx + cs - 30, gy = covY + cs - 26;
    final pl = 0.6 + 0.4 * math.sin(mt * 4);
    g.drawCircle(
      Offset(gx, gy),
      10,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, (4 + 3 * pl)),
    );
    g.drawCircle(Offset(gx, gy), 10, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 3);
    g.drawCircle(Offset(gx, gy), 4, Paint()..color = const Color(0xF2BEFFF5));

    // Text
    const shadow = [Shadow(color: Color(0x8C000000), blurRadius: 6)];
    _drawMarqueeText(
      g,
      p.title,
      tx,
      y + 58,
      rx - tx - 70,
      mt,
      const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700),
      shadows: shadow,
    );
    _drawMarqueeText(
      g,
      p.artist,
      tx,
      y + 84,
      rx - tx - 70,
      mt,
      const TextStyle(color: Color(0xEBFFFFFF), fontSize: 17, fontWeight: FontWeight.w600),
      shadows: shadow,
    );
    _drawText(
      g,
      'Resonia',
      const Offset(tx, y + 108),
      const TextStyle(color: Color(0x9EFFFFFF), fontSize: 16, fontWeight: FontWeight.w500, shadows: shadow),
    );

    final artTp = TextPainter(
      text: TextSpan(text: p.artist, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();
    final aw = math.min(artTp.width, rx - tx - 70);
    g.drawCircle(Offset(tx + aw + 12, y + 79), 5, Paint()..color = const Color(0xFF5AD7FF));

    // 9 mini bars
    final miniP = Paint()..color = const Color(0xD9FFFFFF);
    for (int i = 0; i < 9; i++) {
      final bh = 5.0 + (playing && i < lv.length ? lv[i] : 0.0) * 14.0 + (i % 3);
      g.drawRect(Rect.fromLTWH(rx - 62 + i * 7.0, y + 88 - bh / 2, 3, bh), miniP);
    }

    // Progress bar
    final f = d > 0 ? (t / d).clamp(0.0, 1.0) : 0.0;
    const bw2 = rx - tx;
    final bh = p.effectiveBarH;
    final barY = by + 4 - bh / 2;
    g.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(tx, barY, bw2, bh), Radius.circular(bh / 2)),
      Paint()..color = const Color(0x38FFFFFF),
    );
    g.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(tx, barY, math.max(bh, bw2 * f), bh), Radius.circular(bh / 2)),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(tx, 0),
          const Offset(tx + bw2, 0),
          const [Color(0xF2FFE2D2), Colors.white],
        ),
    );

    _drawText(
      g,
      fmtS(t),
      const Offset(tx + 42, by + 30),
      const TextStyle(color: Color(0xC7FFFFFF), fontSize: 14, fontWeight: FontWeight.w600),
      align: TextAlign.center,
    );
    _drawText(
      g,
      '-${fmtS(math.max(0.0, d - t))}',
      const Offset(tx + 175, by + 30),
      const TextStyle(color: Color(0xC7FFFFFF), fontSize: 14, fontWeight: FontWeight.w600),
      align: TextAlign.center,
    );

    _drawTransportIcon(g, 'prev', tx + 42, cy, 28, Colors.white);
    _drawTransportIcon(g, playing ? 'pause' : 'play', tx + 109, cy, 34, Colors.white);
    _drawTransportIcon(g, 'next', tx + 175, cy, 28, Colors.white);

    _drawResoniaPill(g, tx + 111, y + 226, 0.68);
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt, zt);
  c.translate(-270, -480);

  const pv = y + h / 2;
  c.translate(270, pv);
  c.scale(bs, bs);
  c.translate(-270, -pv);
  _swayXf(c, p, t, 270, pv);

  // Record card once and draw both upright and rippled reflection!
  final rec = ui.PictureRecorder();
  final gc = Canvas(rec);
  drawGroup(gc);
  final pic = rec.endRecording();
  c.drawPicture(pic);

  // Water reflection below yb = y + h (toggleable on Wide template!)
  if (p.waterReflect) {
    const yb = y + h;
    final rh = lowPerfMode ? 240.0 : 300.0;
    final step = lowPerfMode ? 6.0 : 3.0;
    for (double k = 0; k < rh; k += step) {
      final fr = k / rh;
      final amp = 1.5 + fr * 16.0;
      final dx = (math.sin(k * 0.085 + mt * 2.4) * 0.65 + math.sin(k * 0.21 - mt * 3.1) * 0.35) * amp;
      final alpha = math.pow(1.0 - fr, 1.7).toDouble() * 0.62;
      c.save();
      c.clipRect(Rect.fromLTWH(-400, yb + k, 1340, step + 0.5));
      c.saveLayer(
        Rect.fromLTWH(-400, yb + k, 1340, step + 0.5),
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      c.translate(dx, 2 * yb);
      c.scale(1, -1);
      c.drawPicture(pic);
      c.restore();
      c.restore();
    }
  }
  pic.dispose();
  c.restore();
}

/* ==================== 3. TEMPLATE KONTROL (FOTO 1) ==================== */
void _paintControl(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool hasLiveBgVideo,
) {
  final flat = p.style == 'flat';
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;

  // Full 9:16 blurred background
  if (!hasLiveBgVideo || bg != 0) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bgColors[bg]);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr, 0.78, 1.35, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr, 0.78, 1.35, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      }
    }
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = const Color(0x38000000));
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt * bs, zt * bs);
  c.translate(-270, -480);
  _swayXf(c, p, t, 270, 480);

  // Compact centered dark glass card (matching Foto 1 proportions)
  const cx = 34.0, cw = 472.0, ch = 432.0, cy = 264.0, r = 48.0;
  const cardRect = Rect.fromLTWH(cx, cy, cw, ch);
  final cardRR = RRect.fromRectAndRadius(cardRect, const Radius.circular(r));

  if (!flat) {
    c.drawRRect(
      cardRR.shift(const Offset(0, 18)),
      Paint()
        ..color = const Color(0x73000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );
    c.save();
    c.clipRRect(cardRR);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr * 0.6, 0.65, 1.4, 1.08, cardRect, lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr * 0.6, 0.65, 1.4, 1.08, cardRect, lowPerfMode);
      }
    }
    c.drawRect(cardRect, Paint()..color = const Color(0x9C1A191A));
    c.drawRect(
      cardRect,
      Paint()
        ..shader = ui.Gradient.linear(
          cardRect.topLeft,
          cardRect.bottomRight,
          const [Color(0x22FFFFFF), Color(0x05FFFFFF), Color(0x14FFFFFF)],
          const [0.0, 0.45, 1.0],
        ),
    );
    c.restore();
    c.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(cx + 0.75, cy + 0.75, cw - 1.5, ch - 1.5), const Radius.circular(r - 0.75)),
      Paint()
        ..color = const Color(0x2EFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  } else {
    c.drawRRect(cardRR, Paint()..color = const Color(0xD91E1E20));
    c.drawRRect(
      cardRR,
      Paint()
        ..color = const Color(0x24FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  // Cover art top-left
  const pad = 28.0;
  const cs = 128.0;
  const covX = cx + pad, covY = cy + pad;
  const covRect = Rect.fromLTWH(covX, covY, cs, cs);
  final covRR = RRect.fromRectAndRadius(covRect, const Radius.circular(22));
  _drawCoverMedia(c, p, covRect, covRR, cover, mt, 64, 12, flat);

  // Small music note badge bottom-right of cover art (as in Foto 1)
  const badgeRect = Rect.fromLTWH(covX + cs - 32, covY + cs - 32, 26, 26);
  c.drawRRect(RRect.fromRectAndRadius(badgeRect, const Radius.circular(8)), Paint()..color = const Color(0x8A18181A));
  _drawText(
    c,
    '♫',
    Offset(badgeRect.center.dx, badgeRect.center.dy + 6),
    const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
    align: TextAlign.center,
  );

  // Title, artist & transport controls on right of cover art
  const tx = covX + cs + 22;
  const rx = cx + cw - pad;
  const tw = rx - tx;

  _drawMarqueeText(
    c,
    p.title,
    tx,
    covY + 34,
    tw,
    mt,
    const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w700),
  );
  _drawMarqueeText(
    c,
    '${p.artist} - Resonia',
    tx,
    covY + 62,
    tw,
    mt,
    const TextStyle(color: Color(0xB8FFFFFF), fontSize: 16, fontWeight: FontWeight.w500),
  );

  const ctrlY = covY + 104;
  _drawSkipControlIcon(c, 'prev', tx + 42, ctrlY, 26, Colors.white);
  _drawSkipControlIcon(c, playing ? 'pause' : 'play', tx + tw * 0.5, ctrlY, 32, Colors.white);
  _drawSkipControlIcon(c, 'next', rx - 42, ctrlY, 26, Colors.white);

  // Progress bar full width
  const barX = cx + pad;
  const barW = cw - pad * 2;
  const barCenterY = cy + 184;
  final bh = p.effectiveBarH.clamp(4.0, 16.0);
  final by = barCenterY - bh / 2;
  final f = d > 0 ? (t / d).clamp(0.0, 1.0) : 0.0;
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(barX, by, barW, bh), Radius.circular(bh / 2)),
    Paint()..color = const Color(0x3DFFFFFF),
  );
  final fillW = math.max(bh, barW * f);
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(barX, by, fillW, bh), Radius.circular(bh / 2)),
    Paint()..color = Colors.white,
  );
  // Subtle circular head on progress bar
  c.drawCircle(Offset(barX + fillW, barCenterY), bh * 0.7, Paint()..color = Colors.white);

  // Dot-formatted timestamps like Foto 1 (00.24 / 00.59)
  String fmtDot(double s) {
    final sec = s.isFinite && s > 0 ? s : 0.0;
    final m = (sec / 60).floor();
    final rem = (sec % 60).floor();
    return '${m.toString().padLeft(2, '0')}.${rem.toString().padLeft(2, '0')}';
  }

  _drawText(
    c,
    fmtDot(t),
    const Offset(barX, barCenterY + 28),
    const TextStyle(color: Color(0xA6FFFFFF), fontSize: 13.5, fontWeight: FontWeight.w500),
  );
  _drawText(
    c,
    fmtDot(d),
    const Offset(barX + barW, barCenterY + 28),
    const TextStyle(color: Color(0xA6FFFFFF), fontSize: 13.5, fontWeight: FontWeight.w500),
    align: TextAlign.right,
  );

  // Volume pill slider (Foto 1)
  const volY = cy + 236.0;
  const volH = 44.0;
  final volRR = RRect.fromRectAndRadius(const Rect.fromLTWH(barX, volY, barW, volH), const Radius.circular(22));
  c.save();
  c.clipRRect(volRR);
  c.drawRect(const Rect.fromLTWH(barX, volY, barW, volH), Paint()..color = const Color(0x1CFFFFFF));
  final volFrac = playing ? (0.64 + (lv.isNotEmpty ? lv[0] * 0.08 : 0.0)).clamp(0.45, 0.85) : 0.66;
  c.drawRect(Rect.fromLTWH(barX, volY, barW * volFrac, volH), Paint()..color = Colors.white);
  c.restore();
  c.drawRRect(
    volRR,
    Paint()
      ..color = const Color(0x1FFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );
  _drawSpeaker(c, barX + 24, volY + volH / 2, true, const Color(0xFF55555A));

  // Bottom device pill ("Perangkat ini")
  const devY = cy + 306.0;
  const devH = 88.0;
  final devRR = RRect.fromRectAndRadius(const Rect.fromLTWH(barX, devY, barW, devH), const Radius.circular(24));
  c.drawRRect(devRR, Paint()..color = const Color(0x14FFFFFF));
  c.drawRRect(
    devRR,
    Paint()
      ..color = const Color(0x1CFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );

  // Phone outline icon
  const phX = barX + 26.0, phY = devY + devH / 2;
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(phX, phY - 12, 16, 24), const Radius.circular(4)),
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0,
  );
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(phX + 3.5, phY - 7.5, 9, 14), const Radius.circular(1.5)),
    Paint()
      ..color = const Color(0x88FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4,
  );
  _drawText(
    c,
    'Perangkat ini',
    const Offset(phX + 34, phY + 7),
    const TextStyle(color: Color(0xE6FFFFFF), fontSize: 18, fontWeight: FontWeight.w500),
  );

  c.restore();
}

/* ==================== 4. TEMPLATE SHOWCASE (FOTO 2) ==================== */
void _paintShowcase(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool hasLiveBgVideo,
) {
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;

  // Outer 9:16 letterbox frame (pure black or selected color)
  if (!p.landscape) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bg > 0 ? bgColors[bg] : Colors.black);
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt * bs, zt * bs);
  c.translate(-270, -480);
  _swayXf(c, p, t, 270, 480);

  // Horizontal 16:9 showcase banner centered at y=480
  const bx = 0.0, bw = 540.0, bh = 304.0, by = 328.0;
  const bannerRect = Rect.fromLTWH(bx, by, bw, bh);

  c.save();
  c.clipRect(bannerRect);
  if (!hasLiveBgVideo || bg != 0) {
    c.drawRect(bannerRect, Paint()..color = const Color(0xFF141416));
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr * 0.18, 0.52, 0.0, 1.0, bannerRect, lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr * 0.18, 0.52, 0.0, 1.0, bannerRect, lowPerfMode);
      }
    } else {
      c.drawRect(bannerRect, Paint()..color = bgColors[bg].withOpacity(0.55));
    }
  }

  // Subtle vignette & gradient across banner
  c.drawRect(
    bannerRect,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, by),
        const Offset(0, by + bh),
        const [Color(0x88000000), Color(0x28000000), Color(0x88000000)],
        const [0.0, 0.5, 1.0],
      ),
  );

  // Floating outlined triangle particles around cover art (as in Foto 2)
  const covX = 48.0, covY = by + 72.0, covS = 136.0;
  final triPaint = Paint()
    ..color = Colors.white.withOpacity(0.52)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.3;
  final rng = math.Random(77);
  final beatPush = playing && lv.isNotEmpty ? lv[0] * 10.0 : 0.0;
  for (int i = 0; i < 14; i++) {
    final ang = rng.nextDouble() * math.pi * 2;
    final phase = (mt * (0.28 + rng.nextDouble() * 0.25) + rng.nextDouble()) % 1.0;
    final dist = 54.0 + phase * 48.0 + beatPush;
    final px = covX + covS / 2 + math.cos(ang) * dist;
    final py = covY + covS / 2 + math.sin(ang) * dist;
    final sz = 7.0 + rng.nextDouble() * 6.0;
    final rot = ang + mt * (i.isEven ? 0.6 : -0.6);
    final alpha = (1.0 - phase) * 0.65;
    triPaint.color = Colors.white.withOpacity(alpha.clamp(0.1, 0.7));
    c.save();
    c.translate(px, py);
    c.rotate(rot);
    final tp = Path()
      ..moveTo(-sz * 0.5, -sz * 0.55)
      ..lineTo(sz * 0.65, 0)
      ..lineTo(-sz * 0.5, sz * 0.55)
      ..close();
    c.drawPath(tp, triPaint);
    c.restore();
  }

  // Cover art with crisp white frame
  const covRect = Rect.fromLTWH(covX, covY, covS, covS);
  _drawCoverMedia(c, p, covRect, null, cover, mt, 60, 11, false);
  c.drawRect(
    covRect,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0,
  );

  // Elapsed time italic below cover art (like Foto 2: "0:08")
  _drawText(
    c,
    fmtS(t),
    const Offset(covX + covS / 2, covY + covS + 28),
    const TextStyle(
      color: Color(0xD9FFFFFF),
      fontSize: 16,
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.w500,
    ),
    align: TextAlign.center,
  );

  // Right column: Title, Artist + blue verified badge, "This Song..."
  const tx = 216.0;
  const rx = 516.0;
  const tw = rx - tx;
  const textShadow = [Shadow(color: Color(0xB3000000), blurRadius: 8)];

  _drawMarqueeText(
    c,
    p.title,
    tx,
    by + 58,
    tw,
    mt,
    const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
    shadows: textShadow,
  );

  // Artist name + blue verified badge
  final artTp = TextPainter(
    text: TextSpan(
      text: p.artist,
      style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 15, fontWeight: FontWeight.w600, shadows: textShadow),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout(maxWidth: tw - 26);
  artTp.paint(c, Offset(tx, by + 72));
  final badgeCx = tx + artTp.width + 12;
  const badgeCy = by + 81;
  c.drawCircle(Offset(badgeCx, badgeCy), 7, Paint()..color = const Color(0xFF2D9CDB));
  final chk = Path()
    ..moveTo(badgeCx - 3.2, badgeCy + 0.2)
    ..lineTo(badgeCx - 0.8, badgeCy + 2.6)
    ..lineTo(badgeCx + 3.5, badgeCy - 2.4);
  c.drawPath(
    chk,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );

  _drawText(
    c,
    'This Song...',
    const Offset(tx, by + 114),
    const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700, shadows: textShadow),
  );

  // Dense white jagged waveform line (Foto 2)
  const waveX = tx + 24;
  const waveW = rx - waveX - 18;
  const waveMidY = by + 188.0;
  final waveScale = (p.effectiveBarH / 10.0).clamp(0.5, 2.2);
  final wavePath = Path();
  const numPts = 72;
  for (int i = 0; i <= numPts; i++) {
    final u = i / numPts;
    final bi = (u * 8).floor().clamp(0, 8);
    final energy = playing && bi < lv.length ? (0.28 + lv[bi] * 0.95) : 0.35;
    final spike = math.sin(i * 1.9 + mt * 14) * math.cos(i * 0.7 - mt * 6);
    final amp = (3.0 + spike.abs() * 14.0) * energy * waveScale;
    final sign = i.isEven ? -1.0 : 1.0;
    final px = waveX + u * waveW;
    final py = waveMidY + sign * amp;
    if (i == 0) wavePath.moveTo(px, waveMidY);
    else wavePath.lineTo(px, py);
  }
  c.save();
  c.translate(_vizDx(p), _vizDy(p));
  c.drawPath(
    wavePath,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round,
  );
  c.restore();

  // Two rows of crisp monochrome streaming platform badges bottom-right (Foto 2)
  const row1 = ['iTunes', 'Spotify', 'Music', 'amazon', 'DEEZER', 'Play'];
  const row2 = ['napster', 'YouTube', 'beatport', 'TIDAL', 'Shazam', 'iHeart'];
  void drawBadgeRow(List<String> names, double ry) {
    final stepW = tw / names.length;
    for (int i = 0; i < names.length; i++) {
      final bx0 = tx + i * stepW;
      c.drawCircle(Offset(bx0 + 6, ry - 4), 4.5, Paint()..color = Colors.white.withOpacity(0.88));
      _drawText(
        c,
        names[i],
        Offset(bx0 + 13, ry),
        const TextStyle(color: Color(0xE6FFFFFF), fontSize: 8.5, fontWeight: FontWeight.w700),
        maxWidth: stepW - 14,
      );
    }
  }

  drawBadgeRow(row1, by + 236);
  drawBadgeRow(row2, by + 258);

  c.restore();
  c.restore();
}

/* ==================== 5. TEMPLATE VINYL DRIP (FOTO 2) ==================== */
void _paintDrip(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool skipOuterBg,
) {
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;

  if (!skipOuterBg) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bgColors[bg]);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr * 0.45, 0.85, 1.15, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr * 0.45, 0.85, 1.15, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      }
    }
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt * bs, zt * bs);
  c.translate(-270, -480);
  _swayXf(c, p, t, 270, 480);

  // Card geometry (centered slightly left so spinning vinyl peeks nicely on the right)
  const cw = 266.0, ch = 352.0;
  const cx = 126.0, cy = 286.0;

  // Spinning vinyl disc peeking out on the right side behind the card
  const discCx = cx + cw - 8.0;
  const discCy = cy + 124.0;
  const discR = 88.0;
  c.save();
  c.translate(discCx, discCy);
  if (playing) {
    c.rotate(mt * 1.45);
  }
  // Outer vinyl black shadow + disc
  c.drawCircle(
    const Offset(0, 4),
    discR,
    Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
  );
  c.drawCircle(Offset.zero, discR, Paint()..color = const Color(0xFF101218));
  // Subtle vinyl grooves
  final grooveP = Paint()
    ..color = Colors.white.withOpacity(0.12)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2;
  for (final r in [76.0, 68.0, 60.0, 52.0]) {
    c.drawCircle(Offset.zero, r, grooveP);
  }
  // White tribal/radial sticker arcs on vinyl
  final artP = Paint()
    ..color = Colors.white.withOpacity(0.88)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.2
    ..strokeCap = StrokeCap.round;
  for (int i = 0; i < 6; i++) {
    final a = i * math.pi / 3;
    c.drawArc(Rect.fromCircle(center: Offset.zero, radius: 36), a, 0.45, false, artP);
    c.drawArc(Rect.fromCircle(center: Offset.zero, radius: 24), a + 0.3, 0.55, false, artP);
  }
  c.drawCircle(Offset.zero, 13, Paint()..color = Colors.white);
  c.drawCircle(Offset.zero, 4.5, Paint()..color = const Color(0xFF101218));
  c.restore();

  // Dark card body + liquid black paint drips at the bottom
  const darkFill = Color(0xFF0E0E14);
  const r = 20.0;
  final cardPath = Path()
    ..moveTo(cx + r, cy)
    ..lineTo(cx + cw - r, cy)
    ..quadraticBezierTo(cx + cw, cy, cx + cw, cy + r)
    ..lineTo(cx + cw, cy + ch - 8)
    // Drip 4 (right)
    ..quadraticBezierTo(cx + cw, cy + ch + 18, cx + cw - 14, cy + ch + 26)
    ..quadraticBezierTo(cx + cw - 28, cy + ch + 18, cx + cw - 30, cy + ch)
    ..quadraticBezierTo(cx + cw - 42, cy + ch - 4, cx + cw - 52, cy + ch + 6)
    // Drip 3 (big right-center)
    ..lineTo(cx + cw - 54, cy + ch + 58)
    ..arcToPoint(Offset(cx + cw - 78, cy + ch + 58), radius: const Radius.circular(12), clockwise: true)
    ..lineTo(cx + cw - 80, cy + ch + 10)
    ..quadraticBezierTo(cx + cw - 94, cy + ch - 4, cx + cw - 108, cy + ch + 12)
    // Drip 2 (middle)
    ..lineTo(cx + cw - 110, cy + ch + 38)
    ..arcToPoint(Offset(cx + cw - 130, cy + ch + 38), radius: const Radius.circular(10), clockwise: true)
    ..lineTo(cx + cw - 132, cy + ch + 6)
    ..quadraticBezierTo(cx + cw - 152, cy + ch - 6, cx + cw - 168, cy + ch + 10)
    // Drip 1 (left-center)
    ..lineTo(cx + cw - 170, cy + ch + 44)
    ..arcToPoint(Offset(cx + cw - 190, cy + ch + 44), radius: const Radius.circular(10), clockwise: true)
    ..lineTo(cx + cw - 192, cy + ch + 8)
    ..quadraticBezierTo(cx + cw - 220, cy + ch - 4, cx + 22, cy + ch + 22)
    ..quadraticBezierTo(cx, cy + ch + 24, cx, cy + ch - 10)
    ..lineTo(cx, cy + r)
    ..quadraticBezierTo(cx, cy, cx + r, cy)
    ..close();

  c.drawPath(
    cardPath.shift(const Offset(0, 12)),
    Paint()
      ..color = const Color(0x88000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
  );
  c.drawPath(cardPath, Paint()..color = darkFill);

  // Square cover art inside top of card
  const pad = 18.0;
  const covS = cw - pad * 2;
  const covX = cx + pad, covY = cy + pad;
  const covRect = Rect.fromLTWH(covX, covY, covS, covS);
  final covRR = RRect.fromRectAndRadius(covRect, const Radius.circular(12));
  _drawCoverMedia(c, p, covRect, covRR, cover, mt, 84, 14, false);
  c.drawRRect(
    covRR,
    Paint()
      ..color = Colors.white.withOpacity(0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );

  // Progress bar & timestamps
  final bh = p.effectiveBarH.clamp(3.0, 10.0) * 0.65;
  const barY = covY + covS + 20.0;
  final f = d > 0 ? (t / d).clamp(0.0, 1.0) : 0.0;
  _drawText(
    c,
    fmtS(t),
    const Offset(covX, barY - 6),
    const TextStyle(color: Color(0xB3FFFFFF), fontSize: 10, fontWeight: FontWeight.w600),
  );
  _drawText(
    c,
    fmtS(d),
    const Offset(covX + covS, barY - 6),
    const TextStyle(color: Color(0xB3FFFFFF), fontSize: 10, fontWeight: FontWeight.w600),
    align: TextAlign.right,
  );

  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(covX, barY + 4, covS, bh), Radius.circular(bh / 2)),
    Paint()..color = const Color(0x38FFFFFF),
  );
  final fillW = math.max(bh, covS * f);
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(covX, barY + 4, fillW, bh), Radius.circular(bh / 2)),
    Paint()..color = Colors.white,
  );

  // Transport controls (prev, play/pause, next)
  const ctrlY = barY + 36.0;
  _drawTransportIcon(c, 'prev', cx + cw * 0.25, ctrlY, 20, Colors.white);
  _drawTransportIcon(c, playing ? 'pause' : 'play', cx + cw * 0.5, ctrlY, 24, Colors.white);
  _drawTransportIcon(c, 'next', cx + cw * 0.75, ctrlY, 20, Colors.white);

  // Bottom volume bar with speakers
  const volY = ctrlY + 34.0;
  c.save();
  c.translate(covX + 8, volY);
  c.scale(0.62, 0.62);
  _drawSpeaker(c, 0, 0, false, const Color(0xB3FFFFFF));
  c.restore();
  c.save();
  c.translate(covX + covS - 10, volY);
  c.scale(0.62, 0.62);
  _drawSpeaker(c, 0, 0, true, const Color(0xB3FFFFFF));
  c.restore();

  const vBarX = covX + 24;
  const vBarW = covS - 48;
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(vBarX, volY - 2.5, vBarW, 5), const Radius.circular(2.5)),
    Paint()..color = const Color(0x38FFFFFF),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(vBarX, volY - 2.5, vBarW * 0.68, 5), const Radius.circular(2.5)),
    Paint()..color = Colors.white,
  );
  c.drawCircle(Offset(vBarX + vBarW * 0.68, volY), 5.5, Paint()..color = Colors.white);

  c.restore();
}

/* ==================== 6. TEMPLATE KASET RETRO ("Cassette") ==================== */
void _paintCassette(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool skipOuterBg,
) {
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;
  if (!skipOuterBg) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bgColors[bg]);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr * 0.5, 0.72, 1.2, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr * 0.5, 0.72, 1.2, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      }
    }
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = const Color(0x40000000));
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt * bs, zt * bs);
  c.translate(-270, -480);
  _swayXf(c, p, t, 270, 480);

  const cx = 34.0, cy = 278.0, cw = 472.0, ch = 360.0;
  final shellRR = RRect.fromRectAndRadius(const Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(28));
  c.drawRRect(
    shellRR.shift(const Offset(0, 18)),
    Paint()
      ..color = const Color(0x90000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
  );
  c.drawRRect(shellRR, Paint()..color = const Color(0xFF1F2126));
  c.drawRRect(
    shellRR,
    Paint()
      ..color = const Color(0x45FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );

  // Corner screws
  for (final pt in const [
    Offset(cx + 20, cy + 20),
    Offset(cx + cw - 20, cy + 20),
    Offset(cx + 20, cy + ch - 20),
    Offset(cx + cw - 20, cy + ch - 20),
  ]) {
    c.drawCircle(pt, 6, Paint()..color = const Color(0xFF474B54));
    c.drawLine(pt - const Offset(3, 3), pt + const Offset(3, 3), Paint()..color = const Color(0xFF1A1B1E)..strokeWidth = 1.4);
  }

  // Cassette sticker label
  const lx = cx + 26, ly = cy + 26, lw = cw - 52, lh = 216.0;
  final lblRR = RRect.fromRectAndRadius(const Rect.fromLTWH(lx, ly, lw, lh), const Radius.circular(18));
  c.drawRRect(lblRR, Paint()..color = const Color(0xFFF3EBDC));
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(lx, ly, lw, 46), const Radius.circular(18)),
    Paint()..color = const Color(0xFFE0523C),
  );

  // Small cover thumbnail on left of label
  const covRect = Rect.fromLTWH(lx + 14, ly + 12, 86, 86);
  final covRR = RRect.fromRectAndRadius(covRect, const Radius.circular(12));
  _drawCoverMedia(c, p, covRect, covRR, cover, mt, 42, 9, false);

  _drawMarqueeText(
    c,
    p.title,
    lx + 114,
    ly + 36,
    lw - 128,
    mt,
    const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
  );
  _drawMarqueeText(
    c,
    '${p.artist} · Resonia Side A',
    lx + 114,
    ly + 78,
    lw - 128,
    mt,
    const TextStyle(color: Color(0xFF2B2825), fontSize: 15, fontWeight: FontWeight.w700),
  );

  // Central tape window with spinning reels
  const wx = lx + 42, wy = ly + 114, ww = lw - 84, wh = 76.0;
  final winRR = RRect.fromRectAndRadius(const Rect.fromLTWH(wx, wy, ww, wh), const Radius.circular(38));
  c.drawRRect(winRR, Paint()..color = const Color(0xFF18191D));
  for (final rx in [wx + 48, wx + ww - 48]) {
    const ry = wy + wh / 2;
    c.save();
    c.translate(rx, ry);
    if (playing) c.rotate(mt * 2.2);
    c.drawCircle(Offset.zero, 25, Paint()..color = const Color(0xFF31343C));
    c.drawCircle(Offset.zero, 15, Paint()..color = const Color(0xFFF3EBDC));
    for (int i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      c.drawLine(
        Offset(math.cos(a) * 6, math.sin(a) * 6),
        Offset(math.cos(a) * 14, math.sin(a) * 14),
        Paint()..color = const Color(0xFF1A1B1E)..strokeWidth = 2.4,
      );
    }
    c.restore();
  }

  // Spectrum bars in tape window center
  c.save();
  c.translate(_vizDx(p), _vizDy(p));
  final midW = 54.0;
  final mx0 = wx + ww / 2 - midW / 2;
  for (int i = 0; i < 9; i++) {
    final v = playing && i < lv.length ? lv[i] : 0.15;
    final bh = 4.0 + v * 28.0;
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(mx0 + i * 6.0, wy + wh / 2 - bh / 2, 3.5, bh), const Radius.circular(2)),
      Paint()..color = const Color(0xFFE0523C),
    );
  }
  c.restore();

  // Lower cassette trapezoid & progress bar
  const barX = lx + 12, barW = lw - 24, barY = cy + 276.0;
  final bh = p.effectiveBarH.clamp(4.0, 12.0);
  final f = d > 0 ? (t / d).clamp(0.0, 1.0) : 0.0;
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(barX, barY, barW, bh), Radius.circular(bh / 2)), Paint()..color = const Color(0x33FFFFFF));
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(barX, barY, math.max(bh, barW * f), bh), Radius.circular(bh / 2)), Paint()..color = const Color(0xFFE0523C));
  _drawText(c, fmtS(t), const Offset(barX, barY + 26), const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13, fontWeight: FontWeight.w700));
  _drawText(c, fmtS(d), const Offset(barX + barW, barY + 26), const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13, fontWeight: FontWeight.w700), align: TextAlign.right);
  _drawResoniaPill(c, 270, 696, 0.78);
  c.restore();
}

/* ==================== 7. TEMPLATE NEON PULSE ("Neon Pulse") ==================== */
void _paintNeon(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool skipOuterBg,
) {
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;
  if (!skipOuterBg) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bg > 0 ? bgColors[bg] : const Color(0xFF07060D));
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr * 0.55, 0.52, 1.4, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr * 0.55, 0.52, 1.4, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      }
    }
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = const Color(0x4D07060D));
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt * bs, zt * bs);
  c.translate(-270, -480);
  _swayXf(c, p, t, 270, 480);

  const cx = 42.0, cy = 162.0, cw = 456.0, ch = 636.0;
  final cardRR = RRect.fromRectAndRadius(const Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(42));
  c.drawRRect(
    cardRR,
    Paint()
      ..color = const Color(0xAA00F0FF)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4,
  );
  c.drawRRect(cardRR, Paint()..color = const Color(0xB80E0D18));
  c.drawRRect(
    cardRR,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..shader = ui.Gradient.linear(
        const Offset(cx, cy),
        const Offset(cx + cw, cy + ch),
        const [Color(0xFF00F0FF), Color(0xFFFF38C7)],
      ),
  );

  // Circular audio spectrum halo around circular cover
  const covCenter = Offset(270, cy + 190);
  const covR = 112.0;
  final bass = playing && lv.isNotEmpty ? lv[0] : 0.15;
  c.drawCircle(
    covCenter,
    covR + 12 + bass * 8,
    Paint()
      ..color = const Color(0x55FF38C7)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
  );
  const bars = 36;
  c.save();
  c.translate(_vizDx(p), _vizDy(p));
  for (int i = 0; i < bars; i++) {
    final ang = -math.pi / 2 + (i / bars) * math.pi * 2 + mt * 0.4;
    final bi = (i * 9 ~/ bars).clamp(0, 8);
    final v = playing && bi < lv.length ? lv[bi] : 0.14;
    final len = 8.0 + v * 34.0;
    final p0 = Offset(covCenter.dx + math.cos(ang) * (covR + 8), covCenter.dy + math.sin(ang) * (covR + 8));
    final p1 = Offset(covCenter.dx + math.cos(ang) * (covR + 8 + len), covCenter.dy + math.sin(ang) * (covR + 8 + len));
    c.drawLine(
      p0,
      p1,
      Paint()
        ..color = i.isEven ? const Color(0xFF00F0FF) : const Color(0xFFFF4ED8)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }
  c.restore();

  final covRect = Rect.fromCircle(center: covCenter, radius: covR);
  final covRR = RRect.fromRectAndRadius(covRect, const Radius.circular(covR));
  _drawCoverMedia(c, p, covRect, covRR, cover, mt, 88, 13, false);
  c.drawCircle(
    covCenter,
    covR,
    Paint()
      ..color = Colors.white.withOpacity(0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4,
  );

  // Text & Neon Progress Bar
  _drawMarqueeText(
    c,
    p.title,
    cx + 36,
    cy + 392,
    cw - 72,
    mt,
    const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800),
  );
  _drawText(
    c,
    p.artist,
    const Offset(270, cy + 428),
    const TextStyle(color: Color(0xFF8BE9FD), fontSize: 18, fontWeight: FontWeight.w700),
    align: TextAlign.center,
    maxWidth: cw - 72,
  );

  final bh = p.effectiveBarH.clamp(4.0, 12.0);
  const bx = cx + 38, bw = cw - 76, by = cy + 474.0;
  final f = d > 0 ? (t / d).clamp(0.0, 1.0) : 0.0;
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(bx, by, bw, bh), Radius.circular(bh / 2)), Paint()..color = const Color(0x33FFFFFF));
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(bx, by, math.max(bh, bw * f), bh), Radius.circular(bh / 2)),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(bx, 0),
        const Offset(bx + bw, 0),
        const [Color(0xFF00F0FF), Color(0xFFFF38C7)],
      ),
  );
  _drawText(c, fmtS(t), const Offset(bx, by + 28), const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13.5, fontWeight: FontWeight.w600));
  _drawText(c, fmtS(d), const Offset(bx + bw, by + 28), const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13.5, fontWeight: FontWeight.w600), align: TextAlign.right);

  _drawTransportIcon(c, 'prev', 176, cy + 544, 32, Colors.white);
  _drawTransportIcon(c, playing ? 'pause' : 'play', 270, cy + 544, 38, const Color(0xFF00F0FF));
  _drawTransportIcon(c, 'next', 364, cy + 544, 32, Colors.white);

  _drawResoniaPill(c, 270, cy + ch + 46, 0.78);
  c.restore();
}

/* ==================== 8. TEMPLATE POLAROID ("Polaroid") ==================== */
void _paintPolaroid(
  Canvas c,
  ProjectItem p,
  double t,
  double d,
  bool playing,
  List<double> lv,
  double bs,
  double mt,
  double fk,
  ui.Image? cover,
  ui.Image? bgv,
  bool lowPerfMode,
  bool skipOuterBg,
) {
  final bg = p.bg.clamp(0, bgColors.length - 1);
  final blr = p.blur;
  if (!skipOuterBg) {
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = bgColors[bg]);
    if (bg == 0) {
      if (bgv != null) {
        _drawBgVideoOrCover(c, bgv, null, p.bgCrop, blr * 0.5, 0.80, 1.15, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      } else if (cover != null) {
        _drawBgVideoOrCover(c, null, cover, null, blr * 0.5, 0.80, 1.15, 1.0, const Rect.fromLTWH(0, 0, 540, 960), lowPerfMode);
      }
    }
    c.drawRect(const Rect.fromLTWH(0, 0, 540, 960), Paint()..color = const Color(0x36000000));
  }

  final zt = p.zoom;
  c.save();
  c.translate(270 + _cardDx(p), 480 + _cardDy(p));
  c.scale(zt * bs, zt * bs);
  c.rotate(-0.032);
  c.translate(-270, -480);
  _swayXf(c, p, t, 270, 480);

  const cx = 62.0, cy = 192.0, cw = 416.0, ch = 532.0;
  final cardRR = RRect.fromRectAndRadius(const Rect.fromLTWH(cx, cy, cw, ch), const Radius.circular(14));
  c.drawRRect(
    cardRR.shift(const Offset(6, 18)),
    Paint()
      ..color = const Color(0x88000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
  );
  c.drawRRect(cardRR, Paint()..color = const Color(0xFFF6F2E9));

  // Washi tape strip on top center
  c.save();
  c.translate(270, cy - 2);
  c.rotate(0.06);
  c.drawRect(const Rect.fromLTWH(-52, -14, 104, 28), Paint()..color = const Color(0xCCE5C890));
  c.restore();

  // Photo square
  const pad = 26.0, covS = cw - pad * 2;
  const covRect = Rect.fromLTWH(cx + pad, cy + pad, covS, covS);
  _drawCoverMedia(c, p, covRect, null, cover, mt, 120, 16, false);

  // Caption area below photo
  _drawMarqueeText(
    c,
    p.title,
    cx + pad,
    cy + pad + covS + 44,
    covS,
    mt,
    const TextStyle(color: Color(0xFF1A1917), fontSize: 24, fontWeight: FontWeight.w800),
  );
  _drawText(
    c,
    p.artist,
    const Offset(cx + pad, cy + pad + covS + 70),
    const TextStyle(color: Color(0xFF645E55), fontSize: 16, fontWeight: FontWeight.w600),
    maxWidth: covS,
  );

  // Minimal progress strip at bottom of Polaroid
  final bh = p.effectiveBarH.clamp(4.0, 10.0) * 0.7;
  const by = cy + ch - 34.0;
  final f = d > 0 ? (t / d).clamp(0.0, 1.0) : 0.0;
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + pad, by, covS, bh), Radius.circular(bh / 2)), Paint()..color = const Color(0x22000000));
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + pad, by, math.max(bh, covS * f), bh), Radius.circular(bh / 2)), Paint()..color = const Color(0xFF1A1917));
  _drawText(c, '${fmtS(t)} / ${fmtS(d)}', const Offset(cx + pad, by - 10), const TextStyle(color: Color(0xFF645E55), fontSize: 11.5, fontWeight: FontWeight.w700));

  _drawResoniaPill(c, 270, cy + ch + 52, 0.78);
  c.restore();
}
