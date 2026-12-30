import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';

class MoreSettingsPage extends StatelessWidget {
  final AppState state;
  const MoreSettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (_, __) {
        final p = ResoniaThemeScope.of(context);
        final s = state.settings;

        return Scaffold(
          backgroundColor: p.bg,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  SizedBox(
                    height: 76,
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () => Navigator.pop(context),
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
                            'Pengaturan Lainnya',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 32),
                      children: [
                        ResoniaCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Performa & Perangkat Lemah', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
                              const SizedBox(height: 12),
                              ResoniaOptionSlider<String>(
                                title: 'Mode performa pratinjau',
                                items: const ['low', 'balanced', 'high'],
                                value: s.perfMode,
                                label: (v) => const {'low': 'Hemat', 'balanced': 'Seimbang', 'high': 'Maksimal'}[v] ?? v,
                                hint: 'Mode Hemat meringankan blur dan FPS pratinjau di HP berspesifikasi rendah.',
                                onChanged: (v) async {
                                  await state.updateSettings((cfg) {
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
                                  state.applyRuntimeCaches();
                                },
                              ),
                              const SizedBox(height: 14),
                              ResoniaOptionSlider<int>(
                                title: 'Frame rate pratinjau',
                                items: const [20, 30, 60],
                                value: s.previewFps,
                                label: (v) => '$v fps',
                                onChanged: (v) => state.updateSettings((cfg) {
                                  cfg.autoOptimizeByHardware = false;
                                  cfg.previewFps = v;
                                }),
                              ),
                              const SizedBox(height: 8),
                              CheckboxListTile(
                                value: s.autoOptimizeByHardware,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                title: Text('Optimasi otomatis sesuai RAM & GPU', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) async {
                                  final on = v == true;
                                  await state.updateSettings((cfg) => cfg.autoOptimizeByHardware = on);
                                  if (on) {
                                    await state.calibrateHardwarePerformance(forceApply: true, showFeedback: true);
                                  }
                                },
                              ),
                              CheckboxListTile(
                                value: s.reduceBlur,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                title: Text('Ringankan efek blur GPU', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) => state.updateSettings((cfg) {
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
                                title: Text('Kurangi animasi antarmuka', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) => state.updateSettings((cfg) => cfg.reduceMotion = v == true),
                              ),
                              CheckboxListTile(
                                value: s.keepScreenOnExport,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                title: Text('Layar tetap menyala saat ekspor', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) => state.updateSettings((cfg) => cfg.keepScreenOnExport = v != false),
                              ),
                              CheckboxListTile(
                                value: s.backgroundExport,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                title: Text('Ekspor di latar belakang + progres notifikasi', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) async {
                                  final on = v != false;
                                  if (on) await NativeBridge.requestNotificationPermission();
                                  await state.updateSettings((cfg) => cfg.backgroundExport = on);
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        ResoniaCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Pemutar & Editor', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
                              const SizedBox(height: 8),
                              CheckboxListTile(
                                value: s.autoPlayNext,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                title: Text('Putar otomatis lagu berikutnya', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) => state.updateSettings((cfg) => cfg.autoPlayNext = v != false),
                              ),
                              CheckboxListTile(
                                value: s.defaultNormalize,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                title: Text('Normalisasi otomatis di editor baru', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) => state.updateSettings((cfg) => cfg.defaultNormalize = v == true),
                              ),
                              CheckboxListTile(
                                value: s.autoSaveProject,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                activeColor: p.accent,
                                checkColor: p.accentInk,
                                title: Text('Simpan proyek otomatis saat mengedit', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                                onChanged: (v) => state.updateSettings((cfg) => cfg.autoSaveProject = v != false),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        ResoniaCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Lirik Otomatis AI (Gratis)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
                              const SizedBox(height: 6),
                              Text(
                                'Agar Resonia bisa mendengarkan suara vokal langsung dari lagu (termasuk remix atau ekstrak video), pilih layanan gratis & tempel API key pribadi:',
                                style: TextStyle(fontSize: 12.5, color: p.muted),
                              ),
                              const SizedBox(height: 10),
                              ResoniaOptionSlider<String>(
                                title: 'Provider lirik otomatis',
                                items: const ['groq', 'gemini', 'lrclib'],
                                value: s.aiLyricsProvider,
                                label: (v) => const {'groq': 'Groq Whisper', 'gemini': 'Gemini AI', 'lrclib': 'LRCLIB'}[v] ?? v,
                                onChanged: (v) => state.updateSettings((cfg) => cfg.aiLyricsProvider = v),
                              ),
                              const SizedBox(height: 12),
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
                              Text('Aplikasi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
                              const SizedBox(height: 8),
                              Text('Resonia · Audio & Visual Studio', style: TextStyle(fontWeight: FontWeight.w700, color: p.ink)),
                              const SizedBox(height: 2),
                              Text(
                                'Versi Flutter Native · Encoder MP4 Hardware (MediaCodec + OpenGL ES)',
                                style: TextStyle(fontSize: 13, color: p.muted),
                              ),
                              const SizedBox(height: 12),
                              ResoniaButton(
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

class ApiKeyRow extends StatelessWidget {
  final String title;
  final String value;
  final void Function(String v) onSaved;

  const ApiKeyRow({
    super.key,
    required this.title,
    required this.value,
    required this.onSaved,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final configured = value.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: p.ink)),
                const SizedBox(height: 2),
                Text(
                  configured ? 'Terpasang (${value.trim().length} karakter)' : 'Belum diisi (opsional)',
                  style: TextStyle(fontSize: 12, color: configured ? p.ok : p.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ResoniaButton(
            minHeight: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onPressed: () async {
              final ctrl = TextEditingController(text: value);
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => Dialog(
                  backgroundColor: p.surface,
                  insetPadding: const EdgeInsets.all(16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                    side: BorderSide(color: p.line),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
                          const SizedBox(height: 10),
                          TextField(
                            controller: ctrl,
                            obscureText: true,
                            style: TextStyle(color: p.ink, fontSize: 13.5),
                            decoration: InputDecoration(
                              hintText: 'Tempel API key di sini…',
                              hintStyle: TextStyle(color: p.muted),
                              filled: true,
                              fillColor: p.bg,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ResoniaButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Batal'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ResoniaButton(
                                  primary: true,
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Simpan'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
              final entered = ctrl.text.trim();
              ctrl.dispose();
              if (ok == true) onSaved(entered);
            },
            child: Text(configured ? 'Ubah' : 'Isi Key', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
