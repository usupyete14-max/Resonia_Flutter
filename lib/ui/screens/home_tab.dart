import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';

class HomeTab extends StatefulWidget {
  final AppState state;
  final VoidCallback onNewProject;
  final void Function(String target) onGo;
  final void Function(ProjectItem p) onOpenProject;
  final void Function(ProjectItem p) onProjectMenu;

  const HomeTab({
    super.key,
    required this.state,
    required this.onNewProject,
    required this.onGo,
    required this.onOpenProject,
    required this.onProjectMenu,
  });

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  final PageController _heroPageCtrl = PageController();
  int _heroPage = 0;

  static const _currentUpdates = [
    'Optimasi besar anti-lag adaptif GPU & RAM HP',
    'Bagikan media ke Resonia → otomatis buka proyek baru',
    'Tab Ekspor tandai status Sudah / Belum upload TikTok',
    'Tab bar ringkas tanpa teks + Pengaturan kategori terpisah',
  ];

  @override
  void dispose() {
    _heroPageCtrl.dispose();
    super.dispose();
  }

  Widget _buildUpdateCard(ResoniaPalette p, bool hasEvent) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: p.accent,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.accent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: p.accentInk,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Center(
                  child: ResoniaBrandMark(
                    iconIndex: widget.state.settings.appIconIndex,
                    size: 24,
                    color: p.accent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pembaruan Terbaru Resonia v1.3',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: p.accentInk,
                      ),
                    ),
                    Text(
                      hasEvent ? 'Geser ke samping untuk lihat Event 2027 →' : 'Fitur terbaru yang aktif sekarang',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.accentInk.withOpacity(0.75),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: p.accentInk.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: _currentUpdates
                  .map(
                    (line) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(color: p.accentInk, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w600,
                                color: p.accentInk.withOpacity(0.94),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final recent = widget.state.projects.take(3).toList();
    final eventActive = NewYearEventHelper.isEventActive();
    final slides = <Widget>[
      _buildUpdateCard(p, eventActive),
      if (eventActive)
        _NewYear2027Banner(
          palette: p,
          fireworksOn: widget.state.settings.newYearEventTheme && !widget.state.settings.reduceMotion,
          lowPerf: widget.state.settings.perfMode == 'low',
        ),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 114),
      children: [
        // Kartu geser: Pembaruan Terbaru + Event Akhir Tahun
        SizedBox(
          height: 196,
          child: PageView.builder(
            controller: _heroPageCtrl,
            itemCount: slides.length,
            onPageChanged: (idx) => setState(() => _heroPage = idx),
            itemBuilder: (_, idx) => slides[idx],
          ),
        ),
        if (slides.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(slides.length, (idx) {
              final active = idx == _heroPage;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: active ? 20 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: active ? p.accent : p.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          ),
        ],
        const SizedBox(height: 14),

        // Hero "Proyek Baru"
        InkWell(
          onTap: widget.onNewProject,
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
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: p.accent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: ResoniaIcon(ResoniaIconType.plus, size: 28, color: p.accentInk, strokeWidth: 2.4),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Proyek Baru',
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink, letterSpacing: -0.2),
                      ),
                      Text(
                        'Mulai mengedit sekarang',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: p.muted),
                      ),
                    ],
                  ),
                ),
                ResoniaIcon(ResoniaIconType.chev, size: 22, color: p.muted),
              ],
            ),
          ),
        ),

        // Section "Proyek terbaru"
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 26, 2, 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Video terbaru', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink)),
              GestureDetector(
                onTap: () => widget.onGo('video'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('Semua ›', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.muted)),
                ),
              ),
            ],
          ),
        ),

        if (recent.isEmpty)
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
          )
        else
          ...recent.map((proj) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ProjectRowCard(
                  project: proj,
                  onTap: () => widget.onOpenProject(proj),
                  onMore: () => widget.onProjectMenu(proj),
                ),
              )),
      ],
    );
  }
}

class ProjectRowCard extends StatelessWidget {
  final ProjectItem project;
  final VoidCallback onTap;
  final VoidCallback onMore;

  const ProjectRowCard({
    super.key,
    required this.project,
    required this.onTap,
    required this.onMore,
  });

  String _fmtAgo(int ts) {
    final s = (DateTime.now().millisecondsSinceEpoch - ts) / 1000.0;
    if (s < 60) return 'Baru saja';
    if (s < 3600) return '${(s / 60).floor()} menit lalu';
    if (s < 86400) return '${(s / 3600).floor()} jam lalu';
    if (s < 86400 * 30) return '${(s / 86400).floor()} hari lalu';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final d = project.activeTrack;
    final hasCov = project.coverPath != null && File(project.coverPath!).existsSync();
    final dt = project.updated > 0 ? project.updated : project.created;
    final ratioLabel = project.landscape ? '16:9' : '9:16';

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 9, 10, 9),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(15),
              child: Row(
                children: [
                  SizedBox(
                    width: 76,
                    height: 76,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(color: p.surface2),
                          if (hasCov)
                            Image.file(File(project.coverPath!), fit: BoxFit.cover)
                          else
                            Center(child: ResoniaIcon(ResoniaIconType.note, size: 28, color: p.muted)),
                          if (d != null)
                            Positioned(
                              left: 5,
                              bottom: 5,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.62),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  fmtHMS(d.duration),
                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          project.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink),
                        ),
                        Text(
                          d != null ? '$ratioLabel · ${fmtS(d.duration)}' : 'Belum ada lagu',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.muted),
                        ),
                        if (dt > 0)
                          Text(
                            _fmtAgo(dt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.muted),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: onMore,
            borderRadius: BorderRadius.circular(21),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: p.surface2, shape: BoxShape.circle),
              child: Center(child: ResoniaIcon(ResoniaIconType.more, size: 22, color: p.ink)),
            ),
          ),
        ],
      ),
    );
  }
}

class _NewYear2027Banner extends StatefulWidget {
  final ResoniaPalette palette;
  final bool fireworksOn;
  final bool lowPerf;

  const _NewYear2027Banner({
    required this.palette,
    required this.fireworksOn,
    required this.lowPerf,
  });

  @override
  State<_NewYear2027Banner> createState() => _NewYear2027BannerState();
}

class _NewYear2027BannerState extends State<_NewYear2027Banner> with SingleTickerProviderStateMixin {
  late final AnimationController _fwCtrl;
  Timer? _clockTimer;
  Duration _remaining = NewYearEventHelper.timeToNewYear();
  bool _arrived = NewYearEventHelper.hasNewYearArrived();

  @override
  void initState() {
    super.initState();
    _fwCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
    if (widget.fireworksOn) _fwCtrl.repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final rem = NewYearEventHelper.timeToNewYear();
      final arr = NewYearEventHelper.hasNewYearArrived();
      if (rem != _remaining || arr != _arrived) {
        setState(() {
          _remaining = rem;
          _arrived = arr;
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant _NewYear2027Banner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fireworksOn != oldWidget.fireworksOn) {
      if (widget.fireworksOn) {
        _fwCtrl.repeat();
      } else {
        _fwCtrl.stop();
      }
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _fwCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final days = _remaining.inDays;
    final hours = _remaining.inHours % 24;
    final mins = _remaining.inMinutes % 60;
    final secs = _remaining.inSeconds % 60;
    final festive = widget.fireworksOn;

    final bgTop = p.isDark
        ? (festive ? const Color(0xFF15192B) : p.surface)
        : (festive ? const Color(0xFF282012) : p.surface);
    final bgBot = p.isDark
        ? (festive ? const Color(0xFF0A0D18) : p.surface2)
        : (festive ? const Color(0xFF19130A) : p.surface2);
    final gold = festive ? const Color(0xFFF5C451) : p.ink;
    final fg = festive ? Colors.white : p.ink;

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [bgTop, bgBot],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: festive ? gold.withOpacity(0.45) : p.line),
          ),
          child: Stack(
            children: [
              if (widget.fireworksOn)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _fwCtrl,
                      builder: (_, __) => CustomPaint(
                        painter: _FireworksBannerPainter(
                          phase: _fwCtrl.value,
                          gold: gold,
                          lowPerf: widget.lowPerf,
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: gold.withOpacity(festive ? 0.20 : 0.10),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: gold.withOpacity(0.35)),
                          ),
                          child: Text(
                            'EVENT AKHIR TAHUN',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: gold),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          's/d 7 Jan 2027',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg.withOpacity(0.7)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _arrived ? 'Selamat Tahun Baru 2027!' : 'Menuju Tahun Baru 2027',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _arrived
                          ? 'Rayakan awal tahun dengan video & poster musik terbaikmu.'
                          : 'Hitung mundur ke 1 Januari 2027',
                      style: TextStyle(fontSize: 12.5, color: fg.withOpacity(0.75)),
                    ),
                    if (!_arrived) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _countCell(days.toString().padLeft(2, '0'), 'Hari', gold, fg),
                          const SizedBox(width: 8),
                          _countCell(hours.toString().padLeft(2, '0'), 'Jam', gold, fg),
                          const SizedBox(width: 8),
                          _countCell(mins.toString().padLeft(2, '0'), 'Menit', gold, fg),
                          const SizedBox(width: 8),
                          _countCell(secs.toString().padLeft(2, '0'), 'Detik', gold, fg),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _countCell(String val, String label, Color accent, Color fg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.24),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withOpacity(0.32)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: accent)),
            Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg.withOpacity(0.72))),
          ],
        ),
      ),
    );
  }
}

class _FireworksBannerPainter extends CustomPainter {
  final double phase;
  final Color gold;
  final bool lowPerf;

  const _FireworksBannerPainter({
    required this.phase,
    required this.gold,
    required this.lowPerf,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const bursts = [
      (cx: 0.82, cy: 0.28, off: 0.0, c: Color(0xFFFFD166), rad: 34.0),
      (cx: 0.93, cy: 0.62, off: 0.34, c: Color(0xFF72EFDD), rad: 28.0),
      (cx: 0.68, cy: 0.22, off: 0.67, c: Color(0xFFFF99C8), rad: 24.0),
    ];
    final rays = lowPerf ? 8 : 12;
    for (final b in bursts) {
      final p = (phase + b.off) % 1.0;
      final fade = (1.0 - p).clamp(0.0, 1.0);
      final alpha = (math.sin(p * math.pi) * fade).clamp(0.0, 0.85);
      if (alpha <= 0.02) continue;
      final origin = Offset(size.width * b.cx, size.height * b.cy);
      final radius = b.rad * (0.25 + 0.95 * p);
      final dotP = Paint()..color = b.c.withOpacity(alpha);
      for (int i = 0; i < rays; i++) {
        final a = (i / rays) * math.pi * 2.0 + b.off;
        final px = origin.dx + math.cos(a) * radius;
        final py = origin.dy + math.sin(a) * radius + p * 6.0;
        canvas.drawCircle(Offset(px, py), (1.8 + 1.2 * fade), dotP);
      }
      canvas.drawCircle(origin, 2.2 * fade, Paint()..color = gold.withOpacity(alpha * 0.6));
    }
  }

  @override
  bool shouldRepaint(covariant _FireworksBannerPainter old) =>
      old.phase != phase || old.gold != gold || old.lowPerf != lowPerf;
}
