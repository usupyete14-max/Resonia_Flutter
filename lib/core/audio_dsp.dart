import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:dart_lame/dart_lame.dart';
import 'models.dart';

class WavData {
  final int sampleRate;
  final int channels;
  final List<Float32List> samples;
  final double? _durationOverride;
  double get duration => _durationOverride ?? (samples.isEmpty ? 0.0 : samples[0].length / sampleRate);
  int get length => samples.isEmpty ? 0 : samples[0].length;

  WavData(this.sampleRate, this.channels, this.samples, {double? durationOverride})
      : _durationOverride = durationOverride;
}

class _RegionIsolateArgs {
  final String srcWavPath;
  final String outWavPath;
  final double cutS;
  final double cutE;
  final Map<String, dynamic> fxMap;
  final SendPort progressPort;

  const _RegionIsolateArgs({
    required this.srcWavPath,
    required this.outWavPath,
    required this.cutS,
    required this.cutE,
    required this.fxMap,
    required this.progressPort,
  });
}

Future<Map<String, dynamic>> _runRegionIsolate(_RegionIsolateArgs a) {
  return Isolate.run(() => AudioDsp._processRegionSync(a));
}

class AudioDsp {
  static Future<WavData> readWav(String path) async {
    final bytes = await File(path).readAsBytes();
    return parseWavBytes(bytes);
  }

  static WavData parseWavBytes(Uint8List bytes) {
    if (bytes.length < 44) throw Exception('File WAV tidak valid');
    final bd = ByteData.sublistView(bytes);
    int pos = 12;
    int sr = 44100;
    int ch = 2;
    int bitsPerSample = 16;
    int dataOffset = -1;
    int dataLen = 0;

    while (pos + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
      final sz = bd.getUint32(pos + 4, Endian.little);
      final body = pos + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        ch = bd.getUint16(body + 2, Endian.little).clamp(1, 2);
        sr = bd.getUint32(body + 4, Endian.little);
        bitsPerSample = bd.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        dataOffset = body;
        dataLen = math.min(sz, bytes.length - body);
        break;
      }
      pos = body + sz + (sz % 2);
    }

    if (dataOffset < 0 || dataLen <= 0) {
      throw Exception('Chunk data WAV tidak ditemukan');
    }

    final bytesPerSample = (bitsPerSample ~/ 8).clamp(1, 4);
    final frameBytes = ch * bytesPerSample;
    final numFrames = dataLen ~/ frameBytes;
    final out = List.generate(ch, (_) => Float32List(numFrames));

    if (bitsPerSample == 16) {
      int o = dataOffset;
      for (int i = 0; i < numFrames; i++) {
        for (int c = 0; c < ch; c++) {
          final v = bd.getInt16(o, Endian.little);
          out[c][i] = v < 0 ? v / 32768.0 : v / 32767.0;
          o += 2;
        }
      }
    } else if (bitsPerSample == 32) {
      int o = dataOffset;
      for (int i = 0; i < numFrames; i++) {
        for (int c = 0; c < ch; c++) {
          out[c][i] = bd.getFloat32(o, Endian.little).clamp(-1.0, 1.0);
          o += 4;
        }
      }
    } else {
      int o = dataOffset;
      for (int i = 0; i < numFrames; i++) {
        for (int c = 0; c < ch; c++) {
          out[c][i] = (bytes[o] - 128) / 128.0;
          o += 1;
        }
      }
    }

    return WavData(sr, ch, out);
  }

  static Future<void> writeWav(String path, List<Float32List> chs, int sr) async {
    final ch = chs.length;
    final n = chs.isEmpty ? 0 : chs[0].length;
    final dataSize = n * ch * 2;
    final hdr = Uint8List(44);
    final bd = ByteData.sublistView(hdr);

    void wStr(int o, String s) {
      for (int i = 0; i < s.length; i++) {
        hdr[o + i] = s.codeUnitAt(i);
      }
    }

    wStr(0, 'RIFF');
    bd.setUint32(4, 36 + dataSize, Endian.little);
    wStr(8, 'WAVEfmt ');
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 1, Endian.little);
    bd.setUint16(22, ch, Endian.little);
    bd.setUint32(24, sr, Endian.little);
    bd.setUint32(28, sr * ch * 2, Endian.little);
    bd.setUint16(32, ch * 2, Endian.little);
    bd.setUint16(34, 16, Endian.little);
    wStr(36, 'data');
    bd.setUint32(40, dataSize, Endian.little);

    const chunkSamples = 32768;
    final chunkBuf = Uint8List(chunkSamples * math.max<int>(1, ch) * 2);
    final chunkBd = ByteData.sublistView(chunkBuf);
    final raf = await File(path).open(mode: FileMode.write);
    try {
      await raf.writeFrom(hdr);
      for (int base = 0; base < n; base += chunkSamples) {
        final end = math.min(n, base + chunkSamples);
        int o = 0;
        for (int i = base; i < end; i++) {
          for (int c = 0; c < ch; c++) {
            final v = chs[c][i].clamp(-1.0, 1.0);
            final iv = (v < 0 ? v * 32768.0 : v * 32767.0).round().clamp(-32768, 32767);
            chunkBd.setInt16(o, iv, Endian.little);
            o += 2;
          }
        }
        await raf.writeFrom(chunkBuf, 0, o);
      }
      await raf.flush();
    } finally {
      await raf.close();
    }
  }

  /// Streams raw 16-bit PCM directly from a WAV data chunk with <1 MB RAM.
  static Future<void> writeRawPcmFromWav(String wavPath, String pcmPath) async {
    final inFile = File(wavPath);
    final totalLen = await inFile.length();
    if (totalLen < 44) throw Exception('File WAV tidak valid');

    final raf = await inFile.open(mode: FileMode.read);
    int ch = 2;
    int bitsPerSample = 16;
    int dataOffset = -1;
    int dataLen = 0;
    try {
      final scanLen = math.min(totalLen, 4096);
      final hdr = Uint8List(scanLen);
      await raf.readInto(hdr);
      final bd = ByteData.sublistView(hdr);
      int pos = 12;
      while (pos + 8 <= hdr.length) {
        final id = String.fromCharCodes(hdr.sublist(pos, pos + 4));
        final sz = bd.getUint32(pos + 4, Endian.little);
        final body = pos + 8;
        if (id == 'fmt ' && body + 16 <= hdr.length) {
          ch = bd.getUint16(body + 2, Endian.little).clamp(1, 2);
          bitsPerSample = bd.getUint16(body + 14, Endian.little);
        } else if (id == 'data') {
          dataOffset = body;
          dataLen = math.min(sz, totalLen - body);
          break;
        }
        pos = body + sz + (sz % 2);
      }

      if (dataOffset >= 0 && dataLen > 0 && bitsPerSample == 16) {
        await raf.setPosition(dataOffset);
        final outRaf = await File(pcmPath).open(mode: FileMode.write);
        try {
          const bufSz = 262144;
          final buf = Uint8List(bufSz);
          int rem = dataLen;
          while (rem > 0) {
            final toRead = math.min(rem, bufSz);
            final got = await raf.readInto(buf, 0, toRead);
            if (got <= 0) break;
            await outRaf.writeFrom(buf, 0, got);
            rem -= got;
          }
          await outRaf.flush();
        } finally {
          await outRaf.close();
        }
        return;
      }
    } finally {
      await raf.close();
    }

    final wav = await readWav(wavPath);
    final n = wav.length;
    const chunkSamples = 32768;
    final chunkBuf = Uint8List(chunkSamples * math.max<int>(1, ch) * 2);
    final chunkBd = ByteData.sublistView(chunkBuf);
    final outRaf = await File(pcmPath).open(mode: FileMode.write);
    try {
      for (int base = 0; base < n; base += chunkSamples) {
        final end = math.min(n, base + chunkSamples);
        int o = 0;
        for (int i = base; i < end; i++) {
          for (int c = 0; c < ch; c++) {
            final v = wav.samples[c][i].clamp(-1.0, 1.0);
            final iv = (v < 0 ? v * 32768.0 : v * 32767.0).round().clamp(-32768, 32767);
            chunkBd.setInt16(o, iv, Endian.little);
            o += 2;
          }
        }
        await outRaf.writeFrom(chunkBuf, 0, o);
      }
      await outRaf.flush();
    } finally {
      await outRaf.close();
    }
  }

  static Future<Float32List> computePeaks(String wavPath, int width) async {
    return Isolate.run(() async {
      final wav = await readWav(wavPath);
      final n = wav.length;
      final ch = wav.channels;
      final pk = Float32List(width * 2);
      if (n == 0 || width <= 0) return pk;
      final per = n / width;
      for (int x = 0; x < width; x++) {
        final a = (x * per).floor();
        final z = math.min(n, ((x + 1) * per).floor());
        final st = math.max(1, (z - a) ~/ 48);
        double mn = 0, mx = 0;
        for (int i = a; i < z; i += st) {
          double v = 0;
          for (int c = 0; c < ch; c++) {
            v += wav.samples[c][i];
          }
          v /= ch;
          if (v < mn) mn = v;
          if (v > mx) mx = v;
        }
        pk[x * 2] = mn;
        pk[x * 2 + 1] = mx;
      }
      return pk;
    });
  }

  static Float32List _calcBeatEnvelope(WavData wav) {
    const beatHz = 60.0;
    final sr = wav.sampleRate;
    final n = wav.length;
    if (n == 0) return Float32List(0);
    final hop = math.max(1, (sr / beatHz).round());
    final m = (n / hop).ceil();
    final c0 = wav.samples[0];
    final c1 = wav.channels > 1 ? wav.samples[1] : null;
    final a = 1.0 - math.exp(-2.0 * math.pi * 180.0 / sr);
    double y1 = 0, y2 = 0, y3 = 0, y4 = 0;
    final raw = Float32List(m);
    for (int h = 0; h < m; h++) {
      final s = h * hop;
      final e = math.min(n, s + hop);
      double ss = 0;
      for (int i = s; i < e; i++) {
        final x = c1 != null ? (c0[i] + c1[i]) * 0.5 : c0[i];
        y1 += a * (x - y1);
        y2 += a * (y1 - y2);
        y3 += a * (y2 - y3);
        y4 += a * (y3 - y4);
        ss += y4 * y4;
      }
      raw[h] = math.sqrt(ss / math.max(1, e - s));
    }
    final sortedRaw = Float32List.fromList(raw)..sort();
    final pk = math.max(sortedRaw[math.min(m - 1, (m * 0.98).floor())], 0.03);
    const win = 30;
    final tr = Float32List(m);
    double sum = 0;
    for (int i = 0; i < m; i++) {
      final v = math.min(1.3, raw[i] / pk);
      raw[i] = v;
      sum += v;
      if (i >= win) sum -= raw[i - win];
      tr[i] = math.max(0.0, v - sum / math.min(i + 1, win) * 0.95);
    }
    final sortedTr = Float32List.fromList(tr)..sort();
    final ps = math.max(sortedTr[math.min(m - 1, (m * 0.95).floor())], 0.12);
    final env = Float32List(m);
    double prev = 0;
    for (int i = 0; i < m; i++) {
      final x = math.min(1.0, tr[i] / ps);
      prev = math.max(prev * 0.86, prev + (x - prev) * 0.6);
      env[i] = prev;
    }
    return env;
  }

  static Uint8List _calcSpectrumTimeline(WavData wav, int hz) {
    final sr = wav.sampleRate;
    final n = wav.length;
    if (n == 0) return Uint8List(0);
    final c0 = wav.samples[0];
    final c1 = wav.channels > 1 ? wav.samples[1] : null;
    final hop = math.max(1, sr ~/ hz);
    final frames = (n / hop).ceil();
    final rawMags = Float32List(frames * 9);
    const freqs = [90.0, 190.0, 350.0, 620.0, 1050.0, 1750.0, 2900.0, 4800.0, 8200.0];
    const win = 256;
    final coeffs = List<double>.generate(9, (b) => 2.0 * math.cos(2.0 * math.pi * freqs[b] / sr));
    final bandWeights = List<double>.generate(9, (b) => 1.0 + b * 0.28);

    double maxMag = 0.0;
    final framePeaks = Float32List(frames);
    for (int f = 0; f < frames; f++) {
      final center = f * hop;
      final start = math.max(0, center - (win >> 1));
      final end = math.min(n, start + win);
      final len = math.max(1, end - start);
      double fMax = 0.0;
      for (int b = 0; b < 9; b++) {
        final c = coeffs[b];
        double s0 = 0, s1 = 0, s2 = 0;
        for (int i = start; i < end; i++) {
          final x = c1 != null ? (c0[i] + c1[i]) * 0.5 : c0[i];
          s0 = x + c * s1 - s2;
          s2 = s1;
          s1 = s0;
        }
        final mag = (math.sqrt(math.max(0.0, s1 * s1 + s2 * s2 - c * s1 * s2)) / (len * 0.5)) * bandWeights[b];
        rawMags[f * 9 + b] = mag;
        if (mag > fMax) fMax = mag;
      }
      framePeaks[f] = fMax;
      if (fMax > maxMag) maxMag = fMax;
    }

    if (maxMag <= 1e-6) return Uint8List(frames * 9);

    // Adaptive gain normalization so normal/quiet audio (e.g. raw video extracts) bounces smoothly
    final sortedPeaks = Float32List.fromList(framePeaks)..sort();
    final refPeak = math.max(sortedPeaks[math.min(frames - 1, (frames * 0.94).floor())], 0.06);
    final gain = (0.92 / refPeak).clamp(2.2, 16.0);

    final out = Uint8List(frames * 9);
    final prev = Float64List(9);
    for (int f = 0; f < frames; f++) {
      for (int b = 0; b < 9; b++) {
        final norm = rawMags[f * 9 + b] * gain;
        final scaled = norm <= 0.0 ? 0.0 : math.min(1.0, math.pow(norm, 0.80).toDouble());
        prev[b] = math.max(scaled, prev[b] * 0.78);
        out[f * 9 + b] = (prev[b] * 255).round().clamp(0, 255);
      }
    }
    return out;
  }

  /// Computes 60Hz bass-beat envelope matching Resonia 1.0 beatEnv().
  static Future<Float32List> computeBeatEnvelope(String wavPath) async {
    return Isolate.run(() async => _calcBeatEnvelope(await readWav(wavPath)));
  }

  /// Precomputes 9-band spectrum (at 30 Hz) across the entire track for lightweight
  /// zero-allocation reactive visualizers in Player, Project Preview, and MP4 Export.
  static Future<Uint8List> computeSpectrumTimeline(String wavPath, {int hz = 30}) async {
    return Isolate.run(() async => _calcSpectrumTimeline(await readWav(wavPath), hz));
  }

  /// Reads WAV once in one isolate to compute both beat envelope and 9-band spectrum.
  static Future<({Float32List beat, Uint8List spec})> computeBeatAndSpectrum(String wavPath, {int hz = 30}) async {
    return Isolate.run(() async {
      final wav = await readWav(wavPath);
      return (beat: _calcBeatEnvelope(wav), spec: _calcSpectrumTimeline(wav, hz));
    });
  }

  static Future<Map<String, dynamic>> _processRegionSync(_RegionIsolateArgs a) async {
    final sp = a.progressPort;
    final fxMap = a.fxMap;
    final src = await readWav(a.srcWavPath);
    final sr = src.sampleRate;
    if (src.length <= 0) throw Exception('File audio kosong');
    final i0 = (a.cutS * sr).floor().clamp(0, math.max(0, src.length - 1)).toInt();
    final i1 = math.max(i0 + 1, (a.cutE * sr).floor()).clamp(1, src.length).toInt();
    List<Float32List> cur = List.generate(
      src.channels,
      (c) => Float32List.fromList(src.samples[c].sublist(i0, i1)),
    );

    if (fxMap['kOn'] == true && cur.length > 1) {
      cur = _vocalCut(cur, ((fxMap['kAmt'] as num).toDouble()) / 100.0, fxMap['kBass'] != false, sr);
    }

    final tempo = (fxMap['tempo'] as num).toDouble() / 100.0;
    final st = (fxMap['pitch'] as num).toInt();
    final lockPitch = fxMap['lockPitch'] != false;
    if (tempo != 1.0 || st != 0) {
      cur = _tempoPitch(cur, tempo, st, lockPitch, (p) => sp.send(p));
    } else {
      sp.send(0.55);
    }

    sp.send(0.88);
    cur = _applyFx(cur, sr, fxMap);
    sp.send(0.96);
    cur = _finalize(cur, sr, fxMap);
    await writeWav(a.outWavPath, cur, sr);
    sp.send(1.0);
    return <String, dynamic>{
      'sampleRate': sr,
      'channels': cur.length,
      'duration': cur[0].length / sr,
    };
  }

  /// Processes audio cut + vocal removal + tempo/pitch (WSOLA) + EQ/Reverb/Echo + gain/fade/norm
  /// inside a background Isolate and streams progress (0.0 -> 1.0).
  static Future<WavData> processRegionToWav({
    required String srcWavPath,
    required String outWavPath,
    required double cutS,
    required double cutE,
    required AudioFx fx,
    void Function(double progress)? onProgress,
  }) async {
    final rp = ReceivePort();
    final sub = rp.listen((msg) {
      if (msg is double && onProgress != null) {
        onProgress(msg);
      }
    });

    try {
      // Pass arguments through a standalone helper so no closure/Timer/State context leaks into Isolate.run.
      final args = _RegionIsolateArgs(
        srcWavPath: srcWavPath,
        outWavPath: outWavPath,
        cutS: cutS,
        cutE: cutE,
        fxMap: fx.toJson(),
        progressPort: rp.sendPort,
      );
      final result = await _runRegionIsolate(args);

      return WavData(
        result['sampleRate'] as int,
        result['channels'] as int,
        const [],
        durationOverride: (result['duration'] as num).toDouble(),
      );
    } finally {
      await sub.cancel();
      rp.close();
    }
  }

  static List<Float32List> _vocalCut(List<Float32List> b, double s, bool keepBass, int sr) {
    final n = b[0].length;
    final l = b[0], r = b[1];
    final oL = Float32List(n), oR = Float32List(n);
    final a = 1.0 - math.exp(-2.0 * math.pi * 150.0 / sr);
    double l1 = 0, l2 = 0;
    for (int i = 0; i < n; i++) {
      final mid = (l[i] + r[i]) * 0.5;
      final side = (l[i] - r[i]) * 0.5;
      l1 += a * (mid - l1);
      l2 += a * (l1 - l2);
      final v = side + (keepBass ? l2 : 0.0);
      oL[i] = (1.0 - s) * l[i] + s * v;
      oR[i] = (1.0 - s) * r[i] + s * v;
    }
    return [oL, oR];
  }

  static Float32List _resample(Float32List a, double pRate) {
    if (pRate == 1.0 || a.length < 2) return a;
    final n = ((a.length - 1) / pRate).floor();
    if (n <= 0) return a;
    final o = Float32List(n);
    final maxK = a.length - 2;
    for (int i = 0; i < n; i++) {
      final p = i * pRate;
      final k = p.floor().clamp(0, maxK);
      final fr = p - k;
      o[i] = a[k] * (1.0 - fr) + a[k + 1] * fr;
    }
    return o;
  }

  static List<Float32List> _wsola(List<Float32List> x, double f, void Function(double) onProg) {
    const N = 2048;
    const H = 1024;
    const tol = 768;
    final m = x[0].length;
    final outLen = math.max(N, (m * f).floor());
    if (m < N * 2) return x;
    final nCh = x.length;
    final mono = Float32List(m);
    for (int c = 0; c < nCh; c++) {
      final xc = x[c];
      for (int i = 0; i < m; i++) {
        mono[i] += xc[i] / nCh;
      }
    }
    final win = Float32List(N);
    for (int i = 0; i < N; i++) {
      win[i] = 0.5 - 0.5 * math.cos(2.0 * math.pi * i / N);
    }
    final out = List.generate(nCh, (_) => Float32List(outLen + N));
    final ha = H / f;
    final K = (outLen / H).ceil();
    int prev = 0;

    for (int k = 0; k < K; k++) {
      int pos;
      if (k == 0) {
        pos = 0;
      } else {
        final target = (k * ha).round();
        final lo = math.max(0, target - tol);
        final hi = math.min(m - N, target + tol);
        final ref = prev + H;
        if (hi < lo) {
          pos = target.clamp(0, m - N);
        } else if (ref + N > m) {
          pos = target.clamp(lo, hi);
        } else {
          double best = double.negativeInfinity;
          pos = lo;
          for (int p = lo; p <= hi; p += 2) {
            double s = 0;
            for (int j = 0; j < N; j += 4) {
              s += mono[p + j] * mono[ref + j];
            }
            if (s > best) {
              best = s;
              pos = p;
            }
          }
        }
      }
      final o = k * H;
      for (int c = 0; c < nCh; c++) {
        final xc = x[c], oc = out[c];
        for (int j = 0; j < N; j++) {
          oc[o + j] += xc[pos + j] * win[j];
        }
      }
      prev = pos;
      if (k % 32 == 0) {
        onProg((k / K) * 0.85);
      }
    }
    onProg(0.86);
    return out.map((a) => Float32List.sublistView(a, 0, outLen)).toList();
  }

  static List<Float32List> _tempoPitch(
    List<Float32List> b,
    double tempo,
    int st,
    bool lockPitch,
    void Function(double) onProg,
  ) {
    final pRate = math.pow(2.0, st / 12.0).toDouble();
    if (!lockPitch) {
      onProg(0.65);
      final rate = (tempo * pRate).clamp(0.25, 4.0).toDouble();
      return b.map((c) => _resample(c, rate)).toList();
    }
    var x = b.map((c) => _resample(c, pRate)).toList();
    final f = pRate / tempo;
    if ((f - 1.0).abs() > 0.002) {
      x = _wsola(x, f, onProg);
    }
    return x;
  }

  static List<Float32List> _applyFx(List<Float32List> b, int sr, Map<String, dynamic> fx) {
    final eqB = (fx['eqB'] as num).toDouble();
    final eqM = (fx['eqM'] as num).toDouble();
    final eqT = (fx['eqT'] as num).toDouble();
    final rev = (fx['fxRev'] as num).toDouble() / 100.0;
    final echo = (fx['fxEcho'] as num).toDouble() / 100.0;
    if (eqB == 0 && eqM == 0 && eqT == 0 && rev == 0 && echo == 0) return b;

    final tail = math.max(rev > 0 ? 1.8 : 0.0, echo > 0 ? 1.6 : 0.0);
    final inLen = b[0].length;
    final totalLen = inLen + (tail * sr).floor();
    final nCh = b.length;

    // 1. Copy and pad with tail
    final work = List.generate(nCh, (c) {
      final a = Float32List(totalLen);
      a.setAll(0, b[c]);
      return a;
    });

    // 2. Apply EQ Biquads in series
    if (eqB != 0) {
      for (int c = 0; c < nCh; c++) {
        _biquadLowShelf(work[c], sr, 200.0, eqB);
      }
    }
    if (eqM != 0) {
      for (int c = 0; c < nCh; c++) {
        _biquadPeaking(work[c], sr, 1000.0, eqM, 1.0);
      }
    }
    if (eqT != 0) {
      for (int c = 0; c < nCh; c++) {
        _biquadHighShelf(work[c], sr, 4000.0, eqT);
      }
    }

    // 3. Reverb + Echo wet buses
    final wetRev = rev > 0 ? List.generate(nCh, (_) => Float32List(totalLen)) : null;
    final wetEcho = echo > 0 ? List.generate(nCh, (_) => Float32List(totalLen)) : null;

    if (wetEcho != null) {
      final delaySamples = math.max(1, (0.32 * sr).round());
      final wetGain = echo * 0.7;
      for (int c = 0; c < nCh; c++) {
        final src = work[c], dst = wetEcho[c];
        for (int i = 0; i < totalLen; i++) {
          final delayed = i >= delaySamples ? dst[i - delaySamples] : 0.0;
          dst[i] = src[i] + delayed * 0.42;
        }
        for (int i = 0; i < totalLen; i++) {
          dst[i] *= wetGain;
        }
      }
    }

    if (wetRev != null) {
      // Fast O(N) Schroeder/Moorer stereo reverb matching ~1.8s decay
      final combDelays = [1557, 1617, 1491, 1422, 1277, 1356];
      final combDecays = [0.84, 0.85, 0.83, 0.82, 0.80, 0.81];
      final wetGain = rev * 0.38;
      for (int c = 0; c < nCh; c++) {
        final src = work[c], dst = wetRev[c];
        final offset = c * 23;
        for (int k = 0; k < combDelays.length; k++) {
          final d = math.max(1, ((combDelays[k] + offset) * sr / 44100.0).round());
          final fb = combDecays[k];
          final buf = Float32List(d);
          int idx = 0;
          double lp = 0;
          for (int i = 0; i < totalLen; i++) {
            final out = buf[idx];
            lp = lp * 0.3 + out * 0.7;
            buf[idx] = src[i] + lp * fb;
            dst[i] += out;
            idx++;
            if (idx >= d) idx = 0;
          }
        }
        for (int i = 0; i < totalLen; i++) {
          dst[i] *= wetGain;
        }
      }
    }

    for (int c = 0; c < nCh; c++) {
      final w = work[c];
      if (wetRev != null) {
        final wr = wetRev[c];
        for (int i = 0; i < totalLen; i++) {
          w[i] += wr[i];
        }
      }
      if (wetEcho != null) {
        final we = wetEcho[c];
        for (int i = 0; i < totalLen; i++) {
          w[i] += we[i];
        }
      }
    }

    return work;
  }

  static void _runBiquad(Float32List x, double b0, double b1, double b2, double a1, double a2) {
    double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    for (int i = 0; i < x.length; i++) {
      final x0 = x[i];
      final y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = x0;
      y2 = y1;
      y1 = y0;
      x[i] = y0;
    }
  }

  static void _biquadLowShelf(Float32List x, int sr, double freq, double gainDb) {
    final a = math.pow(10.0, gainDb / 40.0).toDouble();
    final w0 = 2.0 * math.pi * freq / sr;
    final cs = math.cos(w0);
    final sn = math.sin(w0);
    final alpha = sn / 2.0 * math.sqrt(2.0);
    final sq = 2.0 * math.sqrt(a) * alpha;
    final a0 = (a + 1.0) + (a - 1.0) * cs + sq;
    final b0 = a * ((a + 1.0) - (a - 1.0) * cs + sq) / a0;
    final b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cs) / a0;
    final b2 = a * ((a + 1.0) - (a - 1.0) * cs - sq) / a0;
    final a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cs) / a0;
    final a2 = ((a + 1.0) + (a - 1.0) * cs - sq) / a0;
    _runBiquad(x, b0, b1, b2, a1, a2);
  }

  static void _biquadHighShelf(Float32List x, int sr, double freq, double gainDb) {
    final a = math.pow(10.0, gainDb / 40.0).toDouble();
    final w0 = 2.0 * math.pi * freq / sr;
    final cs = math.cos(w0);
    final sn = math.sin(w0);
    final alpha = sn / 2.0 * math.sqrt(2.0);
    final sq = 2.0 * math.sqrt(a) * alpha;
    final a0 = (a + 1.0) - (a - 1.0) * cs + sq;
    final b0 = a * ((a + 1.0) + (a - 1.0) * cs + sq) / a0;
    final b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cs) / a0;
    final b2 = a * ((a + 1.0) + (a - 1.0) * cs - sq) / a0;
    final a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cs) / a0;
    final a2 = ((a + 1.0) - (a - 1.0) * cs - sq) / a0;
    _runBiquad(x, b0, b1, b2, a1, a2);
  }

  static void _biquadPeaking(Float32List x, int sr, double freq, double gainDb, double q) {
    final a = math.pow(10.0, gainDb / 40.0).toDouble();
    final w0 = 2.0 * math.pi * freq / sr;
    final cs = math.cos(w0);
    final sn = math.sin(w0);
    final alpha = sn / (2.0 * q);
    final a0 = 1.0 + alpha / a;
    final b0 = (1.0 + alpha * a) / a0;
    final b1 = (-2.0 * cs) / a0;
    final b2 = (1.0 - alpha * a) / a0;
    final a1 = (-2.0 * cs) / a0;
    final a2 = (1.0 - alpha / a) / a0;
    _runBiquad(x, b0, b1, b2, a1, a2);
  }

  static List<Float32List> _finalize(List<Float32List> b, int sr, Map<String, dynamic> fx) {
    final n = b[0].length;
    double gain = (fx['gain'] as num).toDouble() / 100.0;
    if (fx['norm'] == true) {
      double pk = 0;
      for (int c = 0; c < b.length; c++) {
        final d = b[c];
        for (int i = 0; i < n; i++) {
          final a = d[i].abs();
          if (a > pk) pk = a;
        }
      }
      if (pk > 0) gain *= 0.97 / pk;
    }
    final fiN = math.min(n, ((fx['fadeI'] as num).toDouble() * sr).floor());
    final foN = math.min(n, ((fx['fadeO'] as num).toDouble() * sr).floor());
    for (int c = 0; c < b.length; c++) {
      final d = b[c];
      for (int i = 0; i < n; i++) {
        double v = d[i] * gain;
        if (fiN > 0 && i < fiN) v *= i / fiN;
        final r = n - 1 - i;
        if (foN > 0 && r < foN) v *= r / foN;
        d[i] = v.clamp(-1.0, 1.0);
      }
    }
    return b;
  }

  /// Encodes a WAV file into MP3 using native libmp3lame worker isolate.
  static Future<void> encodeWavToMp3({
    required String wavPath,
    required String outMp3Path,
    required int kbps,
    void Function(double progress)? onProgress,
  }) async {
    final wav = await readWav(wavPath);
    final ch = wav.channels.clamp(1, 2);
    final n = wav.length;
    final encoder = LameMp3Encoder(numChannels: ch, sampleRate: wav.sampleRate, bitRate: kbps);
    final outFile = File(outMp3Path);
    final sink = outFile.openWrite();

    Int16List toI16(Float32List src) {
      final out = Int16List(src.length);
      for (int i = 0; i < src.length; i++) {
        final v = src[i].clamp(-1.0, 1.0);
        out[i] = (v < 0 ? v * 32768.0 : v * 32767.0).round().clamp(-32768, 32767);
      }
      return out;
    }

    try {
      final l16 = toI16(wav.samples[0]);
      final r16 = ch > 1 ? toI16(wav.samples[1]) : null;
      const chunk = 1152 * 16;
      for (int i = 0; i < n; i += chunk) {
        final end = math.min(n, i + chunk);
        final lSub = Int16List.sublistView(l16, i, end);
        final rSub = r16 != null ? Int16List.sublistView(r16, i, end) : null;
        final mp3Bytes = await encoder.encode(leftChannel: lSub, rightChannel: rSub);
        if (mp3Bytes.isNotEmpty) sink.add(mp3Bytes);
        onProgress?.call(end / math.max(1, n));
      }
      final tail = await encoder.flush();
      if (tail.isNotEmpty) sink.add(tail);
      await sink.flush();
    } finally {
      await sink.close();
      await encoder.close();
    }
  }

  /// NSDF Pitch detection (matching detectPitch in index.html).
  static double? detectPitchFrame(Float32List x, int sr) {
    final n = x.length;
    double e = 0;
    for (int i = 0; i < n; i++) {
      e += x[i] * x[i];
    }
    if (math.sqrt(e / n) < 0.008) return null;
    final minLag = (sr / 1000).floor();
    final maxLag = math.min((sr / 60).floor(), n >> 1);
    final nsdf = Float32List(maxLag + 2);
    for (int lag = minLag; lag <= maxLag; lag++) {
      double r = 0, m = 0;
      for (int i = 0; i < n - lag; i++) {
        r += x[i] * x[i + lag];
        m += x[i] * x[i] + x[i + lag] * x[i + lag];
      }
      nsdf[lag] = m > 0 ? 2.0 * r / m : 0.0;
    }
    double best = 0;
    for (int l = minLag + 1; l < maxLag; l++) {
      if (nsdf[l] > best) best = nsdf[l];
    }
    if (best < 0.5) return null;
    for (int l = minLag + 1; l < maxLag; l++) {
      if (nsdf[l] >= 0.9 * best && nsdf[l] >= nsdf[l - 1] && nsdf[l] >= nsdf[l + 1]) {
        final a = nsdf[l - 1], b = nsdf[l], c = nsdf[l + 1];
        final d = a - 2.0 * b + c;
        final off = d != 0 ? 0.5 * (a - c) / d : 0.0;
        return sr / (l + off);
      }
    }
    return null;
  }

  static Future<double?> detectPitchAt(String wavPath, double atSec) async {
    return Isolate.run(() async {
      final wav = await readWav(wavPath);
      final sr = wav.sampleRate;
      const n = 4096;
      final res = <double>[];
      for (int k = 0; k < 5; k++) {
        final s0 = ((atSec + k * 0.12) * sr).floor();
        if (s0 < 0 || s0 + n >= wav.length) break;
        final x = Float32List(n);
        for (int c = 0; c < wav.channels; c++) {
          final d = wav.samples[c];
          for (int i = 0; i < n; i++) {
            x[i] += d[s0 + i] / wav.channels;
          }
        }
        final f = detectPitchFrame(x, sr);
        if (f != null) res.add(f);
      }
      if (res.isEmpty) return null;
      res.sort();
      return res[res.length >> 1];
    });
  }

  /// Generates a clean seamless looping triangle-wave WAV for Tuner reference notes.
  static Future<String> generateToneWav(double freqHz, String outPath) async {
    const sr = 44100;
    final cycles = math.max(1, (freqHz * 1.5).round());
    final n = ((cycles / freqHz) * sr).round();
    final ch = Float32List(n);
    for (int i = 0; i < n; i++) {
      final phase = ((i * freqHz / sr) % 1.0);
      final tri = 4.0 * (phase - 0.5).abs() - 1.0;
      ch[i] = tri * 0.28;
    }
    await writeWav(outPath, [ch], sr);
    return outPath;
  }

  /// Detects active phrase/vocal energy intervals (startSec, endSec) directly from a WAV track
  /// inside a background Isolate so lyrics or manual lines can align cleanly to audio timing.
  static Future<List<({double start, double end})>> detectVocalSegments(String wavPath) async {
    return Isolate.run(() async {
      final wav = await readWav(wavPath);
      final n = wav.length;
      final sr = wav.sampleRate;
      final dur = wav.duration;
      if (n <= 0 || dur <= 0.2) return const [];

      final hop = math.max(1, (sr * 0.05).round()); // 50ms frames
      final frames = n ~/ hop;
      if (frames < 4) return [(start: 0.0, end: dur)];

      final energy = Float32List(frames);
      final mono = Float32List(n);
      for (int c = 0; c < wav.channels; c++) {
        final s = wav.samples[c];
        for (int i = 0; i < n; i++) {
          mono[i] += s[i] / wav.channels;
        }
      }
      // Simple bandpass emphasis around vocal range (difference filter emphasizes mid/high over sub-bass)
      double maxE = 0.0;
      for (int f = 0; f < frames; f++) {
        final base = f * hop;
        double sum = 0.0;
        double prev = base > 0 ? mono[base - 1] : 0.0;
        for (int i = 0; i < hop; i++) {
          final v = mono[base + i];
          final mid = v - prev * 0.85;
          prev = v;
          sum += mid * mid;
        }
        final rms = math.sqrt(sum / hop);
        energy[f] = rms;
        if (rms > maxE) maxE = rms;
      }

      if (maxE <= 1e-5) {
        return [(start: 0.0, end: dur)];
      }

      final thresh = maxE * 0.22;
      final rawSegs = <({double start, double end})>[];
      int? segStartFrame;
      int silentRun = 0;

      for (int f = 0; f < frames; f++) {
        if (energy[f] >= thresh) {
          segStartFrame ??= f;
          silentRun = 0;
        } else if (segStartFrame != null) {
          silentRun++;
          if (silentRun >= 6) {
            final sSec = segStartFrame * 0.05;
            final eSec = (f - silentRun + 1) * 0.05;
            if (eSec - sSec >= 0.6) {
              rawSegs.add((start: sSec, end: eSec));
            }
            segStartFrame = null;
            silentRun = 0;
          }
        }
      }
      if (segStartFrame != null) {
        final sSec = segStartFrame * 0.05;
        if (dur - sSec >= 0.5) rawSegs.add((start: sSec, end: dur));
      }

      // Subdivide overly long segments (> 4.2s) cleanly into natural ~3.2s lyric phrases
      final out = <({double start, double end})>[];
      for (final seg in rawSegs) {
        final len = seg.end - seg.start;
        if (len <= 4.2) {
          out.add(seg);
        } else {
          final parts = (len / 3.2).ceil().clamp(2, 16);
          final step = len / parts;
          for (int k = 0; k < parts; k++) {
            out.add((start: seg.start + k * step, end: seg.start + (k + 1) * step));
          }
        }
      }
      if (out.isEmpty) {
        final step = math.min(3.5, math.max(1.5, dur / 6.0));
        for (double t = 0.0; t < dur - 0.4; t += step) {
          out.add((start: t, end: math.min(dur, t + step)));
        }
      }
      return out;
    });
  }
}
