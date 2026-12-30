import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../ui/painters/template_painter.dart';
import 'app_state.dart';
import 'audio_dsp.dart';
import 'models.dart';
import 'native_bridge.dart';
import 'project_store.dart';
import 'theme.dart';

class ExportResultData {
  final String name;
  final String mp4Path;
  final int size;
  final Uint8List? previewThumbRgba;
  final int thumbW;
  final int thumbH;
  final bool landscape;

  ExportResultData({
    required this.name,
    required this.mp4Path,
    required this.size,
    this.previewThumbRgba,
    this.thumbW = 0,
    this.thumbH = 0,
    this.landscape = false,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'mp4Path': mp4Path,
        'size': size,
        'thumbW': thumbW,
        'thumbH': thumbH,
        'landscape': landscape,
      };

  static ExportResultData fromJson(Map<String, dynamic> j) => ExportResultData(
        name: (j['name'] as String?) ?? 'resonia.mp4',
        mp4Path: (j['mp4Path'] as String?) ?? '',
        size: (j['size'] as num?)?.toInt() ?? 0,
        thumbW: (j['thumbW'] as num?)?.toInt() ?? 0,
        thumbH: (j['thumbH'] as num?)?.toInt() ?? 0,
        landscape: j['landscape'] == true,
      );
}

class ExportController {
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    NativeBridge.exportCancel();
  }
}

class VideoExporter {
  static Future<ExportResultData?> exportProject({
    required AppState state,
    required ProjectItem project,
    required int qualityK,
    required int fps,
    required ExportController controller,
    required void Function(double progress) onProgress,
    bool captureThumb = true,
    bool persistentOutput = false,
  }) async {
    final track = project.activeTrack;
    if (track == null) return null;

    final q = exportQualityOptions.firstWhere((e) => e.k == qualityK, orElse: () => exportQualityOptions[2]);
    final w = project.landscape ? q.h : q.w;
    final h = project.landscape ? q.w : q.h;
    final dur = track.duration;
    if (dur <= 0) throw Exception('Durasi audio tidak valid');

    final allowBg = state.settings.backgroundExport;
    if (allowBg) {
      await NativeBridge.requestNotificationPermission();
    }
    if (state.settings.keepScreenOnExport) {
      await NativeBridge.setKeepScreenOn(true);
    }

    final tmpDir = await getTemporaryDirectory();
    final outDir = persistentOutput ? await AppStore.exportsDir() : tmpDir;
    final pcmPath = '${tmpDir.path}/resonia_exp_pcm_${DateTime.now().microsecondsSinceEpoch}.pcm';
    final outPath = '${outDir.path}/resonia_result_${DateTime.now().microsecondsSinceEpoch}.mp4';

    ui.Image? coverImg;
    ui.Image? bgImg;
    ui.Image? covVidImg;
    List<({ui.Image image, int durMs})> liveAnimFrames = const [];
    int liveAnimTotalMs = 0;
    bool bgOpened = false;
    bool covVidOpened = false;
    bool exportStarted = false;
    Uint8List? firstFrameThumb;

    try {
      onProgress(0.01);

      // 1. Decode cover image (or multi-frame animated GIF/WebP when coverMode == 'live')
      if (project.coverPath != null && File(project.coverPath!).existsSync()) {
        final covBytes = await File(project.coverPath!).readAsBytes();
        final maxCoverW = project.landscape ? math.min(w, 1280) : math.min(w, 1080);
        final codec = await ui.instantiateImageCodec(covBytes, targetWidth: maxCoverW);
        if (project.coverMode == 'live' && codec.frameCount > 1) {
          final frames = <({ui.Image image, int durMs})>[];
          int total = 0;
          final lim = math.min(codec.frameCount, 120);
          for (int fi = 0; fi < lim; fi++) {
            final f = await codec.getNextFrame();
            final dMs = f.duration.inMilliseconds <= 10 ? 80 : f.duration.inMilliseconds;
            frames.add((image: f.image, durMs: dMs));
            total += dMs;
          }
          liveAnimFrames = frames;
          liveAnimTotalMs = math.max(100, total);
          if (frames.isNotEmpty) coverImg = frames.first.image;
        } else {
          final frame = await codec.getNextFrame();
          coverImg = frame.image;
        }
        codec.dispose();
      }

      // 2. Precompute deterministic audio beat envelope & 30Hz spectrum
      final beatEnv = project.beat ? await state.getOrComputeBeatEnv(track.wavPath) : null;
      final specData = await state.getOrComputeSpectrum(track.wavPath);

      // 3. Write raw 16-bit PCM file for native hardware AAC encoder
      await AudioDsp.writeRawPcmFromWav(track.wavPath, pcmPath);
      if (controller.cancelled) return null;

      // 4. Open native sequential background video decoder if bgVid is active
      final hasBgVid = project.bg == 0 && project.bgVidPath != null && File(project.bgVidPath!).existsSync();
      final bgBaseW = project.landscape ? 480 : 270;
      final bgBaseH = project.landscape ? 270 : 480;
      final bgW = project.blur >= 16 ? bgBaseW : math.min(project.landscape ? 960 : 540, w);
      final bgH = project.blur >= 16 ? bgBaseH : math.min(project.landscape ? 540 : 960, h);
      if (hasBgVid) {
        await NativeBridge.expBgVideoOpen(project.bgVidPath!, bgW, bgH);
        bgOpened = true;
      }

      final hasCovVid = (project.coverMode == 'video' || project.coverMode == 'live') &&
          project.coverVidPath != null &&
          File(project.coverVidPath!).existsSync();
      int covW = 480;
      int covH = 480;
      if (hasCovVid) {
        final meta = await NativeBridge.getVideoMetadata(project.coverVidPath!);
        final vw = (meta?['width'] as num?)?.toDouble() ?? 1.0;
        final vh = (meta?['height'] as num?)?.toDouble() ?? 1.0;
        if (vw > 0 && vh > 0) {
          if (vw >= vh) {
            covW = 540;
            covH = math.max(120, (540 * vh / vw).round() & ~1);
          } else {
            covH = 540;
            covW = math.max(120, (540 * vw / vh).round() & ~1);
          }
        }
        await NativeBridge.expCovVideoOpen(project.coverVidPath!, covW, covH);
        covVidOpened = true;
      }

      // 5. Begin native hardware H.264 + AAC MediaCodec Surface pipeline
      await NativeBridge.exportBegin(
        width: w,
        height: h,
        fps: fps,
        bitrate: exportBitrate(w, h, fps),
        sampleRate: track.sampleRate,
        channels: track.channels.clamp(1, 2),
        pcmPath: pcmPath,
        outPath: outPath,
        backgroundExport: allowBg,
        title: 'Mengekspor ${project.name}',
      );
      exportStarted = true;

      final totalFrames = math.max(1, (dur * fps).ceil());
      final fk = w / (project.landscape ? 960.0 : 540.0);
      int lastNotifPct = -1;

      List<double> specAt(double tSec) {
        if (specData == null || specData.isEmpty) return const [0, 0, 0, 0, 0, 0, 0, 0, 0];
        final frame = (tSec * 30).floor().clamp(0, (specData.length ~/ 9) - 1);
        final off = frame * 9;
        return List<double>.generate(9, (i) => specData[off + i] / 255.0);
      }

      double beatAt(double tSec) {
        if (!project.beat || beatEnv == null || beatEnv.isEmpty) return 1.0;
        final idx = (tSec.clamp(0.0, double.infinity)) * 60.0;
        final i0 = idx.floor().clamp(0, beatEnv.length - 1);
        final i1 = (i0 + 1).clamp(0, beatEnv.length - 1);
        final f = idx - idx.floor();
        final v = beatEnv[i0] * (1.0 - f) + beatEnv[i1] * f;
        return 1.0 + project.beatAmt * 0.08 * v;
      }

      double particleTime = 0.0;
      for (int i = 0; i < totalFrames; i++) {
        if (controller.cancelled) {
          await NativeBridge.exportCancel();
          return null;
        }
        final t = math.min(dur, i / fps);
        final lvNow = specAt(t);
        final bassNow = lvNow.isNotEmpty ? lvNow[0] : 0.0;
        particleTime += (1.0 / fps) * (project.particleBass ? (1.0 + bassNow * 2.4) : 1.0);

        ui.Image? frameCover = coverImg;
        if (liveAnimFrames.isNotEmpty && liveAnimTotalMs > 0) {
          int targetMs = (t * 1000).round() % liveAnimTotalMs;
          for (final f in liveAnimFrames) {
            if (targetMs < f.durMs) {
              frameCover = f.image;
              break;
            }
            targetMs -= f.durMs;
          }
        }

        if (bgOpened) {
          final bgBytes = await NativeBridge.expBgVideoFrameAt(t);
          if (bgBytes != null && bgBytes.length >= bgW * bgH * 4) {
            bgImg?.dispose();
            bgImg = await _decodeRgba(bgBytes, bgW, bgH);
          }
        }
        if (covVidOpened) {
          final cvBytes = await NativeBridge.expCovVideoFrameAt(t);
          if (cvBytes != null && cvBytes.length >= covW * covH * 4) {
            covVidImg?.dispose();
            covVidImg = await _decodeRgba(cvBytes, covW, covH);
          }
        }

        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
        canvas.scale(fk, fk);
        paintTemplateOn540x960(
          canvas: canvas,
          project: project,
          t: t,
          duration: dur,
          playing: true,
          levels: lvNow,
          beatScale: beatAt(t),
          animTime: t,
          particleTime: particleTime,
          fk: fk,
          coverImage: frameCover,
          bgVideoImage: bgImg,
          coverVideoImage: covVidImg,
          lowPerfMode: false, // Full quality on export regardless of preview perf mode
        );
        final pic = rec.endRecording();
        final img = await pic.toImage(w, h);
        final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        pic.dispose();
        img.dispose();

        if (bd == null) throw Exception('Gagal merender frame $i');
        final rgba = bd.buffer.asUint8List();
        if (i == 0 && captureThumb) {
          firstFrameThumb = Uint8List.fromList(rgba);
        }

        await NativeBridge.exportFrame(i, rgba);
        final pNow = 0.04 + 0.90 * ((i + 1) / totalFrames);
        onProgress(pNow);
        if (allowBg) {
          final pct = (pNow * 100).round().clamp(0, 99);
          if (pct - lastNotifPct >= 2) {
            lastNotifPct = pct;
            NativeBridge.exportUpdateNotification(
              percent: pct,
              title: 'Mengekspor ${project.name}',
              detail: 'Frame ${i + 1}/$totalFrames · tetap berjalan di latar belakang',
            );
          }
        }

        // Yield briefly every 2 frames so Cancel button & UI stay responsive
        if (i % 2 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      if (controller.cancelled) {
        await NativeBridge.exportCancel();
        return null;
      }

      onProgress(0.96);
      final fileSize = await NativeBridge.exportFinish();
      exportStarted = false;
      onProgress(1.0);

      final cleanBase = project.name.replaceAll(RegExp(r'[^\p{L}\p{N} ._()-]', unicode: true), '').trim();
      final outName = '${cleanBase.isEmpty ? 'resonia' : cleanBase} ${q.n} ${fps}fps.mp4';

      return ExportResultData(
        name: outName,
        mp4Path: outPath,
        size: fileSize,
        previewThumbRgba: firstFrameThumb,
        thumbW: w,
        thumbH: h,
        landscape: project.landscape,
      );
    } catch (e) {
      if (exportStarted) await NativeBridge.exportCancel();
      await AppStore.tryDeleteFile(outPath);
      if (controller.cancelled) return null;
      rethrow;
    } finally {
      if (liveAnimFrames.isNotEmpty) {
        for (final f in liveAnimFrames) {
          f.image.dispose();
        }
      } else {
        coverImg?.dispose();
      }
      bgImg?.dispose();
      covVidImg?.dispose();
      if (bgOpened) await NativeBridge.expBgVideoClose();
      if (covVidOpened) await NativeBridge.expCovVideoClose();
      await AppStore.tryDeleteFile(pcmPath);
      if (state.settings.keepScreenOnExport) {
        await NativeBridge.setKeepScreenOn(false);
      }
    }
  }

  static Future<ui.Image> _decodeRgba(Uint8List rgba, int w, int h) {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, (img) {
      c.complete(img);
    });
    return c.future;
  }
}
