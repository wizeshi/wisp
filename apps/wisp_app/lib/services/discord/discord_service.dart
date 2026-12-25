// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/discord/discord_activity_mapper.dart';
import 'package:wisp/services/discord/discord_token_manager.dart';
import 'package:wisp/services/system/connectivity_service.dart';
import 'package:wisp_discord_sdk/wisp_discord_sdk.dart';

/// High-level connection state for wisp's Discord Social SDK integration.
enum DiscordConnectionState {
  unlinked,
  authorizing,
  connecting,
  connected,
  offline,
  sessionExpired,
}

class _PlaybackSnapshot {
  final GenericSong track;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final String? contextId;

  const _PlaybackSnapshot({
    required this.track,
    required this.isPlaying,
    required this.position,
    required this.duration,
    this.contextId,
  });
}

/// Cross-platform Discord Rich Presence and account-linking coordinator backed by
/// the Discord Social SDK (`wisp_discord_sdk`).
class DiscordService extends ChangeNotifier {
  DiscordService._();

  static final DiscordService instance = DiscordService._();

  static const int clientId = 1467666801369288923;
  static const Duration _pauseGraceDuration = Duration(minutes: 5);

  final DiscordTokenManager _tokenManager = DiscordTokenManager();
  final DiscordActivityMapper _activityMapper = DiscordActivityMapper();

  DiscordClient? _client;
  DiscordStoredSession? _session;
  PreferencesProvider? _preferences;

  StreamSubscription<DiscordStatusEvent>? _statusSub;
  StreamSubscription<DiscordLogEvent>? _logSub;
  StreamSubscription<void>? _tokenExpiredSub;
  StreamSubscription<bool>? _connectivitySub;

  Timer? _pauseGraceTimer;
  _PlaybackSnapshot? _lastPlaybackSnapshot;
  Future<bool>? _refreshInFlight;

  bool _initialized = false;
  bool _disposed = false;
  bool _sessionExpired = false;
  bool _allowWispSchemeButtons = true;
  String? _lastError;
  DiscordConnectionState _connectionState = DiscordConnectionState.unlinked;
  DiscordClientStatus _sdkStatus = DiscordClientStatus.disconnected;

  bool get isSupportedPlatform =>
      Platform.isWindows ||
      Platform.isLinux ||
      Platform.isMacOS ||
      Platform.isAndroid ||
      Platform.isIOS;

  DiscordConnectionState get connectionState => _connectionState;
  DiscordClientStatus get sdkStatus => _sdkStatus;
  DiscordUser? get currentUser => _session?.user;
  bool get isLinked => _session != null && _session!.hasTokens;
  bool get isConnected =>
      isLinked &&
      _sdkStatus == DiscordClientStatus.ready &&
      _connectionState == DiscordConnectionState.connected;
  bool get isAuthorizing =>
      _connectionState == DiscordConnectionState.authorizing;
  bool get sessionExpired => _sessionExpired;
  bool get isPresenceEnabled => _preferences?.discordPresenceEnabled ?? true;
  String? get lastError => _lastError;

  @visibleForTesting
  bool get isNativeClientInitialized => _client != null;

  /// Performs lightweight Dart-only initialization (loads saved session and
  /// subscribes to connectivity). The native Discord Social SDK DLL/dylib and
  /// its 50 Hz callback thread are loaded lazily only when linked + enabled or
  /// when the user begins account linking.
  Future<void> initialize() async {
    if (_initialized || _disposed || !isSupportedPlatform) return;

    try {
      _connectivitySub ??= ConnectivityService.instance.onConnectivityChanged
          .listen(_handleConnectivityChanged);

      _session = await _tokenManager.load();
      _initialized = true;

      if (_session != null && _session!.hasTokens) {
        if (!ConnectivityService.instance.isOnline) {
          _setConnectionState(DiscordConnectionState.offline);
        } else if (isPresenceEnabled) {
          unawaited(_connectWithSavedSession());
        } else {
          _setConnectionState(DiscordConnectionState.unlinked);
        }
      } else {
        _setConnectionState(DiscordConnectionState.unlinked);
      }
    } catch (e) {
      logger.w('[Services/Discord] Initialization failed: $e');
      _lastError = e.toString();
      _initialized = false;
      notifyListeners();
    }
  }

  DiscordClient? _ensureNativeInitialized() {
    if (_disposed || !isSupportedPlatform) return null;
    final existing = _client;
    if (existing != null) return existing;

    final client = DiscordClient();
    client.initialize(clientId);
    _client = client;

    _statusSub = client.onStatusChanged.listen(_handleSdkStatus);
    _logSub = client.onLog.listen(_handleSdkLog);
    _tokenExpiredSub = client.onTokenExpired.listen((_) {
      unawaited(_refreshAccessToken());
    });
    return client;
  }

  Future<void> _disposeNativeClient() async {
    final statusSub = _statusSub;
    final logSub = _logSub;
    final tokenExpiredSub = _tokenExpiredSub;
    _statusSub = null;
    _logSub = null;
    _tokenExpiredSub = null;

    await statusSub?.cancel();
    await logSub?.cancel();
    await tokenExpiredSub?.cancel();

    final client = _client;
    _client = null;
    _sdkStatus = DiscordClientStatus.disconnected;
    if (client != null) {
      try {
        client.clearActivity();
      } catch (_) {}
      try {
        client.disconnect();
      } catch (_) {}
      client.dispose();
    }
  }

  /// Binds [PreferencesProvider] so toggling presence immediately updates
  /// Discord connectivity and presence state.
  void bindPreferences(PreferencesProvider preferences) {
    if (identical(_preferences, preferences)) return;
    _preferences?.removeListener(_onPreferencesChanged);
    _preferences = preferences;
    _preferences?.addListener(_onPreferencesChanged);
    _onPreferencesChanged();
  }

  void _onPreferencesChanged() {
    if (_disposed || !_initialized) return;

    if (!isPresenceEnabled) {
      _pauseGraceTimer?.cancel();
      _pauseGraceTimer = null;
      if (_client != null) {
        unawaited(_disposeNativeClient());
      }
      notifyListeners();
    } else if (isLinked && _sdkStatus == DiscordClientStatus.disconnected) {
      unawaited(ensureConnected());
    }
  }

  /// Launches Discord OAuth2 PKCE account linking.
  Future<void> linkAccount() async {
    if (_disposed) return;
    if (!_initialized) {
      await initialize();
    }
    final client = _ensureNativeInitialized();
    if (client == null) {
      throw StateError('Discord Social SDK is unavailable on this platform.');
    }

    _lastError = null;
    _sessionExpired = false;
    _setConnectionState(DiscordConnectionState.authorizing);

    try {
      final authResult = await client.authorize();
      final tokenResult = await client.getToken(
        code: authResult.code,
        codeVerifier: authResult.codeVerifier,
        redirectUri: authResult.redirectUri,
      );

      _session = await _tokenManager.saveTokenResult(tokenResult);
      await client.updateToken(
        accessToken: tokenResult.accessToken,
        tokenType: tokenResult.tokenType,
      );

      _setConnectionState(DiscordConnectionState.connecting);
      client.connect();

      await _republishIfActive();
    } catch (e) {
      if (e is DiscordSdkException && e.isAborted) {
        _setConnectionState(
          isLinked
              ? DiscordConnectionState.connected
              : DiscordConnectionState.unlinked,
        );
        return;
      }
      _lastError = e.toString();
      _setConnectionState(
        isLinked
            ? DiscordConnectionState.connected
            : DiscordConnectionState.unlinked,
      );
      rethrow;
    }
  }

  /// Cancels an in-flight OAuth2 authorization flow.
  void cancelLinking() {
    if (_connectionState != DiscordConnectionState.authorizing) return;
    _client?.abortAuthorize();
    _setConnectionState(
      isLinked
          ? DiscordConnectionState.connected
          : DiscordConnectionState.unlinked,
    );
  }

  /// Unlinks the user's Discord account, revoking tokens and clearing presence.
  Future<void> unlinkAccount() async {
    _pauseGraceTimer?.cancel();
    _pauseGraceTimer = null;
    _lastError = null;
    _sessionExpired = false;

    final tokenToRevoke = _session?.accessToken;
    _client?.clearActivity();

    if (tokenToRevoke != null &&
        tokenToRevoke.isNotEmpty &&
        _client != null &&
        ConnectivityService.instance.isOnline) {
      try {
        await _client!
            .revokeToken(tokenToRevoke)
            .timeout(const Duration(seconds: 2));
      } catch (e) {
        logger.d('[Services/Discord] RevokeToken best-effort failed: $e');
      }
    }

    await _disposeNativeClient();
    await _tokenManager.clear();
    _session = null;
    _setConnectionState(DiscordConnectionState.unlinked);
  }

  /// Ensures the SDK client is connected when linked, online, and enabled.
  Future<bool> ensureConnected() async {
    if (_disposed || !_initialized || !isLinked || !isPresenceEnabled) {
      return false;
    }
    if (isConnected) return true;
    if (!ConnectivityService.instance.isOnline) {
      _setConnectionState(DiscordConnectionState.offline);
      return false;
    }
    if (_sdkStatus == DiscordClientStatus.connecting ||
        _sdkStatus == DiscordClientStatus.connected ||
        _sdkStatus == DiscordClientStatus.reconnecting) {
      return false;
    }
    return _connectWithSavedSession();
  }

  /// Updates Rich Presence for the currently playing or paused track.
  Future<void> updatePresence({
    required GenericSong track,
    required bool isPlaying,
    required Duration position,
    required Duration duration,
    String? contextId,
  }) async {
    if (_disposed) return;

    _lastPlaybackSnapshot = _PlaybackSnapshot(
      track: track,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      contextId: contextId,
    );

    if (!_initialized || !isLinked || !isPresenceEnabled) {
      return;
    }

    if (!ConnectivityService.instance.isOnline) {
      _setConnectionState(DiscordConnectionState.offline);
      return;
    }

    if (isPlaying) {
      _pauseGraceTimer?.cancel();
      _pauseGraceTimer = null;

      if (!isConnected) {
        final ready = await ensureConnected();
        if (!ready && _sdkStatus != DiscordClientStatus.ready) {
          // Will republish automatically once Status::Ready fires.
          return;
        }
      }
    } else {
      if (!isConnected) return;
      _schedulePauseGraceTimeout();
    }

    await _sendActivityForSnapshot(_lastPlaybackSnapshot!);
  }

  /// Clears Rich Presence immediately and disconnects on mobile to save battery.
  Future<void> clearPresence() async {
    _pauseGraceTimer?.cancel();
    _pauseGraceTimer = null;
    _lastPlaybackSnapshot = null;

    if (!_initialized) return;
    _client?.clearActivity();
    if (isMobilePlatform) {
      _client?.disconnect();
    }
  }

  void _schedulePauseGraceTimeout() {
    _pauseGraceTimer?.cancel();
    _pauseGraceTimer = Timer(_pauseGraceDuration, () {
      if (_disposed) return;
      final snapshot = _lastPlaybackSnapshot;
      if (snapshot != null && snapshot.isPlaying) return;

      _client?.clearActivity();
      if (isMobilePlatform) {
        _client?.disconnect();
      }
    });
  }

  Future<void> _sendActivityForSnapshot(_PlaybackSnapshot snapshot) async {
    final client = _client;
    if (client == null || !isConnected) return;

    try {
      final activity = await _activityMapper.mapTrack(
        track: snapshot.track,
        isPlaying: snapshot.isPlaying,
        position: snapshot.position,
        duration: snapshot.duration,
        contextId: snapshot.contextId,
        includeWispSchemeButton: _allowWispSchemeButtons,
      );
      await client.setActivity(activity);
    } on DiscordSdkException catch (e) {
      if (e.isValidationError && _allowWispSchemeButtons) {
        logger.w(
          '[Services/Discord] Custom wisp:// button rejected by SDK; falling back to HTTPS-only links.',
        );
        _allowWispSchemeButtons = false;
        try {
          final fallbackActivity = await _activityMapper.mapTrack(
            track: snapshot.track,
            isPlaying: snapshot.isPlaying,
            position: snapshot.position,
            duration: snapshot.duration,
            contextId: snapshot.contextId,
            includeWispSchemeButton: false,
          );
          await client.setActivity(fallbackActivity);
        } catch (fallbackError) {
          logger.w(
            '[Services/Discord] Fallback setActivity failed: $fallbackError',
          );
        }
      } else {
        logger.w('[Services/Discord] setActivity failed: $e');
      }
    } catch (e) {
      logger.w('[Services/Discord] Unexpected setActivity error: $e');
    }
  }

  Future<bool> _connectWithSavedSession() async {
    var session = _session;
    if (session == null || !session.hasTokens || !isPresenceEnabled) {
      return false;
    }
    final client = _ensureNativeInitialized();
    if (client == null) return false;

    if (session.isExpiredOrNearExpiry) {
      final refreshed = await _refreshAccessToken();
      if (!refreshed) return false;
      session = _session;
      if (session == null) return false;
    }

    try {
      _setConnectionState(DiscordConnectionState.connecting);
      await client.updateToken(
        accessToken: session.accessToken,
        tokenType: session.tokenType,
      );
      client.connect();
      return _sdkStatus == DiscordClientStatus.ready;
    } catch (e) {
      logger.w('[Services/Discord] Failed to connect with saved token: $e');
      _lastError = e.toString();
      return false;
    }
  }

  Future<bool> _refreshAccessToken() {
    return _refreshInFlight ??= _doRefreshAccessToken().whenComplete(() {
      _refreshInFlight = null;
    });
  }

  Future<bool> _doRefreshAccessToken() async {
    final session = _session;
    if (session == null || session.refreshToken.isEmpty) {
      return false;
    }
    final client = _ensureNativeInitialized();
    if (client == null) {
      return false;
    }

    if (!ConnectivityService.instance.isOnline) {
      _setConnectionState(DiscordConnectionState.offline);
      return false;
    }

    try {
      final newTokens = await client.refreshToken(session.refreshToken);
      _session = await _tokenManager.saveTokenResult(
        newTokens,
        user: session.user,
      );
      await client.updateToken(
        accessToken: newTokens.accessToken,
        tokenType: newTokens.tokenType,
      );
      _sessionExpired = false;
      return true;
    } on DiscordSdkException catch (e) {
      logger.w(
        '[Services/Discord] Token refresh failed ($e); degrading silently.',
      );
      if (e.isAuthError || e.errorType == DiscordErrorType.httpError) {
        await _handleSilentSessionInvalidation();
      }
      return false;
    } catch (e) {
      logger.w('[Services/Discord] Unexpected token refresh error: $e');
      return false;
    }
  }

  Future<void> _handleSilentSessionInvalidation() async {
    _pauseGraceTimer?.cancel();
    _pauseGraceTimer = null;
    unawaited(_disposeNativeClient());
    await _tokenManager.clear();
    _session = null;
    _sessionExpired = true;
    _lastError = null;
    _setConnectionState(DiscordConnectionState.sessionExpired);
  }

  void _handleSdkStatus(DiscordStatusEvent event) {
    if (_disposed) return;
    _sdkStatus = event.status;

    if (event.hasError) {
      logger.w(
        '[Services/Discord] SDK status error: ${event.error.name} (${event.errorDetail})',
      );
      _lastError = '${event.error.name} (${event.errorDetail})';
    }

    switch (event.status) {
      case DiscordClientStatus.ready:
        _lastError = null;
        _sessionExpired = false;
        _setConnectionState(DiscordConnectionState.connected);
        _fetchAndCacheCurrentUser();
        unawaited(_republishIfActive());
        break;
      case DiscordClientStatus.connecting:
      case DiscordClientStatus.connected:
      case DiscordClientStatus.reconnecting:
      case DiscordClientStatus.httpWait:
        if (_connectionState != DiscordConnectionState.authorizing &&
            isLinked) {
          _setConnectionState(DiscordConnectionState.connecting);
        }
        break;
      case DiscordClientStatus.disconnecting:
      case DiscordClientStatus.disconnected:
        if (_connectionState == DiscordConnectionState.authorizing ||
            _connectionState == DiscordConnectionState.sessionExpired) {
          break;
        }
        if (!isLinked) {
          _setConnectionState(DiscordConnectionState.unlinked);
        } else if (!ConnectivityService.instance.isOnline) {
          _setConnectionState(DiscordConnectionState.offline);
        } else {
          // If an unexpected close happened with auth failure, try silent refresh once.
          if (event.error == DiscordClientError.connectionFailed &&
              _session != null) {
            unawaited(_refreshAccessToken());
          }
          notifyListeners();
        }
        break;
    }
  }

  void _fetchAndCacheCurrentUser() {
    final user = _client?.getCurrentUser();
    if (user == null || _session == null) return;
    if (_session!.user != user) {
      _session = _session!.copyWith(user: user);
      unawaited(_tokenManager.saveUser(user));
      notifyListeners();
    }
  }

  Future<void> _republishIfActive() async {
    final snapshot = _lastPlaybackSnapshot;
    if (snapshot == null || !isConnected || !isPresenceEnabled) return;
    if (!snapshot.isPlaying) return;
    await _sendActivityForSnapshot(snapshot);
  }

  void _handleConnectivityChanged(bool isOnline) {
    if (_disposed || !_initialized || !isLinked) return;
    if (!isOnline) {
      _setConnectionState(DiscordConnectionState.offline);
      return;
    }
    if (isPresenceEnabled && _sdkStatus == DiscordClientStatus.disconnected) {
      final snapshot = _lastPlaybackSnapshot;
      if (!isMobilePlatform || (snapshot != null && snapshot.isPlaying)) {
        unawaited(_connectWithSavedSession());
      }
    }
  }

  void _handleSdkLog(DiscordLogEvent event) {
    switch (event.severity) {
      case DiscordLogSeverity.error:
        logger.e('[DiscordSDK] ${event.message}');
        break;
      case DiscordLogSeverity.warning:
        logger.w('[DiscordSDK] ${event.message}');
        break;
      case DiscordLogSeverity.info:
      case DiscordLogSeverity.verbose:
        logger.d('[DiscordSDK] ${event.message}');
        break;
      case DiscordLogSeverity.none:
        break;
    }
  }

  void _setConnectionState(DiscordConnectionState next) {
    if (_connectionState == next) {
      notifyListeners();
      return;
    }
    _connectionState = next;
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    _pauseGraceTimer?.cancel();
    _pauseGraceTimer = null;
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    _preferences?.removeListener(_onPreferencesChanged);

    await _disposeNativeClient();
    _initialized = false;
    super.dispose();
  }
}
