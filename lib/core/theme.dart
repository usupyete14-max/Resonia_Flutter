import 'package:flutter/material.dart';

class ResoniaPalette {
  final Color bg;
  final Color surface;
  final Color surface2;
  final Color ink;
  final Color muted;
  final Color line;
  final Color accent;
  final Color accentInk;
  final Color signal;
  final Color dim;
  final Color ok;
  final Color rng;
  final Color edge;
  final bool isDark;

  const ResoniaPalette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.ink,
    required this.muted,
    required this.line,
    required this.accent,
    required this.accentInk,
    required this.signal,
    required this.dim,
    required this.ok,
    required this.rng,
    required this.edge,
    required this.isDark,
  });

  static const light = ResoniaPalette(
    bg: Color(0xFFF3F3F5),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFECECEF),
    ink: Color(0xFF0A0A0B),
    muted: Color(0xFF6C6C74),
    line: Color(0xFFDCDCE1),
    accent: Color(0xFF0A0A0B),
    accentInk: Color(0xFFFFFFFF),
    signal: Color(0xFFD8480C),
    dim: Color(0xBDF3F3F5),
    ok: Color(0xFF14804A),
    rng: Color(0x24000000),
    edge: Color(0x52000000),
    isDark: false,
  );

  static const dark = ResoniaPalette(
    bg: Color(0xFF000000),
    surface: Color(0xFF111113),
    surface2: Color(0xFF1C1C1F),
    ink: Color(0xFFFFFFFF),
    muted: Color(0xFF8E8E95),
    line: Color(0xFF26262A),
    accent: Color(0xFFFFFFFF),
    accentInk: Color(0xFF000000),
    signal: Color(0xFFFF7A52),
    dim: Color(0xA8000000),
    ok: Color(0xFF4CD08A),
    rng: Color(0x33FFFFFF),
    edge: Color(0x8CA0A0A0),
    isDark: true,
  );

  static const eventLight = ResoniaPalette(
    bg: Color(0xFFF6F3EA),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEDE6D5),
    ink: Color(0xFF14110A),
    muted: Color(0xFF706552),
    line: Color(0xFFE0D7C2),
    accent: Color(0xFF8C6214),
    accentInk: Color(0xFFFFFBF2),
    signal: Color(0xFFD8480C),
    dim: Color(0xBDF6F3EA),
    ok: Color(0xFF14804A),
    rng: Color(0x246C4D10),
    edge: Color(0x52563C0A),
    isDark: false,
  );

  static const eventDark = ResoniaPalette(
    bg: Color(0xFF06070C),
    surface: Color(0xFF11131D),
    surface2: Color(0xFF1B1F2E),
    ink: Color(0xFFFBF8EE),
    muted: Color(0xFF989BB0),
    line: Color(0xFF282D42),
    accent: Color(0xFFF5C451),
    accentInk: Color(0xFF161105),
    signal: Color(0xFFFF7A52),
    dim: Color(0xA806070C),
    ok: Color(0xFF4CD08A),
    rng: Color(0x33F5C451),
    edge: Color(0x8C9E7D28),
    isDark: true,
  );
}

/// Year-end 2027 event controller: active Dec 1, 2026 through Jan 7, 2027; ends automatically after Jan 7, 2027.
class NewYearEventHelper {
  static final DateTime eventStart = DateTime(2026, 12, 1, 0, 0, 0);
  static final DateTime newYearDay = DateTime(2027, 1, 1, 0, 0, 0);
  static final DateTime eventEndExclusive = DateTime(2027, 1, 8, 0, 0, 0);

  static bool isEventActive({DateTime? now}) {
    final t = now ?? DateTime.now();
    return !t.isBefore(eventStart) && t.isBefore(eventEndExclusive);
  }

  static bool hasNewYearArrived({DateTime? now}) {
    final t = now ?? DateTime.now();
    return !t.isBefore(newYearDay);
  }

  static Duration timeToNewYear({DateTime? now}) {
    final t = now ?? DateTime.now();
    final diff = newYearDay.difference(t);
    return diff.isNegative ? Duration.zero : diff;
  }
}

class ResoniaThemeScope extends InheritedWidget {
  final ResoniaPalette palette;

  const ResoniaThemeScope({
    super.key,
    required this.palette,
    required super.child,
  });

  static ResoniaPalette of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<ResoniaThemeScope>();
    return w?.palette ?? ResoniaPalette.dark;
  }

  @override
  bool updateShouldNotify(ResoniaThemeScope oldWidget) =>
      palette.isDark != oldWidget.palette.isDark;
}

String fmtS(double t) {
  final sTotal = t.isFinite && t > 0 ? t : 0.0;
  final m = (sTotal / 60).floor();
  final s = (sTotal % 60).floor();
  return '$m:${s.toString().padLeft(2, '0')}';
}

String fmtP(double t) {
  final sTotal = t.isFinite && t > 0 ? t : 0.0;
  final m = (sTotal / 60).floor();
  final s = sTotal - m * 60;
  return '${m.toString().padLeft(2, '0')}:${s.toStringAsFixed(1).padLeft(4, '0')}';
}

String fmtHMS(double t) {
  final total = (t.isFinite && t > 0 ? t : 0.0).round();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

String decComma(num n, [int decimals = 1]) {
  return n.toStringAsFixed(decimals).replaceAll('.', ',');
}

String fmtBytes(int n) {
  if (n >= 1073741824) return '${decComma(n / 1073741824, 2)} GB';
  if (n >= 1048576) return '${decComma(n / 1048576, 1)} MB';
  return '${(n / 1024).round().clamp(0, 999999)} KB';
}

const List<Color> bgColors = [
  Color(0xFF5B606A),
  Color(0xFF23283A),
  Color(0xFF1D3B5C),
  Color(0xFF3F2358),
  Color(0xFF17432B),
];

const List<String> bgNames = ['Otomatis', 'Abu', 'Biru', 'Ungu', 'Hijau'];

class ExportQualityOption {
  final int k;
  final int w;
  final int h;
  final String n;
  final String d;
  const ExportQualityOption(this.k, this.w, this.h, this.n, this.d);
}

const List<ExportQualityOption> exportQualityOptions = [
  ExportQualityOption(360, 360, 640, '360p', 'Hemat, file kecil'),
  ExportQualityOption(540, 540, 960, '540p', 'Standar'),
  ExportQualityOption(720, 720, 1280, '720p', 'HD, disarankan'),
  ExportQualityOption(1080, 1080, 1920, '1080p', 'Full HD, butuh perangkat kuat'),
];

const List<int> exportFpsOptions = [24, 30, 60];

int exportBitrate(int w, int h, int fps) {
  final raw = (w * h * fps * 0.11).round();
  return raw.clamp(1200000, 12000000);
}
