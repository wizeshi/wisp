// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import '../view.dart';
import 'spotify.dart';

extension DesktopAppleMusicLibraryStyle on LibraryTabViewState {
  Widget buildDesktopAppleMusicLibraryContent(double padding) {
    return buildDesktopSpotifyLibraryContent(padding);
  }
}
