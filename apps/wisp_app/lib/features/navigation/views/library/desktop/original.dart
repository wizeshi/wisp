// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import '../view.dart';
import 'spotify.dart';

extension DesktopOriginalLibraryStyle on LibraryTabViewState {
  Widget buildDesktopOriginalLibraryContent(double padding) {
    return buildDesktopSpotifyLibraryContent(padding);
  }
}
