import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/export_queue.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';
import 'export_result_page.dart';

/// Opens a dialog to configure quality & FPS for exporting one or multiple projects to the Export tab queue.
Future<({int q, int f})?> showQuickExportConfigDialog(
  BuildContext context,
  AppState state, {
  required String title,
  required int count,
  bool defaultLandscape = false,
  bool hasBgVideo = false,
}) {
  int q = state.settings.expQ;
  int f = state.settings.expF;
  if (!exportQualityOptions.any((e) => e.k == q)) q = 720;
  if (!exportFpsOptions.contains(f)) f = 30;

  return showDialog<({int q, int f})>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.78),
    builder: (ctx) {
      final p = ResoniaThemeScope.of(context);
      return StatefulBuilder(
        builder: (_, setLocal) {
          final qOpt = exportQualityOptions.firstWhere((e) => e.k == q);
          final ew = defaultLandscape ? qOpt.h : qOpt.w;
          final eh = defaultLandscape ? qOpt.w : qOpt.h;
          final info = count > 1
              ? '$count video akan diproses berurutan di latar belakang (${qOpt.n} · $f fps) agar HP tetap lancar.'
              : '${qOpt.d} · $ew×$eh · $f fps · masuk antrean Ekspor.${hasBgVideo ? ' Video latar butuh waktu ekstra.' : ''}';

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
                    Text(title, style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w700, color: p.ink)),
                    const SizedBox(height: 12),
                    Text('Kualitas', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.muted)),
                    const SizedBox(height: 6),
                    ResoniaSeg<int>(
                      items: exportQualityOptions.map((e) => e.k).toList(),
                      value: q,
                      label: (v) => exportQualityOptions.firstWhere((e) => e.k == v).n,
                      onChanged: (v) => setLocal(() => q = v),
                    ),
                    const SizedBox(height: 12),
                    Text('Frame rate', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.muted)),
                    const SizedBox(height: 6),
                    ResoniaSeg<int>(
                      items: exportFpsOptions,
                      value: f,
                      label: (v) => '$v fps',
                      onChanged: (v) => setLocal(() => f = v),
                    ),
                    const SizedBox(height: 10),
                    Text(info, style: TextStyle(fontSize: 12.5, color: p.muted, height: 1.35)),
                    const SizedBox(height: 14),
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
                            onPressed: () => Navigator.pop(ctx, (q: q, f: f)),
                            child: Text(count > 1 ? 'Ekspor ($count)' : 'Masuk Antrean'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// Multi-select sheet allowing user to pick multiple projects at once and queue them for export.
Future<void> showBatchExportPickerSheet(BuildContext context, AppState state) async {
  final eligible = state.projects.where((p) => p.activeTrack != null).toList();
  if (eligible.isEmpty) {
    state.showToast('Belum ada proyek video yang memiliki lagu/audio.', err: true);
    return;
  }
  final selectedIds = <int>{};
  final confirmed = await showModalBottomSheet<List<ProjectItem>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final p = ResoniaThemeScope.of(context);
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final allSel = selectedIds.length == eligible.length;
          return Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Pilih Video untuk Diekspor',
                        style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: p.ink),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setLocal(() {
                          if (allSel) {
                            selectedIds.clear();
                          } else {
                            selectedIds.addAll(eligible.map((e) => e.id));
                          }
                        });
                      },
                      child: Text(
                        allSel ? 'Batal Semua' : 'Pilih Semua',
                        style: TextStyle(color: p.accent, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: eligible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final proj = eligible[i];
                      final tr = proj.activeTrack!;
                      final checked = selectedIds.contains(proj.id);
                      return InkWell(
                        onTap: () {
                          setLocal(() {
                            if (checked) {
                              selectedIds.remove(proj.id);
                            } else {
                              selectedIds.add(proj.id);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: checked ? p.accent.withOpacity(0.12) : p.surface2,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: checked ? p.accent : p.line),
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: checked,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                onChanged: (_) {
                                  setLocal(() {
                                    if (checked) {
                                      selectedIds.remove(proj.id);
                                    } else {
                                      selectedIds.add(proj.id);
                                    }
                                  });
                                },
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      proj.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.ink),
                                    ),
                                    Text(
                                      '${proj.landscape ? '16:9 Landscape' : '9:16 Potrait'} · ${fmtS(tr.duration)}',
                                      style: TextStyle(fontSize: 12, color: p.muted),
                                    ),
                                  ],
                                ),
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
                  primary: true,
                  onPressed: selectedIds.isEmpty
                      ? null
                      : () {
                          final chosen = eligible.where((e) => selectedIds.contains(e.id)).toList();
                          Navigator.pop(ctx, chosen);
                        },
                  child: Text(
                    selectedIds.isEmpty ? 'Pilih minimal 1 video' : 'Lanjut (${selectedIds.length} video)',
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
  if (confirmed == null || confirmed.isEmpty || !context.mounted) return;
  final cfg = await showQuickExportConfigDialog(
    context,
    state,
    title: 'Ekspor ${confirmed.length} Video',
    count: confirmed.length,
    defaultLandscape: confirmed.length == 1 ? confirmed.first.landscape : false,
  );
  if (cfg != null) {
    state.enqueueBatchVideoExports(confirmed, qualityK: cfg.q, fps: cfg.f);
  }
}

class ExportsTab extends StatelessWidget {
  final AppState state;

  const ExportsTab({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final jobs = state.exportQueue;
    final hasFinished = jobs.any((e) => !e.isActive);
    final hasResumable = jobs.any(
      (e) => e.status == ExportJobStatus.error || e.status == ExportJobStatus.cancelled,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 114),
      children: [
        // Top Batch Export Card
        InkWell(
          onTap: () => showBatchExportPickerSheet(context, state),
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: p.accent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: ResoniaIcon(ResoniaIconType.down, size: 24, color: p.accentInk, strokeWidth: 2.3),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ekspor Banyak Video',
                        style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: p.ink),
                      ),
                      Text(
                        'Pilih 1 atau banyak proyek sekaligus untuk diproses di latar belakang',
                        style: TextStyle(fontSize: 13, color: p.muted),
                      ),
                    ],
                  ),
                ),
                ResoniaIcon(ResoniaIconType.chev, size: 22, color: p.muted),
              ],
            ),
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Antrean Ekspor (${jobs.length})',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink),
                ),
              ),
              if (hasResumable)
                GestureDetector(
                  onTap: () => state.resumeAllPendingExports(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                    child: Text('Lanjutkan semua', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.accent)),
                  ),
                ),
              if (hasFinished)
                GestureDetector(
                  onTap: () => state.clearFinishedExportJobs(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                    child: Text('Bersihkan selesai', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.muted)),
                  ),
                ),
            ],
          ),
        ),

        if (jobs.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.line),
            ),
            child: Text(
              'Belum ada video di antrean ekspor.\nKetuk "Ekspor Banyak Video" di atas, pilih Ekspor dari titik 3 di tab Video, atau masukkan ke antrean saat mengekspor dari dalam editor proyek.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, height: 1.45),
            ),
          )
        else
          for (final job in jobs)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ExportJobCard(state: state, job: job),
            ),
      ],
    );
  }
}

class _ExportJobCard extends StatelessWidget {
  final AppState state;
  final ExportJobItem job;

  const _ExportJobCard({required this.state, required this.job});

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final pct = (job.progress.clamp(0.0, 1.0) * 100).round();
    final Color statusColor = switch (job.status) {
      ExportJobStatus.running => p.accent,
      ExportJobStatus.done => p.ok,
      ExportJobStatus.error => p.signal,
      ExportJobStatus.cancelled => p.muted,
      ExportJobStatus.queued => p.muted,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: job.status == ExportJobStatus.running ? p.accent : p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.projectName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${job.qualityK}p · ${job.fps} fps · ${job.landscape ? '16:9' : '9:16'}',
                      style: TextStyle(fontSize: 12.5, color: p.muted, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: statusColor.withOpacity(0.4)),
                ),
                child: Text(
                  job.status == ExportJobStatus.running ? '$pct%' : job.statusText,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: statusColor),
                ),
              ),
            ],
          ),
          if (job.status == ExportJobStatus.running || job.status == ExportJobStatus.queued) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: job.status == ExportJobStatus.queued ? null : job.progress.clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: p.rng,
                color: p.accent,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(job.statusText, style: TextStyle(fontSize: 12, color: p.muted)),
                ),
                TextButton(
                  onPressed: () => state.cancelExportJob(job.id),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: p.signal,
                  ),
                  child: const Text('Batalkan', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ] else if (job.status == ExportJobStatus.done && job.result != null) ...[
            Builder(builder: (_) {
              final hasLocal = job.result!.mp4Path.isNotEmpty && File(job.result!.mp4Path).existsSync();
              final hasBackupUri = job.savedUri != null && job.savedUri!.isNotEmpty;
              final canShare = hasLocal || hasBackupUri;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  if (!canShare)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'File video lama terhapus/tidak ditemukan — silakan ekspor ulang.',
                        style: TextStyle(fontSize: 12, color: p.signal, fontWeight: FontWeight.w600),
                      ),
                    ),
                  InkWell(
                    onTap: () => state.toggleExportSharedToTikTok(job.id),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: (job.sharedToTikTok ? const Color(0xFF1DB954) : p.muted).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (job.sharedToTikTok ? const Color(0xFF1DB954) : p.line).withOpacity(0.65),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            job.sharedToTikTok ? Icons.check_circle_rounded : Icons.schedule_rounded,
                            size: 15,
                            color: job.sharedToTikTok ? const Color(0xFF1DB954) : p.muted,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              job.sharedToTikTok ? 'Sudah upload ke TikTok ✓' : 'Belum upload ke TikTok',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: job.sharedToTikTok ? const Color(0xFF1DB954) : p.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Ubah',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: p.ink.withOpacity(0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: canShare
                            ? ResoniaButton(
                                primary: true,
                                minHeight: 40,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ExportResultPage(
                                        state: state,
                                        data: job.result!,
                                        exportJobId: job.id,
                                      ),
                                    ),
                                  );
                                },
                                child: const Text('Lihat & Simpan', style: TextStyle(fontSize: 13)),
                              )
                            : ResoniaButton(
                                primary: true,
                                minHeight: 40,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                onPressed: () => state.retryExportJob(job.id),
                                child: const Text('Ekspor Ulang', style: TextStyle(fontSize: 13)),
                              ),
                      ),
                      const SizedBox(width: 8),
                      ResoniaButton(
                        minHeight: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        onPressed: !canShare
                            ? () => state.retryExportJob(job.id)
                            : () async {
                                try {
                                  final direct = await NativeBridge.shareToTikTok(
                                    path: job.result!.mp4Path,
                                    title: job.result!.name,
                                    fallbackUri: job.savedUri,
                                  );
                                  state.markExportSharedToTikTok(jobId: job.id, mp4Path: job.result!.mp4Path);
                                  if (!direct) {
                                    state.showToast('Pilih TikTok pada menu berbagi.');
                                  }
                                } catch (e) {
                                  state.showToast('Gagal membuka TikTok: $e', err: true);
                                }
                              },
                        child: Text(
                          !canShare ? 'Ulangi' : (job.sharedToTikTok ? 'Upload Ulang' : 'TikTok'),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: () => state.removeExportJob(job.id),
                        icon: ResoniaIcon(ResoniaIconType.trash, size: 19, color: p.muted),
                      ),
                    ],
                  ),
                ],
              );
            }),
          ] else ...[
            if (job.errorMessage != null) ...[
              const SizedBox(height: 6),
              Text(job.errorMessage!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.signal)),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ResoniaButton(
                    primary: true,
                    minHeight: 38,
                    onPressed: () => state.retryExportJob(job.id),
                    child: const Text('Lanjutkan Ekspor', style: TextStyle(fontSize: 13)),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: () => state.removeExportJob(job.id),
                  icon: ResoniaIcon(ResoniaIconType.trash, size: 19, color: p.muted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
