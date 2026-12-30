import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../widgets/resonia_widgets.dart';

class ChordPage extends StatefulWidget {
  const ChordPage({super.key});

  @override
  State<ChordPage> createState() => _ChordPageState();
}

class _ChordPageState extends State<ChordPage> {
  static const _sh = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
  static const _fl = {'Db': 'C#', 'Eb': 'D#', 'Gb': 'F#', 'Ab': 'G#', 'Bb': 'A#', 'Cb': 'B', 'Fb': 'E', 'E#': 'F', 'B#': 'C'};
  static final _chRegex = RegExp(r'^([A-G][#b]?)((?:m|maj|min|dim|aug|sus|add)?\d*(?:\([^)]*\))?)(\/([A-G][#b]?))?$');

  final _ctrl = TextEditingController(
    text: 'Am        F\nDi bawah langit malam\nC         G\nKita bernyanyi pelan',
  );
  int _lv = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _tp(String n, int k) {
    final mapped = _fl[n] ?? n;
    final idx = _sh.indexOf(mapped);
    if (idx < 0) return n;
    return _sh[(idx + k + 120) % 12];
  }

  String _tc(String w, int k) {
    final m = _chRegex.firstMatch(w);
    if (m == null) return w;
    final root = _tp(m.group(1)!, k);
    final qual = m.group(2) ?? '';
    final bass = m.group(4);
    return bass != null ? '$root$qual/${_tp(bass, k)}' : '$root$qual';
  }

  String _renderOut() {
    return _ctrl.text.split('\n').map((line) {
      var l = line.replaceAllMapped(RegExp(r'\[([^\]]+)\]'), (m) => '[${_tc(m.group(1)!, _lv)}]');
      final parts = l.split(RegExp(r'(?=\s)|(?<=\s)'));
      final words = l.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
      if (words.isNotEmpty && words.every((x) => _chRegex.hasMatch(x))) {
        return parts.map((x) => x.trim().isNotEmpty ? _tc(x, _lv) : x).join('');
      }
      return l;
    }).join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final lvS = _lv > 6 ? _lv - 12 : _lv;
    final lvTxt = '${lvS > 0 ? '+' : ''}$lvS';

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Chord', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 6),
              Text(
                'Tempel lirik dengan chord (baris chord atau [Am]). Geser nadanya dengan tombol.',
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                maxLines: 8,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontFamily: 'monospace', fontSize: 13.5, height: 1.6, color: p.ink),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: p.surface2,
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.line),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => setState(() => _lv = (_lv + 11) % 12),
                      child: const Text('− Turun'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 70,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.surface2,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.line),
                    ),
                    child: Text(lvTxt, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.ink)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ResoniaButton(
                      onPressed: () => setState(() => _lv = (_lv + 1) % 12),
                      child: const Text('+ Naik'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SelectableText(
                _renderOut(),
                style: TextStyle(fontFamily: 'monospace', fontSize: 13.5, height: 1.6, color: p.ink),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
