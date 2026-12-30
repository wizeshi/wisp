import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/entity_permissions.dart';

void main() {
  group('PlaylistPermissions.fromState truth table', () {
    test('owned remote playlist allows edit/delete/tracks, forbids save/remove', () {
      final p = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isPublic: true,
      );
      expect(p.canSaveToLibrary, isFalse);
      expect(p.canRemoveFromLibrary, isFalse);
      expect(p.canDelete, isTrue);
      expect(p.canEditDetails, isTrue);
      expect(p.canChangeVisibility, isTrue);
      expect(p.canAddTracks, isTrue);
      expect(p.canRemoveTracks, isTrue);
      expect(p.canReorderTracks, isTrue);
      expect(p.canPin, isTrue);
      expect(p.canMoveToFolder, isTrue);

      final gated = p.applyWriteGate(false);
      expect(gated.canDelete, isFalse);
      expect(gated.canEditDetails, isFalse);
      expect(gated.canAddTracks, isFalse);
      expect(gated.canChangeCover, isTrue); // local custom cover stays available
    });

    test('collaborator playlist allows track edits & save/remove, forbids edit/delete', () {
      final saved = PlaylistPermissions.fromState(
        isOwner: false,
        isCollaborator: true,
        inLibrary: true,
      );
      expect(saved.canSaveToLibrary, isFalse);
      expect(saved.canRemoveFromLibrary, isTrue);
      expect(saved.canDelete, isFalse);
      expect(saved.canEditDetails, isFalse);
      expect(saved.canAddTracks, isTrue);
      expect(saved.canRemoveTracks, isTrue);
      expect(saved.canReorderTracks, isTrue);

      final unsaved = PlaylistPermissions.fromState(
        isOwner: false,
        isCollaborator: true,
        inLibrary: false,
      );
      expect(unsaved.canSaveToLibrary, isTrue);
      expect(unsaved.canRemoveFromLibrary, isFalse);
    });

    test('third-party playlist is save/remove only', () {
      final unsaved = PlaylistPermissions.fromState(
        isOwner: false,
        inLibrary: false,
      );
      expect(unsaved.canSaveToLibrary, isTrue);
      expect(unsaved.canRemoveFromLibrary, isFalse);
      expect(unsaved.canDelete, isFalse);
      expect(unsaved.canEditDetails, isFalse);
      expect(unsaved.canAddTracks, isFalse);
      expect(unsaved.canPin, isFalse);

      final saved = PlaylistPermissions.fromState(
        isOwner: false,
        inLibrary: true,
      );
      expect(saved.canSaveToLibrary, isFalse);
      expect(saved.canRemoveFromLibrary, isTrue);
      expect(saved.canDelete, isFalse);
      expect(saved.canEditDetails, isFalse);
      expect(saved.canPin, isTrue);
      expect(saved.canMoveToFolder, isTrue);
    });

    test('system (Liked Songs) forbids delete/edit/save/remove', () {
      final p = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isSystem: true,
      );
      expect(p.canSaveToLibrary, isFalse);
      expect(p.canRemoveFromLibrary, isFalse);
      expect(p.canDelete, isFalse);
      expect(p.canEditDetails, isFalse);
      expect(p.canChangeCover, isTrue);
      expect(p.canPin, isTrue);
    });

    test('local-only playlist stays editable when allowWriting is false', () {
      final p = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isLocal: true,
        isRemoteBacked: false,
      ).applyWriteGate(false);
      expect(p.canDelete, isTrue);
      expect(p.canEditDetails, isTrue);
      expect(p.canAddTracks, isTrue);
      expect(p.canRemoveTracks, isTrue);
      expect(p.canReorderTracks, isTrue);
      expect(p.canShare, isFalse);
    });

    test('local-linked playlist obeys allowWriting gate', () {
      final p = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isLocal: true,
        isRemoteBacked: true,
      ).applyWriteGate(false);
      expect(p.canDelete, isFalse);
      expect(p.canEditDetails, isFalse);
      expect(p.canAddTracks, isFalse);
    });

    test('JSON round-trip for all permission models', () {
      final pl = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isPublic: false,
      );
      expect(PlaylistPermissions.fromJson(pl.toJson()).isPublic, isFalse);
      expect(PlaylistPermissions.fromJson(pl.toJson()).canDelete, isTrue);

      final alb = const AlbumPermissions(
        inLibrary: true,
        canRemoveFromLibrary: true,
        canPin: true,
      );
      expect(AlbumPermissions.fromJson(alb.toJson()).canRemoveFromLibrary, isTrue);
      expect(alb.applyWriteGate(false).canRemoveFromLibrary, isFalse);

      final art = const ArtistPermissions(
        isFollowing: true,
        canUnfollow: true,
        canBlock: true,
        canRadio: true,
      );
      expect(ArtistPermissions.fromJson(art.toJson()).canRadio, isTrue);
      expect(art.applyWriteGate(false).canBlock, isTrue);
      expect(art.applyWriteGate(false).canUnfollow, isFalse);

      final usr = const UserPermissions(
        isFollowing: false,
        canFollow: true,
        canBlock: true,
        canHideActivity: true,
        isActivityHidden: false,
      );
      expect(UserPermissions.fromJson(usr.toJson()).canHideActivity, isTrue);
      expect(usr.applyWriteGate(false).canFollow, isFalse);

      final trk = const TrackPermissions(
        isLiked: true,
        canUnlike: true,
        canViewCredits: true,
        canRadio: true,
      );
      expect(TrackPermissions.fromJson(trk.toJson()).canViewCredits, isTrue);
      expect(trk.applyWriteGate(false).canUnlike, isFalse);
      expect(trk.applyWriteGate(false).canViewCredits, isTrue);

      final show = const ShowPermissions(inLibrary: true, canRemoveFromLibrary: true);
      expect(ShowPermissions.fromJson(show.toJson()).inLibrary, isTrue);
      expect(show.applyWriteGate(false).canRemoveFromLibrary, isFalse);

      final ep = const EpisodePermissions(canSaveToLibrary: true, canMarkPlayed: true);
      expect(EpisodePermissions.fromJson(ep.toJson()).canMarkPlayed, isTrue);
      expect(ep.applyWriteGate(false).canSaveToLibrary, isFalse);
      expect(ep.applyWriteGate(false).canMarkPlayed, isTrue);

      final localFolder = FolderPermissions.local().applyWriteGate(false);
      expect(localFolder.canRename, isTrue);
      final remoteFolder = const FolderPermissions(isRemote: true).applyWriteGate(false);
      expect(remoteFolder.canRename, isFalse);
      expect(remoteFolder.canChangeThumbnail, isTrue);
      expect(FolderPermissions.fromJson(remoteFolder.toJson()).isRemote, isTrue);
    });
  });
}
