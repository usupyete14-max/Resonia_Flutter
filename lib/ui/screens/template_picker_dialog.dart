import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../painters/template_painter.dart';
import '../widgets/resonia_widgets.dart';

Future<String?> showTemplatePickerDialog(BuildContext context) async {
  final sample = await _buildSampleCover();
  if (!context.mounted) {
    sample?.dispose();
    return null;
  }
  final chosen = await showDialog<String>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.78),
    builder: (_) => _TemplatePickerDialog(sampleCover: sample),
  );
  sample?.dispose();
  return chosen;
}

Future<ui.Image?> _buildSampleCover() async {
  try {
    final rec = ui.PictureRecorder();
    final g = Canvas(rec, const Rect.fromLTWH(0, 0, 320, 320));
    g.drawRect(
      const Rect.fromLTWH(0, 0, 320, 320),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          const Offset(320, 320),
          const [Color(0xFFFF7A45), Color(0xFFD11F4A), Color(0xFF3A0A24)],
          const [0.0, 0.55, 1.0],
        ),
    );
    g.drawRect(
      const Rect.fromLTWH(0, 0, 320, 320),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(110, 90),
          200,
          const [Color(0xD9FFE6C8), Color(0x00FFE6C8)],
        ),
    );
    final sil = Paint()..color = const Color(0x8C14000A);
    g.drawOval(Rect.fromCenter(center: const Offset(190, 330), width: 240, height: 300), sil);
    g.drawCircle(const Offset(190, 150), 44, sil);
    final pic = rec.endRecording();
    final img = await pic.toImage(320, 320);
    pic.dispose();
    return img;
  } catch (_) {
    return null;
  }
}

class _TemplatePickerDialog extends StatelessWidget {
  final ui.Image? sampleCover;
  const _TemplatePickerDialog({this.sampleCover});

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
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: MediaQuery.of(context).size.height * 0.86,
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Pilih template',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: allTemplates.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.46,
                  ),
                  itemBuilder: (_, i) {
                    final meta = allTemplates[i];
                    final dummy = ProjectItem(
                      id: 0,
                      name: 'Contoh',
                      created: 0,
                      updated: 0,
                      title: 'Judul lagu',
                      artist: 'Resonia',
                      tpl: meta.id,
                      zoom: (meta.id == 'wide' || meta.id == 'showcase') ? 1.0 : 0.88,
                      blur: 34,
                      style: 'glass',
                    );
                    return InkWell(
                      onTap: () => Navigator.pop(context, meta.id),
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: p.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  color: Colors.black,
                                  child: CustomPaint(
                                    painter: TemplatePainter(
                                      project: dummy,
                                      t: 24,
                                      duration: 59,
                                      playing: true,
                                      levels: const [0.5, 0.8, 0.95, 0.6, 0.85, 0.45, 0.7, 0.5, 0.35],
                                      beatScale: 1.0,
                                      animTime: 3.0,
                                      coverImage: sampleCover,
                                      lowPerfMode: true,
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              meta.title,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink),
                            ),
                            Text(
                              meta.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: p.muted, height: 1.25),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              ResoniaButton(
                onPressed: () => Navigator.pop(context, null),
                child: const Text('Batal'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
