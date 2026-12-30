import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/project_store.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';
import 'more_settings_page.dart';

void showDeveloperContactSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      final p = ResoniaThemeScope.of(context);
      Widget contactRow({
        required String label,
        required String value,
        required String url,
        bool showDivider = true,
      }) {
        return Column(
          children: [
            InkWell(
              onTap: () => NativeBridge.openUrl(url),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                child: Row(
                  children: [
                    Text(
                      label,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: p.ink),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        value,
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (showDivider) Divider(height: 1, thickness: 1, color: p.line),
          ],
        );
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: p.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(99)),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      'Hubungi dan ikuti',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.surface2,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.line),
                      ),
                      child: Text(
                        'UsupYete DEV',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(height: 1, thickness: 1, color: p.line),
                contactRow(
                  label: 'WhatsApp',
                  value: '+62 895-3821-30862',
                  url: 'https://wa.me/62895382130862',
                ),
                contactRow(
                  label: 'Instagram',
                  value: '@u5up_4rr',
                  url: 'https://www.instagram.com/u5up_4rr',
                ),
                contactRow(
                  label: 'TikTok',
                  value: '@yetefactory',
                  url: 'https://www.tiktok.com/@yetefactory',
                  showDivider: false,
                ),
                const SizedBox(height: 8),
                ResoniaButton(
                  minHeight: 44,
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Tutup'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class SettingsTab extends StatefulWidget {
  final AppState state;
  const SettingsTab({super.key, required this.state});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  Timer? _perfTimer;
  double _appRamMb = 0.0;
  double _cpuPercent = 0.0;
  bool _perfReady = false;

  @override
  void initState() {
    super.initState();
    _refreshPerf();
    _perfTimer = Timer.periodic(const Duration(milliseconds: 2200), (_) => _refreshPerf());
  }

  @override
  void dispose() {
    _perfTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshPerf() async {
    final st = await NativeBridge.getPerfStats();
    if (!mounted) return;
    if (st != null) {
      setState(() {
        _appRamMb = (st['appRamMb'] as num?)?.toDouble() ?? 0.0;
        _cpuPercent = (st['cpuPercent'] as num?)?.toDouble() ?? 0.0;
        _perfReady = true;
      });
    } else {
      setState(() {
        _appRamMb = ProcessInfo.currentRss / (1024.0 * 1024.0);
        _perfReady = true;
      });
    }
  }

  void _pushPage(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final s = widget.state.settings;
    final themeLabel = const {'auto': 'Otomatis', 'light': 'Terang', 'dark': 'Gelap'}[s.theme] ?? s.theme;
    final iconMeta = resoniaAppIcons.firstWhere(
      (e) => e.index == s.appIconIndex,
      orElse: () => resoniaAppIcons.first,
    );
    final perfLabel = const {'low': 'Hemat', 'balanced': 'Seimbang', 'high': 'Maksimal'}[s.perfMode] ?? s.perfMode;
    final pathLabel = const {
      'dcim': 'Galeri / DCIM',
      'movies': 'Movies',
      'downloads': 'Downloads',
      'custom': 'Folder Sendiri',
    }[s.exportPathMode] ?? s.exportPathMode;
    final aiLabel = const {'groq': 'Groq Whisper', 'gemini': 'Gemini AI', 'lrclib': 'LRCLIB'}[s.aiLyricsProvider] ?? s.aiLyricsProvider;

    return ListView(
      padding: const EdgeInsets.only(bottom: 114),
      children: [
        // Kartu Pengenal Developer — ketuk untuk memunculkan info "Hubungi dan ikuti"
        _DeveloperBannerCard(
          palette: p,
          iconIndex: s.appIconIndex,
          reduceMotion: s.reduceMotion,
          lowPerf: s.perfMode == 'low',
          onTap: () => showDeveloperContactSheet(context),
        ),

        // Daftar Kategori Pengaturan Terpisah
        _SettingsMenuCard(
          title: 'Tampilan & Ikon',
          subtitle: 'Tema $themeLabel · Ikon ${iconMeta.name}',
          icon: ResoniaIconType.img,
          onTap: () => _pushPage(DisplaySettingsPage(state: widget.state)),
        ),
        const SizedBox(height: 10),
        _SettingsMenuCard(
          title: 'Performa & Optimasi RAM/GPU',
          subtitle: _perfReady
              ? '$perfLabel ${s.previewFps} fps · RAM ${_appRamMb.round()} MB · CPU ${decComma(_cpuPercent, 1)}%'
              : '$perfLabel ${s.previewFps} fps · Mengukur…',
          icon: ResoniaIconType.gauge,
          onTap: () => _pushPage(PerformanceSettingsPage(state: widget.state)),
        ),
        const SizedBox(height: 10),
        _SettingsMenuCard(
          title: 'Audio & Pemutar',
          subtitle: 'MP3 ${s.mp3Kbps} kbps · Putar otomatis ${s.autoPlayOnAudioEdit ? "ON" : "OFF"}',
          icon: ResoniaIconType.note,
          onTap: () => _pushPage(AudioSettingsPage(state: widget.state)),
        ),
        const SizedBox(height: 10),
        _SettingsMenuCard(
          title: 'Ekspor & Penyimpanan',
          subtitle: '${s.expQ}p · ${s.expF} fps · $pathLabel',
          icon: ResoniaIconType.down,
          onTap: () => _pushPage(ExportSettingsPage(state: widget.state)),
        ),
        const SizedBox(height: 10),
        _SettingsMenuCard(
          title: 'Lirik Otomatis AI & Alat',
          subtitle: 'Provider $aiLabel · Pengaturan lainnya',
          icon: ResoniaIconType.sliders,
          onTap: () => _pushPage(AiLyricsSettingsPage(state: widget.state)),
        ),
        const SizedBox(height: 10),
        _SettingsMenuCard(
          title: 'Tentang & Reset',
          subtitle: 'Resonia · Versi 1.3 · UsupYete DEV',
          icon: ResoniaIconType.gear,
          onTap: () => _pushPage(AboutSettingsPage(state: widget.state)),
        ),
      ],
    );
  }
}

class _SettingsMenuCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final ResoniaIconType icon;
  final VoidCallback onTap;

  const _SettingsMenuCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.line),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: p.surface2,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: p.line),
              ),
              child: Center(child: ResoniaIcon(icon, size: 20, color: p.ink)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ResoniaIcon(ResoniaIconType.chev, size: 20, color: p.muted),
          ],
        ),
      ),
    );
  }
}

class _SettingsSubScaffold extends StatelessWidget {
  final AppState state;
  final String title;
  final List<Widget> Function(BuildContext context, ResoniaPalette p, AppSettings s) builder;

  const _SettingsSubScaffold({
    required this.state,
    required this.title,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (ctx, _) {
        final p = ResoniaThemeScope.of(ctx);
        final s = state.settings;
        return Scaffold(
          backgroundColor: p.bg,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  SizedBox(
                    height: 74,
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () => Navigator.pop(ctx),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: p.line),
                            ),
                            child: Center(child: ResoniaIcon(ResoniaIconType.back, size: 22, color: p.ink)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: p.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 32),
                      children: builder(ctx, p, s),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// =====================================================================
// HALAMAN 1: TAMPILAN & IKON
// =====================================================================
class DisplaySettingsPage extends StatelessWidget {
  final AppState state;
  const DisplaySettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return _SettingsSubScaffold(
      state: state,
      title: 'Tampilan & Ikon',
      builder: (ctx, p, s) => [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ResoniaOptionSlider<String>(
                title: 'Tema aplikasi',
                items: const ['auto', 'light', 'dark'],
                value: s.theme,
                label: (v) => const {'auto': 'Otomatis', 'light': 'Terang', 'dark': 'Gelap'}[v] ?? v,
                onChanged: (v) async {
                  await state.updateSettings((cfg) => cfg.theme = v);
                  if (ctx.mounted) {
                    state.syncSystemBars(MediaQuery.platformBrightnessOf(ctx));
                  }
                },
              ),
              if (NewYearEventHelper.isEventActive()) ...[
                const SizedBox(height: 12),
                SwitchListTile(
                  value: s.newYearEventTheme,
                  contentPadding: EdgeInsets.zero,
                  activeColor: p.accentInk,
                  activeTrackColor: p.accent,
                  title: Text(
                    'Tema Event Tahun Baru 2027',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                  ),
                  subtitle: Text(
                    'Tema emas-malam & kembang api ringan (berakhir 7 Jan 2027)',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                  onChanged: (v) => state.updateSettings((cfg) => cfg.newYearEventTheme = v),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ikon Resonia (9 desain musik & suara)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: resoniaAppIcons.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.05,
                ),
                itemBuilder: (_, idx) {
                  final meta = resoniaAppIcons[idx];
                  final selected = s.appIconIndex == meta.index;
                  return InkWell(
                    onTap: () async {
                      await state.updateSettings((cfg) => cfg.appIconIndex = meta.index);
                      final changedNative = await NativeBridge.setAppIcon(meta.index);
                      state.showToast(
                        changedNative
                            ? 'Ikon aplikasi "${meta.name}" diterapkan di HP & Resonia.'
                            : 'Ikon "${meta.name}" diterapkan di dalam Resonia.',
                      );
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? p.accent : p.surface2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: selected ? p.accent : p.line, width: selected ? 1.8 : 1.0),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ResoniaBrandMark(
                            iconIndex: meta.index,
                            size: 28,
                            color: selected ? p.accentInk : p.ink,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            meta.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: selected ? p.accentInk : p.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Mengganti ikon aplikasi di layar utama HP (Android Launcher) & di dalam Resonia.',
                style: TextStyle(fontSize: 12, color: p.muted, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// HALAMAN 2: PERFORMA & OPTIMASI RAM/GPU
// =====================================================================
class PerformanceSettingsPage extends StatefulWidget {
  final AppState state;
  const PerformanceSettingsPage({super.key, required this.state});

  @override
  State<PerformanceSettingsPage> createState() => _PerformanceSettingsPageState();
}

class _PerformanceSettingsPageState extends State<PerformanceSettingsPage> {
  Timer? _timer;
  double _appRamMb = 0.0;
  double _availSysRamMb = 0.0;
  double _totalSysRamMb = 0.0;
  double _cpuPercent = 0.0;
  int _cpuCores = 1;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(milliseconds: 1600), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final st = await NativeBridge.getPerfStats();
    if (!mounted) return;
    if (st != null) {
      setState(() {
        _appRamMb = (st['appRamMb'] as num?)?.toDouble() ?? 0.0;
        _availSysRamMb = (st['availSysRamMb'] as num?)?.toDouble() ?? 0.0;
        _totalSysRamMb = (st['totalSysRamMb'] as num?)?.toDouble() ?? 0.0;
        _cpuPercent = (st['cpuPercent'] as num?)?.toDouble() ?? 0.0;
        _cpuCores = (st['cpuCores'] as num?)?.toInt() ?? 1;
        _ready = true;
      });
    } else {
      setState(() {
        _appRamMb = ProcessInfo.currentRss / (1024.0 * 1024.0);
        _cpuCores = Platform.numberOfProcessors;
        _ready = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsSubScaffold(
      state: widget.state,
      title: 'Performa & Optimasi',
      builder: (ctx, p, s) => [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Penggunaan RAM & CPU saat ini', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.line),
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
                              Text('RAM Resonia', style: TextStyle(fontSize: 12, color: p.muted, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(
                                _ready ? '${_appRamMb.round()} MB' : 'Mengukur…',
                                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.ink),
                              ),
                              if (_totalSysRamMb > 0)
                                Text(
                                  'Sisa RAM HP ${(_availSysRamMb / 1024.0).toStringAsFixed(1)} / ${(_totalSysRamMb / 1024.0).toStringAsFixed(1)} GB',
                                  style: TextStyle(fontSize: 11, color: p.muted),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('CPU Aplikasi ($_cpuCores Core)', style: TextStyle(fontSize: 12, color: p.muted, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(
                                _ready ? '${decComma(_cpuPercent, 1)}%' : 'Mengukur…',
                                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.ink),
                              ),
                              Text(
                                _cpuPercent >= 65 ? 'Beban tinggi' : (_cpuPercent >= 25 ? 'Beban sedang' : 'Ringan & stabil'),
                                style: TextStyle(fontSize: 11, color: p.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: _totalSysRamMb > 0 ? (_appRamMb / _totalSysRamMb).clamp(0.02, 1.0) : 0.08,
                        minHeight: 5,
                        backgroundColor: p.rng,
                        color: p.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: s.autoOptimizeByHardware,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text(
                  'Optimasi otomatis (sesuai RAM & GPU)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                ),
                subtitle: Text(
                  'Menyesuaikan FPS, batas cache & blur sesuai spesifikasi HP',
                  style: TextStyle(fontSize: 11.5, color: p.muted),
                ),
                onChanged: (v) async {
                  final on = v == true;
                  await widget.state.updateSettings((cfg) => cfg.autoOptimizeByHardware = on);
                  if (on) {
                    await widget.state.calibrateHardwarePerformance(forceApply: true, showFeedback: true);
                  }
                },
              ),
              const SizedBox(height: 10),
              ResoniaOptionSlider<String>(
                title: 'Mode performa aplikasi',
                items: const ['low', 'balanced', 'high'],
                value: s.perfMode,
                label: (v) => const {'low': 'Hemat', 'balanced': 'Seimbang', 'high': 'Maksimal'}[v] ?? v,
                onChanged: (v) async {
                  await widget.state.updateSettings((cfg) {
                    cfg.autoOptimizeByHardware = false;
                    cfg.perfMode = v;
                    if (v == 'low') {
                      cfg.previewFps = 20;
                      cfg.reduceBlur = true;
                    } else if (v == 'balanced') {
                      cfg.previewFps = 30;
                      cfg.reduceBlur = false;
                    } else {
                      cfg.previewFps = 60;
                      cfg.reduceBlur = false;
                    }
                  });
                  widget.state.applyRuntimeCaches();
                },
              ),
              const SizedBox(height: 14),
              ResoniaOptionSlider<int>(
                title: 'Frame rate pratinjau',
                items: const [20, 30, 60],
                value: s.previewFps,
                label: (v) => '$v fps',
                onChanged: (v) => widget.state.updateSettings((cfg) {
                  cfg.autoOptimizeByHardware = false;
                  cfg.previewFps = v;
                }),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                value: s.reduceBlur,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Ringankan efek blur GPU (anti-patah)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => widget.state.updateSettings((cfg) {
                  cfg.autoOptimizeByHardware = false;
                  cfg.reduceBlur = v == true;
                }),
              ),
              CheckboxListTile(
                value: s.reduceMotion,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Kurangi animasi antarmuka', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => widget.state.updateSettings((cfg) => cfg.reduceMotion = v == true),
              ),
              const SizedBox(height: 8),
              ResoniaButton(
                primary: true,
                minHeight: 44,
                onPressed: () async {
                  final freed = await widget.state.optimizeMemoryNow();
                  await _refresh();
                  widget.state.showToast('Memori & cache GPU dibersihkan (${fmtBytes(freed)}).');
                },
                child: const Text('Optimalkan RAM & GPU Sekarang'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// HALAMAN 3: AUDIO & PEMUTAR
// =====================================================================
class AudioSettingsPage extends StatelessWidget {
  final AppState state;
  const AudioSettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return _SettingsSubScaffold(
      state: state,
      title: 'Audio & Pemutar',
      builder: (ctx, p, s) => [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ResoniaOptionSlider<int>(
                title: 'Kualitas ekspor MP3',
                items: const [128, 192, 320],
                value: s.mp3Kbps,
                label: (v) => '$v kbps',
                onChanged: (v) => state.updateSettings((cfg) => cfg.mp3Kbps = v),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: s.autoPlayOnAudioEdit,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Putar otomatis setelah edit audio', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => state.updateSettings((cfg) => cfg.autoPlayOnAudioEdit = v == true),
              ),
              CheckboxListTile(
                value: s.defaultNormalize,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Normalisasi volume otomatis di proyek baru', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => state.updateSettings((cfg) => cfg.defaultNormalize = v == true),
              ),
              CheckboxListTile(
                value: s.autoPlayNext,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Putar otomatis lagu berikutnya', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => state.updateSettings((cfg) => cfg.autoPlayNext = v != false),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// HALAMAN 4: EKSPOR & PENYIMPANAN
// =====================================================================
class ExportSettingsPage extends StatefulWidget {
  final AppState state;
  const ExportSettingsPage({super.key, required this.state});

  @override
  State<ExportSettingsPage> createState() => _ExportSettingsPageState();
}

class _ExportSettingsPageState extends State<ExportSettingsPage> {
  String _storeText = 'Menghitung…';

  @override
  void initState() {
    super.initState();
    _refreshStorage();
    _checkCustomFolder();
  }

  Future<void> _refreshStorage() async {
    final appBytes = await AppStore.computeProjectsDiskBytes();
    final cacheBytes = await NativeBridge.getCacheSize();
    if (!mounted) return;
    setState(() {
      _storeText = 'Data aplikasi & proyek: ${fmtBytes(appBytes)} · File sementara: ${fmtBytes(cacheBytes)}';
    });
  }

  Future<void> _checkCustomFolder() async {
    if (widget.state.settings.exportPathMode == 'custom') {
      final st = await NativeBridge.getExportFolderState();
      if (st['valid'] == true && st['treeUri'] != null) {
        if (widget.state.settings.pickedFolderLabel.isEmpty) {
          await widget.state.updateSettings((s) => s.pickedFolderLabel = Uri.decodeComponent(st['treeUri'] as String));
        }
      } else {
        await widget.state.updateSettings((s) => s.pickedFolderLabel = '');
      }
    }
  }

  Future<void> _pickFolder() async {
    try {
      final res = await NativeBridge.pickExportFolder();
      if (res?['picked'] == true) {
        final uri = Uri.decodeComponent((res?['treeUri'] as String?) ?? 'Folder terpilih');
        await widget.state.updateSettings((s) => s.pickedFolderLabel = uri);
      }
    } catch (e) {
      widget.state.showToast('Gagal memilih folder', err: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qualityItems = exportQualityOptions.map((e) => e.k).toList();
    return _SettingsSubScaffold(
      state: widget.state,
      title: 'Ekspor & Penyimpanan',
      builder: (ctx, p, s) => [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Jalur ekspor', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink)),
              const SizedBox(height: 6),
              Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.line),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: s.exportPathMode,
                    isExpanded: true,
                    dropdownColor: p.surface,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 14.5),
                    items: const [
                      DropdownMenuItem(value: 'dcim', child: Text('Galeri / DCIM (DCIM/Resonia)')),
                      DropdownMenuItem(value: 'movies', child: Text('Movies (Movies/Resonia)')),
                      DropdownMenuItem(value: 'downloads', child: Text('Downloads (Download/Resonia)')),
                      DropdownMenuItem(value: 'custom', child: Text('Pilih Folder Sendiri...')),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      await widget.state.updateSettings((cfg) => cfg.exportPathMode = v);
                      if (v == 'custom') await _pickFolder();
                    },
                  ),
                ),
              ),
              if (s.exportPathMode == 'custom') ...[
                const SizedBox(height: 8),
                Text(
                  s.pickedFolderLabel.isEmpty ? 'Belum ada folder dipilih' : s.pickedFolderLabel,
                  style: TextStyle(fontSize: 12.5, color: p.muted),
                ),
                const SizedBox(height: 8),
                ResoniaButton(
                  onPressed: _pickFolder,
                  child: const Text('Pilih Folder Sekarang'),
                ),
              ],
              const SizedBox(height: 16),
              ResoniaOptionSlider<int>(
                title: 'Kualitas bawaan',
                items: qualityItems,
                value: qualityItems.contains(s.expQ) ? s.expQ : 720,
                label: (v) => exportQualityOptions.firstWhere((e) => e.k == v).n,
                onChanged: (v) => widget.state.updateSettings((cfg) => cfg.expQ = v),
              ),
              const SizedBox(height: 16),
              ResoniaOptionSlider<int>(
                title: 'Frame rate bawaan',
                items: exportFpsOptions,
                value: exportFpsOptions.contains(s.expF) ? s.expF : 30,
                label: (v) => '$v fps',
                onChanged: (v) => widget.state.updateSettings((cfg) => cfg.expF = v),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                value: s.autoShare,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Bagikan otomatis setelah ekspor MP3', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => widget.state.updateSettings((cfg) => cfg.autoShare = v == true),
              ),
              CheckboxListTile(
                value: s.backgroundExport,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Izinkan ekspor berjalan di latar belakang', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                subtitle: Text(
                  'Tampilkan persentase progres ekspor di notifikasi saat aplikasi diminimalkan',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
                onChanged: (v) async {
                  final on = v != false;
                  if (on) await NativeBridge.requestNotificationPermission();
                  await widget.state.updateSettings((cfg) => cfg.backgroundExport = on);
                },
              ),
              CheckboxListTile(
                value: s.keepScreenOnExport,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Layar tetap menyala saat ekspor', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => widget.state.updateSettings((cfg) => cfg.keepScreenOnExport = v != false),
              ),
              CheckboxListTile(
                value: s.autoSaveProject,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Simpan proyek otomatis saat mengedit', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) => widget.state.updateSettings((cfg) => cfg.autoSaveProject = v != false),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Penyimpanan lokal', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 4),
              Text(_storeText, style: TextStyle(fontSize: 12.5, color: p.muted)),
              const SizedBox(height: 10),
              ResoniaButton(
                onPressed: () async {
                  final freed = await NativeBridge.clearCache(keep: widget.state.protectedPaths());
                  await _refreshStorage();
                  widget.state.showToast('Cache dibersihkan${freed > 0 ? ' (${fmtBytes(freed)} dibebaskan).' : '.'}');
                },
                child: const Text('Bersihkan cache'),
              ),
              const SizedBox(height: 6),
              Text(
                'Hanya menghapus file sementara. Proyek dan lagu kamu tidak ikut terhapus.',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// HALAMAN 5: LIRIK OTOMATIS AI & ALAT STUDIO
// =====================================================================
class AiLyricsSettingsPage extends StatelessWidget {
  final AppState state;
  const AiLyricsSettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return _SettingsSubScaffold(
      state: state,
      title: 'Lirik AI & Alat',
      builder: (ctx, p, s) => [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Lirik Otomatis AI (Gratis)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 4),
              Text(
                'Agar Resonia bisa mendengarkan vokal lagu langsung, pilih provider gratis & tempel API key pribadi:',
                style: TextStyle(fontSize: 12.5, color: p.muted),
              ),
              const SizedBox(height: 12),
              ResoniaOptionSlider<String>(
                title: 'Provider lirik AI',
                items: const ['groq', 'gemini', 'lrclib'],
                value: s.aiLyricsProvider,
                label: (v) => const {'groq': 'Groq Whisper', 'gemini': 'Gemini AI', 'lrclib': 'LRCLIB'}[v] ?? v,
                onChanged: (v) => state.updateSettings((cfg) => cfg.aiLyricsProvider = v),
              ),
              const SizedBox(height: 14),
              ApiKeyRow(
                title: 'Groq API Key (console.groq.com)',
                value: s.groqApiKey,
                onSaved: (v) => state.updateSettings((cfg) => cfg.groqApiKey = v),
              ),
              const SizedBox(height: 8),
              ApiKeyRow(
                title: 'Gemini API Key (aistudio.google.com)',
                value: s.geminiApiKey,
                onSaved: (v) => state.updateSettings((cfg) => cfg.geminiApiKey = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Pengaturan Lanjutan', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 6),
              Text(
                'Akses ringkasan lengkap seluruh opsi studio & setelan lanjutan.',
                style: TextStyle(fontSize: 12.5, color: p.muted),
              ),
              const SizedBox(height: 10),
              ResoniaButton(
                onPressed: () {
                  Navigator.push(ctx, MaterialPageRoute(builder: (_) => MoreSettingsPage(state: state)));
                },
                child: const Text('Buka Pengaturan Lanjutan'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// HALAMAN 6: TENTANG & RESET
// =====================================================================
class AboutSettingsPage extends StatelessWidget {
  final AppState state;
  const AboutSettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return _SettingsSubScaffold(
      state: state,
      title: 'Tentang & Reset',
      builder: (ctx, p, s) => [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: p.surface2,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.line),
                    ),
                    child: Center(
                      child: ResoniaBrandMark(iconIndex: s.appIconIndex, size: 26, color: p.ink),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Resonia · Versi 1.3', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
                        Text(
                          'Dikembangkan oleh UsupYete DEV · Hardware MP4 MediaCodec & OpenGL ES',
                          style: TextStyle(fontSize: 12.5, color: p.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ResoniaButton(
                primary: true,
                minHeight: 44,
                onPressed: () => showDeveloperContactSheet(ctx),
                child: const Text('Hubungi & Ikuti Developer'),
              ),
              const SizedBox(height: 10),
              ResoniaButton(
                minHeight: 44,
                onPressed: () async {
                  await state.updateSettings((cfg) {
                    final def = AppSettings();
                    cfg.expQ = def.expQ;
                    cfg.expF = def.expF;
                    cfg.theme = def.theme;
                    cfg.autoShare = def.autoShare;
                    cfg.mp3Kbps = def.mp3Kbps;
                    cfg.exportPathMode = def.exportPathMode;
                    cfg.perfMode = def.perfMode;
                    cfg.reduceMotion = def.reduceMotion;
                    cfg.keepScreenOnExport = def.keepScreenOnExport;
                    cfg.backgroundExport = def.backgroundExport;
                    cfg.autoPlayNext = def.autoPlayNext;
                    cfg.autoPlayOnAudioEdit = def.autoPlayOnAudioEdit;
                    cfg.defaultNormalize = def.defaultNormalize;
                    cfg.autoSaveProject = def.autoSaveProject;
                    cfg.previewFps = def.previewFps;
                    cfg.aiLyricsProvider = def.aiLyricsProvider;
                    cfg.groqApiKey = def.groqApiKey;
                    cfg.geminiApiKey = def.geminiApiKey;
                    cfg.appIconIndex = def.appIconIndex;
                    cfg.newYearEventTheme = def.newYearEventTheme;
                    cfg.autoOptimizeByHardware = def.autoOptimizeByHardware;
                    cfg.reduceBlur = def.reduceBlur;
                  });
                  state.applyRuntimeCaches();
                  state.showToast('Pengaturan dikembalikan ke bawaan.');
                },
                child: const Text('Setel ulang semua pengaturan'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DeveloperBannerCard extends StatefulWidget {
  final ResoniaPalette palette;
  final int iconIndex;
  final bool reduceMotion;
  final bool lowPerf;
  final VoidCallback onTap;

  const _DeveloperBannerCard({
    required this.palette,
    required this.iconIndex,
    required this.reduceMotion,
    required this.lowPerf,
    required this.onTap,
  });

  @override
  State<_DeveloperBannerCard> createState() => _DeveloperBannerCardState();
}

class _DeveloperBannerCardState extends State<_DeveloperBannerCard> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 5200));
    if (!widget.reduceMotion) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant _DeveloperBannerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion != oldWidget.reduceMotion) {
      if (widget.reduceMotion) {
        _ctrl.stop();
      } else {
        _ctrl.repeat();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final tintA = p.isDark ? const Color(0xFFDFEBFF) : const Color(0xFF202938);
    final tintB = p.isDark ? const Color(0xFFF6E7FF) : const Color(0xFF261E34);
    final sheenColor = p.isDark ? Colors.white : const Color(0xFFFFF4DC);

    return RepaintBoundary(
      child: Container(
        height: 168,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: p.edge, offset: const Offset(0, 4), blurRadius: 0)],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, __) {
                  final v = widget.reduceMotion ? 0.0 : _ctrl.value;
                  final ang = v * math.pi * 2.0;
                  final bx = math.sin(ang) * 0.85;
                  final by = math.cos(ang) * 0.65;
                  final sheenPos = (v * 1.45) - 0.35;

                  return Container(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(-1.0 + bx * 0.45, -1.0 + by * 0.45),
                        end: Alignment(1.0 - bx * 0.45, 1.0 - by * 0.45),
                        colors: [p.accent, Color.lerp(p.accent, tintA, 0.28)!, Color.lerp(p.accent, tintB, 0.22)!],
                      ),
                    ),
                    child: Stack(
                      children: [
                        if (!widget.lowPerf && !widget.reduceMotion && sheenPos >= -0.4 && sheenPos <= 1.2)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment(sheenPos - 0.38, -1.0),
                                    end: Alignment(sheenPos + 0.38, 1.0),
                                    colors: [
                                      Colors.transparent,
                                      sheenColor.withOpacity(p.isDark ? 0.28 : 0.14),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          right: -6,
                          top: 0,
                          bottom: 0,
                          width: 210,
                          child: Opacity(
                            opacity: 0.15,
                            child: CustomPaint(painter: _BannerBarsPainter(p.accentInk, phase: ang)),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 0,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(color: p.accentInk, borderRadius: BorderRadius.circular(14)),
                            child: Center(child: ResoniaBrandMark(iconIndex: widget.iconIndex, size: 26, color: p.accent)),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          top: 6,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 26,
                                height: 14,
                                child: CustomPaint(painter: _MiniSoundwavePainter(p.accentInk.withOpacity(0.75), phase: ang)),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Resonia',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.accentInk.withOpacity(0.75)),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 0,
                          bottom: 0,
                          right: 0,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Dikembangkan oleh',
                                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.accentInk.withOpacity(0.68)),
                                    ),
                                    Text(
                                      'UsupYete DEV',
                                      style: TextStyle(
                                        fontSize: 30,
                                        fontWeight: FontWeight.w800,
                                        height: 1.1,
                                        letterSpacing: -0.9,
                                        color: p.accentInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: p.accentInk.withOpacity(0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Kontak ›',
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.accentInk),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniSoundwavePainter extends CustomPainter {
  final Color color;
  final double phase;
  const _MiniSoundwavePainter(this.color, {required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const count = 5;
    const bw = 3.0;
    final gap = (size.width - count * bw) / (count - 1);
    for (int i = 0; i < count; i++) {
      final w = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 2.0 + i * 1.15));
      final h = math.max(3.0, size.height * w);
      final x = i * (bw + gap);
      final y = (size.height - h) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, bw, h), const Radius.circular(1.5)),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniSoundwavePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.color != color;
}

class _BannerBarsPainter extends CustomPainter {
  final Color color;
  final double phase;
  const _BannerBarsPainter(this.color, {this.phase = 0.0});

  @override
  void paint(Canvas canvas, Size size) {
    const heights = [70, 38, 44, 14, 26, 26, 70, 14, 50, 14, 26, 44, 44, 26, 50, 26, 44, 14, 26, 50, 14, 44, 14, 50, 14];
    final sx = size.width / 200.0;
    final sy = size.height / 80.0;
    final p = Paint()..color = color;
    for (int i = 0; i < heights.length; i++) {
      final wave = 0.72 + 0.28 * math.sin(phase + i * 0.55);
      final h = heights[i].toDouble() * wave;
      final y = (80 - h) / 2;
      final x = 2.0 + i * 8.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x * sx, y * sy, 5 * sx, h * sy), Radius.circular(2.5 * sx)),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BannerBarsPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.color != color;
}
