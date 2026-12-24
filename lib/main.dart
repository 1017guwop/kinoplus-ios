import 'dart:ui';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

import 'screens/main_shell.dart';
import 'screens/player_screen.dart';
import 'services/app_state.dart';
import 'services/audio_now_playing_service.dart';
import 'services/log_service.dart';
import 'services/storage_service.dart';
import 'theme/netflix_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Paměťový LRU limit pro ImageCache (120 MB / 250 položek), který udrží RAM pod 200 MB
  PaintingBinding.instance.imageCache.maximumSizeBytes = 120 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 250;

  // Globální zachycení nezachycených Flutter a systémových chyb do telemetrického logu
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    LogService.instance.logError(
      'FlutterError',
      details.exception,
      details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    LogService.instance.logError('PlatformDispatcher', error, stack);
    return true;
  };

  try {
    final session = await AudioSession.instance;
    await session.configure(AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playback,
      avAudioSessionCategoryOptions:
          AVAudioSessionCategoryOptions.allowAirPlay |
              AVAudioSessionCategoryOptions.allowBluetooth,
      avAudioSessionMode: AVAudioSessionMode.moviePlayback,
      avAudioSessionRouteSharingPolicy:
          AVAudioSessionRouteSharingPolicy.longFormVideo,
      avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
    ));
  } catch (_) {}

  await AudioNowPlayingService.instance.init();

  final appState = AppState();
  await appState.init();
  await StorageService.applyPreferredOrientation();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  runApp(KinoPlusApp(appState: appState));
}

class KinoPlusApp extends StatelessWidget {
  final AppState appState;

  const KinoPlusApp({super.key, required this.appState});

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      notifier: appState,
      child: MaterialApp(
        title: 'KinoPlus',
        debugShowCheckedModeBanner: false,
        theme: NetflixTheme.darkTheme,
        scrollBehavior: const CupertinoScrollBehavior(),
        builder: (context, child) => GlassScope(
          style: GlassStyle.clear,
          theme: GlassThemeData.dark(),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const _KinoPlusRootWithSplash(),
      ),
    );
  }
}

class _KinoPlusRootWithSplash extends StatefulWidget {
  const _KinoPlusRootWithSplash();

  @override
  State<_KinoPlusRootWithSplash> createState() =>
      _KinoPlusRootWithSplashState();
}

class _KinoPlusRootWithSplashState extends State<_KinoPlusRootWithSplash>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _ctrl;
  bool _splashRemoved = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _splashRemoved = true);
        }
      })
      ..forward();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt ??= DateTime.now();
      if (!PipController.instance.isAnyPipActive) {
        LogService.instance.pauseForBackground();
      }
    } else if (state == AppLifecycleState.resumed) {
      _pausedAt = null;
      if (!_splashRemoved && _ctrl.isCompleted && mounted) {
        setState(() => _splashRemoved = true);
      }
      // Po návratu potichu pokračujeme v aktuální relaci bez resetu obrazovky
      LogService.instance.resumeFromBackground();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const MainShell(),
        if (!_splashRemoved)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) {
                  final t = _ctrl.value;
                  final enterT = Curves.easeOutCubic.transform(
                    (t / 0.58).clamp(0.0, 1.0).toDouble(),
                  );
                  final exitT = Curves.easeOutCubic.transform(
                    ((t - 0.70) / 0.30).clamp(0.0, 1.0).toDouble(),
                  );

                  final blur = (1.0 - enterT) * 10.0;
                  final scale = 0.86 + (1.04 - 0.86) * enterT;
                  final layerOpacity = (1.0 - exitT).clamp(0.0, 1.0).toDouble();
                  final logoOpacity = enterT.clamp(0.0, 1.0).toDouble();

                  return Opacity(
                    opacity: layerOpacity,
                    child: ColoredBox(
                      color: const Color(0xFF0A0A0C),
                      child: Center(
                        child: Opacity(
                          opacity: logoOpacity,
                          child: Transform.scale(
                            scale: scale,
                            child: ImageFiltered(
                              imageFilter: ImageFilter.blur(
                                sigmaX: blur,
                                sigmaY: blur,
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Container(
                                    width: 156,
                                    height: 156,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFFE50914)
                                              .withValues(alpha: 0.24),
                                          blurRadius: 62,
                                          spreadRadius: 10,
                                        ),
                                        BoxShadow(
                                          color: const Color(0xFFFF7A00)
                                              .withValues(alpha: 0.14),
                                          blurRadius: 48,
                                          spreadRadius: 2,
                                        ),
                                      ],
                                    ),
                                  ),
                                  ClipPath(
                                    clipper: ShapeBorderClipper(
                                      shape: ContinuousRectangleBorder(
                                        borderRadius: BorderRadius.circular(64),
                                      ),
                                    ),
                                    child: SizedBox(
                                      width: 122,
                                      height: 122,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ShaderMask(
                                            shaderCallback: (rect) =>
                                                const RadialGradient(
                                              colors: [
                                                Colors.white,
                                                Colors.white,
                                                Color(0xB3FFFFFF),
                                                Colors.transparent,
                                              ],
                                              stops: [0.0, 0.56, 0.82, 1.0],
                                            ).createShader(rect),
                                            blendMode: BlendMode.dstIn,
                                            child: Image.asset(
                                              'assets/icon.png',
                                              fit: BoxFit.cover,
                                            ),
                                          ),
                                          DecoratedBox(
                                            decoration: BoxDecoration(
                                              gradient: RadialGradient(
                                                colors: [
                                                  Colors.transparent,
                                                  Colors.black
                                                      .withValues(alpha: 0.55),
                                                ],
                                                stops: const [0.60, 1.0],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}