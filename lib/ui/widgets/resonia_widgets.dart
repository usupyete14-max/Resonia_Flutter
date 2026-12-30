import 'package:flutter/material.dart';
import '../../core/theme.dart';
import 'resonia_icons.dart';

class ResoniaCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const ResoniaCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.line),
      ),
      child: child,
    );
  }
}

class ResoniaButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final bool primary;
  final bool pill;
  final double minHeight;
  final EdgeInsetsGeometry? padding;

  const ResoniaButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.primary = false,
    this.pill = false,
    this.minHeight = 46,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final disabled = onPressed == null;
    final bg = primary ? p.accent : (pill ? p.surface : p.surface2);
    final fg = primary ? p.accentInk : p.ink;
    final border = primary ? p.accent : p.line;

    return Opacity(
      opacity: disabled ? 0.45 : 1.0,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(pill ? 999 : 14),
          child: Container(
            constraints: BoxConstraints(minHeight: pill ? 40 : minHeight),
            padding: padding ?? EdgeInsets.symmetric(horizontal: pill ? 14 : 18),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(pill ? 999 : 14),
              border: Border.all(color: border),
              boxShadow: primary && !disabled
                  ? [BoxShadow(color: p.edge, offset: const Offset(0, 3), blurRadius: 0)]
                  : null,
            ),
            child: DefaultTextStyle(
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: pill ? 14 : 15,
              ),
              child: IconTheme(
                data: IconThemeData(color: fg, size: pill ? 18 : 20),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [child],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Plus3dButton extends StatelessWidget {
  final VoidCallback onPressed;
  const Plus3dButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: p.accent,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: p.edge, offset: const Offset(0, 4), blurRadius: 0)],
        ),
        child: Center(
          child: ResoniaIcon(ResoniaIconType.plus, size: 26, color: p.accentInk, strokeWidth: 2.4),
        ),
      ),
    );
  }
}

class ResoniaSeg<T> extends StatelessWidget {
  final List<T> items;
  final T value;
  final String Function(T) label;
  final Color? Function(T)? swatchColor;
  final ValueChanged<T> onChanged;

  const ResoniaSeg({
    super.key,
    required this.items,
    required this.value,
    required this.label,
    required this.onChanged,
    this.swatchColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: items.map((item) {
        final active = item == value;
        final sw = swatchColor?.call(item);
        return GestureDetector(
          onTap: () => onChanged(item),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: EdgeInsets.symmetric(horizontal: sw != null ? 12 : 16, vertical: 8),
            decoration: BoxDecoration(
              color: active ? p.accent : p.surface2,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: active ? p.accent : p.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sw != null) ...[
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: sw,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.grey.withOpacity(0.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label(item),
                  style: TextStyle(
                    color: active ? p.accentInk : p.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class ResoniaSlider extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  const ResoniaSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final clamped = value.clamp(min, max);
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 6,
        activeTrackColor: p.accent,
        inactiveTrackColor: p.rng,
        disabledActiveTrackColor: p.accent.withOpacity(0.4),
        disabledInactiveTrackColor: p.rng.withOpacity(0.4),
        thumbColor: p.accent,
        disabledThumbColor: p.accent.withOpacity(0.4),
        overlayColor: p.accent.withOpacity(0.12),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        thumbShape: const _PillThumbShape(),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Slider(
        value: clamped,
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    );
  }
}

class ResoniaOptionSlider<T> extends StatelessWidget {
  final String title;
  final List<T> items;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  final String? hint;

  const ResoniaOptionSlider({
    super.key,
    required this.title,
    required this.items,
    required this.value,
    required this.label,
    required this.onChanged,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final idx = items.indexOf(value).clamp(0, items.length - 1);
    final current = items[idx];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label(current),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.accentInk),
              ),
            ),
          ],
        ),
        if (hint != null) ...[
          const SizedBox(height: 2),
          Text(hint!, style: TextStyle(fontSize: 12, color: p.muted)),
        ],
        const SizedBox(height: 2),
        ResoniaSlider(
          value: idx.toDouble(),
          min: 0,
          max: (items.length - 1).toDouble(),
          divisions: items.length > 1 ? items.length - 1 : null,
          onChanged: (v) {
            final next = items[v.round().clamp(0, items.length - 1)];
            if (next != current) onChanged(next);
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: items.map((item) {
              final active = item == current;
              return Text(
                label(item),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? p.ink : p.muted,
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class _PillThumbShape extends SliderComponentShape {
  const _PillThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(14, 24);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final c = context.canvas;
    final rect = Rect.fromCenter(center: center, width: 14, height: 24);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(7));
    c.drawRRect(rr, Paint()..color = sliderTheme.thumbColor ?? Colors.white);
    c.drawRRect(
      rr,
      Paint()
        ..color = sliderTheme.inactiveTrackColor ?? Colors.black26
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }
}

Future<String?> showAskTextDialog(BuildContext context, String title, String initial) {
  final ctrl = TextEditingController(text: initial);
  ctrl.selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.78),
    builder: (ctx) {
      final p = ResoniaThemeScope.of(context);
      return Dialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: p.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: p.ink)),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 60,
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  counterText: '',
                  filled: true,
                  fillColor: p.bg,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: p.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: p.line),
                  ),
                ),
                onSubmitted: (v) => Navigator.pop(ctx, v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => Navigator.pop(ctx, null),
                      child: const Text('Batal'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      onPressed: () => Navigator.pop(ctx, ctrl.text),
                      child: const Text('Simpan'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
