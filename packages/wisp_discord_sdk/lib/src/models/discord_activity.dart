// Copyright © 2026 wizeshi

/// Discord Rich Presence activity type (`discordpp::ActivityTypes`).
enum DiscordActivityType {
  playing(0),
  streaming(1),
  listening(2),
  watching(3),
  customStatus(4),
  competing(5),
  hangStatus(6);

  const DiscordActivityType(this.value);
  final int value;
}

/// Controls which field appears in the user's primary Discord status text.
enum DiscordStatusDisplayType {
  name(0),
  state(1),
  details(2);

  const DiscordStatusDisplayType(this.value);
  final int value;
}

/// Supported platform flags (`discordpp::ActivityGamePlatforms`).
abstract final class DiscordActivityPlatforms {
  static const int desktop = 1;
  static const int xbox = 2;
  static const int samsung = 4;
  static const int ios = 8;
  static const int android = 16;
  static const int embedded = 32;
  static const int ps4 = 64;
  static const int ps5 = 128;
  static const int allWisp = desktop | ios | android;
}

/// Interactive button attached to a Rich Presence card (max 2 per activity).
class DiscordActivityButton {
  final String label;
  final String url;

  const DiscordActivityButton({
    required this.label,
    required this.url,
  });
}

/// Visual artwork and hover captions for a Rich Presence card.
class DiscordActivityAssets {
  final String? largeImage;
  final String? largeText;
  final String? smallImage;
  final String? smallText;

  const DiscordActivityAssets({
    this.largeImage,
    this.largeText,
    this.smallImage,
    this.smallText,
  });
}

/// Epoch-millisecond progress timestamps for a Rich Presence card.
class DiscordActivityTimestamps {
  final int? startEpochMs;
  final int? endEpochMs;

  const DiscordActivityTimestamps({
    this.startEpochMs,
    this.endEpochMs,
  });
}

/// Rich Presence payload sent via [DiscordClient.setActivity].
class DiscordActivity {
  final DiscordActivityType type;
  final DiscordStatusDisplayType? statusDisplayType;
  final String? details;
  final String? detailsUrl;
  final String? state;
  final String? stateUrl;
  final DiscordActivityTimestamps? timestamps;
  final DiscordActivityAssets? assets;
  final List<DiscordActivityButton> buttons;
  final int supportedPlatforms;

  const DiscordActivity({
    this.type = DiscordActivityType.listening,
    this.statusDisplayType,
    this.details,
    this.detailsUrl,
    this.state,
    this.stateUrl,
    this.timestamps,
    this.assets,
    this.buttons = const [],
    this.supportedPlatforms = 0,
  });
}
