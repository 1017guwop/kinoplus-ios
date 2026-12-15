import 'dart:ui';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/main_shell.dart';
import 'services/app_state.dart';
import 'services/audio_now_playing_service.dart';
import 'services/storage_service.dart';
import 'theme/netflix_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(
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
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _splashRemoved = false;

  @override
  void initState() {
    super.initState();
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
  void dispose() {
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
                  // 0.0 -> 0.58: vynoření z rozmazání a přiblížení (0.88 -> 1.03)
                  final enterT = Curves.easeOutCubic.transform(
                    (t / 0.58).clamp(0.0, 1.0),
                  );
                  // 0.70 -> 1.0: plynulé rozplynutí splash vrstvy
                  final exitT = Curves.easeOutCubic.transform(
                    ((t - 0.70) / 0.30).clamp(0.0, 1.0),
                  );

                  final blur = (1.0 - enterT) * 10.0;
                  final scale = 0.88 + (1.03 - 0.88) * enterT;
                  final layerOpacity = (1.0 - exitT).clamp(0.0, 1.0);
                  final logoOpacity = enterT.clamp(0.0, 1.0);

                  return Opacity(
                    opacity: layerOpacity,
                    child: ColoredBox(
                      color: const Color(0xFF000000),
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
                                    width: 190,
                                    height: 70,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFFE50914)
                                              .withValues(alpha: 0.32),
                                          blurRadius: 48,
                                          spreadRadius: 8,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: 'KINO',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 44,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: -1.6,
                                            decoration: TextDecoration.none,
                                          ),
                                        ),
                                        TextSpan(
                                          text: '+',
                                          style: TextStyle(
                                            color: Color(0xFFE50914),
                                            fontSize: 48,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: -1.0,
                                            decoration: TextDecoration.none,
                                            shadows: [
                                              Shadow(
                                                color: Color(0xAAE50914),
                                                blurRadius: 22,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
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