import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';

class PlayerTab extends StatefulWidget {
  final AppState state;
  final VoidCallback onAddSong;

  const PlayerTab({super.key, required this.state, required this.onAddSong});

  @override
  State<PlayerTab> createState() => _PlayerTabState();
}

class _PlayerTabState extends State<PlayerTab> {
  bool _seeking = false;
  double _seekVal = 0;

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final st = widget.state;
    final t = st.currentTrack;
    final dur = t?.duration ?? 0.0;
    final curSec = st.mainPosition.inMilliseconds / 1000.0;
    final sliderVal = _seeking ? _seekVal : (dur > 0 ? (curSec / dur).clamp(0.0, 1.0) : 0.0);
    final playing = st.isPlayingMain && t != null;
    final spec = st.spectrumAt(t?.wavPath, curSec, playing);

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(999)),
                child: Text(
                  t?.tag ?? 'Kosong',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.muted),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                t?.name ?? 'Belum ada lagu',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: p.ink),
              ),
              const SizedBox(height: 2),
              Text(
                t != null
                    ? '${fmtS(t.duration)} menit, ${t.channels > 1 ? 'stereo' : 'mono'}, ${(t.sampleRate / 100).round() / 10} kHz'
                    : 'Tambahkan berkas audio dari perangkatmu.',
                style: TextStyle(fontSize: 14, color: p.muted),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 110,
                width: double.infinity,
                child: CustomPaint(
                  painter: _VisualizerPainter(accent: p.accent, playing: playing, levels: spec),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    fmtS(_seeking ? _seekVal * dur : curSec),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink),
                  ),
                  Expanded(
                    child: ResoniaSlider(
                      value: sliderVal,
                      min: 0,
                      max: 1,
                      onChanged: t == null
                          ? null
                          : (v) {
                              setState(() {
                                _seeking = true;
                                _seekVal = v;
                              });
                            },
                      onChangeEnd: t == null
                          ? null
                          : (v) {
                              setState(() => _seeking = false);
                              st.mainPlayer.seek(Duration(milliseconds: (v * dur * 1000).round()));
                            },
                    ),
                  ),
                  Text(fmtS(dur), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink)),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 8,
                children: [
                  InkWell(
                    onTap: st.toggleRepeatAll,
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: st.repeatAll ? p.accent : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: ResoniaIcon(
                          ResoniaIconType.repeat,
                          size: 22,
                          color: st.repeatAll ? p.accentInk : p.ink,
                        ),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: st.prevTrack,
                        icon: ResoniaIcon(ResoniaIconType.prev, size: 22, color: p.ink),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: () {
                          if (st.tracks.isEmpty) {
                            widget.onAddSong();
                          } else {
                            st.toggleMainPlay();
                          }
                        },
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: p.accent,
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: p.edge, offset: const Offset(0, 3), blurRadius: 0)],
                          ),
                          child: Center(
                            child: ResoniaIcon(
                              playing ? ResoniaIconType.pause : ResoniaIconType.play,
                              size: 28,
                              color: p.accentInk,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        onPressed: st.nextTrack,
                        icon: ResoniaIcon(ResoniaIconType.next, size: 22, color: p.ink),
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 136,
                    child: Row(
                      children: [
                        ResoniaIcon(ResoniaIconType.vol, size: 20, color: p.muted),
                        Expanded(
                          child: ResoniaSlider(
                            value: st.playerVolume,
                            min: 0,
                            max: 1,
                            onChanged: (v) => st.setVolume(v),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Daftar putar', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink)),
                  Text(
                    st.tracks.isEmpty ? '' : '${st.tracks.length} lagu',
                    style: TextStyle(fontSize: 13, color: p.muted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (st.tracks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
                  child: Column(
                    children: [
                      Text('Daftar putar kosong.', style: TextStyle(color: p.muted)),
                      const SizedBox(height: 12),
                      ResoniaButton(
                        primary: true,
                        onPressed: widget.onAddSong,
                        child: const Text('Tambah lagu'),
                      ),
                    ],
                  ),
                )
              else
                ...List.generate(st.tracks.length, (i) {
                  final tr = st.tracks[i];
                  final active = i == st.currentTrackIndex;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      color: active ? p.surface2 : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              if (active && st.isPlayingMain) {
                                st.mainPlayer.pause();
                              } else {
                                st.playTrackAt(i);
                              }
                            },
                            borderRadius: BorderRadius.circular(16),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: active ? p.accent : p.surface2,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Center(
                                      child: ResoniaIcon(
                                        ResoniaIconType.note,
                                        size: 20,
                                        color: active ? p.accentInk : p.muted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tr.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                                        ),
                                        Text(
                                          '${tr.tag} · ${fmtS(tr.duration)}',
                                          style: TextStyle(fontSize: 13, color: p.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => st.removeTrack(i),
                          icon: ResoniaIcon(ResoniaIconType.trash, size: 20, color: p.ink),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}

class _VisualizerPainter extends CustomPainter {
  final Color accent;
  final bool playing;
  final List<double> levels;
  _VisualizerPainter({required this.accent, required this.playing, required this.levels});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0) return;
    final n = math.max(24, (w / 9).floor());
    final bw = w / n;
    final paint = Paint();
    for (int i = 0; i < n; i++) {
      double v = 0;
      if (playing && levels.isNotEmpty) {
        final u = (i / (n - 1)) * 8.0;
        final i0 = u.floor().clamp(0, levels.length - 1);
        final i1 = (i0 + 1).clamp(0, levels.length - 1);
        final f = u - i0;
        v = levels[i0] * (1 - f) + levels[i1] * f;
      }
      final bh = math.max(3.0, v * (h - 6));
      final x = i * bw + bw * 0.18;
      final ww = bw * 0.64;
      paint.color = accent.withOpacity(playing ? 0.35 + v * 0.65 : 0.35);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, (h - bh) / 2, ww, bh), Radius.circular(ww / 2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VisualizerPainter old) => true;
}
