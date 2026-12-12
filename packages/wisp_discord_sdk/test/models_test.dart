import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_discord_sdk/wisp_discord_sdk.dart';

void main() {
  group('DiscordUser', () {
    test('round-trips JSON and resolves preferredName', () {
      const user = DiscordUser(
        id: 123456789012345678,
        username: 'wizeshi',
        displayName: 'Wizeshi Display',
        globalName: 'Wizeshi Global',
        avatarUrl: 'https://cdn.discordapp.com/avatars/1/abc.webp',
      );

      final roundTripped = DiscordUser.fromJson(user.toJson());
      expect(roundTripped, equals(user));
      expect(roundTripped.preferredName, equals('Wizeshi Global'));

      const noGlobal = DiscordUser(
        id: 42,
        username: 'tester',
        displayName: 'Tester',
        globalName: null,
        avatarUrl: '',
      );
      expect(noGlobal.preferredName, equals('Tester'));
    });
  });

  group('DiscordActivity & enums', () {
    test('sets listening defaults and enum conversions', () {
      const activity = DiscordActivity(
        details: 'Track Title',
        state: 'Artist',
        statusDisplayType: DiscordStatusDisplayType.state,
        buttons: [
          DiscordActivityButton(
            label: 'Listen on Spotify',
            url: 'https://open.spotify.com/track/123',
          ),
        ],
      );

      expect(activity.type, DiscordActivityType.listening);
      expect(activity.statusDisplayType, DiscordStatusDisplayType.state);
      expect(activity.buttons.length, 1);
      expect(DiscordClientStatus.fromValue(3), DiscordClientStatus.ready);
      expect(DiscordClientStatus.fromValue(999), DiscordClientStatus.disconnected);
      expect(DiscordErrorType.fromValue(6), DiscordErrorType.validationError);
    });
  });
}
