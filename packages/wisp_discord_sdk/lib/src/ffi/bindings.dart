// Copyright © 2026 wizeshi

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'types.dart';

typedef InitNative = Bool Function(Uint64 clientId);
typedef InitDart = bool Function(int clientId);

typedef RegisterCallbacksNative = Void Function(
  Pointer<NativeFunction<WispDiscordStatusCallbackNative>> statusCb,
  Pointer<NativeFunction<WispDiscordLogCallbackNative>> logCb,
  Pointer<NativeFunction<WispDiscordAuthCallbackNative>> authCb,
  Pointer<NativeFunction<WispDiscordTokenCallbackNative>> tokenCb,
  Pointer<NativeFunction<WispDiscordResultCallbackNative>> resultCb,
  Pointer<NativeFunction<WispDiscordTokenExpiredCallbackNative>> tokenExpiredCb,
);
typedef RegisterCallbacksDart = void Function(
  Pointer<NativeFunction<WispDiscordStatusCallbackNative>> statusCb,
  Pointer<NativeFunction<WispDiscordLogCallbackNative>> logCb,
  Pointer<NativeFunction<WispDiscordAuthCallbackNative>> authCb,
  Pointer<NativeFunction<WispDiscordTokenCallbackNative>> tokenCb,
  Pointer<NativeFunction<WispDiscordResultCallbackNative>> resultCb,
  Pointer<NativeFunction<WispDiscordTokenExpiredCallbackNative>> tokenExpiredCb,
);

typedef VoidNative = Void Function();
typedef VoidDart = void Function();

typedef BoolNative = Bool Function();
typedef BoolDart = bool Function();

typedef AuthorizeNative = Void Function(
  Int64 requestId,
  Pointer<Utf8> scopesOverride,
);
typedef AuthorizeDart = void Function(
  int requestId,
  Pointer<Utf8> scopesOverride,
);

typedef GetTokenNative = Void Function(
  Int64 requestId,
  Pointer<Utf8> code,
  Pointer<Utf8> codeVerifier,
  Pointer<Utf8> redirectUri,
);
typedef GetTokenDart = void Function(
  int requestId,
  Pointer<Utf8> code,
  Pointer<Utf8> codeVerifier,
  Pointer<Utf8> redirectUri,
);

typedef RefreshOrRevokeTokenNative = Void Function(
  Int64 requestId,
  Pointer<Utf8> token,
);
typedef RefreshOrRevokeTokenDart = void Function(
  int requestId,
  Pointer<Utf8> token,
);

typedef UpdateTokenNative = Void Function(
  Int64 requestId,
  Int32 tokenType,
  Pointer<Utf8> accessToken,
);
typedef UpdateTokenDart = void Function(
  int requestId,
  int tokenType,
  Pointer<Utf8> accessToken,
);

typedef SetActivityNative = Void Function(
  Int64 requestId,
  Pointer<WispDiscordActivityNative> activity,
);
typedef SetActivityDart = void Function(
  int requestId,
  Pointer<WispDiscordActivityNative> activity,
);

typedef GetCurrentUserNative = Pointer<WispDiscordUserNative> Function();
typedef GetCurrentUserDart = Pointer<WispDiscordUserNative> Function();

typedef FreeLogNative = Void Function(Pointer<WispDiscordLogEventNative> event);
typedef FreeLogDart = void Function(Pointer<WispDiscordLogEventNative> event);

typedef FreeAuthNative = Void Function(Pointer<WispDiscordAuthEventNative> event);
typedef FreeAuthDart = void Function(Pointer<WispDiscordAuthEventNative> event);

typedef FreeTokenNative = Void Function(Pointer<WispDiscordTokenEventNative> event);
typedef FreeTokenDart = void Function(Pointer<WispDiscordTokenEventNative> event);

typedef FreeResultNative = Void Function(Pointer<WispDiscordResultEventNative> event);
typedef FreeResultDart = void Function(Pointer<WispDiscordResultEventNative> event);

typedef FreeUserNative = Void Function(Pointer<WispDiscordUserNative> user);
typedef FreeUserDart = void Function(Pointer<WispDiscordUserNative> user);

/// Low-level FFI symbol bindings for `wisp_discord_bridge`.
final class DiscordBridgeBindings {
  DiscordBridgeBindings._(this.library)
      : init = library.lookupFunction<InitNative, InitDart>(
          'wisp_discord_init',
        ),
        registerCallbacks =
            library.lookupFunction<RegisterCallbacksNative, RegisterCallbacksDart>(
          'wisp_discord_register_callbacks',
        ),
        dispose = library.lookupFunction<VoidNative, VoidDart>(
          'wisp_discord_dispose',
        ),
        authorize = library.lookupFunction<AuthorizeNative, AuthorizeDart>(
          'wisp_discord_authorize',
        ),
        abortAuthorize = library.lookupFunction<VoidNative, VoidDart>(
          'wisp_discord_abort_authorize',
        ),
        getToken = library.lookupFunction<GetTokenNative, GetTokenDart>(
          'wisp_discord_get_token',
        ),
        refreshToken = library.lookupFunction<RefreshOrRevokeTokenNative,
            RefreshOrRevokeTokenDart>(
          'wisp_discord_refresh_token',
        ),
        revokeToken = library.lookupFunction<RefreshOrRevokeTokenNative,
            RefreshOrRevokeTokenDart>(
          'wisp_discord_revoke_token',
        ),
        updateToken =
            library.lookupFunction<UpdateTokenNative, UpdateTokenDart>(
          'wisp_discord_update_token',
        ),
        connect = library.lookupFunction<VoidNative, VoidDart>(
          'wisp_discord_connect',
        ),
        disconnect = library.lookupFunction<VoidNative, VoidDart>(
          'wisp_discord_disconnect',
        ),
        isAuthenticated = library.lookupFunction<BoolNative, BoolDart>(
          'wisp_discord_is_authenticated',
        ),
        setActivity =
            library.lookupFunction<SetActivityNative, SetActivityDart>(
          'wisp_discord_set_activity',
        ),
        clearActivity = library.lookupFunction<VoidNative, VoidDart>(
          'wisp_discord_clear_activity',
        ),
        getCurrentUser =
            library.lookupFunction<GetCurrentUserNative, GetCurrentUserDart>(
          'wisp_discord_get_current_user',
        ),
        freeLogEvent = library.lookupFunction<FreeLogNative, FreeLogDart>(
          'wisp_discord_free_log_event',
        ),
        freeAuthEvent = library.lookupFunction<FreeAuthNative, FreeAuthDart>(
          'wisp_discord_free_auth_event',
        ),
        freeTokenEvent =
            library.lookupFunction<FreeTokenNative, FreeTokenDart>(
          'wisp_discord_free_token_event',
        ),
        freeResultEvent =
            library.lookupFunction<FreeResultNative, FreeResultDart>(
          'wisp_discord_free_result_event',
        ),
        freeUser = library.lookupFunction<FreeUserNative, FreeUserDart>(
          'wisp_discord_free_user',
        );

  final DynamicLibrary library;

  final InitDart init;
  final RegisterCallbacksDart registerCallbacks;
  final VoidDart dispose;
  final AuthorizeDart authorize;
  final VoidDart abortAuthorize;
  final GetTokenDart getToken;
  final RefreshOrRevokeTokenDart refreshToken;
  final RefreshOrRevokeTokenDart revokeToken;
  final UpdateTokenDart updateToken;
  final VoidDart connect;
  final VoidDart disconnect;
  final BoolDart isAuthenticated;
  final SetActivityDart setActivity;
  final VoidDart clearActivity;
  final GetCurrentUserDart getCurrentUser;
  final FreeLogDart freeLogEvent;
  final FreeAuthDart freeAuthEvent;
  final FreeTokenDart freeTokenEvent;
  final FreeResultDart freeResultEvent;
  final FreeUserDart freeUser;

  /// Loads the platform-appropriate `wisp_discord_bridge` dynamic library.
  factory DiscordBridgeBindings.open() {
    if (Platform.isWindows) {
      return DiscordBridgeBindings._(
        DynamicLibrary.open('wisp_discord_bridge.dll'),
      );
    }
    if (Platform.isLinux || Platform.isAndroid) {
      return DiscordBridgeBindings._(
        DynamicLibrary.open('libwisp_discord_bridge.so'),
      );
    }
    if (Platform.isIOS || Platform.isMacOS) {
      try {
        return DiscordBridgeBindings._(
          DynamicLibrary.open('wisp_discord_sdk.framework/wisp_discord_sdk'),
        );
      } catch (_) {
        return DiscordBridgeBindings._(DynamicLibrary.process());
      }
    }
    throw UnsupportedError(
      'wisp_discord_sdk is not supported on ${Platform.operatingSystem}.',
    );
  }
}
