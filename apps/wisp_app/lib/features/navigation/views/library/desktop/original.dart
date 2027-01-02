// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../view.dart';

extension DesktopOriginalLibraryStyle on LibraryTabViewState {
  Widget buildDesktopOriginalLibraryView(
    BuildContext context,
    LibraryFolderState folderState,
    LibraryState library,
    double padding,
  ) {
    final colors = context.colors;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.libraryYourLibrary,
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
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
                  buildTabChips(),
                ],
              ),
            ),
          ),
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
                body = LayoutBuilder(
                  builder: (context, constraints) {
                    final useTwoColumns = constraints.maxWidth >= 900;
                    if (!useTwoColumns) {
                      return WispListView.builder(
                        key: ValueKey(
                          'library-original-desktop-1-${selectedTab.name}',
                        ),
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        itemCount: entries.length,
                        itemBuilder: (context, index) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Material(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(16),
                            clipBehavior: Clip.antiAlias,
                            child: buildEntryTile(
                              context,
                              entries[index],
                              padding: 12,
                              folderState: folders,
                              enableDesktopDrag: true,
                            ),
                          ),
                        ),
                      );
                    }

                    return GridView.builder(
                      key: ValueKey(
                        'library-original-desktop-2-${selectedTab.name}',
                      ),
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 10,
                            mainAxisExtent: 72,
                          ),
                      itemCount: entries.length,
                      itemBuilder: (context, index) => Material(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: buildEntryTile(
                          context,
                          entries[index],
                          padding: 12,
                          folderState: folders,
                          enableDesktopDrag: true,
                        ),
                      ),
                    );
                  },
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
