import 'package:flutter/material.dart';

enum ResoniaIconType {
  play,
  pause,
  prev,
  next,
  plus,
  trash,
  repeat,
  stop,
  down,
  save,
  note,
  sliders,
  gauge,
  vol,
  mic,
  film,
  cut,
  img,
  home,
  zoom,
  drop,
  edit,
  share,
  back,
  gear,
  beat,
  chev,
  more,
  back10,
  fwd10,
  phone,
  poster,
  resoniaLogo,
}

class ResoniaIcon extends StatelessWidget {
  final ResoniaIconType icon;
  final double size;
  final Color? color;
  final double strokeWidth;

  const ResoniaIcon(
    this.icon, {
    super.key,
    this.size = 22,
    this.color,
    this.strokeWidth = 2.0,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? Colors.white;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ResoniaIconPainter(icon, c, strokeWidth),
      ),
    );
  }
}

class _ResoniaIconPainter extends CustomPainter {
  final ResoniaIconType icon;
  final Color color;
  final double strokeWidth;

  _ResoniaIconPainter(this.icon, this.color, this.strokeWidth);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final fillP = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final strokeP = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (icon) {
      case ResoniaIconType.play:
        final p = Path()
          ..moveTo(7 * s, 4.5 * s)
          ..lineTo(7 * s, 19.5 * s)
          ..lineTo(19 * s, 12 * s)
          ..close();
        canvas.drawPath(p, fillP);
        break;
      case ResoniaIconType.pause:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(6 * s, 4.5 * s, 4 * s, 15 * s), Radius.circular(1 * s)),
          fillP,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(14 * s, 4.5 * s, 4 * s, 15 * s), Radius.circular(1 * s)),
          fillP,
        );
        break;
      case ResoniaIconType.stop:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(6 * s, 6 * s, 12 * s, 12 * s), Radius.circular(1.5 * s)),
          fillP,
        );
        break;
      case ResoniaIconType.prev:
        final p = Path()
          ..moveTo(18 * s, 5 * s)
          ..lineTo(18 * s, 19 * s)
          ..lineTo(8 * s, 12 * s)
          ..close();
        canvas.drawPath(p, fillP);
        canvas.drawPath(p, strokeP);
        canvas.drawLine(Offset(6 * s, 5 * s), Offset(6 * s, 19 * s), strokeP);
        break;
      case ResoniaIconType.next:
        final p = Path()
          ..moveTo(6 * s, 5 * s)
          ..lineTo(6 * s, 19 * s)
          ..lineTo(16 * s, 12 * s)
          ..close();
        canvas.drawPath(p, fillP);
        canvas.drawPath(p, strokeP);
        canvas.drawLine(Offset(18 * s, 5 * s), Offset(18 * s, 19 * s), strokeP);
        break;
      case ResoniaIconType.plus:
        canvas.drawLine(Offset(12 * s, 5 * s), Offset(12 * s, 19 * s), strokeP);
        canvas.drawLine(Offset(5 * s, 12 * s), Offset(19 * s, 12 * s), strokeP);
        break;
      case ResoniaIconType.trash:
        canvas.drawLine(Offset(4 * s, 7 * s), Offset(20 * s, 7 * s), strokeP);
        final top = Path()
          ..moveTo(9 * s, 7 * s)
          ..lineTo(9 * s, 4 * s)
          ..lineTo(15 * s, 4 * s)
          ..lineTo(15 * s, 7 * s);
        canvas.drawPath(top, strokeP);
        final body = Path()
          ..moveTo(6 * s, 7 * s)
          ..lineTo(7 * s, 20 * s)
          ..lineTo(17 * s, 20 * s)
          ..lineTo(18 * s, 7 * s);
        canvas.drawPath(body, strokeP);
        break;
      case ResoniaIconType.repeat:
        final p1 = Path()
          ..moveTo(17 * s, 2 * s)
          ..lineTo(21 * s, 6 * s)
          ..lineTo(17 * s, 10 * s);
        canvas.drawPath(p1, strokeP);
        final p2 = Path()
          ..moveTo(3 * s, 11 * s)
          ..lineTo(3 * s, 9 * s)
          ..arcToPoint(Offset(6 * s, 6 * s), radius: Radius.circular(3 * s))
          ..lineTo(21 * s, 6 * s);
        canvas.drawPath(p2, strokeP);
        final p3 = Path()
          ..moveTo(7 * s, 22 * s)
          ..lineTo(3 * s, 18 * s)
          ..lineTo(7 * s, 14 * s);
        canvas.drawPath(p3, strokeP);
        final p4 = Path()
          ..moveTo(21 * s, 13 * s)
          ..lineTo(21 * s, 15 * s)
          ..arcToPoint(Offset(18 * s, 18 * s), radius: Radius.circular(3 * s))
          ..lineTo(3 * s, 18 * s);
        canvas.drawPath(p4, strokeP);
        break;
      case ResoniaIconType.down:
        canvas.drawLine(Offset(12 * s, 4 * s), Offset(12 * s, 15 * s), strokeP);
        final p = Path()
          ..moveTo(7 * s, 11 * s)
          ..lineTo(12 * s, 16 * s)
          ..lineTo(17 * s, 11 * s);
        canvas.drawPath(p, strokeP);
        canvas.drawLine(Offset(5 * s, 20 * s), Offset(19 * s, 20 * s), strokeP);
        break;
      case ResoniaIconType.save:
        final p = Path()
          ..moveTo(5 * s, 4 * s)
          ..lineTo(16 * s, 4 * s)
          ..lineTo(19 * s, 7 * s)
          ..lineTo(19 * s, 20 * s)
          ..lineTo(5 * s, 20 * s)
          ..close();
        canvas.drawPath(p, strokeP);
        final p2 = Path()
          ..moveTo(8 * s, 4 * s)
          ..lineTo(8 * s, 9 * s)
          ..lineTo(15 * s, 9 * s)
          ..lineTo(15 * s, 4 * s);
        canvas.drawPath(p2, strokeP);
        final p3 = Path()
          ..moveTo(8 * s, 20 * s)
          ..lineTo(8 * s, 14 * s)
          ..lineTo(16 * s, 14 * s)
          ..lineTo(16 * s, 20 * s);
        canvas.drawPath(p3, strokeP);
        break;
      case ResoniaIconType.note:
        final p = Path()
          ..moveTo(9 * s, 18 * s)
          ..lineTo(9 * s, 6 * s)
          ..lineTo(20 * s, 4 * s)
          ..lineTo(20 * s, 16 * s);
        canvas.drawPath(p, strokeP);
        canvas.drawCircle(Offset(6.5 * s, 18 * s), 2.5 * s, strokeP);
        canvas.drawCircle(Offset(17.5 * s, 16 * s), 2.5 * s, strokeP);
        break;
      case ResoniaIconType.sliders:
        canvas.drawLine(Offset(4 * s, 7 * s), Offset(14 * s, 7 * s), strokeP);
        canvas.drawLine(Offset(18 * s, 7 * s), Offset(20 * s, 7 * s), strokeP);
        canvas.drawLine(Offset(4 * s, 17 * s), Offset(6 * s, 17 * s), strokeP);
        canvas.drawLine(Offset(10 * s, 17 * s), Offset(20 * s, 17 * s), strokeP);
        canvas.drawCircle(Offset(16 * s, 7 * s), 2 * s, strokeP);
        canvas.drawCircle(Offset(8 * s, 17 * s), 2 * s, strokeP);
        break;
      case ResoniaIconType.gauge:
        canvas.drawArc(
          Rect.fromCircle(center: Offset(12 * s, 17 * s), radius: 8 * s),
          3.14159,
          3.14159,
          false,
          strokeP,
        );
        canvas.drawLine(Offset(12 * s, 17 * s), Offset(16 * s, 11 * s), strokeP);
        break;
      case ResoniaIconType.vol:
        final p = Path()
          ..moveTo(4 * s, 10 * s)
          ..lineTo(4 * s, 14 * s)
          ..lineTo(8 * s, 14 * s)
          ..lineTo(13 * s, 18 * s)
          ..lineTo(13 * s, 6 * s)
          ..lineTo(8 * s, 10 * s)
          ..close();
        canvas.drawPath(p, strokeP);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(15 * s, 12 * s), radius: 3.5 * s),
          -0.9,
          1.8,
          false,
          strokeP,
        );
        break;
      case ResoniaIconType.mic:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(9 * s, 3 * s, 6 * s, 11 * s), Radius.circular(3 * s)),
          strokeP,
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(12 * s, 11 * s), radius: 7 * s),
          0,
          3.14159,
          false,
          strokeP,
        );
        canvas.drawLine(Offset(12 * s, 18 * s), Offset(12 * s, 21 * s), strokeP);
        break;
      case ResoniaIconType.film:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(3 * s, 5 * s, 18 * s, 14 * s), Radius.circular(2 * s)),
          strokeP,
        );
        final p = Path()
          ..moveTo(10 * s, 9.5 * s)
          ..lineTo(10 * s, 14.5 * s)
          ..lineTo(14.5 * s, 12 * s)
          ..close();
        canvas.drawPath(p, strokeP);
        break;
      case ResoniaIconType.cut:
        canvas.drawCircle(Offset(6 * s, 7 * s), 2.5 * s, strokeP);
        canvas.drawCircle(Offset(6 * s, 17 * s), 2.5 * s, strokeP);
        canvas.drawLine(Offset(8 * s, 8.5 * s), Offset(20 * s, 18 * s), strokeP);
        canvas.drawLine(Offset(8 * s, 15.5 * s), Offset(20 * s, 6 * s), strokeP);
        break;
      case ResoniaIconType.img:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(3 * s, 4 * s, 18 * s, 16 * s), Radius.circular(2 * s)),
          strokeP,
        );
        canvas.drawCircle(Offset(9 * s, 10 * s), 1.8 * s, strokeP);
        final p = Path()
          ..moveTo(4 * s, 18 * s)
          ..lineTo(9 * s, 13 * s)
          ..lineTo(13 * s, 17 * s)
          ..lineTo(16 * s, 14 * s)
          ..lineTo(20 * s, 18 * s);
        canvas.drawPath(p, strokeP);
        break;
      case ResoniaIconType.home:
        final p = Path()
          ..moveTo(4 * s, 11 * s)
          ..lineTo(12 * s, 4 * s)
          ..lineTo(20 * s, 11 * s)
          ..lineTo(20 * s, 20 * s)
          ..lineTo(4 * s, 20 * s)
          ..close();
        canvas.drawPath(p, strokeP);
        final d = Path()
          ..moveTo(10 * s, 20 * s)
          ..lineTo(10 * s, 14 * s)
          ..lineTo(14 * s, 14 * s)
          ..lineTo(14 * s, 20 * s);
        canvas.drawPath(d, strokeP);
        break;
      case ResoniaIconType.zoom:
        canvas.drawCircle(Offset(10.5 * s, 10.5 * s), 6.5 * s, strokeP);
        canvas.drawLine(Offset(15.5 * s, 15.5 * s), Offset(21 * s, 21 * s), strokeP);
        canvas.drawLine(Offset(8 * s, 10.5 * s), Offset(13 * s, 10.5 * s), strokeP);
        canvas.drawLine(Offset(10.5 * s, 8 * s), Offset(10.5 * s, 13 * s), strokeP);
        break;
      case ResoniaIconType.drop:
        final p = Path()
          ..moveTo(12 * s, 3 * s)
          ..quadraticBezierTo(18 * s, 9.5 * s, 18 * s, 14 * s)
          ..arcToPoint(Offset(6 * s, 14 * s), radius: Radius.circular(6 * s))
          ..quadraticBezierTo(6 * s, 9.5 * s, 12 * s, 3 * s);
        canvas.drawPath(p, strokeP);
        break;
      case ResoniaIconType.edit:
        final p = Path()
          ..moveTo(4 * s, 20 * s)
          ..lineTo(8 * s, 20 * s)
          ..lineTo(19 * s, 9 * s)
          ..lineTo(15 * s, 5 * s)
          ..lineTo(4 * s, 16 * s)
          ..close();
        canvas.drawPath(p, strokeP);
        canvas.drawLine(Offset(13.5 * s, 6.5 * s), Offset(17.5 * s, 10.5 * s), strokeP);
        break;
      case ResoniaIconType.share:
        canvas.drawLine(Offset(12 * s, 15 * s), Offset(12 * s, 3 * s), strokeP);
        final a = Path()
          ..moveTo(8 * s, 7 * s)
          ..lineTo(12 * s, 3 * s)
          ..lineTo(16 * s, 7 * s);
        canvas.drawPath(a, strokeP);
        final b = Path()
          ..moveTo(5 * s, 12 * s)
          ..lineTo(5 * s, 20 * s)
          ..lineTo(19 * s, 20 * s)
          ..lineTo(19 * s, 12 * s);
        canvas.drawPath(b, strokeP);
        break;
      case ResoniaIconType.back:
        canvas.drawLine(Offset(19 * s, 12 * s), Offset(5 * s, 12 * s), strokeP);
        final p = Path()
          ..moveTo(11 * s, 6 * s)
          ..lineTo(5 * s, 12 * s)
          ..lineTo(11 * s, 18 * s);
        canvas.drawPath(p, strokeP);
        break;
      case ResoniaIconType.gear:
        canvas.drawCircle(Offset(12 * s, 12 * s), 3.2 * s, strokeP);
        for (int i = 0; i < 8; i++) {
          final ang = i * 3.14159265 / 4.0;
          final r1 = 6.2 * s;
          final r2 = 8.8 * s;
          canvas.drawLine(
            Offset(12 * s + r1 * _cos(ang), 12 * s + r1 * _sin(ang)),
            Offset(12 * s + r2 * _cos(ang), 12 * s + r2 * _sin(ang)),
            strokeP..strokeWidth = 2.4 * s,
          );
        }
        canvas.drawCircle(Offset(12 * s, 12 * s), 6.2 * s, strokeP..strokeWidth = strokeWidth * s);
        break;
      case ResoniaIconType.beat:
        final p = Path()
          ..moveTo(2 * s, 12 * s)
          ..lineTo(6 * s, 12 * s)
          ..lineTo(8.5 * s, 5.5 * s)
          ..lineTo(12.5 * s, 18.5 * s)
          ..lineTo(15.5 * s, 9 * s)
          ..lineTo(17.3 * s, 12 * s)
          ..lineTo(22 * s, 12 * s);
        canvas.drawPath(p, strokeP);
        break;
      case ResoniaIconType.chev:
        final p = Path()
          ..moveTo(9 * s, 5 * s)
          ..lineTo(16 * s, 12 * s)
          ..lineTo(9 * s, 19 * s);
        canvas.drawPath(p, strokeP);
        break;
      case ResoniaIconType.more:
        canvas.drawCircle(Offset(5.5 * s, 12 * s), 1.7 * s, fillP);
        canvas.drawCircle(Offset(12 * s, 12 * s), 1.7 * s, fillP);
        canvas.drawCircle(Offset(18.5 * s, 12 * s), 1.7 * s, fillP);
        break;
      case ResoniaIconType.back10:
        final arr = Path()
          ..moveTo(4 * s, 4.5 * s)
          ..lineTo(4 * s, 9 * s)
          ..lineTo(8.5 * s, 9 * s);
        canvas.drawPath(arr, strokeP);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(12 * s, 13 * s), radius: 8.5 * s),
          -2.4,
          4.8,
          false,
          strokeP,
        );
        _drawCenteredText(canvas, '10', Offset(12.2 * s, 13.4 * s), 7.6 * s, color);
        break;
      case ResoniaIconType.fwd10:
        final arr = Path()
          ..moveTo(20 * s, 4.5 * s)
          ..lineTo(20 * s, 9 * s)
          ..lineTo(15.5 * s, 9 * s);
        canvas.drawPath(arr, strokeP);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(12 * s, 13 * s), radius: 8.5 * s),
          -0.74,
          -4.8,
          false,
          strokeP,
        );
        _drawCenteredText(canvas, '10', Offset(11.8 * s, 13.4 * s), 7.6 * s, color);
        break;
      case ResoniaIconType.phone:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(6 * s, 2 * s, 12 * s, 20 * s), Radius.circular(2.5 * s)),
          strokeP,
        );
        canvas.drawLine(Offset(10 * s, 18.2 * s), Offset(14 * s, 18.2 * s), strokeP);
        break;
      case ResoniaIconType.poster:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(4 * s, 5 * s, 11 * s, 14 * s), Radius.circular(2.5 * s)),
          strokeP,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(9 * s, 3.5 * s, 11 * s, 15.5 * s), Radius.circular(2.5 * s)),
          strokeP,
        );
        canvas.drawLine(Offset(11.5 * s, 13.5 * s), Offset(17.5 * s, 13.5 * s), strokeP);
        canvas.drawLine(Offset(11.5 * s, 16 * s), Offset(15.5 * s, 16 * s), strokeP);
        break;
      case ResoniaIconType.resoniaLogo:
        final w = size.width / 32.0;
        final lp = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8 * w
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(8.5 * w, 17.5 * w), Offset(8.5 * w, 14.5 * w), lp);
        canvas.drawLine(Offset(12 * w, 21 * w), Offset(12 * w, 11 * w), lp);
        canvas.drawLine(Offset(16 * w, 24 * w), Offset(16 * w, 8 * w), lp);
        canvas.drawLine(Offset(20 * w, 19.5 * w), Offset(20 * w, 12.5 * w), lp);
        canvas.drawLine(Offset(23.5 * w, 17 * w), Offset(23.5 * w, 15 * w), lp);
        break;
    }
  }

  void _drawCenteredText(Canvas canvas, String txt, Offset center, double fontSize, Color c) {
    final tp = TextPainter(
      text: TextSpan(
        text: txt,
        style: TextStyle(color: c, fontSize: fontSize, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  double _cos(double a) => _cosApprox(a);
  double _sin(double a) => _sinApprox(a);

  @override
  bool shouldRepaint(covariant _ResoniaIconPainter old) =>
      old.icon != icon || old.color != color || old.strokeWidth != strokeWidth;
}

double _sinApprox(double x) {
  // Exact enough for 8-tooth gear
  const pi = 3.141592653589793;
  x = x % (2 * pi);
  if (x > pi) x -= 2 * pi;
  final x2 = x * x;
  return x * (1 - x2 / 6 * (1 - x2 / 20 * (1 - x2 / 42)));
}

double _cosApprox(double x) => _sinApprox(x + 1.5707963267948966);

class ResoniaAppIconMeta {
  final int index;
  final String name;
  final String subtitle;
  const ResoniaAppIconMeta(this.index, this.name, this.subtitle);
}

const List<ResoniaAppIconMeta> resoniaAppIcons = [
  ResoniaAppIconMeta(0, 'Wave Bar', 'Spektrum 5 garis Resonia'),
  ResoniaAppIconMeta(1, 'Vinyl', 'Piringan hitam & jarum'),
  ResoniaAppIconMeta(2, 'Headphone', 'Headset studio monitor'),
  ResoniaAppIconMeta(3, 'Kaset', 'Kaset pita retro analog'),
  ResoniaAppIconMeta(4, 'Mikrofon', 'Mic kondensor & vokal'),
  ResoniaAppIconMeta(5, 'Not Musik', 'Not balok ganda berirama'),
  ResoniaAppIconMeta(6, 'Pik Gitar', 'Pik gitar & gelombang senar'),
  ResoniaAppIconMeta(7, 'Speaker', 'Speaker bass & gelombang'),
  ResoniaAppIconMeta(8, 'Pulse Ring', 'Cincin frekuensi melingkar'),
];

class ResoniaBrandMark extends StatelessWidget {
  final int iconIndex;
  final double size;
  final Color? color;

  const ResoniaBrandMark({
    super.key,
    required this.iconIndex,
    this.size = 26,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? Colors.white;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ResoniaBrandMarkPainter(iconIndex.clamp(0, 8), c),
      ),
    );
  }
}

class _ResoniaBrandMarkPainter extends CustomPainter {
  final int index;
  final Color color;

  const _ResoniaBrandMarkPainter(this.index, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 32.0;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (index) {
      case 1: // Vinyl record disc + tonearm
        canvas.drawCircle(Offset(15 * s, 16 * s), 10.5 * s, stroke);
        canvas.drawCircle(
          Offset(15 * s, 16 * s),
          6.8 * s,
          Paint()
            ..color = color.withOpacity(0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * s,
        );
        canvas.drawCircle(Offset(15 * s, 16 * s), 2.8 * s, fill);
        final arm = Path()
          ..moveTo(26.5 * s, 6.5 * s)
          ..lineTo(24.5 * s, 16 * s)
          ..lineTo(20.5 * s, 20.5 * s);
        canvas.drawPath(arm, stroke);
        break;
      case 2: // Studio headphones + inner pulse wave
        canvas.drawArc(
          Rect.fromCircle(center: Offset(16 * s, 16 * s), radius: 10.5 * s),
          3.14159,
          3.14159,
          false,
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(4.5 * s, 15.5 * s, 4.5 * s, 9.5 * s), Radius.circular(2.2 * s)),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(23 * s, 15.5 * s, 4.5 * s, 9.5 * s), Radius.circular(2.2 * s)),
          fill,
        );
        final wave = Path()
          ..moveTo(11.5 * s, 18.5 * s)
          ..lineTo(13.8 * s, 14.5 * s)
          ..lineTo(16 * s, 21 * s)
          ..lineTo(18.2 * s, 15.5 * s)
          ..lineTo(20.5 * s, 18.5 * s);
        canvas.drawPath(wave, stroke..strokeWidth = 1.9 * s);
        break;
      case 3: // Retro cassette tape
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(3.5 * s, 7.5 * s, 25 * s, 17 * s), Radius.circular(3.5 * s)),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(7.5 * s, 11 * s, 17 * s, 6.2 * s), Radius.circular(2 * s)),
          stroke..strokeWidth = 1.8 * s,
        );
        canvas.drawCircle(Offset(11.2 * s, 14.1 * s), 1.8 * s, fill);
        canvas.drawCircle(Offset(20.8 * s, 14.1 * s), 1.8 * s, fill);
        final trap = Path()
          ..moveTo(8.5 * s, 24.5 * s)
          ..lineTo(10.5 * s, 20.5 * s)
          ..lineTo(21.5 * s, 20.5 * s)
          ..lineTo(23.5 * s, 24.5 * s);
        canvas.drawPath(trap, stroke);
        break;
      case 4: // Condenser mic + sound waves
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(11.8 * s, 4.5 * s, 8.4 * s, 14 * s), Radius.circular(4.2 * s)),
          stroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(16 * s, 14.5 * s), radius: 8 * s),
          0.1,
          2.94,
          false,
          stroke,
        );
        canvas.drawLine(Offset(16 * s, 22.5 * s), Offset(16 * s, 27.5 * s), stroke);
        canvas.drawLine(Offset(11 * s, 27.5 * s), Offset(21 * s, 27.5 * s), stroke);
        canvas.drawArc(Rect.fromCircle(center: Offset(25.5 * s, 11.5 * s), radius: 4 * s), -0.8, 1.6, false, stroke..strokeWidth = 1.8 * s);
        canvas.drawArc(Rect.fromCircle(center: Offset(6.5 * s, 11.5 * s), radius: 4 * s), 2.34, 1.6, false, stroke);
        break;
      case 5: // Double beamed music note
        final beam = Path()
          ..moveTo(11.5 * s, 22.5 * s)
          ..lineTo(11.5 * s, 8 * s)
          ..lineTo(24.5 * s, 5.5 * s)
          ..lineTo(24.5 * s, 19.5 * s);
        canvas.drawPath(beam, stroke);
        canvas.drawLine(Offset(11.5 * s, 12.2 * s), Offset(24.5 * s, 9.7 * s), stroke);
        canvas.drawOval(Rect.fromCenter(center: Offset(8.8 * s, 23 * s), width: 6.2 * s, height: 4.6 * s), fill);
        canvas.drawOval(Rect.fromCenter(center: Offset(21.8 * s, 20.2 * s), width: 6.2 * s, height: 4.6 * s), fill);
        break;
      case 6: // Guitar plectrum + strings
        final pick = Path()
          ..moveTo(16 * s, 4 * s)
          ..cubicTo(25.5 * s, 4 * s, 27.5 * s, 12.5 * s, 16 * s, 28 * s)
          ..cubicTo(4.5 * s, 12.5 * s, 6.5 * s, 4 * s, 16 * s, 4 * s)
          ..close();
        canvas.drawPath(pick, stroke);
        canvas.drawCircle(Offset(16 * s, 13.5 * s), 3.6 * s, stroke..strokeWidth = 1.8 * s);
        canvas.drawLine(Offset(13 * s, 10.5 * s), Offset(13 * s, 21.5 * s), stroke..strokeWidth = 1.4 * s);
        canvas.drawLine(Offset(16 * s, 9.5 * s), Offset(16 * s, 23.5 * s), stroke);
        canvas.drawLine(Offset(19 * s, 10.5 * s), Offset(19 * s, 21.5 * s), stroke);
        break;
      case 7: // Bass speaker enclosure + sound arcs
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(4.5 * s, 4.5 * s, 17 * s, 23 * s), Radius.circular(3.5 * s)),
          stroke,
        );
        canvas.drawCircle(Offset(13 * s, 18.5 * s), 5.2 * s, stroke..strokeWidth = 2.0 * s);
        canvas.drawCircle(Offset(13 * s, 18.5 * s), 2.1 * s, fill);
        canvas.drawCircle(Offset(13 * s, 9.5 * s), 1.8 * s, fill);
        canvas.drawArc(Rect.fromCircle(center: Offset(23.5 * s, 16 * s), radius: 4 * s), -0.9, 1.8, false, stroke..strokeWidth = 1.9 * s);
        canvas.drawArc(Rect.fromCircle(center: Offset(23.5 * s, 16 * s), radius: 7.2 * s), -0.9, 1.8, false, stroke);
        break;
      case 8: // Circular radial spectrum crown / pulse ring
        canvas.drawCircle(Offset(16 * s, 16 * s), 5.2 * s, stroke);
        const rays = [5.5, 3.2, 6.4, 3.6, 5.8, 3.4, 6.2, 3.5, 5.6, 3.2, 6.4, 3.6];
        final rp = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.1 * s
          ..strokeCap = StrokeCap.round;
        for (int i = 0; i < rays.length; i++) {
          final a = i * 3.14159265 * 2.0 / rays.length;
          final r0 = 7.4 * s;
          final r1 = (7.4 + rays[i]) * s;
          canvas.drawLine(
            Offset(16 * s + r0 * _cosApprox(a), 16 * s + r0 * _sinApprox(a)),
            Offset(16 * s + r1 * _cosApprox(a), 16 * s + r1 * _sinApprox(a)),
            rp,
          );
        }
        break;
      case 0: // Classic 5 wave bars (default)
      default:
        final lp = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8 * s
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(8.5 * s, 17.5 * s), Offset(8.5 * s, 14.5 * s), lp);
        canvas.drawLine(Offset(12 * s, 21 * s), Offset(12 * s, 11 * s), lp);
        canvas.drawLine(Offset(16 * s, 24 * s), Offset(16 * s, 8 * s), lp);
        canvas.drawLine(Offset(20 * s, 19.5 * s), Offset(20 * s, 12.5 * s), lp);
        canvas.drawLine(Offset(23.5 * s, 17 * s), Offset(23.5 * s, 15 * s), lp);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _ResoniaBrandMarkPainter old) =>
      old.index != index || old.color != color;
}
