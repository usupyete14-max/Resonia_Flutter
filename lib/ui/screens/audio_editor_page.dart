import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/app_state.dart';
import '../../core/audio_dsp.dart';
import '../../core/models.dart';
import '../../core/native_bridge.dart';
import '../../core/project_store.dart';
import '../../core/theme.dart';
import '../widgets/resonia_icons.dart';
import '../widgets/resonia_widgets.dart';

class AudioEditorPage extends StatefulWidget {
  final AppState state;
  final ProjectItem? projectMode;
  final VoidCallback? onCancelProjectMode;
  final Future<void> Function(TrackMedia outTrack, double cutS, double cutE, AudioFx fx)? onFinishProjectMode;

  const AudioEditorPage({
    super.key,
    required this.state,
    this.projectMode,
    this.onCancelProjectMode,
    this.onFinishProjectMode,
  });

  @override
  State<AudioEditorPage> createState() => _AudioEditorPageState();
}

class _AudioEditorPageState extends State<AudioEditorPage> {
  final ScrollController _scrollCtrl = ScrollController();

  int? _selectedTrackId;
  double _s = 0.0;
  double _e = 0.0;
  late AudioFx _fx;

  final _sCtrl = TextEditingController();
  final _eCtrl = TextEditingController();

  Float32List? _peaks;
  String _peaksKey = '';
  String? _dragMode; // 's' | 'e' | 'new'
  double _dragAnchor = 0.0;

  final AudioPlayer _prevPlayer = AudioPlayer();
  bool _isPreviewing = false;
  double _playhead = -1.0;
  bool _busy = false;
  int _pvToken = 0;
  String? _tempPreviewWav;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stSub;

  @override
  void initState() {
    super.initState();
    _initSelection();
    _posSub = _prevPlayer.positionStream.listen((pos) {
      if (!_isPreviewing || !mounted) return;
      setState(() {
        _playhead = math.min(_e, _s + (pos.inMilliseconds / 1000.0) * (_fx.tempo / 100.0));
      });
    });
    _stSub = _prevPlayer.playerStateStream.listen((st) {
      if (st.processingState == ProcessingState.completed && _isPreviewing) {
        _stopPreview();
      }
    });
  }

  void _initSelection() {
    if (widget.projectMode != null) {
      final p = widget.projectMode!;
      _fx = p.fx?.copy() ?? AudioFx(norm: widget.state.settings.defaultNormalize);
      _fx.kOn = false;
      final src = p.src;
      if (src != null) {
        _selectedTrackId = src.id;
        final d = math.max(0.0, src.duration);
        if (p.cutS != null && p.cutE != null && p.cutE! > p.cutS! && d > 0.05) {
          _s = p.cutS!.clamp(0.0, math.max(0.0, d - 0.05));
          _e = p.cutE!.clamp(math.min(d, _s + 0.05), d);
        } else {
          _s = 0.0;
          _e = d;
        }
      }
    } else {
      _fx = AudioFx(norm: widget.state.settings.defaultNormalize);
      _fx.kOn = false;
      if (widget.state.tracks.isNotEmpty) {
        final t = widget.state.tracks.first;
        _selectedTrackId = t.id;
        _s = 0.0;
        _e = t.duration;
      }
    }
    _syncTextInputs();
    _loadPeaks();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _stSub?.cancel();
    _prevPlayer.dispose();
    _sCtrl.dispose();
    _eCtrl.dispose();
    _scrollCtrl.dispose();
    AppStore.tryDeleteFile(_tempPreviewWav);
    super.dispose();
  }

  TrackMedia? get _track {
    if (widget.projectMode != null) return widget.projectMode!.src;
    for (final t in widget.state.tracks) {
      if (t.id == _selectedTrackId) return t;
    }
    return widget.state.tracks.isNotEmpty ? widget.state.tracks.first : null;
  }

  void _syncTextInputs() {
    _sCtrl.text = _s.toStringAsFixed(2);
    _eCtrl.text = _e.toStringAsFixed(2);
  }

  Future<void> _loadPeaks({int width = 320}) async {
    final t = _track;
    if (t == null) {
      if (mounted) setState(() => _peaks = null);
      return;
    }
    final key = '${t.id}:${t.wavPath}:$width';
    if (_peaksKey == key && _peaks != null) return;
    _peaksKey = key;
    if (t.peaksCache != null && t.peaksCacheWidth == width) {
      if (mounted) setState(() => _peaks = t.peaksCache);
      return;
    }
    try {
      final pk = await AudioDsp.computePeaks(t.wavPath, width);
      t.peaksCache = pk;
      t.peaksCacheWidth = width;
      if (mounted && _peaksKey == key) {
        setState(() => _peaks = pk);
      }
    } catch (_) {}
  }

  Future<void> _stopPreview() async {
    _pvToken++;
    if (_isPreviewing) {
      setState(() {
        _isPreviewing = false;
        _playhead = -1.0;
      });
    }
    try {
      await _prevPlayer.stop();
    } catch (_) {}
  }

  Future<WavData?> _runProcess(String label, String outWavPath) async {
    final t = _track;
    if (t == null || _busy) return null;
    setState(() => _busy = true);
    widget.state.setMiniPop(true, '$label…', 0.12);
    try {
      return await AudioDsp.processRegionToWav(
        srcWavPath: t.wavPath,
        outWavPath: outWavPath,
        cutS: _s,
        cutE: _e,
        fx: _fx,
        onProgress: (p) {
          final pct = (p * 100).round();
          widget.state.setMiniPop(true, '$label $pct%', math.max(0.12, p));
        },
      );
    } catch (e) {
      widget.state.showToast('Gagal memproses audio: $e', err: true);
      return null;
    } finally {
      widget.state.setMiniPop(false);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePreview() async {
    if (_isPreviewing) {
      await _stopPreview();
      return;
    }
    if (_track == null || _busy) return;
    await widget.state.mainPlayer.pause();
    final tok = ++_pvToken;
    final tmp = await getTemporaryDirectory();
    final outPath = '${tmp.path}/resonia_prev_${DateTime.now().microsecondsSinceEpoch}.wav';
    final res = await _runProcess('Memproses', outPath);
    if (res == null || tok != _pvToken || !mounted) {
      await AppStore.tryDeleteFile(outPath);
      return;
    }
    await AppStore.tryDeleteFile(_tempPreviewWav);
    _tempPreviewWav = outPath;
    await _prevPlayer.setFilePath(outPath);
    setState(() {
      _isPreviewing = true;
      _playhead = _s;
    });
    await _prevPlayer.play();
  }

  Future<void> _saveToPlayer() async {
    final t = _track;
    if (t == null || _busy) return;
    final tmp = await getTemporaryDirectory();
    final outPath = '${tmp.path}/resonia_save_${DateTime.now().microsecondsSinceEpoch}.wav';
    final wav = await _runProcess('Memproses', outPath);
    if (wav == null) return;
    await widget.state.addTrackFromWav(
      wavPath: outPath,
      name: '${t.name} (edit)',
      tag: 'Hasil edit',
      duration: wav.duration,
      sampleRate: wav.sampleRate,
      channels: wav.channels,
      addToPlaylist: true,
    );
    await AppStore.tryDeleteFile(outPath);
    widget.state.showToast('Disimpan ke Pemutar.');
  }

  Future<void> _downloadMp3() async {
    final t = _track;
    if (t == null || _busy) return;
    setState(() => _busy = true);
    final kbps = widget.state.settings.mp3Kbps;
    widget.state.setMiniPop(true, 'Memproses audio…', 0.12);
    final tmp = await getTemporaryDirectory();
    final wavOut = '${tmp.path}/resonia_mp3src_${DateTime.now().microsecondsSinceEpoch}.wav';
    final mp3Out = '${tmp.path}/resonia_mp3_${DateTime.now().microsecondsSinceEpoch}.mp3';
    try {
      await AudioDsp.processRegionToWav(
        srcWavPath: t.wavPath,
        outWavPath: wavOut,
        cutS: _s,
        cutE: _e,
        fx: _fx,
        onProgress: (p) {
          widget.state.setMiniPop(true, 'Memproses ${(p * 100).round()}%', p * 0.65);
        },
      );
      await AudioDsp.encodeWavToMp3(
        wavPath: wavOut,
        outMp3Path: mp3Out,
        kbps: kbps,
        onProgress: (p) {
          widget.state.setMiniPop(true, 'Mengubah ${(p * 100).round()}%', 0.65 + p * 0.35);
        },
      );
      final clean = '${t.name} (edit)'.replaceAll(RegExp(r'[^\p{L}\p{N} ._()-]', unicode: true), '').trim();
      final filename = '${clean.isEmpty ? 'resonia' : clean}.mp3';
      var mode = widget.state.settings.exportPathMode;
      if (mode == 'custom') {
        final st = await NativeBridge.getExportFolderState();
        if (st['valid'] != true) {
          final picked = await NativeBridge.pickExportFolder();
          if (picked?['picked'] != true) mode = 'downloads';
        }
      }
      final saveRes = await NativeBridge.saveFile(
        srcPath: mp3Out,
        filename: filename,
        mime: 'audio/mpeg',
        targetDir: mode == 'custom' ? 'custom' : 'downloads',
      );
      if (saveRes['saved'] == true) {
        widget.state.showToast('Tersimpan di ${saveRes['path'] ?? 'Download/Resonia/$filename'}');
        if (widget.state.settings.autoShare && saveRes['uri'] != null) {
          await NativeBridge.shareFile(
            path: saveRes['uri'] as String,
            mime: 'audio/mpeg',
            title: 'Bagikan hasil ekspor',
          );
        }
      } else {
        widget.state.showToast('Gagal menyimpan MP3.', err: true);
      }
    } catch (e) {
      widget.state.showToast('Gagal membuat atau menyimpan MP3.', err: true);
    } finally {
      await AppStore.tryDeleteFile(wavOut);
      await AppStore.tryDeleteFile(mp3Out);
      widget.state.setMiniPop(false);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishProject() async {
    final t = _track;
    if (t == null || _busy || widget.onFinishProjectMode == null) return;
    FocusScope.of(context).unfocus();
    _readTextInputs(stopPrev: false);
    await _stopPreview();
    widget.state.tid++;
    final dir = await AppStore.projectsDir();
    final outPath = '${dir.path}/out_${widget.state.tid}.wav';
    final wav = await _runProcess('Memproses', outPath);
    if (wav == null) return;
    try {
      final outTrack = TrackMedia(
        id: widget.state.tid,
        name: '${t.name} (edit)',
        tag: 'Proyek',
        wavPath: outPath,
        duration: wav.duration,
        sampleRate: wav.sampleRate,
        channels: wav.channels,
      );
      widget.state.ensureTrackAnalyzed(outPath);
      await widget.onFinishProjectMode!(outTrack, _s, _e, _fx.copy());
    } catch (e) {
      widget.state.showToast('Gagal menyimpan hasil potongan: $e', err: true);
    }
  }

  void _readTextInputs({bool stopPrev = true}) {
    final t = _track;
    if (t == null) return;
    final d = math.max(0.0, t.duration);
    double s = double.tryParse(_sCtrl.text.replaceAll(',', '.')) ?? _s;
    double e = double.tryParse(_eCtrl.text.replaceAll(',', '.')) ?? _e;
    if (!s.isFinite) s = 0.0;
    if (!e.isFinite) e = d;
    if (d <= 0.05) {
      s = 0.0;
      e = d;
    } else {
      s = s.clamp(0.0, math.max(0.0, d - 0.05));
      e = e.clamp(math.min(d, s + 0.05), d);
    }
    if (stopPrev) _stopPreview();
    setState(() {
      _s = s;
      _e = e;
      _syncTextInputs();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final t = _track;
    final inProj = widget.projectMode != null;
    final outDur = math.max(0.0, _e - _s) / (_fx.tempo / 100.0);
    String sg(int v) => '${v > 0 ? '+' : ''}$v';

    return Column(
      children: [
        if (inProj)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.line),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 18, offset: const Offset(0, 6))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Mengedit lagu untuk proyek', style: TextStyle(fontWeight: FontWeight.w800, color: p.ink)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ResoniaButton(
                        onPressed: _busy ? null : widget.onCancelProjectMode,
                        child: const Text('Kembali ke proyek'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ResoniaButton(
                        primary: true,
                        onPressed: (t == null || _busy) ? null : _finishProject,
                        child: const Text('Selesai'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 104),
            children: [

        // Waveform Card
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('Lagu', style: TextStyle(fontSize: 14, color: p.muted)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: p.surface2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.line),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: t?.id,
                          isExpanded: true,
                          dropdownColor: p.surface,
                          style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 15),
                          items: inProj && t != null
                              ? [DropdownMenuItem(value: t.id, child: Text(t.name, overflow: TextOverflow.ellipsis))]
                              : widget.state.tracks
                                  .map((tr) => DropdownMenuItem(value: tr.id, child: Text(tr.name, overflow: TextOverflow.ellipsis)))
                                  .toList(),
                          onChanged: inProj
                              ? null
                              : (id) {
                                  if (id == null) return;
                                  _stopPreview();
                                  setState(() {
                                    _selectedTrackId = id;
                                    final nt = _track;
                                    _s = 0;
                                    _e = nt?.duration ?? 0;
                                    _syncTextInputs();
                                  });
                                  _loadPeaks();
                                },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  height: 180,
                  color: p.surface2,
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final w = box.maxWidth;
                      return GestureDetector(
                        onPanDown: (d) {
                          if (t == null || t.duration <= 0) return;
                          final x = d.localPosition.dx.clamp(0.0, w);
                          final tt = (x / w * t.duration).clamp(0.0, t.duration);
                          final xs = _s / t.duration * w;
                          final xe = _e / t.duration * w;
                          final hs = (x - xs).abs() < 18;
                          final he = (x - xe).abs() < 18;
                          _stopPreview();
                          setState(() {
                            _dragMode = (hs && he) ? (x < (xs + xe) / 2 ? 's' : 'e') : hs ? 's' : he ? 'e' : 'new';
                            if (_dragMode == 'new') {
                              _dragAnchor = tt;
                              _s = tt;
                              _e = tt;
                            }
                            _syncTextInputs();
                          });
                        },
                        onPanUpdate: (d) {
                          if (_dragMode == null || t == null || t.duration <= 0) return;
                          final tt = (d.localPosition.dx / w * t.duration).clamp(0.0, t.duration);
                          final gap = math.min(0.05, t.duration / 2);
                          setState(() {
                            if (_dragMode == 's') {
                              _s = math.min(tt, _e - gap);
                            } else if (_dragMode == 'e') {
                              _e = math.max(tt, _s + gap);
                            } else {
                              _s = math.min(_dragAnchor, tt);
                              _e = math.max(_dragAnchor, tt);
                            }
                            _syncTextInputs();
                          });
                        },
                        onPanEnd: (_) {
                          if (_dragMode == null) return;
                          setState(() {
                            if (t != null && _e - _s < 0.05) {
                              _s = 0;
                              _e = t.duration;
                            }
                            _dragMode = null;
                            _syncTextInputs();
                          });
                        },
                        onPanCancel: () {
                          if (_dragMode != null) setState(() => _dragMode = null);
                        },
                        child: CustomPaint(
                          painter: _WavePainter(
                            palette: p,
                            track: t,
                            peaks: _peaks,
                            s: _s,
                            e: _e,
                            playhead: _playhead,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Seret di gelombang untuk memilih bagian. Tarik gagang di tepi pilihan untuk menyesuaikan.',
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _NumField(
                      label: 'Mulai (detik)',
                      controller: _sCtrl,
                      onDone: _readTextInputs,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _NumField(
                      label: 'Selesai (detik)',
                      controller: _eCtrl,
                      onDone: _readTextInputs,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Hasil', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.muted)),
                        const SizedBox(height: 4),
                        Container(
                          height: 46,
                          alignment: Alignment.centerLeft,
                          child: Text(fmtP(outDur), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p.ink)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ResoniaButton(
                      primary: true,
                      onPressed: t == null || _busy ? null : _togglePreview,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ResoniaIcon(_isPreviewing ? ResoniaIconType.stop : ResoniaIconType.play, size: 18, color: p.accentInk),
                          const SizedBox(width: 8),
                          Text(_isPreviewing ? 'Berhenti' : 'Dengarkan'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ResoniaButton(
                      onPressed: t == null
                          ? null
                          : () {
                              _stopPreview();
                              setState(() {
                                _s = 0;
                                _e = t.duration;
                                _syncTextInputs();
                              });
                            },
                      child: const Text('Pilih semua'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Tempo dan nada
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tempo dan nada', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 8),
              SwitchListTile(
                value: _fx.lockPitch,
                contentPadding: EdgeInsets.zero,
                activeColor: p.accentInk,
                activeTrackColor: p.accent,
                title: Text('Kunci nada asli', style: TextStyle(fontWeight: FontWeight.w700, color: p.ink)),
                subtitle: Text(
                  _fx.lockPitch
                      ? 'Aktif · Ubah tempo tanpa membuat suara fals'
                      : 'Nonaktif · Tempo ikut mengubah nada (gaya kaset/vinyl)',
                  style: TextStyle(fontSize: 12.5, color: p.muted),
                ),
                onChanged: (v) {
                  _stopPreview();
                  setState(() => _fx.lockPitch = v);
                },
              ),
              const SizedBox(height: 6),
              _SliderRow(
                label: 'Tempo',
                value: _fx.tempo,
                min: 50,
                max: 150,
                outText: '${_fx.tempo.round()}%',
                onChanged: (v) {
                  _stopPreview();
                  setState(() => _fx.tempo = v.roundToDouble());
                },
              ),
              _SliderRow(
                label: 'Nada',
                value: _fx.pitch.toDouble(),
                min: -12,
                max: 12,
                outText: '${sg(_fx.pitch)} st',
                onChanged: (v) {
                  _stopPreview();
                  setState(() => _fx.pitch = v.round());
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Tempo dan nada diatur terpisah. Hasil terbaik di kisaran tempo 70-130% dan nada 5 semiton ke atas atau bawah.',
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Equalizer dan efek
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Equalizer dan efek', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 12),
              _SliderRow(
                label: 'Bass',
                value: _fx.eqB.toDouble(),
                min: -12,
                max: 12,
                outText: '${sg(_fx.eqB)} dB',
                onChanged: (v) { _stopPreview(); setState(() => _fx.eqB = v.round()); },
              ),
              _SliderRow(
                label: 'Mid',
                value: _fx.eqM.toDouble(),
                min: -12,
                max: 12,
                outText: '${sg(_fx.eqM)} dB',
                onChanged: (v) { _stopPreview(); setState(() => _fx.eqM = v.round()); },
              ),
              _SliderRow(
                label: 'Treble',
                value: _fx.eqT.toDouble(),
                min: -12,
                max: 12,
                outText: '${sg(_fx.eqT)} dB',
                onChanged: (v) { _stopPreview(); setState(() => _fx.eqT = v.round()); },
              ),
              _SliderRow(
                label: 'Reverb',
                value: _fx.fxRev.toDouble(),
                min: 0,
                max: 100,
                outText: '${_fx.fxRev}%',
                onChanged: (v) { _stopPreview(); setState(() => _fx.fxRev = v.round()); },
              ),
              _SliderRow(
                label: 'Echo',
                value: _fx.fxEcho.toDouble(),
                min: 0,
                max: 100,
                outText: '${_fx.fxEcho}%',
                onChanged: (v) { _stopPreview(); setState(() => _fx.fxEcho = v.round()); },
              ),
              const SizedBox(height: 12),
              ResoniaButton(
                onPressed: () {
                  _stopPreview();
                  setState(() => _fx = AudioFx());
                },
                child: const Text('Setel ulang semua pengaturan'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Volume dan fade
        ResoniaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Volume dan fade', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 12),
              _SliderRow(
                label: 'Volume',
                value: _fx.gain.toDouble(),
                min: 0,
                max: 200,
                outText: '${_fx.gain}%',
                onChanged: (v) { _stopPreview(); setState(() => _fx.gain = v.round()); },
              ),
              _SliderRow(
                label: 'Fade in',
                value: _fx.fadeI,
                min: 0,
                max: 10,
                outText: '${decComma(_fx.fadeI)} d',
                onChanged: (v) { _stopPreview(); setState(() => _fx.fadeI = (v * 10).round() / 10.0); },
              ),
              _SliderRow(
                label: 'Fade out',
                value: _fx.fadeO,
                min: 0,
                max: 10,
                outText: '${decComma(_fx.fadeO)} d',
                onChanged: (v) { _stopPreview(); setState(() => _fx.fadeO = (v * 10).round() / 10.0); },
              ),
              CheckboxListTile(
                value: _fx.norm,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkColor: p.accentInk,
                title: Text('Normalisasi (naikkan ke puncak maksimum)', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                onChanged: (v) { _stopPreview(); setState(() => _fx.norm = v == true); },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ResoniaButton(
                    primary: true,
                    onPressed: t == null || _busy ? null : _togglePreview,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ResoniaIcon(_isPreviewing ? ResoniaIconType.stop : ResoniaIconType.play, size: 18, color: p.accentInk),
                        const SizedBox(width: 8),
                        Text(_isPreviewing ? 'Berhenti' : 'Dengarkan'),
                      ],
                    ),
                  ),
                  if (!inProj)
                    ResoniaButton(
                      onPressed: t == null || _busy ? null : _saveToPlayer,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ResoniaIcon(ResoniaIconType.save, size: 18, color: p.ink),
                          const SizedBox(width: 8),
                          const Text('Simpan ke Pemutar'),
                        ],
                      ),
                    ),
                  ResoniaButton(
                    onPressed: t == null || _busy ? null : _downloadMp3,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ResoniaIcon(ResoniaIconType.down, size: 18, color: p.ink),
                        const SizedBox(width: 8),
                        const Text('Unduh MP3'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'File MP3 ${widget.state.settings.mp3Kbps} kbps dari bagian yang dipilih, lengkap dengan pengaturan di atas.',
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
            ],
          ),
        ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NumField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final VoidCallback onDone;
  const _NumField({required this.label, required this.controller, required this.onDone});

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.muted)),
        const SizedBox(height: 4),
        SizedBox(
          height: 46,
          child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              filled: true,
              fillColor: p.surface2,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.line)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.line)),
            ),
            onSubmitted: (_) => onDone(),
            onEditingComplete: onDone,
          ),
        ),
      ],
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String outText;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.outText,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    return Row(
      children: [
        SizedBox(width: 82, child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink))),
        Expanded(child: ResoniaSlider(value: value, min: min, max: max, onChanged: onChanged)),
        SizedBox(
          width: 58,
          child: Text(outText, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.muted)),
        ),
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  final ResoniaPalette palette;
  final TrackMedia? track;
  final Float32List? peaks;
  final double s;
  final double e;
  final double playhead;

  _WavePainter({
    required this.palette,
    required this.track,
    required this.peaks,
    required this.s,
    required this.e,
    required this.playhead,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final mid = h / 2;
    if (track == null || track!.duration <= 0) {
      final tp = TextPainter(
        text: TextSpan(text: 'Tambahkan lagu untuk mulai mengedit', style: TextStyle(color: palette.muted, fontSize: 14)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((w - tp.width) / 2, mid - tp.height / 2));
      return;
    }

    if (peaks != null && peaks!.isNotEmpty) {
      final count = peaks!.length ~/ 2;
      final bw = w / count;
      final pBar = Paint()..color = palette.accent;
      for (int i = 0; i < count; i++) {
        final mn = peaks![i * 2];
        final mx = peaks![i * 2 + 1];
        final y1 = mid - mx * mid * 0.94;
        final y2 = mid - mn * mid * 0.94;
        canvas.drawRect(Rect.fromLTWH(i * bw, y1, math.max(1.0, bw), math.max(1.0, y2 - y1)), pBar);
      }
    }

    final xs = (s / track!.duration) * w;
    final xe = (e / track!.duration) * w;
    final dimP = Paint()..color = palette.dim;
    canvas.drawRect(Rect.fromLTWH(0, 0, xs, h), dimP);
    canvas.drawRect(Rect.fromLTWH(xe, 0, w - xe, h), dimP);

    final sigP = Paint()..color = palette.signal;
    canvas.drawRect(Rect.fromLTWH(xs - 1, 0, 2, h), sigP);
    canvas.drawRect(Rect.fromLTWH(xe - 1, 0, 2, h), sigP);

    const hh = 34.0;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(xs - 1, mid - hh / 2, 6, hh), const Radius.circular(3)), sigP);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(xe - 5, mid - hh / 2, 6, hh), const Radius.circular(3)), sigP);

    if (playhead >= 0) {
      final px = (playhead / track!.duration) * w;
      canvas.drawRect(Rect.fromLTWH(px - 1, 0, 2, h), Paint()..color = palette.ink);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) => true;
}
