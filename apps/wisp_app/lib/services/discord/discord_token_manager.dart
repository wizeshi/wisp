// Copyright © 2026 wizeshi

library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp_discord_sdk/wisp_discord_sdk.dart';

/// Persisted Discord OAuth2 token bundle and cached user profile.
class DiscordStoredSession {
  final String accessToken;
  final String refreshToken;
  final DiscordTokenType tokenType;
  final int expiresAtEpochMs;
  final DiscordUser? user;

  const DiscordStoredSession({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    required this.expiresAtEpochMs,
    this.user,
  });

  bool get hasTokens => accessToken.isNotEmpty && refreshToken.isNotEmpty;

  /// True when the access token is expired or within 5 minutes of expiry.
  bool get isExpiredOrNearExpiry {
    if (expiresAtEpochMs <= 0) return true;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return nowMs >= (expiresAtEpochMs - const Duration(minutes: 5).inMilliseconds);
  }

  DiscordStoredSession copyWith({
    String? accessToken,
    String? refreshToken,
    DiscordTokenType? tokenType,
    int? expiresAtEpochMs,
    DiscordUser? user,
  }) {
    return DiscordStoredSession(
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      tokenType: tokenType ?? this.tokenType,
      expiresAtEpochMs: expiresAtEpochMs ?? this.expiresAtEpochMs,
      user: user ?? this.user,
    );
  }
}

/// Manages secure persistence of Discord OAuth2 tokens and cached profile info.
class DiscordTokenManager {
  DiscordTokenManager({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            );

  static const _keyAccessToken = 'discord_sdk_access_token';
  static const _keyRefreshToken = 'discord_sdk_refresh_token';
  static const _keyTokenType = 'discord_sdk_token_type';
  static const _keyExpiresAtMs = 'discord_sdk_expires_at_ms';
  static const _keyUserProfile = 'discord_sdk_user_profile';

  final FlutterSecureStorage _storage;

  Future<DiscordStoredSession?> load() async {
    try {
      final results = await Future.wait([
        _storage.read(key: _keyAccessToken),
        _storage.read(key: _keyRefreshToken),
        _storage.read(key: _keyTokenType),
        _storage.read(key: _keyExpiresAtMs),
        _storage.read(key: _keyUserProfile),
      ]);

      final accessToken = results[0] ?? '';
      final refreshToken = results[1] ?? '';
      if (accessToken.isEmpty || refreshToken.isEmpty) {
        return null;
      }

      final tokenTypeValue = int.tryParse(results[2] ?? '') ?? 1;
      final expiresAtMs = int.tryParse(results[3] ?? '') ?? 0;

      DiscordUser? cachedUser;
      final userJson = results[4];
      if (userJson != null && userJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(userJson);
          if (decoded is Map<String, dynamic>) {
            cachedUser = DiscordUser.fromJson(decoded);
          }
        } catch (_) {}
      }

      return DiscordStoredSession(
        accessToken: accessToken,
        refreshToken: refreshToken,
        tokenType: DiscordTokenType.fromValue(tokenTypeValue),
        expiresAtEpochMs: expiresAtMs,
        user: cachedUser,
      );
    } catch (e) {
      logger.w('[Services/DiscordTokens] Failed to load session: $e');
      return null;
    }
  }

  Future<DiscordStoredSession> saveTokenResult(
    DiscordTokenResult result, {
    DiscordUser? user,
  }) async {
    final expiresAtEpochMs = DateTime.now().millisecondsSinceEpoch +
        (result.expiresIn > 0 ? result.expiresIn * 1000 : 3600 * 1000);

    await Future.wait([
      _storage.write(key: _keyAccessToken, value: result.accessToken),
      _storage.write(key: _keyRefreshToken, value: result.refreshToken),
      _storage.write(
        key: _keyTokenType,
        value: result.tokenType.value.toString(),
      ),
      _storage.write(
        key: _keyExpiresAtMs,
        value: expiresAtEpochMs.toString(),
      ),
      if (user != null)
        _storage.write(key: _keyUserProfile, value: jsonEncode(user.toJson())),
    ]);

    return DiscordStoredSession(
      accessToken: result.accessToken,
      refreshToken: result.refreshToken,
      tokenType: result.tokenType,
      expiresAtEpochMs: expiresAtEpochMs,
      user: user,
    );
  }

  Future<void> saveUser(DiscordUser user) async {
    try {
      await _storage.write(
        key: _keyUserProfile,
        value: jsonEncode(user.toJson()),
      );
    } catch (e) {
      logger.w('[Services/DiscordTokens] Failed to save user profile: $e');
    }
  }

  Future<void> clear() async {
    try {
      await Future.wait([
        _storage.delete(key: _keyAccessToken),
        _storage.delete(key: _keyRefreshToken),
        _storage.delete(key: _keyTokenType),
        _storage.delete(key: _keyExpiresAtMs),
        _storage.delete(key: _keyUserProfile),
      ]);
    } catch (e) {
      logger.w('[Services/DiscordTokens] Failed to clear session: $e');
    }
  }
}
