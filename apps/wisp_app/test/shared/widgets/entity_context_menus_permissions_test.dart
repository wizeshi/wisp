import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/entity_permissions.dart';

void main() {
  group('Playlist menu permission gating contract', () {
    test('non-owned playlist exposes save/remove and hides edit/delete', () {
      final unsaved = PlaylistPermissions.fromState(
        isOwner: false,
        inLibrary: false,
      );
      expect(unsaved.canSaveToLibrary || unsaved.canRemoveFromLibrary, isTrue);
      expect(unsaved.canEditDetails, isFalse);
      expect(unsaved.canDelete, isFalse);
      expect(unsaved.canShare, isTrue);

      final saved = PlaylistPermissions.fromState(
        isOwner: false,
        inLibrary: true,
      );
      expect(saved.canSaveToLibrary, isFalse);
      expect(saved.canRemoveFromLibrary, isTrue);
      expect(saved.canEditDetails, isFalse);
      expect(saved.canDelete, isFalse);
    });

    test('owned playlist exposes edit/delete and hides save/remove', () {
      final owned = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
      );
      expect(owned.canSaveToLibrary, isFalse);
      expect(owned.canRemoveFromLibrary, isFalse);
      expect(owned.canEditDetails, isTrue);
      expect(owned.canDelete, isTrue);
      expect(owned.canChangeVisibility, isTrue);
      expect(owned.canShare, isTrue);
    });
  });
}
