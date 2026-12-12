// Copyright © 2026 wizeshi

/// Authenticated Discord user profile retrieved via `Client::GetCurrentUserV2`.
class DiscordUser {
  final int id;
  final String username;
  final String displayName;
  final String? globalName;
  final String avatarUrl;

  const DiscordUser({
    required this.id,
    required this.username,
    required this.displayName,
    this.globalName,
    required this.avatarUrl,
  });

  /// Effective user-facing name, preferring [globalName] / [displayName].
  String get preferredName {
    final global = globalName?.trim();
    if (global != null && global.isNotEmpty) return global;
    final display = displayName.trim();
    if (display.isNotEmpty) return display;
    return username;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'display_name': displayName,
        'global_name': globalName,
        'avatar_url': avatarUrl,
      };

  factory DiscordUser.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final parsedId = rawId is int
        ? rawId
        : int.tryParse(rawId?.toString() ?? '') ?? 0;
    return DiscordUser(
      id: parsedId,
      username: json['username'] as String? ?? '',
      displayName: json['display_name'] as String? ?? '',
      globalName: json['global_name'] as String?,
      avatarUrl: json['avatar_url'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscordUser &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          username == other.username &&
          displayName == other.displayName &&
          globalName == other.globalName &&
          avatarUrl == other.avatarUrl;

  @override
  int get hashCode =>
      Object.hash(id, username, displayName, globalName, avatarUrl);

  @override
  String toString() =>
      'DiscordUser(id: $id, username: @$username, displayName: $displayName)';
}
