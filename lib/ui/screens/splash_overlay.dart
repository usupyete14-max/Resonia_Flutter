import 'package:flutter/material.dart';
import '../widgets/resonia_icons.dart';

class SplashOverlay extends StatefulWidget {
  final VoidCallback onFinished;
  final int appIconIndex;
  const SplashOverlay({super.key, required this.onFinished, this.appIconIndex = 0});

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay> with TickerProviderStateMixin {
  late AnimationController _waveCtrl;
  late AnimationController _fadeCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
    _fadeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
    Future.delayed(const Duration(milliseconds: 1150), () async {
      if (!mounted) return;
      await _fadeCtrl.forward();
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 1.0, end: 0.0).animate(CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut)),
      child: ScaleTransition(
        scale: Tween<double>(begin: 1.0, end: 1.04).animate(CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut)),
        child: Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: const [BoxShadow(color: Color(0x8CA0A0A0), offset: Offset(0, 5), blurRadius: 0)],
                ),
                child: widget.appIconIndex != 0
                    ? Center(
                        child: ResoniaBrandMark(
                          iconIndex: widget.appIconIndex,
                          size: 48,
                          color: Colors.black,
                        ),
                      )
                    : AnimatedBuilder(
                        animation: _waveCtrl,
                        builder: (_, __) => CustomPaint(
                          painter: _SplashLogoPainter(_waveCtrl.value),
                        ),
                      ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Resonia',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Audio & Visual Studio',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.6),
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 22),
              Container(
                width: 130,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: AnimatedBuilder(
                  animation: _waveCtrl,
                  builder: (_, __) => FractionallySizedBox(
                    alignment: Alignment(-1.0 + _waveCtrl.value * 2.0, 0),
                    widthFactor: 0.45,
                    child: Container(
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashLogoPainter extends CustomPainter {
  final double anim;
  _SplashLogoPainter(this.anim);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 88.0;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final scale = 52.0 / 32.0 * w;
    canvas.save();
    canvas.translate(cx - 16 * scale, cy - 16 * scale);
    canvas.scale(scale, scale);

    canvas.drawCircle(
      const Offset(16, 16),
      13,
      Paint()
        ..color = Colors.black.withOpacity(0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    const bars = [
      (8.0, 13.0, 19.0, 0.0),
      (12.0, 9.5, 22.5, 0.12),
      (16.0, 7.0, 25.0, 0.24),
      (20.0, 10.5, 21.5, 0.36),
      (24.0, 13.5, 18.5, 0.48),
    ];
    final p = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;

    for (final b in bars) {
      final t = ((anim + b.$4) % 1.0);
      final k = 0.55 + (1.08 - 0.55) * t;
      final mid = (b.$2 + b.$3) / 2;
      final half = (b.$3 - b.$2) / 2 * k;
      canvas.drawLine(Offset(b.$1, mid - half), Offset(b.$1, mid + half), p);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SplashLogoPainter oldDelegate) => true;
}
