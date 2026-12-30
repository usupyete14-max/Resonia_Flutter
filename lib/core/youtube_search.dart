import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class YouTubeTrackResult {
  final String videoId;
  final String title;
  final String artist;
  final String durationText;
  final String thumbUrl;

  const YouTubeTrackResult({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.durationText,
    required this.thumbUrl,
  });
}

class YouTubeSearchService {
  static Future<List<YouTubeTrackResult>> searchSongs(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https('www.youtube.com', '/results', {
        'search_query': q,
        'sp': 'EgIQAQ==',
      });
      final req = await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
      );
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7');
      final res = await req.close();
      final html = await res.transform(utf8.decoder).join();

      final list = _extractFromYtInitialData(html);
      if (list.isNotEmpty) return list;
      return await _fallbackItunesSearch(client, q);
    } catch (_) {
      return await _fallbackItunesSearch(client, q);
    } finally {
      client.close(force: true);
    }
  }

  static List<YouTubeTrackResult> _extractFromYtInitialData(String html) {
    final markers = ['var ytInitialData = ', 'window["ytInitialData"] = '];
    for (final m in markers) {
      final idx = html.indexOf(m);
      if (idx < 0) continue;
      final start = html.indexOf('{', idx + m.length);
      if (start < 0) continue;
      int depth = 0;
      bool inStr = false;
      bool esc = false;
      int end = -1;
      for (int i = start; i < html.length; i++) {
        final c = html.codeUnitAt(i);
        if (inStr) {
          if (esc) {
            esc = false;
          } else if (c == 92) {
            esc = true;
          } else if (c == 34) {
            inStr = false;
          }
        } else {
          if (c == 34) {
            inStr = true;
          } else if (c == 123) {
            depth++;
          } else if (c == 125) {
            depth--;
            if (depth == 0) {
              end = i + 1;
              break;
            }
          }
        }
      }
      if (end <= start) continue;
      try {
        final root = jsonDecode(html.substring(start, end)) as Map<String, dynamic>;
        final results = <YouTubeTrackResult>[];
        _collectVideoRenderers(root, results);
        if (results.isNotEmpty) return results.take(15).toList();
      } catch (_) {}
    }
    return const [];
  }

  static void _collectVideoRenderers(dynamic node, List<YouTubeTrackResult> out) {
    if (out.length >= 15 || node == null) return;
    if (node is Map) {
      final vr = node['videoRenderer'];
      if (vr is Map) {
        final vid = (vr['videoId'] as String?) ?? '';
        final runs = ((vr['title'] as Map?)?['runs'] as List?) ?? const [];
        final title = runs.map((e) => (e is Map ? e['text'] : '') ?? '').join().trim();
        final ownerRuns = ((vr['ownerText'] as Map?)?['runs'] as List?) ?? const [];
        final artist = ownerRuns.map((e) => (e is Map ? e['text'] : '') ?? '').join().trim();
        final dur = ((vr['lengthText'] as Map?)?['simpleText'] as String?) ?? '';
        if (vid.isNotEmpty && title.isNotEmpty) {
          out.add(YouTubeTrackResult(
            videoId: vid,
            title: title,
            artist: artist.isEmpty ? 'YouTube Music' : artist,
            durationText: dur,
            thumbUrl: 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
          ));
        }
      }
      for (final v in node.values) {
        _collectVideoRenderers(v, out);
      }
    } else if (node is List) {
      for (final v in node) {
        _collectVideoRenderers(v, out);
      }
    }
  }

  static Future<List<YouTubeTrackResult>> _fallbackItunesSearch(HttpClient client, String q) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': q,
        'entity': 'song',
        'limit': '12',
      });
      final req = await client.getUrl(uri);
      final res = await req.close();
      final raw = await res.transform(utf8.decoder).join();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final list = (map['results'] as List?) ?? const [];
      return list.whereType<Map>().map((item) {
        final track = (item['trackName'] as String?) ?? '';
        final artist = (item['artistName'] as String?) ?? 'Artis';
        final art = ((item['artworkUrl100'] as String?) ?? '').replaceAll('100x100bb', '600x600bb');
        final ms = (item['trackTimeMillis'] as num?)?.toInt() ?? 0;
        final sec = ms ~/ 1000;
        final durTxt = sec > 0 ? '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}' : '';
        return YouTubeTrackResult(
          videoId: '${item['trackId'] ?? track.hashCode}',
          title: track,
          artist: artist,
          durationText: durTxt,
          thumbUrl: art,
        );
      }).where((e) => e.title.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<Uint8List?> downloadThumbnail(String url) async {
    if (url.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
