import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/app_state.dart';
import 'core/models.dart';
import 'core/native_bridge.dart';
import 'core/project_store.dart';
import 'core/shared_link_resolver.dart';
import 'core/theme.dart';
import 'ui/screens/exports_tab.dart';
import 'ui/screens/home_tab.dart';
import 'ui/screens/poster_editor_page.dart';
import 'ui/screens/poster_tab.dart';
import 'ui/screens/project_editor_page.dart';
import 'ui/screens/projects_tab.dart';
import 'ui/screens/settings_tab.dart';
import 'ui/screens/splash_overlay.dart';
import 'ui/widgets/resonia_icons.dart';
import 'ui/widgets/resonia_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught platform/async error: $error');
    return true;
  };
  runApp(const ResoniaApp());
}

class ResoniaApp extends StatefulWidget {
  const ResoniaApp({super.key});

  @override
  State<ResoniaApp> createState() => _ResoniaAppState();
}

class _ResoniaAppState extends State<ResoniaApp> with WidgetsBindingObserver {
  final AppState _state = AppState();
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  bool _showSplash = true;
  bool _bootDone = false;
  bool _openingShare = false;
  Map<String, dynamic>? _queuedShare;
  final Set<int> _handledShareIds = <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeBridge.setSharedMediaListener((info) {
      if (_bootDone) {
        unawaited(_handleIncomingSharedMedia(info));
      } else {
        _queuedShare = info;
      }
    });
    _boot();
  }

  Future<void> _boot() async {
    await _state.init();
    _bootDone = true;
    if (mounted) {
      _state.syncSystemBars(MediaQuery.platformBrightnessOf(context));
    }
    await NativeBridge.requestStoragePermission();
    final initialShare = _queuedShare ?? await NativeBridge.consumeSharedMedia();
    _queuedShare = null;
    if (initialShare != null && mounted) {
      await _handleIncomingSharedMedia(initialShare);
    }
  }

  Future<void> _handleIncomingSharedMedia(Map<String, dynamic> info) async {
    if (_openingShare || !mounted) return;
    final eventId = (info['eventId'] as num?)?.toInt();
    if (eventId != null && !_handledShareIds.add(eventId)) return;
    final kind = (info['kind'] as String?) ?? 'file';
    final rawText = (info['text'] as String?)?.trim() ?? '';
    final subject = (info['subject'] as String?)?.trim();
    final rawPath = info['path'] as String?;

    if (kind == 'text' || rawPath == null || rawPath.isEmpty || !File(rawPath).existsSync()) {
      if (rawText.isEmpty) return;
      _openingShare = true;
      if (_showSplash && mounted) {
        setState(() => _showSplash = false);
      }
      try {
        await _state.mainPlayer.pause();
        _state.setMiniPop(true, 'Mengambil media dari tautan…', 0.20);
        final resolved = await SharedLinkResolver.resolveSharedText(rawText, subject: subject);
        final proj = await _state.createProject('classic');
        if (resolved.title.isNotEmpty) {
          proj.name = resolved.title;
          proj.title = resolved.title;
        }
        if (resolved.artist.isNotEmpty) {
          proj.artist = resolved.artist;
        }
        if (resolved.coverPath != null && File(resolved.coverPath!).existsSync()) {
          proj.coverPath = await AppStore.copyFileToProjectMedia(resolved.coverPath!, 'cov', 'jpg');
          await AppStore.tryDeleteFile(resolved.coverPath);
        }
        if (resolved.mediaPath != null && File(resolved.mediaPath!).existsSync()) {
          _state.setMiniPop(true, 'Mengimpor audio ke proyek baru…', 0.65);
          final imp = await _state.importMediaFile(
            resolved.mediaPath!,
            resolved.mediaName ?? '${resolved.title}.mp4',
            addToPlaylist: false,
            say: (_, __) {},
          );
          if (imp.track != null) {
            proj.src = imp.track;
            if ((proj.coverPath == null || proj.coverPath!.isEmpty) && imp.coverPath != null) {
              proj.coverPath = imp.coverPath;
            }
          }
          await AppStore.tryDeleteFile(resolved.mediaPath);
        }
        await _state.saveProjects();
        _state.setMiniPop(false);
        _state.showToast(
          proj.src != null
              ? 'Media dari bagikan siap diedit di proyek baru.'
              : 'Proyek baru dibuat dari tautan bagikan.',
        );
        final nav = _navKey.currentState;
        if (nav != null && mounted) {
          unawaited(
            nav.push(
              MaterialPageRoute(
                builder: (_) => ProjectEditorPage(state: _state, project: proj),
              ),
            ),
          );
        }
      } finally {
        _state.setMiniPop(false);
        _openingShare = false;
      }
      return;
    }

    final path = rawPath;
    final name = (info['name'] as String?) ?? 'Media Bagikan';
    final mime = ((info['mime'] as String?) ?? '').toLowerCase();

    _openingShare = true;
    if (_showSplash && mounted) {
      setState(() => _showSplash = false);
    }
    try {
      await _state.mainPlayer.pause();
      final isImg = mime.startsWith('image/') ||
          RegExp(r'\.(jpg|jpeg|png|webp|bmp|gif)$', caseSensitive: false).hasMatch(name);
      final cleanTitle = name.replaceAll(RegExp(r'\.[^.]+$'), '').trim();
      final proj = await _state.createProject('classic');
      if (cleanTitle.isNotEmpty) {
        proj.name = cleanTitle;
      }

      if (isImg) {
        final dot = name.lastIndexOf('.');
        final ext = dot >= 0 && dot < name.length - 1 ? name.substring(dot + 1) : 'jpg';
        final savedCover = await AppStore.copyFileToProjectMedia(path, 'cov', ext);
        proj.coverPath = savedCover;
        await _state.saveProjects();
        _state.showToast('Foto dipasang di proyek baru.');
      } else {
        _state.setMiniPop(true, 'Menyiapkan media ke proyek baru…', 0.25);
        final imp = await _state.importMediaFile(path, name, addToPlaylist: false, say: (_, __) {});
        _state.setMiniPop(false);
        if (imp.track != null) {
          proj.src = imp.track;
          proj.coverPath = imp.coverPath;
          await _state.saveProjects();
          _state.showToast('Media siap diedit di proyek baru.');
        } else {
          _state.showToast('Audio dari media gagal dibaca, proyek kosong dibuka.', err: true);
        }
      }

      await AppStore.tryDeleteFile(path);
      final nav = _navKey.currentState;
      if (nav != null && mounted) {
        unawaited(
          nav.push(
            MaterialPageRoute(
              builder: (_) => ProjectEditorPage(state: _state, project: proj),
            ),
          ),
        );
      }
    } finally {
      _state.setMiniPop(false);
      _openingShare = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_state.flushPersistence());
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted) {
      _state.syncSystemBars(MediaQuery.platformBrightnessOf(context));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _state,
      builder: (ctx, _) {
        final platDark = MediaQuery.platformBrightnessOf(ctx) == Brightness.dark;
        final isDark = _state.settings.theme == 'dark' ||
            (_state.settings.theme == 'auto' && platDark);
        final eventThemeOn = NewYearEventHelper.isEventActive() && _state.settings.newYearEventTheme;
        final pal = eventThemeOn
            ? (isDark ? ResoniaPalette.eventDark : ResoniaPalette.eventLight)
            : (isDark ? ResoniaPalette.dark : ResoniaPalette.light);
        final baseText = isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme;

        return ResoniaThemeScope(
          palette: pal,
          child: MaterialApp(
            navigatorKey: _navKey,
            title: 'Resonia',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: isDark ? Brightness.dark : Brightness.light,
              scaffoldBackgroundColor: pal.bg,
              textTheme: GoogleFonts.interTextTheme(baseText).apply(
                bodyColor: pal.ink,
                displayColor: pal.ink,
              ),
              useMaterial3: true,
            ),
            builder: (bCtx, navChild) {
              return Stack(
                children: [
                  if (navChild != null) navChild,
                  if (_state.miniPopVisible)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: false,
                        child: Container(
                          color: Colors.black.withOpacity(0.28),
                          alignment: Alignment.center,
                          child: Container(
                            width: 260,
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                            decoration: BoxDecoration(
                              color: pal.surface,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: pal.line),
                              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 30)],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 34,
                                  height: 34,
                                  child: CircularProgressIndicator(strokeWidth: 3, color: pal.accent),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _state.miniPopText,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.ink, decoration: TextDecoration.none),
                                ),
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: _state.miniPopProgress,
                                    minHeight: 6,
                                    backgroundColor: pal.rng,
                                    color: pal.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_state.toastText != null)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 102 + MediaQuery.of(bCtx).padding.bottom,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                          decoration: BoxDecoration(
                            color: _state.toastError ? pal.signal : pal.ink,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 20, offset: const Offset(0, 6))],
                          ),
                          child: Text(
                            _state.toastText!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _state.toastError ? Colors.white : pal.bg,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
            home: Stack(
              children: [
                ResoniaShell(state: _state),
                if (_showSplash)
                  SplashOverlay(
                    appIconIndex: _state.settings.appIconIndex,
                    onFinished: () {
                      if (mounted) setState(() => _showSplash = false);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class ResoniaShell extends StatefulWidget {
  final AppState state;
  const ResoniaShell({super.key, required this.state});

  @override
  State<ResoniaShell> createState() => _ResoniaShellState();
}

class _ResoniaShellState extends State<ResoniaShell> with SingleTickerProviderStateMixin {
  String _tab = 'beranda';
  final ValueNotifier<String?> _scrubTabNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<bool> _bubbleNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<ResoniaIconType?> _centerCueNotifier = ValueNotifier<ResoniaIconType?>(null);
  late final AnimationController _pageAnim;
  late final Animation<double> _pageFade;
  late final Animation<double> _pageScale;
  Timer? _cueTimer;

  static const _tabs = [
    (id: 'beranda', label: 'Beranda', icon: ResoniaIconType.home),
    (id: 'video', label: 'Video', icon: ResoniaIconType.film),
    (id: 'ekspor', label: 'Ekspor', icon: ResoniaIconType.down),
    (id: 'poster', label: 'Poster', icon: ResoniaIconType.poster),
    (id: 'setelan', label: 'Pengaturan', icon: ResoniaIconType.gear),
  ];

  static const _titles = {
    'beranda': 'Resonia',
    'video': 'Video',
    'ekspor': 'Ekspor',
    'poster': 'Poster',
    'setelan': 'Pengaturan',
  };

  @override
  void initState() {
    super.initState();
    _pageAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 170),
      value: 1.0,
    );
    _pageFade = CurvedAnimation(parent: _pageAnim, curve: Curves.easeOutCubic);
    _pageScale = Tween<double>(begin: 0.985, end: 1.0).animate(
      CurvedAnimation(parent: _pageAnim, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _cueTimer?.cancel();
    _scrubTabNotifier.dispose();
    _bubbleNotifier.dispose();
    _centerCueNotifier.dispose();
    _pageAnim.dispose();
    super.dispose();
  }

  Future<void> _createNewProject() async {
    final p = await widget.state.createProject('classic');
    if (!mounted) return;
    _openProject(p);
  }

  Future<void> _openProject(ProjectItem p) async {
    await widget.state.mainPlayer.pause();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProjectEditorPage(state: widget.state, project: p)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _createNewPoster() async {
    final poster = await widget.state.createPoster();
    if (!mounted) return;
    _openPoster(poster);
  }

  Future<void> _openPoster(PosterItem poster) async {
    await widget.state.mainPlayer.pause();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PosterEditorPage(state: widget.state, poster: poster)),
    );
    if (mounted) setState(() {});
  }

  void _go(String target) {
    final norm = target == 'proyek' ? 'video' : target;
    final meta = _tabs.firstWhere((e) => e.id == norm, orElse: () => _tabs.first);
    final reduce = widget.state.settings.reduceMotion;
    _cueTimer?.cancel();
    _scrubTabNotifier.value = null;
    if (norm == _tab) {
      if (!reduce) {
        _bubbleNotifier.value = true;
        _cueTimer = Timer(const Duration(milliseconds: 240), () {
          if (mounted) _bubbleNotifier.value = false;
        });
      }
      return;
    }
    setState(() => _tab = norm);
    if (!reduce) {
      _pageAnim.forward(from: 0.45);
      _centerCueNotifier.value = meta.icon;
      _bubbleNotifier.value = true;
      _cueTimer = Timer(const Duration(milliseconds: 260), () {
        if (mounted) {
          _centerCueNotifier.value = null;
          _bubbleNotifier.value = false;
        }
      });
    } else {
      _pageAnim.value = 1.0;
    }
  }

  void _onDockScrub(double localX, double totalW) {
    if (totalW <= 0) return;
    final idx = ((localX / totalW) * _tabs.length).floor().clamp(0, _tabs.length - 1);
    final target = _tabs[idx];
    _cueTimer?.cancel();
    if (_scrubTabNotifier.value != target.id) {
      _scrubTabNotifier.value = target.id;
    }
    if (!_bubbleNotifier.value) {
      _bubbleNotifier.value = true;
    }
    if (!widget.state.settings.reduceMotion && _centerCueNotifier.value != target.icon) {
      _centerCueNotifier.value = target.icon;
    }
  }

  void _onDockScrubEnd() {
    final target = _scrubTabNotifier.value;
    _cueTimer?.cancel();
    _scrubTabNotifier.value = null;
    if (target != null && target != _tab) {
      setState(() => _tab = target);
      if (!widget.state.settings.reduceMotion) {
        _pageAnim.forward(from: 0.45);
      }
    }
    _cueTimer = Timer(const Duration(milliseconds: 210), () {
      if (mounted) {
        _centerCueNotifier.value = null;
        _bubbleNotifier.value = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final reduce = widget.state.settings.reduceMotion;
    final activeIndex = _tabs.indexWhere((e) => e.id == _tab).clamp(0, _tabs.length - 1);
    final safeBottom = MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: _tab == 'beranda',
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tab != 'beranda') {
          _go('beranda');
        }
      },
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          bottom: false,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    // Header
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 74),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _titles[_tab] ?? 'Resonia',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.9, color: p.ink),
                              ),
                            ),
                            if (_tab == 'video') Plus3dButton(onPressed: _createNewProject),
                            if (_tab == 'poster') Plus3dButton(onPressed: _createNewPoster),
                          ],
                        ),
                      ),
                    ),

                    // Cached IndexedStack + lightweight compositor-only fade/scale + isolated scrub cue
                    Expanded(
                      child: Stack(
                        children: [
                          ValueListenableBuilder<String?>(
                            valueListenable: _scrubTabNotifier,
                            builder: (_, scrubId, child) => AnimatedOpacity(
                              opacity: scrubId != null ? 0.20 : 1.0,
                              duration: Duration(milliseconds: reduce ? 0 : 120),
                              child: child,
                            ),
                            child: FadeTransition(
                              opacity: _pageFade,
                              child: ScaleTransition(
                                scale: _pageScale,
                                child: IndexedStack(
                                  index: activeIndex,
                                  children: [
                                    RepaintBoundary(
                                      child: HomeTab(
                                        state: widget.state,
                                        onNewProject: _createNewProject,
                                        onGo: _go,
                                        onOpenProject: _openProject,
                                        onProjectMenu: (proj) => showProjectMenuSheet(context, widget.state, proj),
                                      ),
                                    ),
                                    RepaintBoundary(
                                      child: ProjectsTab(state: widget.state, onOpenProject: _openProject),
                                    ),
                                    RepaintBoundary(
                                      child: ExportsTab(state: widget.state),
                                    ),
                                    RepaintBoundary(
                                      child: PosterTab(
                                        state: widget.state,
                                        onNewPoster: _createNewPoster,
                                        onOpenPoster: _openPoster,
                                      ),
                                    ),
                                    RepaintBoundary(
                                      child: SettingsTab(state: widget.state),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (!reduce)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Center(
                                  child: ValueListenableBuilder<ResoniaIconType?>(
                                    valueListenable: _centerCueNotifier,
                                    builder: (_, cueIcon, __) => AnimatedOpacity(
                                      opacity: cueIcon != null ? 1.0 : 0.0,
                                      duration: const Duration(milliseconds: 120),
                                      child: AnimatedScale(
                                        scale: cueIcon != null ? 1.0 : 0.84,
                                        duration: const Duration(milliseconds: 140),
                                        curve: Curves.easeOutCubic,
                                        child: Container(
                                          width: 78,
                                          height: 78,
                                          decoration: BoxDecoration(
                                            color: p.surface.withOpacity(0.75),
                                            borderRadius: BorderRadius.circular(24),
                                            border: Border.all(color: p.line.withOpacity(0.5)),
                                          ),
                                          child: Center(
                                            child: ResoniaIcon(
                                              cueIcon ?? ResoniaIconType.home,
                                              size: 38,
                                              color: p.ink.withOpacity(0.45),
                                              strokeWidth: 2.0,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Floating Icon-Only Bottom Navigation Dock (isolated RepaintBoundary & ValueListenableBuilder)
              Positioned(
                left: 20,
                right: 20,
                bottom: 14 + safeBottom,
                child: RepaintBoundary(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: LayoutBuilder(
                        builder: (_, box) {
                          final dockW = box.maxWidth;
                          const innerPad = 6.0;
                          final trackW = (dockW - innerPad * 2).clamp(120.0, 520.0);
                          final slotW = trackW / _tabs.length;
                          final indicatorW = (slotW - 12.0).clamp(40.0, 74.0);
                          const bubbleW = 96.0;

                          return ListenableBuilder(
                            listenable: Listenable.merge([_scrubTabNotifier, _bubbleNotifier]),
                            builder: (_, __) {
                              final scrubId = _scrubTabNotifier.value;
                              final bubbleOn = _bubbleNotifier.value;
                              final visId = scrubId ?? _tab;
                              final visIdx = _tabs.indexWhere((e) => e.id == visId).clamp(0, _tabs.length - 1);
                              final visMeta = _tabs[visIdx];
                              final indicatorLeft = innerPad + visIdx * slotW + (slotW - indicatorW) / 2;
                              final bubbleLeft = (innerPad + (visIdx + 0.5) * slotW - bubbleW / 2)
                                  .clamp(4.0, dockW - bubbleW - 4.0)
                                  .toDouble();

                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  if (bubbleOn || scrubId != null)
                                    AnimatedPositioned(
                                      duration: Duration(milliseconds: reduce ? 0 : 120),
                                      curve: Curves.easeOutCubic,
                                      left: bubbleLeft,
                                      bottom: 66,
                                      child: IgnorePointer(
                                        child: Container(
                                          width: bubbleW,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                          decoration: BoxDecoration(
                                            color: p.isDark ? Colors.white : p.ink,
                                            borderRadius: BorderRadius.circular(999),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withOpacity(0.24),
                                                blurRadius: 12,
                                                offset: const Offset(0, 4),
                                              ),
                                            ],
                                          ),
                                          child: Text(
                                            visMeta.label,
                                            textAlign: TextAlign.center,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: p.isDark ? const Color(0xFF111113) : p.bg,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),

                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (d) => _onDockScrub(d.localPosition.dx - innerPad, trackW),
                                    onHorizontalDragUpdate: (d) => _onDockScrub(d.localPosition.dx - innerPad, trackW),
                                    onHorizontalDragEnd: (_) => _onDockScrubEnd(),
                                    onHorizontalDragCancel: _onDockScrubEnd,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: p.surface.withOpacity(0.96),
                                        borderRadius: BorderRadius.circular(28),
                                        border: Border.all(color: p.line.withOpacity(0.95), width: 1.2),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(p.isDark ? 0.48 : 0.14),
                                            blurRadius: 18,
                                            offset: const Offset(0, 8),
                                          ),
                                        ],
                                      ),
                                      padding: const EdgeInsets.symmetric(horizontal: innerPad, vertical: 6),
                                      child: Stack(
                                        children: [
                                          AnimatedPositioned(
                                            duration: Duration(milliseconds: reduce ? 0 : 140),
                                            curve: Curves.easeOutCubic,
                                            left: indicatorLeft - innerPad,
                                            top: 2,
                                            width: indicatorW,
                                            height: 40,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: p.ink.withOpacity(p.isDark ? 0.14 : 0.10),
                                                borderRadius: BorderRadius.circular(999),
                                              ),
                                            ),
                                          ),
                                          Row(
                                            children: _tabs.map((t) {
                                              return _NavBtn(
                                                btnKey: ValueKey('nav_${t.id}'),
                                                icon: t.icon,
                                                label: t.label,
                                                selected: visId == t.id,
                                                badgeCount: t.id == 'ekspor' ? widget.state.activeExportCount : 0,
                                                onTap: () => _go(t.id),
                                              );
                                            }).toList(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  final Key btnKey;
  final ResoniaIconType icon;
  final String label;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _NavBtn({
    required this.btnKey,
    required this.icon,
    required this.label,
    required this.selected,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = ResoniaThemeScope.of(context);
    final color = selected ? p.ink : p.muted;
    return Expanded(
      child: Semantics(
        label: label,
        button: true,
        selected: selected,
        child: InkWell(
          key: btnKey,
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            height: 44,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedScale(
                    scale: selected ? 1.10 : 1.0,
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    child: ResoniaIcon(icon, size: 23, color: color, strokeWidth: selected ? 2.3 : 1.9),
                  ),
                  if (badgeCount > 0)
                    Positioned(
                      right: -8,
                      top: -5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                        decoration: BoxDecoration(
                          color: p.signal,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
