import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/main_shell.dart';
import 'services/app_state.dart';
import 'services/storage_service.dart';
import 'theme/netflix_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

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
        home: const MainShell(),
      ),
    );
  }
}