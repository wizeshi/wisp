// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/data/models/metadata_models.dart';

class HomeViewData {
  final List<GenericAlbum> savedAlbums;
  final List<GenericPlaylist> savedPlaylists;
  final Map<String, List<dynamic>> homeSections;
  final String greeting;
  final ScrollController scrollController;
  final Widget? cartridgeSelector;

  const HomeViewData({
    required this.savedAlbums,
    required this.savedPlaylists,
    required this.homeSections,
    required this.greeting,
    required this.scrollController,
    this.cartridgeSelector,
  });
}

class HomeViewActions {
  final void Function(GenericSong) onPlaySong;
  final void Function(GenericSong) onShowTrackMenu;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenDJ;
  final VoidCallback onOpenDebug;

  const HomeViewActions({
    required this.onPlaySong,
    required this.onShowTrackMenu,
    required this.onOpenSettings,
    required this.onOpenDJ,
    required this.onOpenDebug,
  });
}

