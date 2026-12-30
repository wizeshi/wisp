// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:zikzak_inappwebview/zikzak_inappwebview.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Generic in-app webview modal for cartridge authentication (OAuth, cookie capture, etc.).
class AuthWebviewDialog extends StatefulWidget {
  final String initialUrl;
  final String title;
  final List<String> targetCookies;
  final String? redirectUrlPrefix;
  final String? requiredHost;
  final List<String> cookieUrls;

  const AuthWebviewDialog({
    super.key,
    required this.initialUrl,
    this.title = 'Login',
    this.targetCookies = const [],
    this.redirectUrlPrefix,
    this.requiredHost,
    this.cookieUrls = const [],
  });

  @override
  State<AuthWebviewDialog> createState() => _AuthWebviewDialogState();
}

class _AuthWebviewDialogState extends State<AuthWebviewDialog> {
  static const MethodChannel _windowsWebviewChannel =
      MethodChannel('io.jns.webview.win');
  static Timer? _windowsHostDisposeTimer;
  static int _activeDialogCount = 0;

  InAppWebViewController? _controller;
  final CookieManager _cookieManager = CookieManager.instance();
  bool _isLoading = true;
  bool _hasPopped = false;

  @override
  void initState() {
    super.initState();
    _activeDialogCount++;
    _windowsHostDisposeTimer?.cancel();
    _windowsHostDisposeTimer = null;
  }

  void _popWithResult(Map<String, dynamic>? result) {
    if (_hasPopped || !mounted) return;
    _hasPopped = true;

    // Do NOT invoke _controller?.stopLoading() here, as calling Stop() during native
    // NavigationCompleted event handlers can corrupt WebView2 COM state on Windows.
    // Defer the Navigator pop so that the native event callback completes before disposal,
    // and schedule a frame in case Flutter's scheduler is idle after an async channel call.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) {
        Navigator.of(context).pop(result);
      } else {
        _hasPopped = false;
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<Map<String, String>> _collectCookiesForCurrentUrl() async {
    if (_hasPopped) return {};
    try {
      final uri = await _controller?.getUrl();
      if (_hasPopped) return {};
      final urlsToQuery = <WebUri>[
        for (final extra in widget.cookieUrls) WebUri(extra),
        uri ?? WebUri(widget.initialUrl),
      ];

      final Map<String, String> map = {};
      for (final u in urlsToQuery) {
        final cookies = await _cookieManager.getCookies(url: u);
        for (final c in cookies) {
          final value = c.value?.trim();
          if (c.name.isNotEmpty && value != null && value.isNotEmpty) {
            map[c.name] = value;
          }
        }
      }
      return map;
    } catch (e) {
      logger.d('[AuthWebviewDialog] Failed to collect cookies: $e');
      return {};
    }
  }

  void _checkConditions(Map<String, String> cookies, String? currentUrl) {
    if (_hasPopped || !mounted) return;

    if (widget.requiredHost != null && currentUrl != null) {
      try {
        final uri = Uri.parse(currentUrl);
        if (!uri.host.toLowerCase().contains(widget.requiredHost!.toLowerCase())) {
          return;
        }
      } catch (_) {
        return;
      }
    }

    // 1. Check target cookies condition
    if (widget.targetCookies.isNotEmpty) {
      final hasAllTargets = widget.targetCookies.every(
        (target) => cookies.containsKey(target) && cookies[target]!.isNotEmpty,
      );
      if (hasAllTargets) {
        final sortedKeys = cookies.keys.toList()..sort();
        logger.i(
          '[AuthWebviewDialog] Target cookies captured successfully: ${widget.targetCookies} '
          '(count=${cookies.length}, keys=$sortedKeys)',
        );
        _popWithResult({'cookies': cookies});
        return;
      }
    }

    // 2. Check redirect URL prefix condition
    if (widget.redirectUrlPrefix != null && currentUrl != null) {
      if (currentUrl.startsWith(widget.redirectUrlPrefix!)) {
        logger.i('[AuthWebviewDialog] Reached redirect URL: $currentUrl');
        _popWithResult({'url': currentUrl, 'cookies': cookies});
        return;
      }
    }
  }

  @override
  void dispose() {
    _hasPopped = true;
    if (_activeDialogCount > 0) {
      _activeDialogCount--;
    }
    if (Platform.isWindows && _activeDialogCount == 0) {
      _windowsHostDisposeTimer?.cancel();
      _windowsHostDisposeTimer = Timer(const Duration(seconds: 5), () {
        _windowsHostDisposeTimer = null;
        if (_activeDialogCount == 0) {
          unawaited(
            _windowsWebviewChannel
                .invokeMethod<void>('disposeHost')
                .catchError((_) {}),
          );
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uiScale = WispUiScaleScope.scaleOf(context);
    final isApple = Platform.isMacOS || Platform.isIOS;

    final webViewSettings = InAppWebViewSettings(
      userAgent: isApple
          ? null
          : isDesktopPlatform
              ? 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36'
              : 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/156.0.0.0 Mobile Safari/537.36',
      applicationNameForUserAgent: Platform.isMacOS
          ? 'Version/18.3 Safari/605.1.15'
          : Platform.isIOS
              ? 'Version/18.3 Mobile/15E148 Safari/604.1'
              : null,
      thirdPartyCookiesEnabled: true,
      javaScriptEnabled: true,
      domStorageEnabled: true,
      safeBrowsingEnabled: true,
    );

    final webView = InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
      initialSettings: webViewSettings,
      onWebViewCreated: (controller) {
        _controller = controller;
      },
      onLoadStop: (controller, url) async {
        if (_hasPopped) return;
        setState(() => _isLoading = false);
        if (url == null) return;
        final cookies = await _collectCookiesForCurrentUrl();
        _checkConditions(cookies, url.toString());
      },
      onConsoleMessage: (controller, message) {
        logger.d('[AuthWebviewDialog] ${message.message}');
      },
    );

    // WispScaledWidgetsBinding scales the Flutter viewport DPR on desktop.
    // On macOS, AppKitView (WKWebView) visual layer and mouse hit-testing
    // diverge whenever uiScale != 1.0, so neutralize the scale back to 1.0x.
    final Widget webViewWidget =
        Platform.isMacOS && (uiScale - 1.0).abs() > 1e-6
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final unscaledWidth = constraints.maxWidth * uiScale;
                  final unscaledHeight = constraints.maxHeight * uiScale;
                  return OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: unscaledWidth,
                    maxWidth: unscaledWidth,
                    minHeight: unscaledHeight,
                    maxHeight: unscaledHeight,
                    child: Transform.scale(
                      scale: 1.0 / uiScale,
                      alignment: Alignment.topLeft,
                      child: webView,
                    ),
                  );
                },
              )
            : webView;

    return PopScope(
      canPop: !_hasPopped,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _hasPopped = true;
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            GenericTextButton(
              onPressed: () async {
                if (_hasPopped) return;
                final cookies = await _collectCookiesForCurrentUrl();
                if (!context.mounted) return;
                _popWithResult(cookies.isNotEmpty ? {'cookies': cookies} : null);
              },
              child: Text(
                context.l10n.commonDone,
                style: TextStyle(color: context.colors.textPrimary),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Stack(
            children: [
              webViewWidget,
              if (_isLoading) const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
      ),
    );
  }
}
