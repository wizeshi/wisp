// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:zikzak_inappwebview/zikzak_inappwebview.dart';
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
  InAppWebViewController? _controller;
  final CookieManager _cookieManager = CookieManager.instance();
  bool _isLoading = true;
  bool _hasPopped = false;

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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                'Done',
                style: TextStyle(color: context.colors.textPrimary),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Stack(
            children: [
              InAppWebView(
                initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
                initialSettings: InAppWebViewSettings(
                  userAgent:
                      isDesktopPlatform 
                      ? "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36"
                      : "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/156.0.0.0 Mobile Safari/537.36",
                  thirdPartyCookiesEnabled: true,
                  javaScriptEnabled: true,
                  domStorageEnabled: true,
                  safeBrowsingEnabled: true,
                ),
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
              ),
              if (_isLoading) const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
      ),
    );
  }
}
