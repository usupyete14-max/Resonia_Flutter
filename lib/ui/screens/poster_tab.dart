import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';

class PosterTab extends StatelessWidget {
  final AppState state;
  final VoidCallback onNewPoster;
  final void Function(PosterItem p) onOpenPoster;

  const PosterTab({
    super.key,
    required this.state,
    required this.onNewPoster,
    required this.onOpenPoster,
  });

  String _fmtDate(int ts) {
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final list = state.posters;

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 12),
          child: Text('Poster lagu', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink)),
        ),
        InkWell(
          onTap: onNewPoster,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(16)),
                  child: Center(
                    child: ResoniaIcon(ResoniaIconType.poster, size: 26, color: p.accentInk, strokeWidth: 2.2),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Poster Baru', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink)),
                      Text(
                        'Susun kartu kaca estetik & cahaya sinematik',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.muted),
                      ),
                    ],
                  ),
                ),
                ResoniaIcon(ResoniaIconType.chev, size: 22, color: p.muted),
              ],
            ),
          ),
        ),
        if (list.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.line),
            ),
            child: Text(
              'Belum ada poster tersimpan. Ketuk Poster Baru atau tombol + untuk membuat poster lagu pertamamu.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, height: 1.45),
            ),
          )
        else
          for (final item in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                onTap: () => onOpenPoster(item),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.line),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 68,
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.line),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ResoniaIcon(ResoniaIconType.poster, size: 22, color: p.ink),
                            const SizedBox(height: 4),
                            Text(
                              item.ratio,
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.ink),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${item.title} · ${item.layout.toUpperCase()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: p.muted),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _fmtDate(item.updated > 0 ? item.updated : item.created),
                              style: TextStyle(fontSize: 12, color: p.muted.withOpacity(0.8)),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _showPosterMenu(context, state, item),
                        icon: ResoniaIcon(ResoniaIconType.more, size: 22, color: p.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

void _showPosterMenu(BuildContext context, AppState state, PosterItem poster) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final p = ResoniaThemeScope.of(context);
      return Container(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: p.line), left: BorderSide(color: p.line), right: BorderSide(color: p.line)),
        ),
        padding: EdgeInsets.fromLTRB(14, 10, 14, 14 + MediaQuery.of(ctx).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
              child: Text(poster.name, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.ink)),
            ),
            ListTile(
              leading: ResoniaIcon(ResoniaIconType.edit, color: p.ink),
              title: Text('Ganti nama', style: TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
              onTap: () async {
                Navigator.pop(ctx);
                final v = await showAskTextDialog(context, 'Ganti nama poster', poster.name);
                if (v != null) await state.renamePoster(poster, v);
              },
            ),
            ListTile(
              leading: ResoniaIcon(ResoniaIconType.trash, color: p.signal),
              title: Text('Hapus poster', style: TextStyle(color: p.signal, fontWeight: FontWeight.w700)),
              onTap: () async {
                Navigator.pop(ctx);
                await state.deletePoster(poster.id);
              },
            ),
          ],
        ),
      );
    },
  );
}
