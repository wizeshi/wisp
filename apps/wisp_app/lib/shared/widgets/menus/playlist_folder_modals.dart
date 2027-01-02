// Copyright © 2026 wizeshi

/// Playlist folder dialogs and menus
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/local_playlist.dart';

import 'package:wisp/data/cache/playlist_cover_store.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/inputs/owned_text_controller_builder.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

class PlaylistFolderModals {
  static void _showWriteBlockedSnack(BuildContext context) {
    if (!context.mounted) return;
    context.showWarningAlert(context.l10n.modalWriteDisabled);
  }

  static void _showSyncErrorSnack(BuildContext context, String message) {
    if (!context.mounted) return;
    context.showErrorAlert(message);
  }

  static Future<void> _syncDeleteToCartridge(
    BuildContext context,
    LocalPlaylist localPlaylist,
  ) async {
    if (!localPlaylist.isLinked) return;
    if (!context.read<PreferencesProvider>().allowWriting) {
      _showWriteBlockedSnack(context);
      return;
    }
    final linkedId = localPlaylist.linkedId;
    if (linkedId == null || linkedId.isEmpty) return;
    try {
      await context.read<MetadataManager>().deletePlaylist(
        linkedId,
        source: localPlaylist.linkedSource,
      );
    } catch (e) {
      if (context.mounted) {
        _showSyncErrorSnack(
          context,
          context.l10n.modalFailedDeleteCartridge('$e'),
        );
      }
    }
  }

  static Future<void> _syncCreateToCartridge(
    BuildContext context,
    LocalPlaylist localPlaylist,
  ) async {
    if (!context.read<PreferencesProvider>().allowWriting) {
      _showWriteBlockedSnack(context);
      return;
    }
    final metadataManager = context.read<MetadataManager>();
    final libraryState = context.read<LibraryState>();
    final targetSource = libraryState.selectedCartridgeId.isNotEmpty
        ? libraryState.selectedCartridgeId
        : (metadataManager.activeCatalogCartridge?.cartridgeId ?? '');
    if (targetSource.isEmpty) {
      _showSyncErrorSnack(
        context,
        context.l10n.modalNoActiveMetadataCartridge,
      );
      return;
    }
    if (!metadataManager.isAuthenticatedFor(cartridgeId: targetSource)) {
      _showSyncErrorSnack(
        context,
        context.l10n.modalActiveCartridgeDisconnected,
      );
      return;
    }
    String? linkedId;
    final activeSource = targetSource;
    try {
      linkedId = await metadataManager.createPlaylist(
        name: localPlaylist.title,
        cartridgeId: targetSource,
      );
    } catch (e) {
      if (context.mounted) {
        _showSyncErrorSnack(
          context,
          context.l10n.modalFailedCreatePlaylist('$e'),
        );
      }
      return;
    }
    if (linkedId.isEmpty) {
      if (context.mounted) {
        _showSyncErrorSnack(
          context,
          context.l10n.modalFailedCreateRemotePlaylist,
        );
      }
      return;
    }
    if (context.mounted) {
      await context.read<LocalPlaylistState>().linkToCartridge(
        id: localPlaylist.id,
        cartridge: activeSource,
        cartridgeId: linkedId,
      );
    }
  }

  static Future<void> deletePlaylistWithSync(
    BuildContext context,
    String playlistId,
  ) async {
    final localState = context.read<LocalPlaylistState>();
    final localPlaylist = localState.getById(playlistId);
    await localState.deletePlaylist(playlistId);
    if (localPlaylist != null) {
      if (context.mounted) {
        await _syncDeleteToCartridge(context, localPlaylist);
      }
    }
  }

  static Future<void> showCreateFolderDialog(BuildContext context) async {
    final isMobile = isMobilePlatform;
    File? selectedFile;

    Future<void> pickThumbnail(StateSetter setModalState) async {
      final result = await FilePicker.pickFiles(type: FileType.image);
      if (result.isEmpty) return;
      final filePath = result.first.path;
      if (filePath == null) return;
      setModalState(() {
        selectedFile = File(filePath);
      });
    }

    Future<void> save(
      BuildContext modalContext,
      TextEditingController controller,
    ) async {
      final title = controller.text.trim();
      if (title.isEmpty) return;
      final selectedCartridge =
          modalContext.read<LibraryState>().selectedCartridgeId;
      await modalContext.read<LibraryFolderState>().createFolder(
        title: title,
        thumbnailFile: selectedFile,
        cartridgeId: selectedCartridge.isNotEmpty ? selectedCartridge : 'local',
      );
      if (modalContext.mounted) {
        Navigator.pop(modalContext);
      }
    }

    if (isMobile) {
      await showModalBottomSheet(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: context.colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (modalContext) => OwnedTextControllerBuilder(
          builder: (modalContext, controller) {
            return StatefulBuilder(
              builder: (context, setModalState) {
                final colors = context.colors;
                return Padding(
                  padding: EdgeInsets.only(
                    left: 20,
                    right: 20,
                    top: 16,
                    bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.modalCreateFolder,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: controller,
                        style: TextStyle(color: colors.textPrimary),
                        decoration: InputDecoration(
                          hintText: context.l10n.modalFolderTitleHint,
                          hintStyle: TextStyle(color: colors.textMuted),
                          filled: true,
                          fillColor: colors.inputFill,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _ThumbnailPreview(file: selectedFile),
                          const SizedBox(width: 12),
                          Expanded(
                            child: GenericOutlinedButton.icon(
                              onPressed: () => pickThumbnail(setModalState),
                              icon: const Icon(Icons.image_outlined),
                              label: Text(context.l10n.modalChooseThumbnail),
                              foregroundColor: colors.textPrimary,
                              side: BorderSide(color: colors.border),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: GenericTextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(
                                context.l10n.commonCancel,
                                style: TextStyle(color: colors.textSecondary),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GenericElevatedButton(
                              onPressed: () => save(modalContext, controller),
                              child: Text(context.l10n.commonCreate),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      );
      return;
    }

    await showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => OwnedTextControllerBuilder(
        builder: (dialogContext, controller) {
          final colors = dialogContext.colors;
          return AlertDialog(
            backgroundColor: colors.surfaceElevated,
            title: Text(
              dialogContext.l10n.modalCreateFolder,
              style: TextStyle(color: colors.textPrimary),
            ),
            content: StatefulBuilder(
              builder: (context, setModalState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      style: TextStyle(color: colors.textPrimary),
                      decoration: InputDecoration(
                        hintText: context.l10n.modalFolderTitleHint,
                        hintStyle: TextStyle(color: colors.textMuted),
                        filled: true,
                        fillColor: colors.inputFill,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _ThumbnailPreview(file: selectedFile),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GenericOutlinedButton.icon(
                            onPressed: () => pickThumbnail(setModalState),
                            icon: const Icon(Icons.image_outlined),
                            label: Text(context.l10n.modalChooseThumbnail),
                            foregroundColor: colors.textPrimary,
                            side: BorderSide(color: colors.border),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
            actions: [
              GenericTextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  dialogContext.l10n.commonCancel,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
              GenericElevatedButton(
                onPressed: () => save(dialogContext, controller),
                child: Text(dialogContext.l10n.commonCreate),
              ),
            ],
          );
        },
      ),
    );
  }

  static Future<LocalPlaylist?> showCreatePlaylistDialog(
    BuildContext context, {
    List<GenericSong> initialTracks = const [],
  }) async {
    final isMobile = isMobilePlatform;
    File? selectedFile;

    Future<void> pickThumbnail(StateSetter setModalState) async {
      final result = await FilePicker.pickFiles(type: FileType.image);
      if (result.isEmpty) return;
      final filePath = result.first.path;
      if (filePath == null) return;
      setModalState(() {
        selectedFile = File(filePath);
      });
    }

    Future<void> save(
      BuildContext modalContext,
      TextEditingController controller,
    ) async {
      final name = controller.text.trim();
      if (name.isEmpty) return;
      final localState = modalContext.read<LocalPlaylistState>();
      final localPlaylist = await localState.createPlaylist(
        title: name,
        thumbnailFile: selectedFile,
      );

      for (final track in initialTracks) {
        await localState.addTrackFromSong(localPlaylist.id, track);
      }

      if (modalContext.mounted) {
        await _syncCreateToCartridge(modalContext, localPlaylist);
      }

      if (modalContext.mounted && initialTracks.isNotEmpty) {
        final refreshed = localState.getById(localPlaylist.id);
        final linkedId = refreshed?.linkedId;
        final linkedSource = refreshed?.linkedSource;
        if (linkedId != null &&
            linkedId.isNotEmpty &&
            modalContext.read<MetadataManager>().canWriteTo(
              source: linkedSource,
              requiredCapability: MetadataCapability.playlistManagement,
            )) {
          try {
            await modalContext.read<MetadataManager>().addTracksToPlaylist(
              linkedId,
              initialTracks.map((t) => t.id).toList(),
              source: linkedSource,
            );
          } catch (_) {}
        }
      }

      if (modalContext.mounted) {
        Navigator.of(modalContext).pop(localPlaylist);
      }
    }

    if (isMobile) {
      return await showModalBottomSheet<LocalPlaylist>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: context.colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (modalContext) => OwnedTextControllerBuilder(
          builder: (modalContext, controller) {
            return StatefulBuilder(
              builder: (context, setModalState) {
                final colors = context.colors;
                return Padding(
                  padding: EdgeInsets.only(
                    left: 20,
                    right: 20,
                    top: 16,
                    bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.modalCreatePlaylist,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: controller,
                        autofocus: true,
                        style: TextStyle(color: colors.textPrimary),
                        decoration: InputDecoration(
                          hintText: context.l10n.modalPlaylistNameHint,
                          hintStyle: TextStyle(color: colors.textMuted),
                          filled: true,
                          fillColor: colors.inputFill,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _ThumbnailPreview(file: selectedFile),
                          const SizedBox(width: 12),
                          Expanded(
                            child: GenericOutlinedButton.icon(
                              onPressed: () => pickThumbnail(setModalState),
                              icon: const Icon(Icons.image_outlined),
                              label: Text(context.l10n.modalChooseThumbnail),
                              foregroundColor: colors.textPrimary,
                              side: BorderSide(color: colors.border),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: GenericTextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(
                                context.l10n.commonCancel,
                                style: TextStyle(color: colors.textSecondary),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GenericElevatedButton(
                              onPressed: () => save(modalContext, controller),
                              child: Text(context.l10n.commonCreate),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      );
    }

    return await showDialog<LocalPlaylist>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => OwnedTextControllerBuilder(
        builder: (dialogContext, controller) {
          final colors = dialogContext.colors;
          return AlertDialog(
            backgroundColor: colors.surfaceElevated,
            title: Text(
              dialogContext.l10n.modalCreatePlaylist,
              style: TextStyle(color: colors.textPrimary),
            ),
            content: StatefulBuilder(
              builder: (context, setModalState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      autofocus: true,
                      style: TextStyle(color: colors.textPrimary),
                      decoration: InputDecoration(
                        hintText: context.l10n.modalPlaylistNameHint,
                        hintStyle: TextStyle(color: colors.textMuted),
                        filled: true,
                        fillColor: colors.inputFill,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _ThumbnailPreview(file: selectedFile),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GenericOutlinedButton.icon(
                            onPressed: () => pickThumbnail(setModalState),
                            icon: const Icon(Icons.image_outlined),
                            label: Text(context.l10n.modalChooseThumbnail),
                            foregroundColor: colors.textPrimary,
                            side: BorderSide(color: colors.border),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
            actions: [
              GenericTextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  dialogContext.l10n.commonCancel,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
              GenericTextButton(
                onPressed: () => save(dialogContext, controller),
                child: Text(
                  dialogContext.l10n.commonCreate,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static Future<void> showRenamePlaylistDialog(
    BuildContext context,
    GenericPlaylist playlist,
  ) =>
      showEditPlaylistDetailsDialog(context, playlist);

  /// Unified playlist details editor supporting name, description (clearing when
  /// empty), public/private visibility (when permitted), and local custom cover
  /// overrides. Works for both remote-only and local/linked playlists.
  static Future<void> showEditPlaylistDetailsDialog(
    BuildContext context,
    GenericPlaylist playlist, {
    PlaylistPermissions? permissions,
  }) async {
    final localState = context.read<LocalPlaylistState>();
    final metadata = context.read<MetadataManager>();
    final isLocal = localState.isLocalPlaylistId(playlist.id);
    final localEntry = isLocal ? localState.getById(playlist.id) : null;
    final perms = permissions ??
        (isLocal && !(localEntry?.isLinked ?? false)
            ? PlaylistPermissions.fromState(
                isOwner: true,
                inLibrary: true,
                isLocal: true,
                isRemoteBacked: false,
              )
            : await metadata.playlistPermissions(
                playlist.id,
                source: playlist.source,
                context: playlist,
              ));
    if (!context.mounted) return;

    final descController = TextEditingController(
      text: playlist.description ?? '',
    );
    bool isPublic = playlist.isPublic ?? true;
    File? pickedCover;
    bool clearCover = false;
    final hadCustomCover = PlaylistCoverStore.instance.hasCustomCover(playlist.id);

    try {
      await showDialog<void>(
        context: context,
        useRootNavigator: true,
        builder: (dialogContext) => OwnedTextControllerBuilder(
          initialText: playlist.title,
          builder: (dialogContext, nameController) {
            return StatefulBuilder(
              builder: (dialogContext, setDialogState) {
                final colors = dialogContext.colors;
                return AlertDialog(
                  backgroundColor: colors.surfaceElevated,
                  title: Text(
                    'Edit playlist details',
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  content: SingleChildScrollView(
                    child: SizedBox(
                      width: 380,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: nameController,
                            autofocus: true,
                            style: TextStyle(color: colors.textPrimary),
                            decoration: InputDecoration(
                              labelText: 'Name',
                              hintText: dialogContext.l10n.modalPlaylistNameHint,
                              hintStyle: TextStyle(color: colors.textMuted),
                              filled: true,
                              fillColor: colors.inputFill,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                          if (!isLocal || (localEntry?.isLinked ?? false)) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: descController,
                              maxLines: 3,
                              minLines: 2,
                              style: TextStyle(color: colors.textPrimary),
                              decoration: InputDecoration(
                                labelText: 'Description',
                                hintText: 'Add an optional description',
                                hintStyle: TextStyle(color: colors.textMuted),
                                filled: true,
                                fillColor: colors.inputFill,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ],
                          if (perms.canChangeVisibility) ...[
                            const SizedBox(height: 12),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'Public playlist',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                isPublic
                                    ? 'Anyone can view this playlist'
                                    : 'Private to your account',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                              value: isPublic,
                              onChanged: (v) => setDialogState(() => isPublic = v),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              _ThumbnailPreview(file: pickedCover),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    GenericOutlinedButton.icon(
                                      onPressed: () async {
                                        final res = await FilePicker.pickFiles(
                                          type: FileType.image,
                                        );
                                        final path =
                                            res.isNotEmpty ? res.first.path : null;
                                        if (path != null) {
                                          setDialogState(() {
                                            pickedCover = File(path);
                                            clearCover = false;
                                          });
                                        }
                                      },
                                      icon: const Icon(Icons.image_outlined, size: 18),
                                      label: const Text('Custom cover'),
                                      foregroundColor: colors.textPrimary,
                                      side: BorderSide(color: colors.border),
                                    ),
                                    if (hadCustomCover && !clearCover)
                                      GenericTextButton(
                                        onPressed: () => setDialogState(() {
                                          pickedCover = null;
                                          clearCover = true;
                                        }),
                                        child: Text(
                                          'Reset cover',
                                          style: TextStyle(color: colors.textSecondary),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    GenericTextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: Text(
                        dialogContext.l10n.commonCancel,
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    ),
                    GenericFilledButton(
                      onPressed: () async {
                        final name = nameController.text.trim();
                        if (name.isEmpty) return;
                        final desc = descController.text.trim();
                        final coordinator =
                            context.read<LibraryWriteCoordinator>();
                        final result = await coordinator.execute(
                          EditPlaylistMutation(
                            playlistId: playlist.id,
                            source: playlist.source,
                            name: name,
                            description: desc,
                            isPublic: perms.canChangeVisibility ? isPublic : null,
                            isLocal: isLocal,
                            isRemoteBacked:
                                !isLocal || (localEntry?.isLinked ?? false),
                          ),
                        );
                        if (pickedCover != null) {
                          if (isLocal) {
                            await localState.updateThumbnail(
                              playlist.id,
                              pickedCover!,
                            );
                          }
                          await PlaylistCoverStore.instance.setCustomCover(
                            playlist.id,
                            pickedCover!,
                          );
                        } else if (clearCover) {
                          await PlaylistCoverStore.instance.clearCustomCover(
                            playlist.id,
                          );
                        }
                        if (context.mounted) {
                          if (result.success) {
                            context.showSuccessAlert(result.message);
                          } else if (result.blocked) {
                            context.showWarningAlert(result.message);
                          } else {
                            context.showErrorAlert(result.message);
                          }
                        }
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      },
                      child: Text(dialogContext.l10n.commonSave),
                    ),
                  ],
                );
              },
            );
          },
        ),
      );
    } finally {
      descController.dispose();
    }
  }

  /// Opens a file picker to set a local custom cover image override for any
  /// playlist (including Liked Songs and non-owned playlists).
  static Future<void> showCustomPlaylistCoverDialog(
    BuildContext context,
    GenericPlaylist playlist,
  ) async {
    final result = await FilePicker.pickFiles(type: FileType.image);
    if (result.isEmpty || result.first.path == null || !context.mounted) return;
    final file = File(result.first.path!);
    final saved = await PlaylistCoverStore.instance.setCustomCover(
      playlist.id,
      file,
    );
    if (!context.mounted) return;
    if (saved != null) {
      context.showSuccessAlert(context.l10n.menuCustomCoverUpdated);
    } else {
      context.showErrorAlert(context.l10n.menuCustomCoverFailed);
    }
  }

  /// Dialog to edit the signed-in user's own display name.
  static Future<void> showEditUserProfileDialog(
    BuildContext context, {
    required String currentName,
    required String source,
  }) async {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => OwnedTextControllerBuilder(
        initialText: currentName,
        builder: (dialogContext, controller) {
          final colors = dialogContext.colors;
          return AlertDialog(
            backgroundColor: colors.surfaceElevated,
            title: Text(
              dialogContext.l10n.menuEditProfile,
              style: TextStyle(color: colors.textPrimary),
            ),
            content: TextField(
              controller: controller,
              autofocus: true,
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Display name',
                filled: true,
                fillColor: colors.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            actions: [
              GenericTextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  dialogContext.l10n.commonCancel,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
              GenericFilledButton(
                onPressed: () async {
                  final next = controller.text.trim();
                  if (next.isEmpty) return;
                  final result = await context
                      .read<LibraryWriteCoordinator>()
                      .execute(
                        EditUserProfileMutation(
                          displayName: next,
                          source: source,
                        ),
                      );
                  if (context.mounted) {
                    if (result.success) {
                      context.showSuccessAlert(result.message);
                    } else if (result.blocked) {
                      context.showWarningAlert(result.message);
                    } else {
                      context.showErrorAlert(result.message);
                    }
                  }
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                },
                child: Text(dialogContext.l10n.commonSave),
              ),
            ],
          );
        },
      ),
    );
  }

  static Future<void> showRenameFolderDialog(
    BuildContext context,
    PlaylistFolder folder,
  ) async {
    final isMobile = isMobilePlatform;

    Future<void> submit(
      BuildContext modalContext,
      TextEditingController controller,
    ) async {
      final title = controller.text.trim();
      if (title.isEmpty) return;
      await modalContext.read<LibraryFolderState>().renameFolder(
        folder.id,
        title,
      );

      if (modalContext.mounted) {
        Navigator.pop(modalContext);
      }
    }

    if (isMobile) {
      await showModalBottomSheet(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: context.colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (modalContext) => OwnedTextControllerBuilder(
          initialText: folder.title,
          builder: (modalContext, controller) {
            final colors = modalContext.colors;
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    modalContext.l10n.modalRenameFolder,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    style: TextStyle(color: colors.textPrimary),
                    decoration: InputDecoration(
                      hintText: modalContext.l10n.modalFolderTitleHint,
                      hintStyle: TextStyle(color: colors.textMuted),
                      filled: true,
                      fillColor: colors.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: GenericTextButton(
                          onPressed: () => Navigator.pop(modalContext),
                          child: Text(
                            modalContext.l10n.commonCancel,
                            style: TextStyle(color: colors.textSecondary),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GenericElevatedButton(
                          onPressed: () => submit(modalContext, controller),
                          child: Text(modalContext.l10n.commonSave),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      );
      return;
    }

    await showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => OwnedTextControllerBuilder(
        initialText: folder.title,
        builder: (dialogContext, controller) {
          final colors = dialogContext.colors;
          return AlertDialog(
            backgroundColor: colors.surfaceElevated,
            title: Text(
              dialogContext.l10n.modalRenameFolder,
              style: TextStyle(color: colors.textPrimary),
            ),
            content: TextField(
              controller: controller,
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                hintText: dialogContext.l10n.modalFolderTitleHint,
                hintStyle: TextStyle(color: colors.textMuted),
                filled: true,
                fillColor: colors.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            actions: [
              GenericTextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  dialogContext.l10n.commonCancel,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
              GenericElevatedButton(
                onPressed: () => submit(dialogContext, controller),
                child: Text(dialogContext.l10n.commonSave),
              ),
            ],
          );
        },
      ),
    );
  }

  static Future<void> showChangeThumbnailDialog(
    BuildContext context,
    PlaylistFolder folder,
  ) async {
    final result = await FilePicker.pickFiles(type: FileType.image);
    if (result.isEmpty) return;
    final filePath = result.first.path;
    if (filePath == null) return;
    if (context.mounted) {
      await context.read<LibraryFolderState>().changeFolderThumbnail(
        folder.id,
        File(filePath),
      );
    }
  }

  static Future<void> showChangePlaylistThumbnailDialog(
    BuildContext context,
    GenericPlaylist playlist,
  ) async {
    final result = await FilePicker.pickFiles(type: FileType.image);
    if (result.isEmpty) return;
    final filePath = result.first.path;
    if (filePath == null) return;
    if (context.mounted) {
      await context.read<LocalPlaylistState>().updateThumbnail(
        playlist.id,
        File(filePath),
      );
    }
  }

  static Future<void> showAddToFolderMenu(
    BuildContext context, {
    required GenericPlaylist playlist,
    Offset? position,
  }) async {
    final isMobile = isMobilePlatform;
    final folderState = context.read<LibraryFolderState>();
    final selectedCartridge = context.read<LibraryState>().selectedCartridgeId;
    final folderScopeId = (playlist.source.isNotEmpty &&
            playlist.source.toLowerCase() != 'local')
        ? playlist.source
        : (selectedCartridge.isNotEmpty ? selectedCartridge : 'local');
    final folders = folderState.foldersForCartridge(folderScopeId);
    final currentFolderId = folderState.folderIdForPlaylist(playlist.id);

    if (isMobile) {
      await showModalBottomSheet(
        context: context,
        useRootNavigator: true,
        backgroundColor: context.colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (modalContext) {
          final colors = modalContext.colors;
          return SafeArea(
            child: WispListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                if (currentFolderId != null)
                  ListTile(
                    leading: Icon(
                      Icons.folder_off_outlined,
                      color: colors.textPrimary,
                    ),
                    title: Text(
                      modalContext.l10n.modalRemoveFromFolder,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                    onTap: () async {
                      Navigator.pop(modalContext);
                      await folderState.movePlaylistIntoFolder(
                        playlist.id,
                        null,
                      );
                    },
                  ),
                ...folders.map(
                  (folder) => ListTile(
                    leading: Icon(Icons.folder, color: colors.textPrimary),
                    title: Text(
                      folder.title,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                    trailing: currentFolderId == folder.id
                        ? Icon(
                            Icons.check,
                            color: colors.isDark
                                ? Colors.greenAccent
                                : Theme.of(modalContext).colorScheme.primary,
                          )
                        : null,
                    onTap: () async {
                      Navigator.pop(modalContext);
                      await folderState.movePlaylistIntoFolder(
                        playlist.id,
                        folder.id,
                      );
                    },
                  ),
                ),
                ListTile(
                  leading: Icon(
                    Icons.create_new_folder_outlined,
                    color: colors.textPrimary,
                  ),
                  title: Text(
                    modalContext.l10n.modalCreateFolderEllipsis,
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  onTap: () async {
                    Navigator.pop(modalContext);
                    await showCreateFolderDialog(context);
                  },
                ),
              ],
            ),
          );
        },
      );
      return;
    }

    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final positionOffset = position ?? const Offset(0, 0);
    final menuPosition = overlay.globalToLocal(positionOffset);

    await showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      useRootNavigator: true,
      builder: (dialogContext) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(dialogContext).pop(),
          child: Stack(
            children: [
              Positioned(
                left: menuPosition.dx,
                top: menuPosition.dy,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {},
                  child: Material(
                    color: dialogContext.colors.surfaceElevated,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: dialogContext.colors.borderSubtle),
                    ),
                    elevation: 10,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 220,
                        maxWidth: 280,
                      ),
                      child: IntrinsicWidth(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (currentFolderId != null)
                                _buildMenuButton(
                                  dialogContext,
                                  icon: Icons.folder_off_outlined,
                                  label: dialogContext.l10n.modalRemoveFromFolder,
                                  onTap: () =>
                                      folderState.movePlaylistIntoFolder(
                                        playlist.id,
                                        null,
                                      ),
                                ),
                              for (final folder in folders)
                                _buildMenuButton(
                                  dialogContext,
                                  icon: Icons.folder,
                                  label: folder.title,
                                  trailing: currentFolderId == folder.id
                                      ? Icon(
                                          Icons.check,
                                          color: dialogContext.colors.isDark
                                              ? Colors.greenAccent
                                              : Theme.of(
                                                  dialogContext,
                                                ).colorScheme.primary,
                                          size: 18,
                                        )
                                      : null,
                                  onTap: () =>
                                      folderState.movePlaylistIntoFolder(
                                        playlist.id,
                                        folder.id,
                                      ),
                                ),
                              _buildMenuButton(
                                dialogContext,
                                icon: Icons.create_new_folder_outlined,
                                label: dialogContext.l10n.modalCreateFolderEllipsis,
                                onTap: () => showCreateFolderDialog(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static Widget _buildMenuButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return InkWell(
      onTap: () {
        Navigator.of(context).pop();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: context.colors.textSecondary, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: context.colors.textPrimary),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class _ThumbnailPreview extends StatelessWidget {
  final File? file;

  const _ThumbnailPreview({this.file});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 56,
        height: 56,
        color: colors.surfaceSubtle,
        child: file == null
            ? Icon(Icons.folder, color: colors.textMuted)
            : Image.file(
                file!,
                fit: BoxFit.cover,
                cacheWidth: 112,
                cacheHeight: 112,
              ),
      ),
    );
  }
}
