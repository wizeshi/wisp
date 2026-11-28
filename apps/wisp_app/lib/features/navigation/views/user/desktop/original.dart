// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/data/models/metadata_models.dart';
import '../view.dart';
import 'spotify.dart';

/// Original user profile style — redirects to Spotify for now until M3E / Liquid Glass are officially supported.
Widget buildDesktopOriginalUserContent(
  UserDetailViewState view,
  GenericUser user,
) {
  return buildDesktopSpotifyUserContent(view, user);
}
