import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:path_provider/path_provider.dart';
import '../ui/painters/poster_painter.dart';
import 'app_state.dart';
import 'audio_dsp.dart';
import 'models.dart';
import 'native_bridge.dart';
import 'project_store.dart';
import 'theme.dart';
import 'video_exporter.dart';

class PosterExporter {
  static Future<ExportResultData?> exportPosterVideo({
    required AppState state,
    required PosterItem poster,
    required int qualityK,
    required int fps,
    required double durationSec,
    required bool isLivePhoto,
    required ExportController controller,
    required void Function(double progress) onProgress,
    ui.Image? mainCover,
    ui.Image? bgPhoto,
    ui.Image? subjectPhoto,
    Map<int, ui.Image> cardImages = const {},
  }) async {
    final allowBg = state.settings.backgroundExport;
    if (allowBg) {
      await NativeBridge.requestNotificationPermission();
    }
    if (state.settings.keepScreenOnExport) {
      await NativeBridge.setKeepScreenOn(true);
    }

    final rMeta = posterRatioFor(poster.ratio);
    final baseW = qualityK == 480 ? 480 : (qualityK == 1080 ? 1080 : 720);
    final int w;
    final int h;
    if (rMeta.id == '16:9') {
      w = (baseW * 16 / 9).round() & ~1;
      h = baseW & ~1;
    } else if (rMeta.id == '1:1') {
      w = baseW & ~1;
      h = baseW & ~1;
    } else if (rMeta.id == '4:5') {
      w = baseW & ~1;
      h = (baseW * 5 / 4).round() & ~1;
    } else {
      w = baseW & ~1;
      h = (baseW * 16 / 9).round() & ~1;
    }

    final track = isLivePhoto ? null : poster.activeTrack;
    final dur = (track != null && durationSec <= 0) ? track.duration : math.max(2.0, durationSec);
    final tmpDir = await getTemporaryDirectory();
    final pcmPath = '${tmpDir.path}/resonia_poster_pcm_${DateTime.now().microsecondsSinceEpoch}.pcm';
    final outPath = '${tmpDir.path}/resonia_poster_vid_${DateTime.now().microsecondsSinceEpoch}.mp4';
    bool hasPcm = false;
    bool exportStarted = false;
    Uint8List? firstFrameThumb;

    try {
      onProgress(0.02);
      if (track != null && File(track.wavPath).existsSync()) {
        await AudioDsp.writeRawPcmFromWav(track.wavPath, pcmPath);
        hasPcm = File(pcmPath).existsSync();
      }
      if (controller.cancelled) return null;

      await NativeBridge.exportBegin(
        width: w,
        height: h,
        fps: fps,
        bitrate: exportBitrate(w, h, fps),
        sampleRate: track?.sampleRate ?? 44100,
        channels: (track?.channels ?? 2).clamp(1, 2),
        pcmPath: hasPcm ? pcmPath : null,
        outPath: outPath,
        backgroundExport: allowBg,
        title: 'Mengekspor ${poster.name}',
      );
      exportStarted = true;

      final totalFrames = math.max(1, (dur * fps).ceil());
      final fk = w / rMeta.logicalW;
      int lastNotifPct = -1;

      for (int i = 0; i < totalFrames; i++) {
        if (controller.cancelled) {
          await NativeBridge.exportCancel();
          return null;
        }
        final t = math.min(dur, i / fps);
        final rec = ui.PictureRecorder();
        final canvas = ui.Canvas(rec, ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
        canvas.scale(fk, fk);
        paintPosterOnLogicalCanvas(
          canvas: canvas,
          w: rMeta.logicalW,
          h: rMeta.logicalH,
          poster: poster,
          mainCover: mainCover,
          bgPhoto: bgPhoto,
          subjectPhoto: subjectPhoto,
          cardImages: cardImages,
          playing: true,
          animTime: t,
          lowPerfMode: false,
        );
        final pic = rec.endRecording();
        final img = await pic.toImage(w, h);
        final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        pic.dispose();
        img.dispose();

        if (bd == null) throw Exception('Gagal merender frame $i');
        final rgba = bd.buffer.asUint8List();
        if (i == 0) firstFrameThumb = Uint8List.fromList(rgba);

        await NativeBridge.exportFrame(i, rgba);
        final pNow = 0.04 + 0.90 * ((i + 1) / totalFrames);
        onProgress(pNow);
        if (allowBg) {
          final pct = (pNow * 100).round().clamp(0, 99);
          if (pct - lastNotifPct >= 2) {
            lastNotifPct = pct;
            NativeBridge.exportUpdateNotification(
              percent: pct,
              title: 'Mengekspor ${poster.name}',
              detail: 'Frame ${i + 1}/$totalFrames · poster berjalan di latar belakang',
            );
          }
        }
        if (i % 2 == 0) await Future<void>.delayed(Duration.zero);
      }

      if (controller.cancelled) {
        await NativeBridge.exportCancel();
        return null;
      }

      onProgress(0.96);
      final fileSize = await NativeBridge.exportFinish();
      exportStarted = false;
      onProgress(1.0);

      final cleanBase = poster.name.replaceAll(RegExp(r'[^\p{L}\p{N} ._()-]', unicode: true), '').trim();
      final tag = isLivePhoto ? 'Live' : '${qualityK}p';
      final outName = '${cleanBase.isEmpty ? 'poster_resonia' : cleanBase} $tag ${fps}fps.mp4';

      return ExportResultData(
        name: outName,
        mp4Path: outPath,
        size: fileSize,
        previewThumbRgba: firstFrameThumb,
        thumbW: w,
        thumbH: h,
        landscape: rMeta.id == '16:9',
      );
    } catch (e) {
      if (exportStarted) await NativeBridge.exportCancel();
      await AppStore.tryDeleteFile(outPath);
      if (controller.cancelled) return null;
      rethrow;
    } finally {
      await AppStore.tryDeleteFile(pcmPath);
      if (state.settings.keepScreenOnExport) {
        await NativeBridge.setKeepScreenOn(false);
      }
    }
  }
}
