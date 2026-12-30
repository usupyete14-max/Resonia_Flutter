import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/app_state.dart';
import '../../core/audio_dsp.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';

class TunerPage extends StatefulWidget {
  final AppState state;
  const TunerPage({super.key, required this.state});

  @override
  State<TunerPage> createState() => _TunerPageState();
}

class _TunerPageState extends State<TunerPage> {
  static const _notes = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
  static const _inst = <String, List<(String, int)>>{
    'Gitar': [('E2', 40), ('A2', 45), ('D3', 50), ('G3', 55), ('B3', 59), ('E4', 64)],
    'Bass': [('E1', 28), ('A1', 33), ('D2', 38), ('G2', 43)],
    'Ukulele': [('G4', 67), ('C4', 60), ('E4', 64), ('A4', 69)],
    'Biola': [('G3', 55), ('D4', 62), ('A4', 69), ('E5', 76)],
  };

  String _selectedInst = 'Gitar';
  int _a4 = 440;
  int? _playingMidi;
  final AudioPlayer _tonePlayer = AudioPlayer();

  bool _showReadout = false;
  String _rNote = 'A4';
  String _rHz = '440,0 Hz';
  String _rTxt = '';
  double _cents = 0;

  @override
  void dispose() {
    _tonePlayer.dispose();
    super.dispose();
  }

  double _freq(int m) => (_a4 * math.pow(2.0, (m - 69) / 12.0)).toDouble();

  Future<void> _stopTone() async {
    if (_playingMidi != null) {
      setState(() => _playingMidi = null);
    }
    try {
      await _tonePlayer.stop();
    } catch (_) {}
  }

  Future<void> _toggleTone(int midi) async {
    if (_playingMidi == midi) {
      await _stopTone();
      return;
    }
    setState(() => _playingMidi = midi);
    try {
      final cache = await getTemporaryDirectory();
      final wav = await AudioDsp.generateToneWav(_freq(midi), '${cache.path}/resonia_tone_${midi}_$_a4.wav');
      await _tonePlayer.setFilePath(wav);
      await _tonePlayer.setLoopMode(LoopMode.one);
      await _tonePlayer.play();
    } catch (_) {}
  }

  Future<void> _detectPitch() async {
    final st = widget.state;
    final t = st.currentTrack ?? (st.tracks.isNotEmpty ? st.tracks.first : null);
    if (t == null) {
      st.showToast('Tambahkan lagu dulu di Pemutar.', err: true);
      return;
    }
    final at = st.currentTrackIndex >= 0 ? st.mainPosition.inMilliseconds / 1000.0 : 0.0;
    final f = await AudioDsp.detectPitchAt(t.wavPath, at);
    if (!mounted) return;
    setState(() {
      _showReadout = true;
      if (f == null) {
        _rNote = '--';
        _rHz = '';
        _cents = 0;
        _rTxt = 'Nada tidak terdeteksi di posisi ini. Geser lagu ke bagian yang ada melodi atau vokal, lalu coba lagi.';
      } else {
        final midi = 69.0 + 12.0 * (math.log(f / _a4) / math.ln2);
        final near = midi.round();
        final cents = (midi - near) * 100.0;
        _rNote = '${_notes[((near % 12) + 12) % 12]}${(near ~/ 12) - 1}';
        _rHz = '${decComma(f, 1)} Hz';
        _cents = cents.clamp(-50.0, 50.0);
        if (cents.abs() <= 5) {
          _rTxt = 'Pas di nada ini (${cents >= 0 ? '+' : ''}${decComma(cents, 0)} cent).';
        } else {
          _rTxt = '${cents > 0 ? 'Agak tinggi, ' : 'Agak rendah, '}${decComma(cents.abs(), 0)} cent dari nada terdekat. Dari lagu: ${t.name} pada ${fmtS(at)}.';
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final strings = _inst[_selectedInst]!;

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nada acuan', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 4),
              Text(
                'Pilih alat, lalu ketuk senar untuk memainkan nadanya. Ketuk lagi untuk berhenti.',
                style: TextStyle(fontSize: 14, color: p.muted),
              ),
              const SizedBox(height: 12),
              ResoniaSeg<String>(
                items: _inst.keys.toList(),
                value: _selectedInst,
                label: (k) => k,
                onChanged: (k) {
                  _stopTone();
                  setState(() => _selectedInst = k);
                },
              ),
              const SizedBox(height: 14),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.25,
                children: strings.map((s) {
                  final active = _playingMidi == s.$2;
                  return InkWell(
                    onTap: () => _toggleTone(s.$2),
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      decoration: BoxDecoration(
                        color: active ? p.accent : p.surface2,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: active ? p.accent : p.line),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            s.$1,
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: active ? p.accentInk : p.ink,
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${decComma(_freq(s.$2), 2)} Hz',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: active ? p.accentInk.withOpacity(0.8) : p.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('Acuan A4', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ResoniaSlider(
                      value: _a4.toDouble(),
                      min: 430,
                      max: 450,
                      onChanged: (v) {
                        final nv = v.round();
                        setState(() => _a4 = nv);
                        if (_playingMidi != null) _toggleTone(_playingMidi!);
                      },
                    ),
                  ),
                  Text('$_a4 Hz', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Deteksi nada dari lagu', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 4),
              Text(
                'Mengukur nada di posisi putar sekarang pada lagu yang aktif di Pemutar. Paling tepat untuk melodi atau vokal satu suara.',
                style: TextStyle(fontSize: 14, color: p.muted),
              ),
              const SizedBox(height: 12),
              ResoniaButton(
                primary: true,
                onPressed: _detectPitch,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ResoniaIcon(ResoniaIconType.gauge, size: 20, color: p.accentInk),
                    const SizedBox(width: 8),
                    const Text('Deteksi nada'),
                  ],
                ),
              ),
              if (_showReadout) ...[
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(_rNote, style: TextStyle(fontSize: 56, fontWeight: FontWeight.w800, height: 1, color: p.ink)),
                    const SizedBox(width: 12),
                    Text(_rHz, style: TextStyle(fontSize: 15, color: p.muted)),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  height: 44,
                  decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(14)),
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final w = box.maxWidth;
                      final leftPct = (50 + _cents) / 100.0;
                      final ok = _rNote != '--' && _cents.abs() <= 5;
                      return Stack(
                        children: [
                          Positioned(left: w * 0.25, top: 0, bottom: 0, child: Container(width: 2, color: p.line.withOpacity(0.6))),
                          Positioned(left: w * 0.50, top: 0, bottom: 0, child: Container(width: 2, color: p.line)),
                          Positioned(left: w * 0.75, top: 0, bottom: 0, child: Container(width: 2, color: p.line.withOpacity(0.6))),
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 220),
                            left: (w * leftPct - 3).clamp(4.0, w - 10.0),
                            top: 6,
                            bottom: 6,
                            child: Container(
                              width: 6,
                              decoration: BoxDecoration(
                                color: ok ? p.ok : p.signal,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('-50 cent', style: TextStyle(fontSize: 12, color: p.muted)),
                    Text('pas', style: TextStyle(fontSize: 12, color: p.muted)),
                    Text('+50 cent', style: TextStyle(fontSize: 12, color: p.muted)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(_rTxt, style: TextStyle(color: p.muted)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
