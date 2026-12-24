import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'liquid_glass.dart';

Future<void> showTrailerPlayerModal(
  BuildContext context, {
  required String trailerKey,
  required String title,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => _TrailerPlayerModal(
        trailerKey: trailerKey,
        title: title,
      ),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

class _TrailerPlayerModal extends StatefulWidget {
  final String trailerKey;
  final String title;

  const _TrailerPlayerModal({
    required this.trailerKey,
    required this.title,
  });

  @override
  State<_TrailerPlayerModal> createState() => _TrailerPlayerModalState();
}

class _TrailerPlayerModalState extends State<_TrailerPlayerModal> {
  late final WebViewController _webCtrl;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final safeKey =
        widget.trailerKey.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
  <style>
    html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
    iframe { position: absolute; top: 0; left: 0; width: 100%; height: 100%; border: 0; }
  </style>
</head>
<body>
  <iframe
    src="https://www.youtube-nocookie.com/embed/$safeKey?autoplay=1&playsinline=1&rel=0&modestbranding=1&iv_load_policy=3"
    allow="autoplay; encrypted-media; fullscreen; picture-in-picture"
    allowfullscreen
    playsinline>
  </iframe>
</body>
</html>
''';

    _webCtrl = WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadHtmlString(html, baseUrl: 'https://www.youtube-nocookie.com');
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final outerRadius = BorderRadius.circular(24);
    final videoRadius = BorderRadius.circular(16);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Center(
            child: GestureDetector(
              onTap: () {},
              child: SizedBox(
                width: isLandscape ? mq.size.width * 0.84 : mq.size.width - 20,
                child: ClipRRect(
                  borderRadius: outerRadius,
                  child: GlassSurface(
                    borderRadius: outerRadius,
                    padding: EdgeInsets.zero,
                    style: GlassStyle.clear,
                    shareBackdrop: false,
                    rim: false,
                    edge: false,
                    shadows: const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 34,
                        offset: Offset(0, 12),
                      ),
                    ],
                    child: ColoredBox(
                      color: const Color(0xC80E0E14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 13, 12, 11),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Trailer • ${widget.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                LiquidGlassIconButton(
                                  icon: CupertinoIcons.xmark,
                                  size: 32,
                                  iconSize: 14,
                                  onTap: () => Navigator.of(context).pop(),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                            child: ClipRRect(
                              borderRadius: videoRadius,
                              child: AspectRatio(
                                aspectRatio: 16.0 / 9.0,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(
                                      color: Colors.black,
                                      child: WebViewWidget(controller: _webCtrl),
                                    ),
                                    if (_loading)
                                      const Center(
                                        child: CupertinoActivityIndicator(
                                          radius: 14,
                                        ),
                                      ),
                                  ],
                                ),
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
          ),
        ),
      ),
    );
  }
}