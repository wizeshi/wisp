// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import '../view.dart';
import 'spotify.dart';

extension DesktopOriginalArtistStyle on ArtistDetailViewState {
  Widget buildDesktopArtistContentOriginal({
    required String imageUrl,
    required String name,
    required int followers,
    required String description,
    required Color headerColor,
    required Color actionsRowColor,
  }) {
    // Currently redirects to Spotify style.
    // Planned for future Material 3 Expressive / Liquid Glass implementation.
    return buildDesktopArtistContentSpotify(
      imageUrl: imageUrl,
      name: name,
      followers: followers,
      description: description,
      headerColor: headerColor,
      actionsRowColor: actionsRowColor,
    );
  }
}
