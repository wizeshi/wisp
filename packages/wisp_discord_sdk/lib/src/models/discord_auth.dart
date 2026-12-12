// Copyright © 2026 wizeshi

/// OAuth2 token type recognized by `Client::UpdateToken`.
enum DiscordTokenType {
  user(0),
  bearer(1);

  const DiscordTokenType(this.value);
  final int value;

  static DiscordTokenType fromValue(int value) {
    return DiscordTokenType.values.firstWhere(
      (e) => e.value == value,
      orElse: () => DiscordTokenType.bearer,
    );
  }
}

/// Result of `Client::Authorize` including the C++-generated PKCE verifier.
class DiscordAuthResult {
  final String code;
  final String codeVerifier;
  final String redirectUri;

  const DiscordAuthResult({
    required this.code,
    required this.codeVerifier,
    required this.redirectUri,
  });
}

/// Result of `Client::GetToken` or `Client::RefreshToken`.
class DiscordTokenResult {
  final String accessToken;
  final String refreshToken;
  final DiscordTokenType tokenType;
  final int expiresIn;
  final String scope;

  const DiscordTokenResult({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    required this.expiresIn,
    required this.scope,
  });
}
