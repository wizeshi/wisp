// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'ffi/bindings.dart';
import 'ffi/types.dart';
import 'models/discord_activity.dart';
import 'models/discord_auth.dart';
import 'models/discord_status.dart';
import 'models/discord_user.dart';

/// High-level Dart client wrapping the native Discord Social SDK bridge.
class DiscordClient {
  DiscordClient({DiscordBridgeBindings? bindings})
      : _bindings = bindings ?? DiscordBridgeBindings.open();

  final DiscordBridgeBindings _bindings;

  bool _initialized = false;
  bool _disposed = false;
  int _nextRequestId = 1;

  final Map<int, Completer<DiscordAuthResult>> _pendingAuth = {};
  final Map<int, Completer<DiscordTokenResult>> _pendingTokens = {};
  final Map<int, Completer<void>> _pendingResults = {};

  final StreamController<DiscordStatusEvent> _statusController =
      StreamController<DiscordStatusEvent>.broadcast();
  final StreamController<DiscordLogEvent> _logController =
      StreamController<DiscordLogEvent>.broadcast();
  final StreamController<void> _tokenExpiredController =
      StreamController<void>.broadcast();

  NativeCallable<WispDiscordStatusCallbackNative>? _statusCallable;
  NativeCallable<WispDiscordLogCallbackNative>? _logCallable;
  NativeCallable<WispDiscordAuthCallbackNative>? _authCallable;
  NativeCallable<WispDiscordTokenCallbackNative>? _tokenCallable;
  NativeCallable<WispDiscordResultCallbackNative>? _resultCallable;
  NativeCallable<WispDiscordTokenExpiredCallbackNative>? _tokenExpiredCallable;

  /// Stream of Discord client connection status updates.
  Stream<DiscordStatusEvent> get onStatusChanged => _statusController.stream;

  /// Stream of internal Discord SDK log entries.
  Stream<DiscordLogEvent> get onLog => _logController.stream;

  /// Emits when the SDK signals that the active token is expiring or expired.
  Stream<void> get onTokenExpired => _tokenExpiredController.stream;

  /// Whether [initialize] has succeeded and [dispose] has not been called.
  bool get isInitialized => _initialized && !_disposed;

  static const bool _isReleaseMode = bool.fromEnvironment('dart.vm.product');

  /// Initializes the Discord Social SDK client and starts the C++ callback pump.
  void initialize(int clientId) {
    if (_disposed) {
      throw StateError('DiscordClient has already been disposed.');
    }
    if (_initialized) return;

    _registerNativeCallbacks();

    final ok = _bindings.init(clientId);
    if (!ok) {
      _closeCallables();
      throw const DiscordSdkException(
        errorType: DiscordErrorType.clientNotReady,
        message: 'Failed to initialize Discord Social SDK client.',
      );
    }

    _bindings.registerCallbacks(
      _statusCallable!.nativeFunction,
      _isReleaseMode ? nullptr : _logCallable!.nativeFunction,
      _authCallable!.nativeFunction,
      _tokenCallable!.nativeFunction,
      _resultCallable!.nativeFunction,
      _tokenExpiredCallable!.nativeFunction,
    );

    _initialized = true;
  }

  /// Launches the OAuth2 PKCE authorization flow (browser/overlay/deep-link).
  Future<DiscordAuthResult> authorize({String? scopes}) {
    _ensureReady();
    final requestId = _nextRequestId++;
    final completer = Completer<DiscordAuthResult>();
    _pendingAuth[requestId] = completer;

    final scopesPtr =
        scopes != null ? scopes.toNativeUtf8() : nullptr.cast<Utf8>();
    try {
      _bindings.authorize(requestId, scopesPtr);
    } finally {
      if (scopesPtr != nullptr) {
        calloc.free(scopesPtr);
      }
    }
    return completer.future;
  }

  /// Aborts an in-progress [authorize] flow.
  void abortAuthorize() {
    if (!isInitialized) return;
    _bindings.abortAuthorize();
  }

  /// Exchanges an authorization [code] + [codeVerifier] for OAuth2 tokens.
  Future<DiscordTokenResult> getToken({
    required String code,
    required String codeVerifier,
    required String redirectUri,
  }) {
    _ensureReady();
    final requestId = _nextRequestId++;
    final completer = Completer<DiscordTokenResult>();
    _pendingTokens[requestId] = completer;

    final codePtr = code.toNativeUtf8();
    final verifierPtr = codeVerifier.toNativeUtf8();
    final redirectPtr = redirectUri.toNativeUtf8();
    try {
      _bindings.getToken(requestId, codePtr, verifierPtr, redirectPtr);
    } finally {
      calloc.free(codePtr);
      calloc.free(verifierPtr);
      calloc.free(redirectPtr);
    }
    return completer.future;
  }

  /// Exchanges a [refreshToken] for a fresh access/refresh token pair.
  Future<DiscordTokenResult> refreshToken(String refreshToken) {
    _ensureReady();
    final requestId = _nextRequestId++;
    final completer = Completer<DiscordTokenResult>();
    _pendingTokens[requestId] = completer;

    final tokenPtr = refreshToken.toNativeUtf8();
    try {
      _bindings.refreshToken(requestId, tokenPtr);
    } finally {
      calloc.free(tokenPtr);
    }
    return completer.future;
  }

  /// Revokes all application tokens for the user associated with [token].
  Future<void> revokeToken(String token) {
    _ensureReady();
    final requestId = _nextRequestId++;
    final completer = Completer<void>();
    _pendingResults[requestId] = completer;

    final tokenPtr = token.toNativeUtf8();
    try {
      _bindings.revokeToken(requestId, tokenPtr);
    } finally {
      calloc.free(tokenPtr);
    }
    return completer.future;
  }

  /// Passes a bearer/user access token into the Discord SDK client.
  Future<void> updateToken({
    required String accessToken,
    DiscordTokenType tokenType = DiscordTokenType.bearer,
  }) {
    _ensureReady();
    final requestId = _nextRequestId++;
    final completer = Completer<void>();
    _pendingResults[requestId] = completer;

    final tokenPtr = accessToken.toNativeUtf8();
    try {
      _bindings.updateToken(requestId, tokenType.value, tokenPtr);
    } finally {
      calloc.free(tokenPtr);
    }
    return completer.future;
  }

  /// Connects the SDK WebSocket gateway using the updated token.
  void connect() {
    _ensureReady();
    _bindings.connect();
  }

  /// Disconnects from the Discord gateway while retaining client state.
  void disconnect() {
    if (!isInitialized) return;
    _bindings.disconnect();
  }

  /// Returns whether the SDK currently holds a non-empty OAuth2 token.
  bool isAuthenticated() {
    if (!isInitialized) return false;
    return _bindings.isAuthenticated();
  }

  /// Publishes a Rich Presence [activity] to Discord.
  Future<void> setActivity(DiscordActivity activity) {
    _ensureReady();
    final requestId = _nextRequestId++;
    final completer = Completer<void>();
    _pendingResults[requestId] = completer;

    final arena = Arena();
    try {
      final native = arena<WispDiscordActivityNative>();
      final ref = native.ref;
      ref.type = activity.type.value;
      ref.statusDisplayType = activity.statusDisplayType?.value ?? -1;
      ref.details = _allocNullable(arena, activity.details);
      ref.detailsUrl = _allocNullable(arena, activity.detailsUrl);
      ref.state = _allocNullable(arena, activity.state);
      ref.stateUrl = _allocNullable(arena, activity.stateUrl);
      ref.startTimestamp = activity.timestamps?.startEpochMs ?? 0;
      ref.endTimestamp = activity.timestamps?.endEpochMs ?? 0;
      ref.largeImage = _allocNullable(arena, activity.assets?.largeImage);
      ref.largeText = _allocNullable(arena, activity.assets?.largeText);
      ref.smallImage = _allocNullable(arena, activity.assets?.smallImage);
      ref.smallText = _allocNullable(arena, activity.assets?.smallText);

      final btn1 = activity.buttons.isNotEmpty ? activity.buttons[0] : null;
      final btn2 = activity.buttons.length > 1 ? activity.buttons[1] : null;
      ref.button1Label = _allocNullable(arena, btn1?.label);
      ref.button1Url = _allocNullable(arena, btn1?.url);
      ref.button2Label = _allocNullable(arena, btn2?.label);
      ref.button2Url = _allocNullable(arena, btn2?.url);
      ref.supportedPlatforms = activity.supportedPlatforms;

      _bindings.setActivity(requestId, native);
    } finally {
      arena.releaseAll();
    }

    return completer.future;
  }

  /// Clears the current Rich Presence activity synchronously.
  void clearActivity() {
    if (!isInitialized) return;
    _bindings.clearActivity();
  }

  /// Fetches the current authenticated Discord user, or `null` if not ready.
  DiscordUser? getCurrentUser() {
    if (!isInitialized) return null;
    final ptr = _bindings.getCurrentUser();
    if (ptr == nullptr) return null;
    try {
      final ref = ptr.ref;
      final global = readNullableUtf8(ref.globalName);
      return DiscordUser(
        id: ref.id,
        username: readNullableUtf8(ref.username),
        displayName: readNullableUtf8(ref.displayName),
        globalName: global.isEmpty ? null : global,
        avatarUrl: readNullableUtf8(ref.avatarUrl),
      );
    } finally {
      _bindings.freeUser(ptr);
    }
  }

  /// Shuts down the C++ worker thread and releases all native resources.
  void dispose() {
    if (_disposed) return;
    _disposed = true;

    if (_initialized) {
      // Joins the C++ callback worker thread first so no further callbacks fire.
      _bindings.dispose();
      _initialized = false;
    }

    const cancelledError = DiscordSdkException(
      errorType: DiscordErrorType.clientDestroyed,
      message: 'DiscordClient disposed before operation completed.',
    );

    for (final c in _pendingAuth.values) {
      if (!c.isCompleted) c.completeError(cancelledError);
    }
    _pendingAuth.clear();

    for (final c in _pendingTokens.values) {
      if (!c.isCompleted) c.completeError(cancelledError);
    }
    _pendingTokens.clear();

    for (final c in _pendingResults.values) {
      if (!c.isCompleted) c.completeError(cancelledError);
    }
    _pendingResults.clear();

    _closeCallables();
    _statusController.close();
    _logController.close();
    _tokenExpiredController.close();
  }

  void _ensureReady() {
    if (!isInitialized) {
      throw StateError('DiscordClient is not initialized.');
    }
  }

  Pointer<Utf8> _allocNullable(Arena arena, String? value) {
    if (value == null || value.isEmpty) return nullptr;
    return value.toNativeUtf8(allocator: arena);
  }

  void _registerNativeCallbacks() {
    _statusCallable = NativeCallable<WispDiscordStatusCallbackNative>.listener((
      int status,
      int error,
      int errorDetail,
    ) {
      if (_disposed || _statusController.isClosed) return;
      _statusController.add(
        DiscordStatusEvent(
          status: DiscordClientStatus.fromValue(status),
          error: DiscordClientError.fromValue(error),
          errorDetail: errorDetail,
        ),
      );
    });

    _logCallable = NativeCallable<WispDiscordLogCallbackNative>.listener((
      Pointer<WispDiscordLogEventNative> eventPtr,
    ) {
      if (eventPtr == nullptr) return;
      try {
        if (_disposed || _logController.isClosed) return;
        final ref = eventPtr.ref;
        _logController.add(
          DiscordLogEvent(
            severity: DiscordLogSeverity.fromValue(ref.severity),
            message: readNullableUtf8(ref.message),
          ),
        );
      } finally {
        _bindings.freeLogEvent(eventPtr);
      }
    });

    _authCallable = NativeCallable<WispDiscordAuthCallbackNative>.listener((
      Pointer<WispDiscordAuthEventNative> eventPtr,
    ) {
      if (eventPtr == nullptr) return;
      try {
        final ref = eventPtr.ref;
        final completer = _pendingAuth.remove(ref.requestId);
        if (completer == null || completer.isCompleted) return;
        if (ref.success) {
          completer.complete(
            DiscordAuthResult(
              code: readNullableUtf8(ref.code),
              codeVerifier: readNullableUtf8(ref.codeVerifier),
              redirectUri: readNullableUtf8(ref.redirectUri),
            ),
          );
        } else {
          completer.completeError(
            DiscordSdkException(
              errorType: DiscordErrorType.fromValue(ref.errorType),
              message: readNullableUtf8(ref.errorMsg),
            ),
          );
        }
      } finally {
        _bindings.freeAuthEvent(eventPtr);
      }
    });

    _tokenCallable = NativeCallable<WispDiscordTokenCallbackNative>.listener((
      Pointer<WispDiscordTokenEventNative> eventPtr,
    ) {
      if (eventPtr == nullptr) return;
      try {
        final ref = eventPtr.ref;
        final completer = _pendingTokens.remove(ref.requestId);
        if (completer == null || completer.isCompleted) return;
        if (ref.success) {
          completer.complete(
            DiscordTokenResult(
              accessToken: readNullableUtf8(ref.accessToken),
              refreshToken: readNullableUtf8(ref.refreshToken),
              tokenType: DiscordTokenType.fromValue(ref.tokenType),
              expiresIn: ref.expiresIn,
              scope: readNullableUtf8(ref.scope),
            ),
          );
        } else {
          completer.completeError(
            DiscordSdkException(
              errorType: DiscordErrorType.fromValue(ref.errorType),
              message: readNullableUtf8(ref.errorMsg),
            ),
          );
        }
      } finally {
        _bindings.freeTokenEvent(eventPtr);
      }
    });

    _resultCallable = NativeCallable<WispDiscordResultCallbackNative>.listener((
      Pointer<WispDiscordResultEventNative> eventPtr,
    ) {
      if (eventPtr == nullptr) return;
      try {
        final ref = eventPtr.ref;
        final completer = _pendingResults.remove(ref.requestId);
        if (completer == null || completer.isCompleted) return;
        if (ref.success) {
          completer.complete();
        } else {
          completer.completeError(
            DiscordSdkException(
              errorType: DiscordErrorType.fromValue(ref.errorType),
              message: readNullableUtf8(ref.errorMsg),
            ),
          );
        }
      } finally {
        _bindings.freeResultEvent(eventPtr);
      }
    });

    _tokenExpiredCallable =
        NativeCallable<WispDiscordTokenExpiredCallbackNative>.listener(() {
      if (_disposed || _tokenExpiredController.isClosed) return;
      _tokenExpiredController.add(null);
    });
  }

  void _closeCallables() {
    _statusCallable?.close();
    _statusCallable = null;
    _logCallable?.close();
    _logCallable = null;
    _authCallable?.close();
    _authCallable = null;
    _tokenCallable?.close();
    _tokenCallable = null;
    _resultCallable?.close();
    _resultCallable = null;
    _tokenExpiredCallable?.close();
    _tokenExpiredCallable = null;
  }
}
