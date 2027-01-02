// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../view.dart';

extension MobileOriginalLibraryStyle on LibraryTabViewState {
  Widget buildMobileOriginalLibraryView(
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(20),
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
                      buildHabitsButton(context, isMobile: true),
                      buildReactiveSortMenuButton(isMobile: true),
                      buildCreateMenuButton(isMobile: true),
                    ],
                  ),
                  const SizedBox(height: 10),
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
                body = RefreshIndicator(
                  onRefresh: () => forceRefresh(),
                  child: WispListView.builder(
                    key: ValueKey('library-original-mobile-${selectedTab.name}'),
                    controller: scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      mobileBottomBarPadding(context, extra: 16),
                    ),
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
                          enableDesktopDrag: false,
                        ),
                      ),
                    ),
                  ),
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
