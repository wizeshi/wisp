// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import '../view.dart';
import 'spotify.dart';

extension MobileOriginalLibraryStyle on LibraryTabViewState {
  Widget buildMobileOriginalLibraryContent(double padding) {
    return buildMobileSpotifyLibraryContent(padding);
  }
}
