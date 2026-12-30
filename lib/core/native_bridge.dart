import 'package:flutter/services.dart';
import 'models.dart';

class NativeBridge {
  static const _ch = MethodChannel('com.resonia.studio/native');

  static Future<bool> requestStoragePermission() async {
    try {
      final res = await _ch.invokeMapMethod<String, dynamic>('requestStoragePermission');
      return res?['granted'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<NativeMediaItem>?> listMedia(String kind) async {
    try {
      final res = await _ch.invokeListMethod<dynamic>('listMedia', {'kind': kind});
      if (res == null) return null;
      return res.map((e) => NativeMediaItem.fromMap(e as Map)).toList();
    } catch (_) {
      return null;
    }
  }

  static final Map<String, Uint8List> _thumbCache = {};

  static Future<Uint8List?> getMediaThumbnail(String uri, {int size = 240}) async {
    final cached = _thumbCache[uri];
    if (cached != null) return cached;
    try {
      final bytes = await _ch.invokeMethod<Uint8List>('getMediaThumbnail', {'uri': uri, 'size': size});
      if (bytes != null && bytes.isNotEmpty) {
        if (_thumbCache.length >= 80) {
          _thumbCache.remove(_thumbCache.keys.first);
        }
        _thumbCache[uri] = bytes;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> removeImageBg(String path) async {
    try {
      return await _ch.invokeMethod<String>('removeImageBg', {'path': path});
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> prepareLivePhoto(String path) async {
    try {
      return await _ch.invokeMapMethod<String, dynamic>('prepareLivePhoto', {'path': path});
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> stageMedia(String uri) async {
    try {
      final res = await _ch.invokeMapMethod<String, dynamic>('stageMedia', {'uri': uri});
      return res;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> decodeToWav(String path) async {
    final res = await _ch.invokeMapMethod<String, dynamic>('decodeToWav', {'path': path});
    if (res == null) throw Exception('Gagal mendekode audio');
    return res;
  }

  static Future<String?> extractVideoCover(String path) async {
    try {
      return await _ch.invokeMethod<String>('extractVideoCover', {'path': path});
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> getVideoMetadata(String path) async {
    try {
      return await _ch.invokeMapMethod<String, dynamic>('getVideoMetadata', {'path': path});
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> pickExportFolder() async {
    return await _ch.invokeMapMethod<String, dynamic>('pickExportFolder');
  }

  static Future<Map<String, dynamic>?> pickSystemFile({
    required String kind,
    bool allowVideo = false,
  }) async {
    return await _ch.invokeMapMethod<String, dynamic>('pickSystemFile', {
      'kind': kind,
      'allowVideo': allowVideo,
    });
  }

  static Future<Map<String, dynamic>> getExportFolderState() async {
    final res = await _ch.invokeMapMethod<String, dynamic>('getExportFolderState');
    return res ?? {'picked': false, 'valid': false};
  }

  static Future<Map<String, dynamic>> saveFile({
    required String srcPath,
    required String filename,
    required String mime,
    required String targetDir,
  }) async {
    final res = await _ch.invokeMapMethod<String, dynamic>('saveFile', {
      'srcPath': srcPath,
      'filename': filename,
      'mime': mime,
      'targetDir': targetDir,
    });
    return res ?? {'saved': false};
  }

  static Future<void> shareFile({
    required String path,
    required String mime,
    String title = 'Bagikan',
    String? fallbackUri,
  }) async {
    await _ch.invokeMethod('shareFile', {
      'path': path,
      'mime': mime,
      'title': title,
      if (fallbackUri != null && fallbackUri.isNotEmpty) 'fallbackUri': fallbackUri,
    });
  }

  static Future<bool> shareToTikTok({
    required String path,
    String title = 'Bagikan ke TikTok',
    String? fallbackUri,
  }) async {
    final res = await _ch.invokeMethod<bool>('shareToTikTok', {
      'path': path,
      'title': title,
      if (fallbackUri != null && fallbackUri.isNotEmpty) 'fallbackUri': fallbackUri,
    });
    return res == true;
  }

  static Future<int> getCacheSize() async {
    try {
      return (await _ch.invokeMethod<int>('getCacheSize')) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<int> clearCache({List<String> keep = const []}) async {
    try {
      return (await _ch.invokeMethod<int>('clearCache', {'keep': keep})) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> setSystemBars(bool dark) async {
    try {
      await _ch.invokeMethod('setSystemBars', {'dark': dark});
    } catch (_) {}
  }

  static Future<void> setKeepScreenOn(bool on) async {
    try {
      await _ch.invokeMethod('setKeepScreenOn', {'on': on});
    } catch (_) {}
  }

  static Future<bool> setAppIcon(int index) async {
    try {
      final res = await _ch.invokeMethod<bool>('setAppIcon', {'index': index.clamp(0, 8)});
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> getPerfStats() async {
    try {
      return await _ch.invokeMapMethod<String, dynamic>('getPerfStats');
    } catch (_) {
      return null;
    }
  }

  static void setSharedMediaListener(void Function(Map<String, dynamic> info) onShared) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onSharedMedia' && call.arguments is Map) {
        onShared(Map<String, dynamic>.from(call.arguments as Map));
      }
      return null;
    });
  }

  static Future<Map<String, dynamic>?> consumeSharedMedia() async {
    try {
      return await _ch.invokeMapMethod<String, dynamic>('consumeSharedMedia');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> openUrl(String url) async {
    try {
      final res = await _ch.invokeMethod<bool>('openUrl', {'url': url});
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> expBgVideoOpen(String path, int width, int height) async {
    await _ch.invokeMethod('expBgVideoOpen', {
      'path': path,
      'width': width,
      'height': height,
    });
  }

  static Future<Uint8List?> expBgVideoFrameAt(double timeSec) async {
    return await _ch.invokeMethod<Uint8List>('expBgVideoFrameAt', {'time': timeSec});
  }

  static Future<void> expBgVideoClose() async {
    try {
      await _ch.invokeMethod('expBgVideoClose');
    } catch (_) {}
  }

  static Future<void> expCovVideoOpen(String path, int width, int height) async {
    await _ch.invokeMethod('expCovVideoOpen', {
      'path': path,
      'width': width,
      'height': height,
    });
  }

  static Future<Uint8List?> expCovVideoFrameAt(double timeSec) async {
    return await _ch.invokeMethod<Uint8List>('expCovVideoFrameAt', {'time': timeSec});
  }

  static Future<void> expCovVideoClose() async {
    try {
      await _ch.invokeMethod('expCovVideoClose');
    } catch (_) {}
  }

  static Future<void> bgVideoOpen(String path, int width, int height) async {
    await _ch.invokeMethod('bgVideoOpen', {
      'path': path,
      'width': width,
      'height': height,
    });
  }

  static Future<Uint8List?> bgVideoFrameAt(double timeSec) async {
    return await _ch.invokeMethod<Uint8List>('bgVideoFrameAt', {'time': timeSec});
  }

  static Future<void> bgVideoClose() async {
    try {
      await _ch.invokeMethod('bgVideoClose');
    } catch (_) {}
  }

  static Future<void> covVideoOpen(String path, int width, int height) async {
    await _ch.invokeMethod('covVideoOpen', {
      'path': path,
      'width': width,
      'height': height,
    });
  }

  static Future<Uint8List?> covVideoFrameAt(double timeSec) async {
    return await _ch.invokeMethod<Uint8List>('covVideoFrameAt', {'time': timeSec});
  }

  static Future<void> covVideoClose() async {
    try {
      await _ch.invokeMethod('covVideoClose');
    } catch (_) {}
  }

  static Future<bool> requestNotificationPermission() async {
    try {
      return (await _ch.invokeMethod<bool>('requestNotificationPermission')) ?? true;
    } catch (_) {
      return false;
    }
  }

  static Future<String> exportBegin({
    required int width,
    required int height,
    required int fps,
    required int bitrate,
    required int sampleRate,
    required int channels,
    String? pcmPath,
    String? outPath,
    bool backgroundExport = true,
    String title = 'Mengekspor video',
  }) async {
    final res = await _ch.invokeMethod<String>('exportBegin', {
      'width': width,
      'height': height,
      'fps': fps,
      'bitrate': bitrate,
      'sampleRate': sampleRate,
      'channels': channels,
      'pcmPath': pcmPath,
      'outPath': outPath,
      'backgroundExport': backgroundExport,
      'title': title,
    });
    return res ?? '';
  }

  static Future<void> exportUpdateNotification({
    required int percent,
    required String title,
    required String detail,
  }) async {
    try {
      await _ch.invokeMethod('exportUpdateNotification', {
        'percent': percent,
        'title': title,
        'detail': detail,
      });
    } catch (_) {}
  }

  static Future<void> exportFrame(int index, Uint8List rgba) async {
    await _ch.invokeMethod('exportFrame', {'index': index, 'rgba': rgba});
  }

  static Future<int> exportFinish() async {
    return (await _ch.invokeMethod<int>('exportFinish')) ?? 0;
  }

  static Future<void> exportCancel() async {
    try {
      await _ch.invokeMethod('exportCancel');
    } catch (_) {}
  }
}
