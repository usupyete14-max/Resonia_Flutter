import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class ResolvedSharedLink {
  final String title;
  final String artist;
  final String? mediaPath;
  final String? mediaName;
  final String? coverPath;

  const ResolvedSharedLink({
    required this.title,
    required this.artist,
    this.mediaPath,
    this.mediaName,
    this.coverPath,
  });
}

class SharedLinkResolver {
  static String? extractUrl(String rawText) {
    final m = RegExp(r'https?://[^\s<>"\]\)]+', caseSensitive: false).firstMatch(rawText);
    return m?.group(0);
  }

  static bool isTikTokUrl(String url) {
    final low = url.toLowerCase();
    return low.contains('tiktok.com');
  }

  static Future<ResolvedSharedLink> resolveSharedText(String rawText, {String? subject}) async {
    final url = extractUrl(rawText);
    String title = (subject ?? '').trim();
    String artist = '';
    if (title.isEmpty) {
      final cleaned = rawText.replaceAll(RegExp(r'https?://[^\s]+'), '').trim();
      title = cleaned.isNotEmpty ? cleaned.split('\n').first.trim() : '';
    }
    if (url == null) {
      return ResolvedSharedLink(
        title: title.isEmpty ? 'Proyek Bagikan' : title,
        artist: artist,
      );
    }

    final tmpDir = await getTemporaryDirectory();
    final ts = DateTime.now().microsecondsSinceEpoch;
    String? mediaUrl;
    String mediaExt = 'mp4';
    String? coverUrl;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      String canonical = url;
      if (isTikTokUrl(url)) {
        try {
          final finalUri = await _resolveRedirect(client, Uri.parse(url));
          canonical = finalUri.toString();
        } catch (_) {}

        // 1. Try tikwm public API (no-key JSON metadata + video/audio stream)
        try {
          final apiUri = Uri.parse(
            'https://www.tikwm.com/api/?url=${Uri.encodeQueryComponent(canonical)}',
          );
          final body = await _getString(client, apiUri);
          if (body != null && body.isNotEmpty) {
            final parsed = jsonDecode(body);
            if (parsed is Map && parsed['data'] is Map) {
              final d = parsed['data'] as Map;
              final tTitle = (d['title'] as String?)?.trim();
              if (tTitle != null && tTitle.isNotEmpty) title = tTitle;
              if (d['author'] is Map) {
                final auth = ((d['author'] as Map)['nickname'] as String?)?.trim() ??
                    ((d['author'] as Map)['unique_id'] as String?)?.trim();
                if (auth != null && auth.isNotEmpty) artist = auth;
              }
              coverUrl = (d['cover'] as String?) ?? (d['origin_cover'] as String?);
              final play = (d['play'] as String?)?.trim();
              final music = (d['music'] as String?)?.trim();
              if (play != null && play.startsWith('http')) {
                mediaUrl = play;
                mediaExt = 'mp4';
              } else if (music != null && music.startsWith('http')) {
                mediaUrl = music;
                mediaExt = 'mp3';
              }
            }
          }
        } catch (_) {}

        // 2. Fallback: official TikTok oEmbed for title/author/thumbnail
        if ((title.isEmpty || coverUrl == null)) {
          try {
            final oeUri = Uri.parse(
              'https://www.tiktok.com/oembed?url=${Uri.encodeQueryComponent(canonical)}',
            );
            final body = await _getString(client, oeUri);
            if (body != null && body.isNotEmpty) {
              final oe = jsonDecode(body);
              if (oe is Map) {
                final oeTitle = (oe['title'] as String?)?.trim();
                final oeAuthor = (oe['author_name'] as String?)?.trim();
                final oeThumb = (oe['thumbnail_url'] as String?)?.trim();
                if (title.isEmpty && oeTitle != null && oeTitle.isNotEmpty) title = oeTitle;
                if (artist.isEmpty && oeAuthor != null && oeAuthor.isNotEmpty) artist = oeAuthor;
                coverUrl ??= oeThumb;
              }
            }
          } catch (_) {}
        }
      } else {
        final lowUrl = url.toLowerCase();
        if (RegExp(r'\.(mp3|wav|m4a|aac|ogg|flac)(\?|$)').hasMatch(lowUrl)) {
          mediaUrl = url;
          mediaExt = 'mp3';
        } else if (RegExp(r'\.(mp4|mov|mkv|webm)(\?|$)').hasMatch(lowUrl)) {
          mediaUrl = url;
          mediaExt = 'mp4';
        }
      }

      String? downloadedMediaPath;
      if (mediaUrl != null && mediaUrl.startsWith('http')) {
        final dst = '${tmpDir.path}/shared_media_$ts.$mediaExt';
        final ok = await _downloadFile(client, Uri.parse(mediaUrl), dst);
        if (ok) downloadedMediaPath = dst;
      }

      String? downloadedCoverPath;
      if (coverUrl != null && coverUrl.startsWith('http')) {
        final dst = '${tmpDir.path}/shared_cov_$ts.jpg';
        final ok = await _downloadFile(client, Uri.parse(coverUrl), dst);
        if (ok) downloadedCoverPath = dst;
      }

      if (title.length > 52) {
        title = title.substring(0, 52).trim();
      }
      if (title.isEmpty) {
        title = isTikTokUrl(url) ? 'TikTok Audio' : 'Media Tautan';
      }

      return ResolvedSharedLink(
        title: title,
        artist: artist.isEmpty ? 'Resonia' : artist,
        mediaPath: downloadedMediaPath,
        mediaName: downloadedMediaPath != null ? '$title.$mediaExt' : null,
        coverPath: downloadedCoverPath,
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<Uri> _resolveRedirect(HttpClient client, Uri uri) async {
    var cur = uri;
    for (int i = 0; i < 5; i++) {
      final req = await client.getUrl(cur);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 13) Resonia/1.3');
      final res = await req.close().timeout(const Duration(seconds: 8));
      await res.drain<void>();
      final loc = res.headers.value(HttpHeaders.locationHeader);
      if (res.isRedirect && loc != null && loc.isNotEmpty) {
        cur = cur.resolve(loc);
      } else {
        break;
      }
    }
    return cur;
  }

  static Future<String?> _getString(HttpClient client, Uri uri) async {
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 13) Resonia/1.3');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await res.drain<void>();
      return null;
    }
    return await res.transform(utf8.decoder).join();
  }

  static Future<bool> _downloadFile(HttpClient client, Uri uri, String dstPath) async {
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 13) Resonia/1.3');
    final res = await req.close().timeout(const Duration(seconds: 25));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await res.drain<void>();
      return false;
    }
    final f = File(dstPath);
    final sink = f.openWrite();
    try {
      await res.forEach(sink.add);
      await sink.flush();
      await sink.close();
      return await f.exists() && await f.length() > 1024;
    } catch (_) {
      await sink.close();
      if (await f.exists()) await f.delete();
      return false;
    }
  }
}
