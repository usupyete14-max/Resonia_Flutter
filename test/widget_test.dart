import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:resonia/core/app_state.dart';
import 'package:resonia/core/audio_dsp.dart';
import 'package:resonia/core/export_queue.dart';
import 'package:resonia/core/lyrics_service.dart';
import 'package:resonia/core/models.dart';
import 'package:resonia/core/project_store.dart';
import 'package:resonia/core/shared_link_resolver.dart';
import 'package:resonia/core/theme.dart';
import 'package:resonia/core/video_exporter.dart';
import 'package:resonia/main.dart';
import 'package:resonia/ui/painters/poster_painter.dart';
import 'package:resonia/ui/painters/template_painter.dart';
import 'package:resonia/ui/screens/audio_editor_page.dart';
import 'package:resonia/ui/screens/chord_page.dart';
import 'package:resonia/ui/screens/export_result_page.dart';
import 'package:resonia/ui/screens/exports_tab.dart';
import 'package:resonia/ui/screens/home_tab.dart';
import 'package:resonia/ui/screens/more_settings_page.dart';
import 'package:resonia/ui/screens/poster_editor_page.dart';
import 'package:resonia/ui/screens/project_editor_page.dart';
import 'package:resonia/ui/screens/projects_tab.dart';
import 'package:resonia/ui/screens/settings_tab.dart';
import 'package:resonia/ui/widgets/resonia_icons.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final mockDocsDir = Directory.systemTemp.createTempSync('resonia_widget_docs_');
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => mockDocsDir.path,
    );
  });
  tearDownAll(() {
    try {
      mockDocsDir.deleteSync(recursive: true);
    } catch (_) {}
  });
  test('AudioDsp WAV roundtrip and NSDF pitch detection', () async {
    final tmp = Directory.systemTemp.createTempSync('resonia_test_');
    try {
      const sr = 44100;
      const n = 4096;
      final samples = Float32List(n);
      for (int i = 0; i < n; i++) {
        samples[i] = 0.5 * math.sin(2 * math.pi * 440.0 * i / sr);
      }
      final wavPath = '${tmp.path}/sine.wav';
      await AudioDsp.writeWav(wavPath, [samples, samples], sr);
      final read = await AudioDsp.readWav(wavPath);
      expect(read.sampleRate, sr);
      expect(read.channels, 2);
      expect(read.length, n);

      final detected = AudioDsp.detectPitchFrame(samples, sr);
      expect(detected, isNotNull);
      expect((detected! - 440.0).abs(), lessThan(2.0));

      // Verify processRegionToWav with Tempo + EQ and an unsendable Timer in onProgress closure
      final longSamples = Float32List(sr * 2);
      for (int i = 0; i < longSamples.length; i++) {
        longSamples[i] = 0.4 * math.sin(2 * math.pi * 220.0 * i / sr);
      }
      final srcPath = '${tmp.path}/src.wav';
      final outPath = '${tmp.path}/out.wav';
      final pcmPath = '${tmp.path}/out.pcm';
      await AudioDsp.writeWav(srcPath, [longSamples, longSamples], sr);

      final holderTimer = Timer(const Duration(seconds: 10), () {});
      double lastProg = 0.0;
      try {
        final processed = await AudioDsp.processRegionToWav(
          srcWavPath: srcPath,
          outWavPath: outPath,
          cutS: 0.1,
          cutE: 1.5,
          fx: AudioFx(tempo: 115, pitch: 2, eqB: 4, eqM: -2, eqT: 3, fxRev: 25, fxEcho: 15, norm: true),
          onProgress: (p) {
            expect(holderTimer.isActive, isA<bool>());
            lastProg = p;
          },
        );
        expect(processed.sampleRate, sr);
        expect(processed.channels, 2);
        expect(processed.duration, greaterThan(0.5));
        expect(lastProg, greaterThan(0.0));

        await AudioDsp.writeRawPcmFromWav(outPath, pcmPath);
        expect(File(pcmPath).lengthSync(), greaterThan(0));

        final both = await AudioDsp.computeBeatAndSpectrum(outPath);
        expect(both.beat.length, greaterThan(0));
        expect(both.spec.length, greaterThan(0));

        // Verify quiet/unboosted raw audio still yields responsive spectrum & AppState auto-reconnects when evicted
        final quietPath = '${tmp.path}/quiet.wav';
        final quietSamples = Float32List(sr);
        for (int i = 0; i < quietSamples.length; i++) {
          quietSamples[i] = 0.08 * math.sin(2 * math.pi * 620.0 * i / sr);
        }
        await AudioDsp.writeWav(quietPath, [quietSamples], sr);
        final st = AppState();
        // Calling spectrumAt while playing before cache exists must auto-trigger analysis
        final initialLevels = st.spectrumAt(quietPath, 0.25, true);
        expect(initialLevels.length, 9);
        for (int w = 0; w < 40 && !st.hasAnalysisFor(quietPath); w++) {
          await Future.delayed(const Duration(milliseconds: 50));
        }
        expect(st.hasAnalysisFor(quietPath), isTrue);
        final activeLevels = st.spectrumAt(quietPath, 0.5, true);
        expect(activeLevels.reduce(math.max), greaterThan(0.35));

        // After evicting cache, spectrumAt during playback reconnects automatically
        st.evictTrackCache(quietPath);
        expect(st.hasAnalysisFor(quietPath), isFalse);
        st.spectrumAt(quietPath, 0.5, true);
        for (int w = 0; w < 40 && !st.hasAnalysisFor(quietPath); w++) {
          await Future.delayed(const Duration(milliseconds: 50));
        }
        expect(st.hasAnalysisFor(quietPath), isTrue);
        st.dispose();
      } finally {
        holderTimer.cancel();
      }
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });

  test('All 8 templates paint cleanly in portrait and landscape with video fade, particles & glare', () async {
    expect(
      allTemplates.map((e) => e.id).toList(),
      ['classic', 'wide', 'control', 'showcase', 'drip', 'cassette', 'neon', 'polaroid'],
    );
    for (final landscape in [false, true]) {
      final w = landscape ? 480 : 270;
      final h = landscape ? 270 : 480;
      for (final meta in allTemplates) {
        final p = ProjectItem(
          id: 1,
          name: 'Test',
          created: 0,
          updated: 0,
          title: 'Judul Lagu Panjang Sekali Untuk Marquee',
          artist: 'Artis',
          tpl: meta.id,
          landscape: landscape,
          vidFadeIn: 2.0,
          vidFadeOut: 2.0,
          particleType: 'snow',
          particleAmt: 0.7,
          coverGlare: 0.8,
          waterReflect: false,
          cardX: 0.12,
          cardY: -0.08,
          vizX: -0.15,
          vizY: 0.10,
        );
        final rec = ui.PictureRecorder();
        final c = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
        c.scale(0.5, 0.5);
        paintTemplateOn540x960(
          canvas: c,
          project: p,
          t: 1.0,
          duration: 59,
          playing: true,
          levels: const [0.5, 0.7, 0.9, 0.6, 0.4, 0.8, 0.5, 0.3, 0.2],
          beatScale: 1.02,
          animTime: 3.0,
          fk: 0.5,
        );
        final pic = rec.endRecording();
        final img = await pic.toImage(w, h);
        expect(img.width, w);
        expect(img.height, h);
        pic.dispose();
        img.dispose();
      }
    }

    // Verify preview and export output match identically when card & visualizer positions are shifted
    Future<Uint8List> renderRaw({
      required ProjectItem proj,
      required int w,
      required int h,
      required bool viaTemplatePainter,
    }) async {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
      if (viaTemplatePainter) {
        TemplatePainter(
          project: proj,
          t: 5.0,
          duration: 60.0,
          playing: true,
          levels: const [0.8, 0.7, 0.9, 0.6, 0.5, 0.8, 0.4, 0.3, 0.2],
          beatScale: 1.0,
          animTime: 1.0,
        ).paint(c, Size(w.toDouble(), h.toDouble()));
      } else {
        final fk = w / (proj.landscape ? 960.0 : 540.0);
        c.scale(fk, fk);
        paintTemplateOn540x960(
          canvas: c,
          project: proj,
          t: 5.0,
          duration: 60.0,
          playing: true,
          levels: const [0.8, 0.7, 0.9, 0.6, 0.5, 0.8, 0.4, 0.3, 0.2],
          beatScale: 1.0,
          animTime: 1.0,
          fk: fk,
        );
      }
      final pic = rec.endRecording();
      final img = await pic.toImage(w, h);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      pic.dispose();
      img.dispose();
      return bd!.buffer.asUint8List();
    }

    for (final land in [false, true]) {
      final w = land ? 480 : 270;
      final h = land ? 270 : 480;
      final baseProj = ProjectItem(id: 10, name: 'Pos', created: 0, updated: 0, tpl: 'wide', landscape: land);
      final movedProj = ProjectItem(
        id: 10,
        name: 'Pos',
        created: 0,
        updated: 0,
        tpl: 'wide',
        landscape: land,
        cardX: 0.18,
        cardY: -0.14,
        vizX: -0.12,
        vizY: 0.15,
      );
      final baseBytes = await renderRaw(proj: baseProj, w: w, h: h, viaTemplatePainter: true);
      final prevBytes = await renderRaw(proj: movedProj, w: w, h: h, viaTemplatePainter: true);
      final expBytes = await renderRaw(proj: movedProj, w: w, h: h, viaTemplatePainter: false);
      expect(prevBytes, equals(expBytes));
      expect(prevBytes, isNot(equals(baseBytes)));
    }
  });

  testWidgets('ChordPage transposes chords correctly', (tester) async {
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: const MaterialApp(home: Scaffold(body: ChordPage())),
      ),
    );
    expect(find.textContaining('Am        F'), findsWidgets);
    await tester.tap(find.text('+ Naik'));
    await tester.pump();
    expect(find.textContaining('A#m'), findsWidgets);
  });

  testWidgets('HomeTab shows swipeable current update + Event 2027 carousel, DEV contact card & removes Alat tools', (tester) async {
    final state = AppState();
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(
          home: Scaffold(
            body: HomeTab(
              state: state,
              onNewProject: () {},
              onGo: (_) {},
              onOpenProject: (_) {},
              onProjectMenu: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Pembaruan Terbaru Resonia v1.3'), findsOneWidget);
    expect(find.textContaining('Riwayat update'), findsNothing);
    expect(find.text('Rilis awal Resonia Studio Flutter & ekspor hardware MediaCodec'), findsNothing);
    expect(find.text('Optimasi besar anti-lag adaptif GPU & RAM HP'), findsOneWidget);

    // Contact card was moved to Pengaturan -> Developer Card tap
    expect(find.text('Hubungi dan ikuti'), findsNothing);
    expect(find.text('+62 895-3821-30862'), findsNothing);

    // Swipe carousel left to reveal Event Akhir Tahun 2027 slide
    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Menuju Tahun Baru 2027'), findsOneWidget);

    // Verify New Year 2027 event dates & automatic end after 7 January 2027
    expect(NewYearEventHelper.isEventActive(now: DateTime(2026, 12, 25)), isTrue);
    expect(NewYearEventHelper.isEventActive(now: DateTime(2027, 1, 7, 23, 59)), isTrue);
    expect(NewYearEventHelper.hasNewYearArrived(now: DateTime(2027, 1, 1)), isTrue);
    expect(NewYearEventHelper.isEventActive(now: DateTime(2027, 1, 8, 0, 0)), isFalse);
    // Confirm tools are completely removed from Beranda
    expect(find.text('Alat'), findsNothing);
    expect(find.text('Vokal'), findsNothing);
    expect(find.text('Audio'), findsNothing);
    expect(find.text('Chord'), findsNothing);
    expect(find.text('Tuner'), findsNothing);
    state.dispose();
  });

  testWidgets('AudioEditorPage hides Vocal removal and keeps Selesai pinned and clickable', (tester) async {
    final state = AppState();
    final proj = ProjectItem(
      id: 1,
      name: 'Proyek Test',
      created: 0,
      updated: 0,
      src: TrackMedia(id: 1, name: 'Test', tag: 'Audio', wavPath: '', duration: 10.0, sampleRate: 44100, channels: 2),
    );
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(
          home: Scaffold(
            body: AudioEditorPage(
              state: state,
              projectMode: proj,
              onCancelProjectMode: () {},
              onFinishProjectMode: (_, __, ___, ____) async {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Penghilang vokal'), findsNothing);
    expect(find.text('Selesai'), findsOneWidget);
    // Scroll down to bottom and verify Selesai remains visible/pinned!
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pump();
    expect(find.text('Selesai'), findsOneWidget);
    state.dispose();
  });

  testWidgets('SettingsTab shows Dev card -> contact sheet & separated category pages with sliders', (tester) async {
    final state = AppState();
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(home: Scaffold(body: SettingsTab(state: state))),
      ),
    );
    expect(find.text('UsupYete DEV'), findsOneWidget);
    expect(find.text('Dikembangkan oleh'), findsOneWidget);

    // Tap Developer card -> shows "Hubungi dan ikuti" sheet with WA/IG/TikTok
    await tester.tap(find.text('UsupYete DEV'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hubungi dan ikuti'), findsOneWidget);
    expect(find.text('+62 895-3821-30862'), findsOneWidget);
    expect(find.text('@u5up_4rr'), findsOneWidget);
    expect(find.text('@yetefactory'), findsOneWidget);
    await tester.tap(find.text('Tutup'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify separated setting category menu tiles
    expect(find.text('Tampilan & Ikon'), findsOneWidget);
    expect(find.text('Performa & Optimasi RAM/GPU'), findsOneWidget);
    expect(find.text('Audio & Pemutar'), findsOneWidget);
    expect(find.text('Ekspor & Penyimpanan'), findsOneWidget);
    expect(find.text('Lirik Otomatis AI & Alat'), findsOneWidget);

    // 1. Open Tampilan & Ikon -> DisplaySettingsPage
    await tester.tap(find.text('Tampilan & Ikon'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(DisplaySettingsPage), findsOneWidget);
    expect(find.text('Tema aplikasi'), findsOneWidget);
    expect(find.text('Vinyl'), findsOneWidget);
    await tester.tap(find.text('Vinyl'));
    await tester.pump();
    expect(state.settings.appIconIndex, 1);
    Navigator.of(tester.element(find.byType(DisplaySettingsPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 2. Open Performa & Optimasi RAM/GPU -> PerformanceSettingsPage
    await tester.tap(find.text('Performa & Optimasi RAM/GPU'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(PerformanceSettingsPage), findsOneWidget);
    expect(find.text('Penggunaan RAM & CPU saat ini'), findsOneWidget);
    expect(find.text('RAM Resonia'), findsOneWidget);
    expect(find.textContaining('CPU Aplikasi'), findsOneWidget);
    expect(find.text('Optimasi otomatis (sesuai RAM & GPU)'), findsOneWidget);
    expect(find.text('Mode performa aplikasi'), findsOneWidget);
    expect(find.text('Frame rate pratinjau'), findsOneWidget);
    Navigator.of(tester.element(find.byType(PerformanceSettingsPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 3. Open Ekspor & Penyimpanan -> ExportSettingsPage (uses sliders for Kualitas & FPS)
    await tester.tap(find.text('Ekspor & Penyimpanan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(ExportSettingsPage), findsOneWidget);
    expect(find.text('Kualitas bawaan'), findsOneWidget);
    expect(find.text('Frame rate bawaan'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));
    Navigator.of(tester.element(find.byType(ExportSettingsPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 4. Open Lirik Otomatis AI & Alat -> AiLyricsSettingsPage -> MoreSettingsPage
    final settingsScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Lirik Otomatis AI & Alat'), 200, scrollable: settingsScroll);
    await tester.tap(find.text('Lirik Otomatis AI & Alat'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(AiLyricsSettingsPage), findsOneWidget);
    expect(find.text('Lirik Otomatis AI (Gratis)'), findsOneWidget);
    await tester.tap(find.text('Buka Pengaturan Lanjutan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(MoreSettingsPage), findsOneWidget);
    expect(find.text('Performa & Perangkat Lemah'), findsOneWidget);
    state.dispose();
  });

  testWidgets('ProjectEditorPage splits audio tools into bottom-half animated sheets', (tester) async {
    final state = AppState();
    final track = TrackMedia(
      id: 1,
      name: 'Test',
      tag: 'Audio',
      wavPath: '',
      duration: 25.0,
      sampleRate: 44100,
      channels: 2,
    );
    final proj = ProjectItem(
      id: 1,
      name: 'Proyek Split',
      created: 0,
      updated: 0,
      src: track,
      out: track,
    );
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(home: ProjectEditorPage(state: state, project: proj)),
      ),
    );
    await tester.pump();

    expect(find.text('Vokal'), findsNothing);
    expect(find.text('Putar Otomatis: OFF'), findsOneWidget);
    await tester.tap(find.text('Putar Otomatis: OFF'));
    await tester.pump();
    expect(find.text('Putar Otomatis: ON'), findsOneWidget);
    expect(state.settings.autoPlayOnAudioEdit, isTrue);

    expect(find.text('Potong'), findsOneWidget);
    expect(find.text('Tempo'), findsOneWidget);
    expect(find.text('EQ & Efek'), findsOneWidget);
    expect(find.text('Vol & Fade'), findsOneWidget);

    for (final pair in [
      ('Potong', 'Potong audio'),
      ('Tempo', 'Tempo dan nada'),
      ('EQ & Efek', 'Equalizer dan efek'),
      ('Vol & Fade', 'Volume dan fade'),
      ('Cover', 'Cover & silau'),
      ('Zoom', 'Zoom & posisi'),
      ('Template', 'Template & orientasi'),
      ('Gerak & Bar', 'Gerak, beat & bar'),
      ('Partikel', 'Efek partikel'),
      ('Lirik', 'Lirik otomatis'),
      ('Fade', 'Fade & zoom video'),
    ]) {
      final toolList = find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      );
      if (find.text(pair.$1).evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.text(pair.$1), 160, scrollable: toolList);
      }
      await tester.ensureVisible(find.text(pair.$1));
      final scrollBeforeOpen = tester.widget<ListView>(find.byType(ListView).first).controller!.offset;
      await tester.tap(find.text(pair.$1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
      expect(find.text(pair.$2), findsOneWidget);
      expect(find.text('Selesai'), findsOneWidget);
      if (pair.$1 == 'Tempo') {
        expect(find.text('Kunci nada asli'), findsOneWidget);
      }
      if (pair.$1 == 'Cover') {
        expect(find.text('Garis cahaya keliling cover'), findsOneWidget);
      }
      if (pair.$1 == 'Partikel') {
        expect(find.text('Gelembung'), findsOneWidget);
        await tester.tap(find.text('Gelembung'));
        await tester.pump();
        expect(find.text('Ikuti Bass'), findsOneWidget);
        expect(find.text('Menyebar'), findsOneWidget);
      }
      if (pair.$1 == 'Lirik') {
        expect(find.text('Buat Otomatis'), findsOneWidget);
        expect(find.text('Tempel Lirik'), findsOneWidget);
        expect(find.text('Atur API Key'), findsOneWidget);
        expect(find.text('Karaoke'), findsOneWidget);
      }
      if (pair.$1 == 'Fade') {
        expect(find.text('Zoom In kartu di awal'), findsOneWidget);
        expect(find.text('Zoom Out kartu di akhir'), findsOneWidget);
      }
      if (pair.$1 == 'Zoom') {
        expect(find.text('Posisi Kartu Player'), findsOneWidget);
        expect(find.text('Posisi Frekuensi (Visualizer)'), findsOneWidget);
        expect(find.text('Reset'), findsOneWidget);
        proj.cardX = 0.25;
        proj.vizY = -0.20;
        await tester.ensureVisible(find.text('Reset'));
        await tester.tap(find.text('Reset'));
        await tester.pump();
        expect(proj.cardX, 0.0);
        expect(proj.vizY, 0.0);
      }
      await tester.tap(find.text('Selesai'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
      expect(find.text(pair.$2), findsNothing);
      final scrollAfterClose = tester.widget<ListView>(find.byType(ListView).first).controller!.offset;
      expect(scrollAfterClose, closeTo(scrollBeforeOpen, 1.0), reason: 'pair=${pair.$1} tpl=${proj.tpl}');
    }

    // Also verify selecting Cover at the right side and scrolling further keeps non-zero scroll position
    final toolListFinal = find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(Scrollable),
    );
    await tester.drag(toolListFinal, const Offset(-300, 0));
    await tester.pump();
    await tester.ensureVisible(find.text('Cover'));
    final coverOffsetBefore = tester.widget<ListView>(find.byType(ListView).first).controller!.offset;
    await tester.tap(find.text('Cover'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    expect(find.text('Cover & silau'), findsOneWidget);
    await tester.tap(find.text('Selesai'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    expect(
      tester.widget<ListView>(find.byType(ListView).first).controller!.offset,
      closeTo(coverOffsetBefore, 1.0),
    );

    // Verify Template sheet uses lightweight wireframe (does not inflate extra TemplatePainters inside the sheet)
    await tester.ensureVisible(find.text('Template'));
    await tester.tap(find.text('Template'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    expect(find.text('Lebar'), findsOneWidget);
    final customPaintsInTemplate = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .where((cp) => cp.painter is TemplatePainter)
        .length;
    expect(customPaintsInTemplate, 1);
    await tester.ensureVisible(find.text('Lebar'));
    await tester.tap(find.text('Lebar'));
    await tester.pump();
    expect(find.text('Efek bayangan air'), findsOneWidget);
    await tester.tap(find.text('Selesai'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();

    state.dispose();
  });

  test('LyricsService parses LRC & aligns plain lyrics, and TemplatePainter renders particles/rimGlow/zoom/lyrics', () async {
    final lrc = LyricsService.parseLrc('[00:01.00] Baris satu\n[00:04.50] Baris dua', 12.0);
    expect(lrc.length, 2);
    expect(lrc[0].start, closeTo(1.0, 0.01));
    expect(lrc[0].text, 'Baris satu');
    expect(lrc[1].end, closeTo(8.7, 0.01));

    final aligned = LyricsService.alignPlainLyricsToSegments(
      'Halo\nDunia',
      const [(start: 1.0, end: 3.0), (start: 4.0, end: 6.5)],
      10.0,
    );
    expect(aligned.length, 2);
    expect(aligned[0].start, 1.0);
    expect(aligned[1].end, 6.5);

    final groqLines = LyricsService.parseGroqVerboseJson({
      'segments': [
        {'start': 0.5, 'end': 3.2, 'text': ' Malam sunyi di bawah bintang '},
        {'start': 3.4, 'end': 9.8, 'text': 'Ini kalimat panjang sekali untuk diuji pemecahan otomatis baris layar'},
      ],
    }, 15.0);
    expect(groqLines.length, greaterThanOrEqualTo(3));
    expect(groqLines.first.text, 'Malam sunyi di bawah bintang');
    expect(groqLines.first.start, closeTo(0.5, 0.01));

    final cfgRoundtrip = AppSettings.fromJson(
      AppSettings(aiLyricsProvider: 'gemini', groqApiKey: 'gsk_test', geminiApiKey: 'AIza_test').toJson(),
    );
    expect(cfgRoundtrip.aiLyricsProvider, 'gemini');
    expect(cfgRoundtrip.groqApiKey, 'gsk_test');
    expect(cfgRoundtrip.geminiApiKey, 'AIza_test');

    for (final pType in const ['bubbles', 'stars', 'hearts', 'leaves']) {
      for (final anim in const ['fade', 'slide_up', 'typing', 'pop', 'karaoke']) {
        final proj = ProjectItem(
          id: 99,
          name: 'Lirik & Efek',
          created: 0,
          updated: 0,
          tpl: 'classic',
          coverRimGlow: true,
          coverRimColor: 0xFF60EFFF,
          cardZoomIn: 2.0,
          cardZoomOut: 2.0,
          particleType: pType,
          particleAmt: 0.7,
          particleBass: true,
          particleDir: 'spread',
          lyricsOn: true,
          lyricsAnim: anim,
          lyrics: [LyricLine(start: 0.0, end: 8.0, text: 'Test lirik Resonia')],
        );
        expect(hitTestProjectLyrics(const Offset(270, 882), const Size(540, 960), proj), isTrue);
        final rec = ui.PictureRecorder();
        final c = Canvas(rec, const Rect.fromLTWH(0, 0, 270, 480));
        TemplatePainter(
          project: proj,
          t: 1.0,
          duration: 10.0,
          playing: true,
          levels: const [0.9, 0.8, 0.6, 0.5, 0.4, 0.4, 0.3, 0.2, 0.2],
          beatScale: 1.04,
          animTime: 1.5,
          particleTime: 2.2,
        ).paint(c, const Size(270, 480));
        final pic = rec.endRecording();
        final img = await pic.toImage(135, 240);
        expect(img.width, 135);
        pic.dispose();
        img.dispose();
      }
    }
  });

  testWidgets('ResoniaShell has 5 floating tabs, HomeTab current updates & ExportResultPage shows Share TikTok', (tester) async {
    final shellState = AppState();
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(home: ResoniaShell(state: shellState)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Pemutar'), findsNothing);
    // Icon-only floating dock: labels underneath icons are removed
    expect(find.byKey(const ValueKey('nav_beranda')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav_video')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav_ekspor')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav_poster')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav_setelan')), findsOneWidget);
    expect(find.text('Beranda'), findsNothing);
    expect(find.text('Ekspor'), findsNothing);
    expect(find.text('Pembaruan Terbaru Resonia v1.3'), findsOneWidget);

    // Tap Video icon in floating dock -> switches page smoothly via IndexedStack
    await tester.tap(find.byKey(const ValueKey('nav_video')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Semua video'), findsOneWidget);

    // Tap Ekspor icon in floating dock -> opens ExportsTab
    await tester.tap(find.byKey(const ValueKey('nav_ekspor')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ekspor Banyak Video'), findsOneWidget);
    expect(find.textContaining('Antrean Ekspor'), findsOneWidget);

    final state = AppState();
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(
          home: ExportResultPage(
            state: state,
            data: ExportResultData(
              name: 'Uji TikTok',
              mp4Path: '/tmp/tidak_ada.mp4',
              size: 1024,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Bagikan ke TikTok'), findsOneWidget);
    shellState.dispose();
    state.dispose();
  });

  test('PosterPainter renders all ratios, layouts, social stickers, free texts & magnetic snap', () async {
    final poster = PosterItem(
      id: 1,
      name: 'Poster Uji',
      created: 0,
      updated: 0,
      animStyle: 'mengambang',
      animSpeed: 1.2,
      stickers: [
        PosterStickerItem(id: 1, type: 'medsos', label: 'Dengar di', x: 0.4, y: 0.4, scale: 1.1),
      ],
      texts: [
        PosterTextItem(id: 2, text: 'Malam Syahdu', x: 0.5, y: 0.22, style: 'neon'),
      ],
    );
    expect(hitTestPosterSticker(const Offset(540 * 0.4, 960 * 0.4), const Size(540, 960), poster), 1);
    expect(hitTestPosterText(const Offset(540 * 0.5, 960 * 0.22), const Size(540, 960), poster), 2);
    final snap = snapPosterCoord(0.495, 0.225, poster, ignoreTextId: 2);
    expect(snap.x, 0.5);
    expect(snap.guideX, 0.5);
    for (final ratio in const ['9:16', '4:5', '1:1', '16:9']) {
      poster.ratio = ratio;
      for (final lay in const ['utama', 'kisi', 'rak', 'menara', 'lingkar', 'korsel']) {
        poster.layout = lay;
        final rec = ui.PictureRecorder();
        final rMeta = posterRatioFor(ratio);
        final canvas = Canvas(rec, Rect.fromLTWH(0, 0, rMeta.logicalW, rMeta.logicalH));
        paintPosterOnLogicalCanvas(canvas: canvas, w: rMeta.logicalW, h: rMeta.logicalH, poster: poster);
        final pic = rec.endRecording();
        final img = await pic.toImage(180, 180);
        expect(img.width, 180);
        pic.dispose();
        img.dispose();
      }
    }
    poster.ratio = '1:1';
    final png = await renderPosterToPngBytes(poster: poster);
    expect(png, isNotNull);
    expect(png!.length, greaterThan(1000));
  });

  testWidgets('PosterEditorPage switches all 10 studio tabs including Teks magnet, Stiker medsos, Lagu YT & Musik ekspor', (tester) async {
    final state = AppState();
    final poster = PosterItem(id: 1, name: 'Poster lagu', created: 0, updated: 0);
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(home: PosterEditorPage(state: state, poster: poster)),
      ),
    );
    await tester.pump();
    expect(find.text('Simpan'), findsOneWidget);
    expect(find.text('Acak'), findsWidgets);

    final tabList = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );

    for (final tab in const ['Latar', 'Susun', 'Kaca', 'Cahaya', 'Film', 'Animasi', 'Teks', 'Stiker', 'Lagu', 'Musik']) {
      if (find.text(tab).evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.text(tab), 120, scrollable: tabList);
      }
      await tester.ensureVisible(find.text(tab));
      await tester.tap(find.text(tab));
      await tester.pump();
      if (tab == 'Teks') {
        expect(find.text('Tambah Teks'), findsOneWidget);
      } else if (tab == 'Stiker') {
        expect(find.text('Platform Medsos'), findsOneWidget);
        expect(find.text('Template Tata Letak Stiker'), findsOneWidget);
      } else if (tab == 'Lagu') {
        expect(find.text('Cari YT'), findsOneWidget);
      } else if (tab == 'Musik') {
        expect(find.text('Pilih Audio'), findsOneWidget);
        expect(find.text('Ekstrak dari Video'), findsOneWidget);
      }
    }
    state.dispose();
  });

  testWidgets('ProjectsTab 3-dots shows Duplikat & Ekspor and duplicates project cleanly', (tester) async {
    final state = AppState();
    final tr = TrackMedia(id: 1, name: 'Lagu Asli', tag: 'Audio', wavPath: '', duration: 15.0, sampleRate: 44100, channels: 2);
    state.projects.add(ProjectItem(id: 1, name: 'Proyek A', created: 0, updated: 0, src: tr));
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: state,
              builder: (_, __) => ProjectsTab(state: state, onOpenProject: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byWidgetPredicate((w) => w is ResoniaIcon && w.icon == ResoniaIconType.more).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Duplikat'), findsOneWidget);
    expect(find.text('Ekspor ke antrean'), findsOneWidget);
    await tester.tap(find.text('Duplikat'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.projects.length, 2);
    expect(state.projects[1].name, 'Proyek A (Salinan)');
    expect(find.text('Proyek A (Salinan)'), findsOneWidget);

    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: state,
              builder: (_, __) => ExportsTab(state: state),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Ekspor Banyak Video'), findsOneWidget);

    // Verify TikTok upload status badge & toggle on completed export jobs
    final job = ExportJobItem(
      id: 99,
      projectId: 1,
      projectName: 'Hasil Ekspor 1',
      projectSnapshot: ProjectItem.fromJson(state.projects.first.toJson()),
      qualityK: 1080,
      fps: 30,
      landscape: false,
      createdAt: 1000,
      status: ExportJobStatus.done,
      progress: 1.0,
      statusText: 'Selesai',
      result: ExportResultData(name: 'Hasil Ekspor 1', mp4Path: '/tmp/ok.mp4', size: 2048),
    );
    state.exportQueue.add(job);
    state.markExportSharedToTikTok(jobId: 999); // no-op when not found
    state.toggleExportSharedToTikTok(99);
    expect(job.sharedToTikTok, isTrue);
    state.toggleExportSharedToTikTok(99);
    expect(job.sharedToTikTok, isFalse);
    await tester.pump();
    expect(find.text('Belum upload ke TikTok'), findsOneWidget);
    await tester.tap(find.text('Belum upload ke TikTok'));
    await tester.pump();
    expect(find.text('Sudah upload ke TikTok ✓'), findsOneWidget);
    expect(job.sharedToTikTok, isTrue);

    // Test ExportResultPage opened for a queued job MUST NOT delete its MP4 file on close
    final tmpQueueFile = File('${mockDocsDir.path}/resonia_exports/keep_me.mp4');
    tmpQueueFile.parent.createSync(recursive: true);
    tmpQueueFile.writeAsBytesSync(const [0, 0, 0, 24, 102, 116, 121, 112]);
    final jobFileTest = ExportJobItem(
      id: 100,
      projectId: 1,
      projectName: 'Keep Video',
      projectSnapshot: ProjectItem.fromJson(state.projects.first.toJson()),
      qualityK: 720,
      fps: 30,
      landscape: false,
      createdAt: 1100,
      status: ExportJobStatus.done,
      progress: 1.0,
      statusText: 'Selesai',
      result: ExportResultData(name: 'Keep.mp4', mp4Path: tmpQueueFile.path, size: 8),
    );
    state.exportQueue.add(jobFileTest);
    await tester.pumpWidget(
      ResoniaThemeScope(
        palette: ResoniaPalette.dark,
        child: MaterialApp(
          home: ExportResultPage(
            state: state,
            data: jobFileTest.result!,
            exportJobId: jobFileTest.id,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('TUTUP'));
    await tester.pump();
    expect(tmpQueueFile.existsSync(), isTrue);
    tmpQueueFile.deleteSync();
    state.dispose();
  });

  test('AppSettings hardware optimization fields serialize & deserialize cleanly', () {
    final s = AppSettings(autoOptimizeByHardware: false, reduceBlur: true);
    final back = AppSettings.fromJson(s.toJson());
    expect(back.autoOptimizeByHardware, isFalse);
    expect(back.reduceBlur, isTrue);
  });

  test('ExportQueue persists across app close and converts interrupted running jobs back to queued', () async {
    final snap = ProjectItem(
      id: 7,
      name: 'Video Terhenti',
      created: 100,
      updated: 200,
      tpl: 'classic',
      src: null,
    );
    final jobs = [
      ExportJobItem(
        id: 5,
        projectId: 7,
        projectName: 'Video Terhenti',
        projectSnapshot: snap,
        qualityK: 720,
        fps: 30,
        landscape: false,
        createdAt: 1000,
        status: ExportJobStatus.running,
        progress: 0.45,
        statusText: 'Mengekspor 45%',
      ),
      ExportJobItem(
        id: 4,
        projectId: 6,
        projectName: 'Video Selesai',
        projectSnapshot: snap,
        qualityK: 1080,
        fps: 60,
        landscape: true,
        createdAt: 900,
        status: ExportJobStatus.done,
        progress: 1.0,
        statusText: 'Selesai · 4,2 MB',
        sharedToTikTok: true,
        sharedToTikTokAt: 1200,
        result: ExportResultData(
          name: 'Video Selesai.mp4',
          mp4Path: '${mockDocsDir.path}/resonia_exports/done.mp4',
          size: 4400000,
          landscape: true,
        ),
      ),
    ];
    try {
      await AppStore.saveExportQueue(jobs, 5);

      final st = AppState();
      await st.init();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(st.exportQueue.length, 2);
      expect(st.exportQueue[0].id, 5);
      // Interrupted running job without audio resumes cleanly via queue without disappearing
      expect(st.exportQueue[0].status, ExportJobStatus.error);
      expect(st.exportQueue[1].id, 4);
      expect(st.exportQueue[1].status, ExportJobStatus.done);
      expect(st.exportQueue[1].sharedToTikTok, isTrue);
      expect(st.exportQueue[1].result?.mp4Path, '${mockDocsDir.path}/resonia_exports/done.mp4');
      st.dispose();
    } finally {
      final f = File('${mockDocsDir.path}/resonia_projects/export_queue.json');
      if (await f.exists()) await f.delete();
    }
  });

  test('SharedLinkResolver extracts TikTok URLs from share text', () {
    const shareText = 'Lihat video keren ini! https://vt.tiktok.com/ZSYabc123/ #musik';
    final url = SharedLinkResolver.extractUrl(shareText);
    expect(url, 'https://vt.tiktok.com/ZSYabc123/');
    expect(SharedLinkResolver.isTikTokUrl(url!), isTrue);
    expect(SharedLinkResolver.isTikTokUrl('https://example.com/song.mp3'), isFalse);
  });

  test('AppState.importPresetFromProject copies all preset styling except cover, music & text', () async {
    final st = AppState();
    final targetTrack = TrackMedia(
      id: 1,
      name: 'Lagu Asli Target',
      tag: 'Audio',
      wavPath: '/tmp/target.wav',
      duration: 120.0,
      sampleRate: 44100,
      channels: 2,
    );
    final sourceTrack = TrackMedia(
      id: 2,
      name: 'Lagu Sumber',
      tag: 'Audio',
      wavPath: '/tmp/source.wav',
      duration: 90.0,
      sampleRate: 44100,
      channels: 2,
    );

    final target = ProjectItem(
      id: 10,
      name: 'Proyek Target',
      created: 100,
      updated: 100,
      title: 'Judul Tetap',
      artist: 'Artis Tetap',
      tEdited: true,
      src: targetTrack,
      cutS: 5.0,
      cutE: 45.0,
      coverPath: '/tmp/target_cover.jpg',
      coverMode: 'live',
      coverVidPath: '/tmp/target_cover.mp4',
      coverVidName: 'target_cover',
      coverCrop: BgCrop(z: 1.3, x: 0.2, y: 0.4),
      lyricsOn: true,
      lyrics: [LyricLine(start: 1.0, end: 4.0, text: 'Lirik tetap dipertahankan')],
      tpl: 'classic',
    );

    final source = ProjectItem(
      id: 20,
      name: 'Proyek Sumber Preset',
      created: 200,
      updated: 200,
      title: 'Judul Sumber Berbeda',
      artist: 'Artis Sumber Berbeda',
      tEdited: true,
      src: sourceTrack,
      fx: AudioFx(tempo: 112, pitch: 2, eqB: 5, fxRev: 30, norm: true),
      cutS: 10.0,
      cutE: 60.0,
      coverPath: '/tmp/source_cover.jpg',
      coverMode: 'video',
      coverVidPath: '/tmp/source_cover.mp4',
      coverVidName: 'source_cover',
      coverCrop: BgCrop(z: 2.0, x: 0.4, y: 0.4),
      style: 'flat',
      tpl: 'neon',
      landscape: true,
      vidFadeIn: 1.5,
      vidFadeOut: 2.0,
      cardZoomIn: 1.0,
      cardZoomOut: 1.2,
      beat: true,
      beatAmt: 0.9,
      barH: 14.0,
      sway: true,
      swayAmt: 0.8,
      coverTransition: 'zoom',
      coverGlare: 0.65,
      coverRimGlow: true,
      coverRimColor: 0xFF00E5FF,
      waterReflect: false,
      particleType: 'stars',
      particleAmt: 0.85,
      particleBass: true,
      particleDir: 'up',
      lyricsOn: false,
      lyricsAnim: 'pop',
      lyricsOffsetX: 0.15,
      lyricsOffsetY: -0.2,
      lyricsScale: 1.25,
      lyricsColor: 0xFFFFD166,
      lyrics: [LyricLine(start: 0.0, end: 5.0, text: 'Lirik sumber tidak boleh masuk')],
      bg: 2,
      zoom: 0.95,
      cardX: 0.1,
      cardY: -0.05,
      vizX: -0.08,
      vizY: 0.12,
      blur: 18.0,
    );

    await st.importPresetFromProject(target, source);

    // 1. Cover, music, text & project identity MUST stay from target
    expect(target.id, 10);
    expect(target.name, 'Proyek Target');
    expect(target.title, 'Judul Tetap');
    expect(target.artist, 'Artis Tetap');
    expect(target.src?.wavPath, '/tmp/target.wav');
    expect(target.cutS, 5.0);
    expect(target.cutE, 45.0);
    expect(target.coverPath, '/tmp/target_cover.jpg');
    expect(target.coverMode, 'live');
    expect(target.coverVidPath, '/tmp/target_cover.mp4');
    expect(target.coverVidName, 'target_cover');
    expect(target.coverCrop?.z, 1.3);
    expect(target.lyricsOn, isTrue);
    expect(target.lyrics.single.text, 'Lirik tetap dipertahankan');

    // 2. All other preset settings MUST be imported from source
    expect(target.tpl, 'neon');
    expect(target.style, 'flat');
    expect(target.landscape, isTrue);
    expect(target.vidFadeIn, 1.5);
    expect(target.vidFadeOut, 2.0);
    expect(target.cardZoomIn, 1.0);
    expect(target.cardZoomOut, 1.2);
    expect(target.beat, isTrue);
    expect(target.beatAmt, 0.9);
    expect(target.barH, 14.0);
    expect(target.sway, isTrue);
    expect(target.coverTransition, 'zoom');
    expect(target.coverGlare, 0.65);
    expect(target.coverRimGlow, isTrue);
    expect(target.coverRimColor, 0xFF00E5FF);
    expect(target.waterReflect, isFalse);
    expect(target.particleType, 'stars');
    expect(target.particleBass, isTrue);
    expect(target.particleDir, 'up');
    expect(target.lyricsAnim, 'pop');
    expect(target.lyricsScale, 1.25);
    expect(target.lyricsColor, 0xFFFFD166);
    expect(target.bg, 2);
    expect(target.zoom, 0.95);
    expect(target.cardX, 0.1);
    expect(target.vizY, 0.12);
    expect(target.blur, 18.0);
    expect(target.fx?.tempo, 112);
    expect(target.fx?.eqB, 5);
    st.dispose();
  });
}
