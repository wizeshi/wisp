// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import '../view.dart';

extension DesktopSpotifyLibraryStyle on LibraryTabViewState {
  Widget buildDesktopSpotifyLibraryView(
    BuildContext context,
    LibraryFolderState folderState,
    LibraryState library,
    double padding,
  ) => buildDefaultLibraryScaffold(
    context,
    folderState,
    library,
    padding,
    isMobile: false,
  );
}
