// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../view.dart';

extension DesktopAppleMusicLibraryStyle on LibraryTabViewState {
  Widget buildDesktopAppleMusicLibraryView(
    BuildContext context,
    LibraryFolderState folderState,
    LibraryState library,
    double padding,
  ) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    Widget buildSegment(LibraryView view, String label) {
      final selected = selectedTab == view;
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => selectTab(view),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? primary : colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? primary : colors.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : colors.textPrimary,
            ),
          ),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l10n.libraryTitle,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          letterSpacing: -0.5,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    buildLibraryCartridgeSelector(context),
                    buildReactiveSortMenuButton(isMobile: false),
                    buildReactiveRefreshButton(),
                    buildCreateMenuButton(isMobile: false),
                  ],
                ),
                const SizedBox(height: 12),
                WispSingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      buildSegment(LibraryView.all, context.l10n.libraryAll),
                      const SizedBox(width: 8),
                      buildSegment(
                        LibraryView.playlists,
                        context.l10n.libraryPlaylists,
                      ),
                      const SizedBox(width: 8),
                      buildSegment(
                        LibraryView.albums,
                        context.l10n.libraryAlbums,
                      ),
                      const SizedBox(width: 8),
                      buildSegment(
                        LibraryView.artists,
                        context.l10n.libraryArtists,
                      ),
                      const SizedBox(width: 8),
                      buildSegment(
                        LibraryView.podcasts,
                        context.l10n.libraryPodcasts,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.borderSubtle),
          buildRefreshingIndicator(),
          Expanded(
            child: buildReactiveEntriesBody((ctx, lib, folders, entries) {
              Widget body;
              if (errorMessage != null && entries.isEmpty) {
                body = buildErrorWidget(errorMessage!, () => forceRefresh());
              } else if (lib.isLoading && entries.isEmpty) {
                body = const Center(child: CircularProgressIndicator());
              } else if (entries.isEmpty) {
                body = buildEmptyState(emptyMessageFor(selectedTab));
              } else {
                body = GridView.builder(
                  key: ValueKey('library-apple-desktop-${selectedTab.name}'),
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(28, 16, 28, 28),
                  gridDelegate:
                      const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 200,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                        childAspectRatio: 0.78,
                      ),
                  itemCount: entries.length,
                  itemBuilder: (context, index) =>
                      buildGridCardForEntry(context, entries[index]),
                );
              }
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: body,
              );
            }),
          ),
        ],
      ),
    );
  }
}
