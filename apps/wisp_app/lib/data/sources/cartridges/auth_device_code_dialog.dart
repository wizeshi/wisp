// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Modal dialog that guides the user through an RFC 8628 OAuth 2.0 Device
/// Authorization Flow and polls [tokenUrl] until approved, denied, expired, or
/// cancelled.
class AuthDeviceCodeDialog extends StatefulWidget {
  final String title;
  final String userCode;
  final String verificationUri;
  final String? verificationUriComplete;
  final String tokenUrl;
  final String deviceCode;
  final String clientId;
  final int intervalSecs;
  final int expiresInSecs;
  final String userAgent;
  final String? description;
  final String? clientToken;
  final String? dpopPrivateKeyHex;
  final String? dpopPublicKey;

  const AuthDeviceCodeDialog({
    super.key,
    required this.title,
    required this.userCode,
    required this.verificationUri,
    this.verificationUriComplete,
    required this.tokenUrl,
    required this.deviceCode,
    required this.clientId,
    this.intervalSecs = 5,
    this.expiresInSecs = 300,
    this.userAgent = 'wisp',
    this.description,
    this.clientToken,
    this.dpopPrivateKeyHex,
    this.dpopPublicKey,
  });

  @visibleForTesting
  static Future<String> createDpopProofInIsolate({
    required String privateKeyHex,
    required String publicKeyB64Url,
    required String url,
    String? nonce,
  }) {
    return Isolate.run(
      () => JumoCryptoUtils.createDpopProof(
        privateKeyHex: privateKeyHex,
        publicKeyB64Url: publicKeyB64Url,
        method: 'POST',
        url: url,
        nonce: nonce,
      ),
    );
  }

  @override
  State<AuthDeviceCodeDialog> createState() => _AuthDeviceCodeDialogState();
}

class _AuthDeviceCodeDialogState extends State<AuthDeviceCodeDialog> {
  late int _remainingSecs;
  late Duration _pollInterval;
  Timer? _countdownTimer;
  bool _disposed = false;
  bool _copied = false;
  String? _statusMessage;
  bool _terminalError = false;

  String get _targetUrl {
    final complete = widget.verificationUriComplete?.trim();
    if (complete != null && complete.isNotEmpty) return complete;
    return widget.verificationUri.trim();
  }

  @override
  void initState() {
    super.initState();
    _remainingSecs = widget.expiresInSecs.clamp(30, 3600);
    _pollInterval = Duration(seconds: widget.intervalSecs.clamp(2, 30));
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _terminalError) return;
      setState(() {
        if (_remainingSecs > 0) _remainingSecs--;
      });
    });
    unawaited(_openBrowser());
    unawaited(_pollLoop());
  }

  @override
  void dispose() {
    _disposed = true;
    _countdownTimer?.cancel();
    super.dispose();
  }

  Future<void> _openBrowser() async {
    final uri = Uri.tryParse(_targetUrl);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Headless or browser-less environments can still enter the code manually.
    }
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.userCode));
    if (!mounted) return;
    setState(() => _copied = true);
    Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _pollLoop() async {
    final deadline = DateTime.now().add(Duration(seconds: widget.expiresInSecs.clamp(30, 3600)));
    final body =
        'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code'
        '&device_code=${Uri.encodeQueryComponent(widget.deviceCode)}'
        '&client_id=${Uri.encodeQueryComponent(widget.clientId)}';

    String? dpopNonce;
    var useDpop = (widget.dpopPrivateKeyHex?.isNotEmpty ?? false) &&
        (widget.dpopPublicKey?.isNotEmpty ?? false);

    logger.i(
      '[AuthDeviceCodeDialog] Polling started '
      '(interval=${_pollInterval.inSeconds}s, expiresIn=${widget.expiresInSecs}s, dpop=$useDpop)',
    );

    Future<http.Response> sendTokenRequest() async {
      final req = http.Request('POST', Uri.parse(widget.tokenUrl))
        ..headers['Content-Type'] = 'application/x-www-form-urlencoded'
        ..headers['User-Agent'] = widget.userAgent
        ..headers['X-Client-Id'] = widget.clientId
        ..body = body;
      final clientToken = widget.clientToken;
      if (clientToken != null && clientToken.isNotEmpty) {
        req.headers['Client-Token'] = clientToken;
      }
      if (useDpop) {
        req.headers['DPoP'] = await AuthDeviceCodeDialog.createDpopProofInIsolate(
          privateKeyHex: widget.dpopPrivateKeyHex!,
          publicKeyB64Url: widget.dpopPublicKey!,
          url: widget.tokenUrl,
          nonce: dpopNonce,
        );
      }
      final streamed = await AppHttpClient.instance.send(
        req,
        timeout: const Duration(seconds: 20),
      );
      return http.Response.fromStream(streamed);
    }

    Map<String, dynamic> decodeBody(String text) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          return decoded.cast<String, dynamic>();
        }
      } catch (_) {}
      return const {};
    }

    while (!_disposed && mounted) {
      await Future<void>.delayed(_pollInterval);
      if (_disposed || !mounted) return;
      if (DateTime.now().isAfter(deadline)) {
        _setTerminal(context.l10n.authCodeExpired);
        return;
      }

      try {
        var res = await sendTokenRequest();
        if (_disposed || !mounted) return;

        var headerNonce = res.headers['dpop-nonce'];
        if (headerNonce != null && headerNonce.isNotEmpty) {
          dpopNonce = headerNonce;
        }
        var json = decodeBody(res.body);
        var errCode = json['error']?.toString() ?? '';

        for (var attempt = 0; attempt < 2; attempt++) {
          if (!useDpop ||
              (res.statusCode != 400 && res.statusCode != 401) ||
              errCode != 'use_dpop_nonce' ||
              dpopNonce == null ||
              dpopNonce.isEmpty) {
            break;
          }
          logger.d(
            '[AuthDeviceCodeDialog] Retrying poll with server dpop-nonce '
            '(status=${res.statusCode}, attempt=${attempt + 1})',
          );
          res = await sendTokenRequest();
          if (_disposed || !mounted) return;
          headerNonce = res.headers['dpop-nonce'];
          if (headerNonce != null && headerNonce.isNotEmpty) {
            dpopNonce = headerNonce;
          }
          json = decodeBody(res.body);
          errCode = json['error']?.toString() ?? '';
        }

        if (res.statusCode == 200) {
          final accessToken = json['access_token']?.toString() ?? '';
          final refreshToken = json['refresh_token']?.toString() ?? '';
          final tokenType = json['token_type']?.toString() ?? 'Bearer';
          if (accessToken.isNotEmpty) {
            final dpopBound = tokenType.toLowerCase() == 'dpop';
            logger.i(
              '[AuthDeviceCodeDialog] Token granted '
              '(tokenType=$tokenType, dpopUsed=$useDpop, dpopBound=$dpopBound, '
              'hasDpopNonce=${dpopNonce != null && dpopNonce.isNotEmpty})',
            );
            Navigator.of(context).pop(<String, dynamic>{
              'accessToken': accessToken,
              'refreshToken': refreshToken,
              'expiresIn': (json['expires_in'] as num?)?.toInt() ?? 3600,
              'scope': json['scope']?.toString() ?? '',
              'tokenType': tokenType,
              'username': json['username']?.toString() ?? '',
              'dpopNonce': dpopNonce ?? '',
              'dpopUsed': useDpop,
            });
            return;
          }
          logger.e('[AuthDeviceCodeDialog] HTTP 200 missing access_token: ${res.body}');
          _setTerminal(context.l10n.authMissingAccessToken);
          return;
        }

        if (useDpop &&
            (res.statusCode == 400 || res.statusCode == 401) &&
            (errCode == 'invalid_dpop_proof' ||
                errCode == 'invalid_request' ||
                errCode == 'use_dpop_nonce')) {
          logger.w(
            '[AuthDeviceCodeDialog] DPoP rejected on device_code '
            '(HTTP ${res.statusCode}, error=$errCode, desc=${json['error_description']}); '
            'falling back to plain bearer',
          );
          useDpop = false;
          dpopNonce = null;
          continue;
        }

        switch (errCode) {
          case 'authorization_pending':
            continue;
          case 'slow_down':
            _pollInterval += const Duration(seconds: 5);
            logger.d(
              '[AuthDeviceCodeDialog] Server requested slow_down; '
              'new interval=${_pollInterval.inSeconds}s',
            );
            continue;
          case 'expired_token':
            logger.w(
              '[AuthDeviceCodeDialog] Authorization failed '
              '(HTTP ${res.statusCode}, error=$errCode, desc=${json['error_description']})',
            );
            _setTerminal(context.l10n.authCodeExpired);
            return;
          case 'access_denied':
            logger.w(
              '[AuthDeviceCodeDialog] Authorization failed '
              '(HTTP ${res.statusCode}, error=$errCode, desc=${json['error_description']})',
            );
            _setTerminal(context.l10n.authAccessDenied);
            return;
          default:
            if (res.statusCode == 408 || res.statusCode == 429 || res.statusCode >= 500) {
              logger.w(
                '[AuthDeviceCodeDialog] Transient poll failure '
                '(HTTP ${res.statusCode}, error=$errCode, desc=${json['error_description']}); retrying',
              );
              continue;
            }
            logger.w(
              '[AuthDeviceCodeDialog] Terminal poll failure '
              '(HTTP ${res.statusCode}, error=$errCode, desc=${json['error_description']})',
            );
            _setTerminal(
              json['error_description']?.toString() ??
                  context.l10n.authFailedHttp(res.statusCode),
            );
            return;
        }
      } catch (e, st) {
        logger.w(
          '[AuthDeviceCodeDialog] Poll request error: $e',
          error: e,
          stackTrace: st,
        );
        // Retry transient network errors until the code expires.
        continue;
      }
    }
  }

  void _setTerminal(String message) {
    if (!mounted) return;
    _countdownTimer?.cancel();
    setState(() {
      _terminalError = true;
      _statusMessage = message;
    });
  }

  String _formatCountdown(int secs) {
    final m = secs ~/ 60;
    final s = secs % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      backgroundColor: colors.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      title: Text(
        widget.title,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: WispSingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.description ?? context.l10n.authDeviceCodeInstructions,
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: SelectableText(
                        widget.userCode,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 3,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    GenericTextButton(
                      onPressed: _copyCode,
                      child: Text(
                        _copied ? context.l10n.authCopied : context.l10n.authCopy,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.verificationUri,
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              if (_terminalError)
                Text(
                  _statusMessage ?? context.l10n.authFailed,
                  style: TextStyle(color: colorScheme.error, fontSize: 13),
                )
              else
                Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.l10n.authWaitingApproval(
                          _formatCountdown(_remainingSecs),
                        ),
                        style: TextStyle(color: colors.textSecondary, fontSize: 13),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        GenericTextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: Text(
            context.l10n.commonCancel,
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
        if (!_terminalError)
          GenericElevatedButton(
            onPressed: _openBrowser,
            child: Text(context.l10n.authOpenBrowser),
          ),
      ],
    );
  }
}
