import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'audio_dsp.dart';
import 'models.dart';

class LyricsService {
  static List<LyricLine> parseLrc(String raw, double totalDuration) {
    final re = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\](.*)');
    final parsed = <({double t, String text})>[];
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final m = re.firstMatch(line.trim());
      if (m == null) continue;
      final min = int.tryParse(m.group(1)!) ?? 0;
      final sec = double.tryParse(m.group(2)!) ?? 0.0;
      final txt = (m.group(3) ?? '').trim();
      if (txt.isEmpty) continue;
      parsed.add((t: min * 60.0 + sec, text: txt));
    }
    if (parsed.isEmpty) return const [];
    parsed.sort((a, b) => a.t.compareTo(b.t));

    final maxDur = totalDuration > 0 ? totalDuration : parsed.last.t + 4.0;
    final out = <LyricLine>[];
    for (int i = 0; i < parsed.length; i++) {
      final s = parsed[i].t.clamp(0.0, math.max(0.0, maxDur - 0.2)).toDouble();
      final nextT = i + 1 < parsed.length ? parsed[i + 1].t : math.min(maxDur, s + 4.2);
      final e = nextT.clamp(s + 0.35, maxDur).toDouble();
      if (s < maxDur - 0.1) {
        out.add(LyricLine(start: s, end: e, text: parsed[i].text));
      }
    }
    return out;
  }

  /// Splits an overly long transcribed phrase cleanly into ~4-7 word lines proportional to character length.
  static List<LyricLine> _splitLongPhrase(double start, double end, String text, double maxDur) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return const [];
    final words = clean.split(' ');
    if (words.length <= 7 && (end - start) <= 4.8) {
      return [
        LyricLine(
          start: start.clamp(0.0, maxDur).toDouble(),
          end: end.clamp(start + 0.25, math.max(start + 0.3, maxDur)).toDouble(),
          text: clean,
        ),
      ];
    }
    final chunks = <String>[];
    final buf = StringBuffer();
    int wc = 0;
    for (final w in words) {
      if (wc >= 6 || (buf.length + w.length > 36 && wc >= 3)) {
        chunks.add(buf.toString().trim());
        buf.clear();
        wc = 0;
      }
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(w);
      wc++;
    }
    if (buf.isNotEmpty) chunks.add(buf.toString().trim());

    final totalChars = chunks.fold<int>(0, (acc, e) => acc + math.max(1, e.length));
    final span = math.max(0.4, end - start);
    final out = <LyricLine>[];
    double cur = start;
    for (int i = 0; i < chunks.length; i++) {
      final share = math.max(1, chunks[i].length) / math.max(1, totalChars);
      final next = i == chunks.length - 1 ? end : cur + span * share;
      out.add(LyricLine(
        start: cur.clamp(0.0, maxDur).toDouble(),
        end: next.clamp(cur + 0.25, math.max(cur + 0.3, maxDur)).toDouble(),
        text: chunks[i],
      ));
      cur = next;
    }
    return out;
  }

  /// Parses Groq Whisper `verbose_json` output into synced [LyricLine] entries.
  static List<LyricLine> parseGroqVerboseJson(Map<String, dynamic> json, double totalDuration) {
    final maxDur = totalDuration > 0 ? totalDuration : 600.0;
    final rawSegs = json['segments'];
    if (rawSegs is! List || rawSegs.isEmpty) {
      final text = (json['text'] as String?)?.trim() ?? '';
      if (text.isEmpty) return const [];
      return _splitLongPhrase(0.0, math.max(2.0, totalDuration), text, maxDur);
    }
    final out = <LyricLine>[];
    for (final item in rawSegs) {
      if (item is! Map) continue;
      final txt = (item['text'] as String?)?.trim() ?? '';
      if (txt.isEmpty) continue;
      final s = ((item['start'] as num?)?.toDouble() ?? 0.0).clamp(0.0, math.max(0.0, maxDur - 0.2)).toDouble();
      final rawEnd = (item['end'] as num?)?.toDouble() ?? (s + 3.0);
      final e = rawEnd.clamp(s + 0.3, maxDur).toDouble();
      out.addAll(_splitLongPhrase(s, e, txt, maxDur));
    }
    return out;
  }

  static Future<String?> _prepareCompactMp3(String wavPath) async {
    if (!File(wavPath).existsSync()) return null;
    try {
      final tmp = await getTemporaryDirectory();
      final mp3Path = '${tmp.path}/resonia_stt_${DateTime.now().microsecondsSinceEpoch}.mp3';
      await AudioDsp.encodeWavToMp3(wavPath: wavPath, outMp3Path: mp3Path, kbps: 64);
      final f = File(mp3Path);
      if (f.existsSync() && await f.length() > 256) {
        return mp3Path;
      }
    } catch (_) {}
    return null;
  }

  static Future<({List<LyricLine> lines, String note})> transcribeWithGroq({
    required String wavPath,
    required String apiKey,
    required double duration,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      return (lines: const <LyricLine>[], note: 'API key Groq belum diisi.');
    }
    final mp3Path = await _prepareCompactMp3(wavPath);
    if (mp3Path == null) {
      return (lines: const <LyricLine>[], note: 'Gagal menyiapkan audio MP3 untuk transkripsi AI.');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final bytes = await File(mp3Path).readAsBytes();
      if (bytes.length > 24 * 1024 * 1024) {
        return (
          lines: const <LyricLine>[],
          note: 'Audio melebihi batas 24 MB untuk AI online. Potong lagu terlebih dahulu.',
        );
      }

      final boundary = '----ResoniaBoundary${DateTime.now().microsecondsSinceEpoch}';
      final req = await client.postUrl(Uri.https('api.groq.com', '/openai/v1/audio/transcriptions'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      req.headers.set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');

      final builder = BytesBuilder(copy: false);
      void addField(String name, String value) {
        builder.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="$name"\r\n\r\n$value\r\n'));
      }

      addField('model', 'whisper-large-v3-turbo');
      addField('response_format', 'verbose_json');
      addField('timestamp_granularities[]', 'segment');
      builder.add(utf8.encode(
        '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="audio.mp3"\r\nContent-Type: audio/mpeg\r\n\r\n',
      ));
      builder.add(bytes);
      builder.add(utf8.encode('\r\n--$boundary--\r\n'));

      final payload = builder.takeBytes();
      req.contentLength = payload.length;
      req.add(payload);

      final res = await req.close().timeout(const Duration(seconds: 90));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          final parsed = parseGroqVerboseJson(Map<String, dynamic>.from(decoded), duration);
          if (parsed.isNotEmpty) {
            return (
              lines: parsed,
              note: 'Lirik berhasil ditranskripsi langsung dari audio lewat Groq Whisper AI (${parsed.length} baris).',
            );
          }
          return (
            lines: const <LyricLine>[],
            note: 'Groq Whisper tidak mendeteksi ucapan/vokal yang jelas pada audio ini.',
          );
        }
      }
      String errMsg = 'HTTP ${res.statusCode}';
      try {
        final j = jsonDecode(body);
        if (j is Map && j['error'] is Map && j['error']['message'] is String) {
          errMsg = '${res.statusCode}: ${j['error']['message']}';
        }
      } catch (_) {}
      return (lines: const <LyricLine>[], note: 'Groq Whisper gagal ($errMsg).');
    } catch (e) {
      return (lines: const <LyricLine>[], note: 'Koneksi Groq AI gagal: $e');
    } finally {
      client.close(force: true);
      try {
        final f = File(mp3Path);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  }

  static Future<({List<LyricLine> lines, String note})> transcribeWithGemini({
    required String wavPath,
    required String apiKey,
    required double duration,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      return (lines: const <LyricLine>[], note: 'API key Google Gemini belum diisi.');
    }
    final mp3Path = await _prepareCompactMp3(wavPath);
    if (mp3Path == null) {
      return (lines: const <LyricLine>[], note: 'Gagal menyiapkan audio MP3 untuk Gemini AI.');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final bytes = await File(mp3Path).readAsBytes();
      if (bytes.length > 16 * 1024 * 1024) {
        return (
          lines: const <LyricLine>[],
          note: 'Audio terlalu panjang (>16 MB) untuk kirim langsung ke Gemini. Potong lagu dulu atau gunakan Groq Whisper.',
        );
      }
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/gemini-2.5-flash:generateContent',
        {'key': key},
      );
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');

      const prompt =
          'Listen closely to the vocals/singing/speech in this audio and transcribe EVERY sung/spoken line in its original language as valid LRC lyrics with exact [MM:SS.xx] timestamps matching when each line starts. '
          'Keep each line short (max 6-7 words per line). Do not include commentary, markdown code fences, or [ti:]/[ar:] headers. '
          'Output ONLY [MM:SS.xx] lyric lines.';

      final payload = jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': 'audio/mp3',
                  'data': base64Encode(bytes),
                },
              },
            ],
          },
        ],
        'generationConfig': {
          'temperature': 0.1,
        },
      });
      final payloadBytes = utf8.encode(payload);
      req.contentLength = payloadBytes.length;
      req.add(payloadBytes);

      final res = await req.close().timeout(const Duration(seconds: 90));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          final cands = decoded['candidates'];
          if (cands is List && cands.isNotEmpty) {
            final parts = (cands.first['content']?['parts'] as List?) ?? const [];
            final text = parts.map((p) => (p['text'] as String?) ?? '').join('\n').trim();
            final lines = parseLrc(text, duration);
            if (lines.isNotEmpty) {
              return (
                lines: lines,
                note: 'Lirik berhasil didengarkan & dibuat lewat Google Gemini AI (${lines.length} baris).',
              );
            }
          }
          return (
            lines: const <LyricLine>[],
            note: 'Gemini tidak mengembalikan baris LRC yang valid dari audio ini.',
          );
        }
      }
      String errMsg = 'HTTP ${res.statusCode}';
      try {
        final j = jsonDecode(body);
        if (j is Map && j['error'] is Map && j['error']['message'] is String) {
          errMsg = '${res.statusCode}: ${j['error']['message']}';
        }
      } catch (_) {}
      return (lines: const <LyricLine>[], note: 'Gemini AI gagal ($errMsg).');
    } catch (e) {
      return (lines: const <LyricLine>[], note: 'Koneksi Gemini AI gagal: $e');
    } finally {
      client.close(force: true);
      try {
        final f = File(mp3Path);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  }

  static List<LyricLine> alignPlainLyricsToSegments(
    String plainText,
    List<({double start, double end})> segments,
    double totalDuration,
  ) {
    final rawLines = plainText
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (rawLines.isEmpty) return const [];

    // Check if user actually pasted LRC timestamps
    if (rawLines.any((l) => RegExp(r'\[\d+:\d+').hasMatch(l))) {
      final lrcParsed = parseLrc(plainText, totalDuration);
      if (lrcParsed.isNotEmpty) return lrcParsed;
    }

    final dur = totalDuration > 0 ? totalDuration : rawLines.length * 3.0;
    final out = <LyricLine>[];
    if (segments.length >= rawLines.length) {
      for (int i = 0; i < rawLines.length; i++) {
        final segIdx = (i * segments.length / rawLines.length).floor().clamp(0, segments.length - 1);
        final seg = segments[segIdx];
        out.add(LyricLine(start: seg.start, end: seg.end, text: rawLines[i]));
      }
      return out;
    }

    final step = dur / rawLines.length;
    for (int i = 0; i < rawLines.length; i++) {
      final s = (i * step).clamp(0.0, dur);
      final e = ((i + 1) * step).clamp(s + 0.3, dur);
      out.add(LyricLine(start: s, end: e, text: rawLines[i]));
    }
    return out;
  }

  static Future<({List<LyricLine> lines, String note, bool syncedFromDatabase, bool needsApiKey})> autoGenerateFromAudio({
    required String wavPath,
    required String title,
    required String artist,
    required double duration,
    String aiProvider = 'groq', // 'groq' | 'gemini' | 'lrclib'
    String groqApiKey = '',
    String geminiApiKey = '',
  }) async {
    String? aiErrorNote;

    // 1. Direct audio listening via free-tier AI Speech-to-Text when an API key is configured
    if (aiProvider != 'lrclib') {
      final tryGroqFirst = (aiProvider == 'groq' && groqApiKey.trim().isNotEmpty) ||
          (aiProvider != 'gemini' && groqApiKey.trim().isNotEmpty);
      final tryGeminiFirst = aiProvider == 'gemini' && geminiApiKey.trim().isNotEmpty;

      if (tryGroqFirst) {
        final r = await transcribeWithGroq(wavPath: wavPath, apiKey: groqApiKey, duration: duration);
        if (r.lines.isNotEmpty) {
          return (lines: r.lines, note: r.note, syncedFromDatabase: true, needsApiKey: false);
        }
        aiErrorNote = r.note;
        if (geminiApiKey.trim().isNotEmpty) {
          final g = await transcribeWithGemini(wavPath: wavPath, apiKey: geminiApiKey, duration: duration);
          if (g.lines.isNotEmpty) {
            return (lines: g.lines, note: g.note, syncedFromDatabase: true, needsApiKey: false);
          }
        }
      } else if (tryGeminiFirst || geminiApiKey.trim().isNotEmpty) {
        final r = await transcribeWithGemini(wavPath: wavPath, apiKey: geminiApiKey, duration: duration);
        if (r.lines.isNotEmpty) {
          return (lines: r.lines, note: r.note, syncedFromDatabase: true, needsApiKey: false);
        }
        aiErrorNote = r.note;
        if (groqApiKey.trim().isNotEmpty) {
          final g = await transcribeWithGroq(wavPath: wavPath, apiKey: groqApiKey, duration: duration);
          if (g.lines.isNotEmpty) {
            return (lines: g.lines, note: g.note, syncedFromDatabase: true, needsApiKey: false);
          }
        }
      }
    }

    final segments = File(wavPath).existsSync()
        ? await AudioDsp.detectVocalSegments(wavPath)
        : <({double start, double end})>[];

    // 2. Fallback: Free LRCLIB public synced-lyrics lookup by song title/artist
    final qTitle = title.replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '').trim();
    final qArtist = artist == 'Resonia' ? '' : artist.trim();
    if (qTitle.isNotEmpty && qTitle.toLowerCase() != 'judul lagu') {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      try {
        final uri = Uri.https('lrclib.net', '/api/search', {
          'q': qArtist.isEmpty ? qTitle : '$qTitle $qArtist',
        });
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, 'ResoniaStudio/2.7');
        final res = await req.close();
        if (res.statusCode == 200) {
          final body = await res.transform(utf8.decoder).join();
          final decoded = jsonDecode(body);
          if (decoded is List && decoded.isNotEmpty) {
            for (final item in decoded.whereType<Map>()) {
              final synced = item['syncedLyrics'] as String?;
              if (synced != null && synced.trim().isNotEmpty) {
                final lines = parseLrc(synced, duration);
                if (lines.isNotEmpty) {
                  return (
                    lines: lines,
                    note: 'Lirik sinkron ditemukan di database LRCLIB (${lines.length} baris).',
                    syncedFromDatabase: true,
                    needsApiKey: false,
                  );
                }
              }
            }
            for (final item in decoded.whereType<Map>()) {
              final plain = item['plainLyrics'] as String?;
              if (plain != null && plain.trim().isNotEmpty) {
                final lines = alignPlainLyricsToSegments(plain, segments, duration);
                if (lines.isNotEmpty) {
                  return (
                    lines: lines,
                    note: 'Lirik ditemukan & disinkronkan ke energi vokal audio (${lines.length} baris).',
                    syncedFromDatabase: true,
                    needsApiKey: false,
                  );
                }
              }
            }
          }
        }
      } catch (_) {
        // Offline or unreachable -> proceed cleanly to local audio segmentation
      } finally {
        client.close(force: true);
      }
    }

    // 3. Offline fallback: vocal-energy timing segments directly from the local WAV audio
    final fallbackSegs = segments.isNotEmpty
        ? segments
        : <({double start, double end})>[
            for (double t = 0.0; t < math.max(3.0, duration) - 0.5; t += 3.0)
              (start: t, end: math.min(math.max(3.0, duration), t + 3.0))
          ];
    final out = <LyricLine>[];
    for (int i = 0; i < fallbackSegs.length; i++) {
      final seg = fallbackSegs[i];
      out.add(LyricLine(
        start: seg.start,
        end: seg.end,
        text: 'Baris lirik ${i + 1}',
      ));
    }
    final hasAnyKey = groqApiKey.trim().isNotEmpty || geminiApiKey.trim().isNotEmpty;
    return (
      lines: out,
      note: aiErrorNote != null
          ? '$aiErrorNote Segmen waktu vokal disiapkan (${out.length} baris).'
          : hasAnyKey
              ? 'Segmen waktu dibuat dari audio (${out.length} baris). Silakan edit teks jika diperlukan.'
              : 'Segmen waktu dibuat (${out.length} baris). Isi API key gratis (Groq/Gemini) di menu Atur API AI agar Resonia mendengarkan langsung suara lagunya!',
      syncedFromDatabase: false,
      needsApiKey: !hasAnyKey && aiProvider != 'lrclib',
    );
  }
}
