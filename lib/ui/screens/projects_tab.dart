import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/project_store.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';
import 'exports_tab.dart';
import 'home_tab.dart';

class ProjectsTab extends StatefulWidget {
  final AppState state;
  final void Function(ProjectItem p) onOpenProject;

  const ProjectsTab({super.key, required this.state, required this.onOpenProject});

  @override
  State<ProjectsTab> createState() => _ProjectsTabState();
}

class _ProjectsTabState extends State<ProjectsTab> {
  String _usageText = '';

  @override
  void initState() {
    super.initState();
    _refreshUsage();
  }

  Future<void> _refreshUsage() async {
    final bytes = await AppStore.computeProjectsDiskBytes();
    if (!mounted) return;
    setState(() {
      _usageText = 'Terpakai ${fmtBytes(bytes)}';
    });
  }

  String _fmtLongDate(int ts) {
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    const months = [
      'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
      'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final list = widget.state.projects;

    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        child: Text('Semua video', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink)),
      ),
    ];

    if (list.isEmpty) {
      children.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 26),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.line),
          ),
          child: Text(
            'Belum ada proyek. Ketuk Proyek Baru untuk mulai.',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.muted),
          ),
        ),
      );
    } else {
      String lastGroup = '';
      for (final proj in list) {
        final g = _fmtLongDate(proj.updated > 0 ? proj.updated : proj.created);
        if (g.isNotEmpty && g != lastGroup) {
          lastGroup = g;
          children.add(
            Padding(
              padding: EdgeInsets.fromLTRB(4, children.length == 1 ? 2 : 12, 4, 8),
              child: Text(g, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.muted)),
            ),
          );
        }
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ProjectRowCard(
              project: proj,
              onTap: () => widget.onOpenProject(proj),
              onMore: () => showProjectMenuSheet(context, widget.state, proj),
            ),
          ),
        );
      }
    }

    children.add(
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: ResoniaIcon(ResoniaIconType.phone, size: 22, color: p.ink),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tersimpan di aplikasi ini', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
                    const SizedBox(height: 2),
                    Text(
                      'Proyek, audio, dan cover disimpan di dalam aplikasi. Menghapus data aplikasi atau mencopotnya ikut menghapus proyek, jadi ekspor videonya secara berkala.',
                      style: TextStyle(fontSize: 14.5, color: p.muted, height: 1.45),
                    ),
                    if (_usageText.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(_usageText, style: TextStyle(fontSize: 14, color: p.muted.withOpacity(0.85))),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: children,
    );
  }
}

void showProjectMenuSheet(BuildContext context, AppState state, ProjectItem proj) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final p = ResoniaThemeScope.of(context);
      return Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: p.line),
            left: BorderSide(color: p.line),
            right: BorderSide(color: p.line),
          ),
        ),
        padding: EdgeInsets.fromLTRB(14, 10, 14, 14 + MediaQuery.of(ctx).padding.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
              child: Text(
                proj.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.ink),
              ),
            ),
            _SheetBtn(
              icon: ResoniaIconType.edit,
              label: 'Ganti nama',
              color: p.ink,
              bg: p.surface2,
              onTap: () async {
                Navigator.pop(ctx);
                final v = await showAskTextDialog(context, 'Ganti nama proyek', proj.name);
                if (v != null) await state.renameProject(proj, v);
              },
            ),
            const SizedBox(height: 8),
            _SheetBtn(
              icon: ResoniaIconType.poster,
              label: 'Duplikat',
              color: p.ink,
              bg: p.surface2,
              onTap: () async {
                Navigator.pop(ctx);
                await state.duplicateProject(proj);
              },
            ),
            const SizedBox(height: 8),
            _SheetBtn(
              icon: ResoniaIconType.down,
              label: 'Ekspor ke antrean',
              color: p.ink,
              bg: p.surface2,
              onTap: () async {
                Navigator.pop(ctx);
                if (proj.activeTrack == null) {
                  state.showToast('Proyek ini belum memiliki audio/video.', err: true);
                  return;
                }
                final cfg = await showQuickExportConfigDialog(
                  context,
                  state,
                  title: 'Ekspor "${proj.name}"',
                  count: 1,
                  defaultLandscape: proj.landscape,
                  hasBgVideo: proj.bgVidPath != null && proj.bg == 0,
                );
                if (cfg != null) {
                  state.enqueueVideoExport(proj, qualityK: cfg.q, fps: cfg.f);
                }
              },
            ),
            const SizedBox(height: 8),
            _SheetBtn(
              icon: ResoniaIconType.trash,
              label: 'Hapus proyek',
              color: p.signal,
              bg: p.surface2,
              onTap: () {
                Navigator.pop(ctx);
                state.deleteProject(proj.id);
              },
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => Navigator.pop(ctx),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                height: 48,
                alignment: Alignment.center,
                child: Text('Batal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.muted)),
              ),
            ),
          ],
          ),
        ),
      );
    },
  );
}

class _SheetBtn extends StatelessWidget {
  final ResoniaIconType icon;
  final String label;
  final Color color;
  final Color bg;
  final VoidCallback onTap;

  const _SheetBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.bg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            ResoniaIcon(icon, size: 22, color: color),
            const SizedBox(width: 12),
            Text(label, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }
}
