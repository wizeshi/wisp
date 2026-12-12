// Copyright © 2026 wizeshi

import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Native `WispDiscordActivity` struct passed to `wisp_discord_set_activity`.
final class WispDiscordActivityNative extends Struct {
  @Int32()
  external int type;

  @Int32()
  external int statusDisplayType;

  external Pointer<Utf8> details;
  external Pointer<Utf8> detailsUrl;
  external Pointer<Utf8> state;
  external Pointer<Utf8> stateUrl;

  @Int64()
  external int startTimestamp;

  @Int64()
  external int endTimestamp;

  external Pointer<Utf8> largeImage;
  external Pointer<Utf8> largeText;
  external Pointer<Utf8> smallImage;
  external Pointer<Utf8> smallText;
  external Pointer<Utf8> button1Label;
  external Pointer<Utf8> button1Url;
  external Pointer<Utf8> button2Label;
  external Pointer<Utf8> button2Url;

  @Int32()
  external int supportedPlatforms;
}

/// Native `WispDiscordUser` payload returned by `wisp_discord_get_current_user`.
final class WispDiscordUserNative extends Struct {
  @Uint64()
  external int id;

  external Pointer<Utf8> username;
  external Pointer<Utf8> displayName;
  external Pointer<Utf8> globalName;
  external Pointer<Utf8> avatarUrl;
}

/// Native `WispDiscordLogEvent` payload.
final class WispDiscordLogEventNative extends Struct {
  @Int32()
  external int severity;

  external Pointer<Utf8> message;
}

/// Native `WispDiscordAuthEvent` payload.
final class WispDiscordAuthEventNative extends Struct {
  @Int64()
  external int requestId;

  @Bool()
  external bool success;

  @Int32()
  external int errorType;

  external Pointer<Utf8> code;
  external Pointer<Utf8> codeVerifier;
  external Pointer<Utf8> redirectUri;
  external Pointer<Utf8> errorMsg;
}

/// Native `WispDiscordTokenEvent` payload.
final class WispDiscordTokenEventNative extends Struct {
  @Int64()
  external int requestId;

  @Bool()
  external bool success;

  @Int32()
  external int errorType;

  external Pointer<Utf8> accessToken;
  external Pointer<Utf8> refreshToken;

  @Int32()
  external int tokenType;

  @Int32()
  external int expiresIn;

  external Pointer<Utf8> scope;
  external Pointer<Utf8> errorMsg;
}

/// Native `WispDiscordResultEvent` payload.
final class WispDiscordResultEventNative extends Struct {
  @Int64()
  external int requestId;

  @Bool()
  external bool success;

  @Int32()
  external int errorType;

  external Pointer<Utf8> errorMsg;
}

typedef WispDiscordStatusCallbackNative =
    Void Function(Int32 status, Int32 error, Int32 errorDetail);
typedef WispDiscordLogCallbackNative =
    Void Function(Pointer<WispDiscordLogEventNative> event);
typedef WispDiscordAuthCallbackNative =
    Void Function(Pointer<WispDiscordAuthEventNative> event);
typedef WispDiscordTokenCallbackNative =
    Void Function(Pointer<WispDiscordTokenEventNative> event);
typedef WispDiscordResultCallbackNative =
    Void Function(Pointer<WispDiscordResultEventNative> event);
typedef WispDiscordTokenExpiredCallbackNative = Void Function();

/// Reads a nullable UTF-8 C string safely.
String readNullableUtf8(Pointer<Utf8> ptr) {
  if (ptr == nullptr) return '';
  return ptr.toDartString();
}
