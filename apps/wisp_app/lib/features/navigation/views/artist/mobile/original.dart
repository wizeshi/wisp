// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import '../view.dart';
import 'spotify.dart';

extension MobileOriginalArtistStyle on ArtistDetailViewState {
  Widget buildMobileArtistContentOriginal({
    required String imageUrl,
    required String name,
    required int followers,
  }) {
    // Currently redirects to Spotify style.
    // Planned for future Material 3 Expressive / Liquid Glass implementation.
    return buildMobileArtistContentSpotify(
      imageUrl: imageUrl,
      name: name,
      followers: followers,
    );
  }
}
