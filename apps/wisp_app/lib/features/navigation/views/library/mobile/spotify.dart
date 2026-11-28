// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import '../view.dart';

extension MobileSpotifyLibraryStyle on LibraryTabViewState {
  Widget buildMobileSpotifyLibraryContent(double padding) {
    switch (selectedTab) {
      case LibraryView.playlists:
        return buildPlaylistsContent(padding);
      case LibraryView.all:
        return buildPlaylistsContent(padding);
      case LibraryView.albums:
        return buildAlbumsContent(padding);
      case LibraryView.artists:
        return buildArtistsContent(padding);
    }
  }
}
