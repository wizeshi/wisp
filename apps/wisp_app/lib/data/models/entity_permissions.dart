// Copyright © 2026 wizeshi

library;

/// Typed, immutable per-entity permission snapshots returned by metadata
/// cartridges and consumed by UI menus, detail headers, and write coordinators.

class PlaylistPermissions {
  // State
  final bool isOwner;
  final bool isCollaborator;
  final bool inLibrary;
  final bool isPinned;
  final bool? isPublic;
  final bool isSystem;
  final bool isLocal;
  final bool isRemoteBacked;

  // Allowed actions
  final bool canSaveToLibrary;
  final bool canRemoveFromLibrary;
  final bool canDelete;
  final bool canEditDetails;
  final bool canChangeVisibility;
  final bool canChangeCover;
  final bool canAddTracks;
  final bool canRemoveTracks;
  final bool canReorderTracks;
  final bool canPin;
  final bool canMoveToFolder;
  final bool canShare;

  const PlaylistPermissions({
    this.isOwner = false,
    this.isCollaborator = false,
    this.inLibrary = false,
    this.isPinned = false,
    this.isPublic,
    this.isSystem = false,
    this.isLocal = false,
    this.isRemoteBacked = false,
    this.canSaveToLibrary = false,
    this.canRemoveFromLibrary = false,
    this.canDelete = false,
    this.canEditDetails = false,
    this.canChangeVisibility = false,
    this.canChangeCover = false,
    this.canAddTracks = false,
    this.canRemoveTracks = false,
    this.canReorderTracks = false,
    this.canPin = false,
    this.canMoveToFolder = false,
    this.canShare = true,
  });

  /// Derives canonical permissions from entity ownership/library state
  /// following wisp's playlist truth table.
  factory PlaylistPermissions.fromState({
    required bool isOwner,
    bool isCollaborator = false,
    required bool inLibrary,
    bool isPinned = false,
    bool? isPublic,
    bool isSystem = false,
    bool isLocal = false,
    bool isRemoteBacked = true,
    bool canManagePlaylists = true,
    bool canWriteLibrary = true,
    bool canShare = true,
    bool isAuthenticated = true,
  }) {
    if (isLocal && !isRemoteBacked) {
      return PlaylistPermissions(
        isOwner: true,
        isCollaborator: false,
        inLibrary: true,
        isPinned: isPinned,
        isPublic: false,
        isSystem: false,
        isLocal: true,
        isRemoteBacked: false,
        canSaveToLibrary: false,
        canRemoveFromLibrary: false,
        canDelete: true,
        canEditDetails: true,
        canChangeVisibility: false,
        canChangeCover: true,
        canAddTracks: true,
        canRemoveTracks: true,
        canReorderTracks: true,
        canPin: true,
        canMoveToFolder: true,
        canShare: false,
      );
    }

    if (isSystem) {
      return PlaylistPermissions(
        isOwner: false,
        isCollaborator: false,
        inLibrary: true,
        isPinned: isPinned,
        isPublic: false,
        isSystem: true,
        isLocal: isLocal,
        isRemoteBacked: isRemoteBacked,
        canSaveToLibrary: false,
        canRemoveFromLibrary: false,
        canDelete: false,
        canEditDetails: false,
        canChangeVisibility: false,
        canChangeCover: true, // local custom cover override
        canAddTracks: false,
        canRemoveTracks: false,
        canReorderTracks: false,
        canPin: isAuthenticated && canWriteLibrary,
        canMoveToFolder: false,
        canShare: false,
      );
    }

    final remoteAllowed = isAuthenticated;
    if (isOwner) {
      final canMutate = remoteAllowed && canManagePlaylists;
      return PlaylistPermissions(
        isOwner: true,
        isCollaborator: isCollaborator,
        inLibrary: inLibrary,
        isPinned: isPinned,
        isPublic: isPublic,
        isSystem: false,
        isLocal: isLocal,
        isRemoteBacked: isRemoteBacked,
        canSaveToLibrary: false,
        canRemoveFromLibrary: false,
        canDelete: canMutate,
        canEditDetails: canMutate,
        canChangeVisibility: canMutate,
        canChangeCover: true,
        canAddTracks: canMutate,
        canRemoveTracks: canMutate,
        canReorderTracks: canMutate,
        canPin: remoteAllowed && canWriteLibrary,
        canMoveToFolder: remoteAllowed && canWriteLibrary,
        canShare: canShare,
      );
    }

    if (isCollaborator) {
      final canMutateTracks = remoteAllowed && canManagePlaylists;
      return PlaylistPermissions(
        isOwner: false,
        isCollaborator: true,
        inLibrary: inLibrary,
        isPinned: isPinned,
        isPublic: isPublic,
        isSystem: false,
        isLocal: isLocal,
        isRemoteBacked: isRemoteBacked,
        canSaveToLibrary: remoteAllowed && canWriteLibrary && !inLibrary,
        canRemoveFromLibrary: remoteAllowed && canWriteLibrary && inLibrary,
        canDelete: false,
        canEditDetails: false,
        canChangeVisibility: false,
        canChangeCover: true,
        canAddTracks: canMutateTracks,
        canRemoveTracks: canMutateTracks,
        canReorderTracks: canMutateTracks,
        canPin: remoteAllowed && canWriteLibrary && inLibrary,
        canMoveToFolder: remoteAllowed && canWriteLibrary && inLibrary,
        canShare: canShare,
      );
    }

    return PlaylistPermissions(
      isOwner: false,
      isCollaborator: false,
      inLibrary: inLibrary,
      isPinned: isPinned,
      isPublic: isPublic,
      isSystem: false,
      isLocal: isLocal,
      isRemoteBacked: isRemoteBacked,
      canSaveToLibrary: remoteAllowed && canWriteLibrary && !inLibrary,
      canRemoveFromLibrary: remoteAllowed && canWriteLibrary && inLibrary,
      canDelete: false,
      canEditDetails: false,
      canChangeVisibility: false,
      canChangeCover: true,
      canAddTracks: false,
      canRemoveTracks: false,
      canReorderTracks: false,
      canPin: remoteAllowed && canWriteLibrary && inLibrary,
      canMoveToFolder: remoteAllowed && canWriteLibrary && inLibrary,
      canShare: canShare,
    );
  }

  factory PlaylistPermissions.readOnly({
    bool inLibrary = false,
    bool isPinned = false,
    bool? isPublic,
    bool isOwner = false,
    bool isCollaborator = false,
    bool isSystem = false,
    bool canShare = true,
  }) {
    return PlaylistPermissions(
      isOwner: isOwner,
      isCollaborator: isCollaborator,
      inLibrary: inLibrary,
      isPinned: isPinned,
      isPublic: isPublic,
      isSystem: isSystem,
      canChangeCover: true,
      canShare: canShare,
    );
  }

  bool get canEditTracks => canAddTracks || canRemoveTracks || canReorderTracks;

  /// Applies the global `allowWriting` toggle. Local-only playlists stay
  /// unaffected so users can still manage on-device playlists in read-only mode.
  PlaylistPermissions applyWriteGate(bool allowWriting) {
    if (allowWriting || (isLocal && !isRemoteBacked)) return this;
    return copyWith(
      canSaveToLibrary: false,
      canRemoveFromLibrary: false,
      canDelete: false,
      canEditDetails: false,
      canChangeVisibility: false,
      canAddTracks: false,
      canRemoveTracks: false,
      canReorderTracks: false,
      canPin: false,
      canMoveToFolder: false,
    );
  }

  PlaylistPermissions copyWith({
    bool? isOwner,
    bool? isCollaborator,
    bool? inLibrary,
    bool? isPinned,
    bool? isPublic,
    bool clearIsPublic = false,
    bool? isSystem,
    bool? isLocal,
    bool? isRemoteBacked,
    bool? canSaveToLibrary,
    bool? canRemoveFromLibrary,
    bool? canDelete,
    bool? canEditDetails,
    bool? canChangeVisibility,
    bool? canChangeCover,
    bool? canAddTracks,
    bool? canRemoveTracks,
    bool? canReorderTracks,
    bool? canPin,
    bool? canMoveToFolder,
    bool? canShare,
  }) {
    return PlaylistPermissions(
      isOwner: isOwner ?? this.isOwner,
      isCollaborator: isCollaborator ?? this.isCollaborator,
      inLibrary: inLibrary ?? this.inLibrary,
      isPinned: isPinned ?? this.isPinned,
      isPublic: clearIsPublic ? null : (isPublic ?? this.isPublic),
      isSystem: isSystem ?? this.isSystem,
      isLocal: isLocal ?? this.isLocal,
      isRemoteBacked: isRemoteBacked ?? this.isRemoteBacked,
      canSaveToLibrary: canSaveToLibrary ?? this.canSaveToLibrary,
      canRemoveFromLibrary: canRemoveFromLibrary ?? this.canRemoveFromLibrary,
      canDelete: canDelete ?? this.canDelete,
      canEditDetails: canEditDetails ?? this.canEditDetails,
      canChangeVisibility: canChangeVisibility ?? this.canChangeVisibility,
      canChangeCover: canChangeCover ?? this.canChangeCover,
      canAddTracks: canAddTracks ?? this.canAddTracks,
      canRemoveTracks: canRemoveTracks ?? this.canRemoveTracks,
      canReorderTracks: canReorderTracks ?? this.canReorderTracks,
      canPin: canPin ?? this.canPin,
      canMoveToFolder: canMoveToFolder ?? this.canMoveToFolder,
      canShare: canShare ?? this.canShare,
    );
  }

  Map<String, dynamic> toJson() => {
    'is_owner': isOwner,
    'is_collaborator': isCollaborator,
    'in_library': inLibrary,
    'is_pinned': isPinned,
    if (isPublic != null) 'is_public': isPublic,
    'is_system': isSystem,
    'is_local': isLocal,
    'is_remote_backed': isRemoteBacked,
    'can_save_to_library': canSaveToLibrary,
    'can_remove_from_library': canRemoveFromLibrary,
    'can_delete': canDelete,
    'can_edit_details': canEditDetails,
    'can_change_visibility': canChangeVisibility,
    'can_change_cover': canChangeCover,
    'can_add_tracks': canAddTracks,
    'can_remove_tracks': canRemoveTracks,
    'can_reorder_tracks': canReorderTracks,
    'can_pin': canPin,
    'can_move_to_folder': canMoveToFolder,
    'can_share': canShare,
  };

  factory PlaylistPermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    return PlaylistPermissions(
      isOwner: b('is_owner', 'isOwner'),
      isCollaborator: b('is_collaborator', 'isCollaborator'),
      inLibrary: b('in_library', 'inLibrary'),
      isPinned: b('is_pinned', 'isPinned'),
      isPublic: (json['is_public'] ?? json['isPublic']) as bool?,
      isSystem: b('is_system', 'isSystem'),
      isLocal: b('is_local', 'isLocal'),
      isRemoteBacked: b('is_remote_backed', 'isRemoteBacked', true),
      canSaveToLibrary: b('can_save_to_library', 'canSaveToLibrary'),
      canRemoveFromLibrary: b('can_remove_from_library', 'canRemoveFromLibrary'),
      canDelete: b('can_delete', 'canDelete'),
      canEditDetails: b('can_edit_details', 'canEditDetails'),
      canChangeVisibility: b('can_change_visibility', 'canChangeVisibility'),
      canChangeCover: b('can_change_cover', 'canChangeCover', true),
      canAddTracks: b('can_add_tracks', 'canAddTracks'),
      canRemoveTracks: b('can_remove_tracks', 'canRemoveTracks'),
      canReorderTracks: b('can_reorder_tracks', 'canReorderTracks'),
      canPin: b('can_pin', 'canPin'),
      canMoveToFolder: b('can_move_to_folder', 'canMoveToFolder'),
      canShare: b('can_share', 'canShare', true),
    );
  }
}

class AlbumPermissions {
  final bool inLibrary;
  final bool isPinned;
  final bool canSaveToLibrary;
  final bool canRemoveFromLibrary;
  final bool canPin;
  final bool canAddToPlaylist;
  final bool canShare;

  const AlbumPermissions({
    this.inLibrary = false,
    this.isPinned = false,
    this.canSaveToLibrary = false,
    this.canRemoveFromLibrary = false,
    this.canPin = false,
    this.canAddToPlaylist = true,
    this.canShare = true,
  });

  factory AlbumPermissions.readOnly({
    bool inLibrary = false,
    bool isPinned = false,
    bool canShare = true,
  }) =>
      AlbumPermissions(
        inLibrary: inLibrary,
        isPinned: isPinned,
        canAddToPlaylist: true,
        canShare: canShare,
      );

  AlbumPermissions applyWriteGate(bool allowWriting) {
    if (allowWriting) return this;
    return copyWith(
      canSaveToLibrary: false,
      canRemoveFromLibrary: false,
      canPin: false,
    );
  }

  AlbumPermissions copyWith({
    bool? inLibrary,
    bool? isPinned,
    bool? canSaveToLibrary,
    bool? canRemoveFromLibrary,
    bool? canPin,
    bool? canAddToPlaylist,
    bool? canShare,
  }) =>
      AlbumPermissions(
        inLibrary: inLibrary ?? this.inLibrary,
        isPinned: isPinned ?? this.isPinned,
        canSaveToLibrary: canSaveToLibrary ?? this.canSaveToLibrary,
        canRemoveFromLibrary: canRemoveFromLibrary ?? this.canRemoveFromLibrary,
        canPin: canPin ?? this.canPin,
        canAddToPlaylist: canAddToPlaylist ?? this.canAddToPlaylist,
        canShare: canShare ?? this.canShare,
      );

  Map<String, dynamic> toJson() => {
    'in_library': inLibrary,
    'is_pinned': isPinned,
    'can_save_to_library': canSaveToLibrary,
    'can_remove_from_library': canRemoveFromLibrary,
    'can_pin': canPin,
    'can_add_to_playlist': canAddToPlaylist,
    'can_share': canShare,
  };

  factory AlbumPermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    return AlbumPermissions(
      inLibrary: b('in_library', 'inLibrary'),
      isPinned: b('is_pinned', 'isPinned'),
      canSaveToLibrary: b('can_save_to_library', 'canSaveToLibrary'),
      canRemoveFromLibrary: b('can_remove_from_library', 'canRemoveFromLibrary'),
      canPin: b('can_pin', 'canPin'),
      canAddToPlaylist: b('can_add_to_playlist', 'canAddToPlaylist', true),
      canShare: b('can_share', 'canShare', true),
    );
  }
}

class ArtistPermissions {
  final bool isFollowing;
  final bool isPinned;
  final bool isBlocked;
  final bool canFollow;
  final bool canUnfollow;
  final bool canPin;
  final bool canBlock;
  final bool canRadio;
  final bool canShare;

  const ArtistPermissions({
    this.isFollowing = false,
    this.isPinned = false,
    this.isBlocked = false,
    this.canFollow = false,
    this.canUnfollow = false,
    this.canPin = false,
    this.canBlock = true,
    this.canRadio = false,
    this.canShare = true,
  });

  factory ArtistPermissions.readOnly({
    bool isFollowing = false,
    bool isPinned = false,
    bool isBlocked = false,
    bool canRadio = false,
    bool canShare = true,
  }) =>
      ArtistPermissions(
        isFollowing: isFollowing,
        isPinned: isPinned,
        isBlocked: isBlocked,
        canBlock: true, // local-only blocklist
        canRadio: canRadio,
        canShare: canShare,
      );

  ArtistPermissions applyWriteGate(bool allowWriting) {
    if (allowWriting) return this;
    return copyWith(canFollow: false, canUnfollow: false, canPin: false);
  }

  ArtistPermissions copyWith({
    bool? isFollowing,
    bool? isPinned,
    bool? isBlocked,
    bool? canFollow,
    bool? canUnfollow,
    bool? canPin,
    bool? canBlock,
    bool? canRadio,
    bool? canShare,
  }) =>
      ArtistPermissions(
        isFollowing: isFollowing ?? this.isFollowing,
        isPinned: isPinned ?? this.isPinned,
        isBlocked: isBlocked ?? this.isBlocked,
        canFollow: canFollow ?? this.canFollow,
        canUnfollow: canUnfollow ?? this.canUnfollow,
        canPin: canPin ?? this.canPin,
        canBlock: canBlock ?? this.canBlock,
        canRadio: canRadio ?? this.canRadio,
        canShare: canShare ?? this.canShare,
      );

  Map<String, dynamic> toJson() => {
    'is_following': isFollowing,
    'is_pinned': isPinned,
    'is_blocked': isBlocked,
    'can_follow': canFollow,
    'can_unfollow': canUnfollow,
    'can_pin': canPin,
    'can_block': canBlock,
    'can_radio': canRadio,
    'can_share': canShare,
  };

  factory ArtistPermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    return ArtistPermissions(
      isFollowing: b('is_following', 'isFollowing'),
      isPinned: b('is_pinned', 'isPinned'),
      isBlocked: b('is_blocked', 'isBlocked'),
      canFollow: b('can_follow', 'canFollow'),
      canUnfollow: b('can_unfollow', 'canUnfollow'),
      canPin: b('can_pin', 'canPin'),
      canBlock: b('can_block', 'canBlock', true),
      canRadio: b('can_radio', 'canRadio'),
      canShare: b('can_share', 'canShare', true),
    );
  }
}

class UserPermissions {
  final bool isSelf;
  final bool isFollowing;
  final bool isBlocked;
  final bool? isActivityHidden;
  final bool canEditProfile;
  final bool canFollow;
  final bool canUnfollow;
  final bool canBlock;
  final bool canHideActivity;
  final bool canShare;

  const UserPermissions({
    this.isSelf = false,
    this.isFollowing = false,
    this.isBlocked = false,
    this.isActivityHidden,
    this.canEditProfile = false,
    this.canFollow = false,
    this.canUnfollow = false,
    this.canBlock = false,
    this.canHideActivity = false,
    this.canShare = true,
  });

  factory UserPermissions.readOnly({
    bool isSelf = false,
    bool isFollowing = false,
    bool isBlocked = false,
    bool? isActivityHidden,
    bool canShare = true,
  }) =>
      UserPermissions(
        isSelf: isSelf,
        isFollowing: isFollowing,
        isBlocked: isBlocked,
        isActivityHidden: isActivityHidden,
        canShare: canShare,
      );

  UserPermissions applyWriteGate(bool allowWriting) {
    if (allowWriting) return this;
    return copyWith(
      canEditProfile: false,
      canFollow: false,
      canUnfollow: false,
      canBlock: false,
      canHideActivity: false,
    );
  }

  UserPermissions copyWith({
    bool? isSelf,
    bool? isFollowing,
    bool? isBlocked,
    bool? isActivityHidden,
    bool? canEditProfile,
    bool? canFollow,
    bool? canUnfollow,
    bool? canBlock,
    bool? canHideActivity,
    bool? canShare,
  }) =>
      UserPermissions(
        isSelf: isSelf ?? this.isSelf,
        isFollowing: isFollowing ?? this.isFollowing,
        isBlocked: isBlocked ?? this.isBlocked,
        isActivityHidden: isActivityHidden ?? this.isActivityHidden,
        canEditProfile: canEditProfile ?? this.canEditProfile,
        canFollow: canFollow ?? this.canFollow,
        canUnfollow: canUnfollow ?? this.canUnfollow,
        canBlock: canBlock ?? this.canBlock,
        canHideActivity: canHideActivity ?? this.canHideActivity,
        canShare: canShare ?? this.canShare,
      );

  Map<String, dynamic> toJson() => {
    'is_self': isSelf,
    'is_following': isFollowing,
    'is_blocked': isBlocked,
    if (isActivityHidden != null) 'is_activity_hidden': isActivityHidden,
    'can_edit_profile': canEditProfile,
    'can_follow': canFollow,
    'can_unfollow': canUnfollow,
    'can_block': canBlock,
    'can_hide_activity': canHideActivity,
    'can_share': canShare,
  };

  factory UserPermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    return UserPermissions(
      isSelf: b('is_self', 'isSelf'),
      isFollowing: b('is_following', 'isFollowing'),
      isBlocked: b('is_blocked', 'isBlocked'),
      isActivityHidden:
          (json['is_activity_hidden'] ?? json['isActivityHidden']) as bool?,
      canEditProfile: b('can_edit_profile', 'canEditProfile'),
      canFollow: b('can_follow', 'canFollow'),
      canUnfollow: b('can_unfollow', 'canUnfollow'),
      canBlock: b('can_block', 'canBlock'),
      canHideActivity: b('can_hide_activity', 'canHideActivity'),
      canShare: b('can_share', 'canShare', true),
    );
  }
}

class TrackPermissions {
  final bool isLiked;
  final bool isExcludedFromTaste;
  final bool isLocal;
  final bool isNarration;
  final bool canLike;
  final bool canUnlike;
  final bool canAddToPlaylist;
  final bool canRemoveFromPlaylist;
  final bool canReorderInPlaylist;
  final bool canExcludeFromTaste;
  final bool canViewCredits;
  final bool canRadio;
  final bool canShare;

  const TrackPermissions({
    this.isLiked = false,
    this.isExcludedFromTaste = false,
    this.isLocal = false,
    this.isNarration = false,
    this.canLike = false,
    this.canUnlike = false,
    this.canAddToPlaylist = true,
    this.canRemoveFromPlaylist = false,
    this.canReorderInPlaylist = false,
    this.canExcludeFromTaste = false,
    this.canViewCredits = false,
    this.canRadio = false,
    this.canShare = true,
  });

  factory TrackPermissions.readOnly({
    bool isLiked = false,
    bool isExcludedFromTaste = false,
    bool isLocal = false,
    bool isNarration = false,
    bool canViewCredits = false,
    bool canRadio = false,
    bool canShare = true,
  }) =>
      TrackPermissions(
        isLiked: isLiked,
        isExcludedFromTaste: isExcludedFromTaste,
        isLocal: isLocal,
        isNarration: isNarration,
        canAddToPlaylist: !isNarration,
        canViewCredits: canViewCredits,
        canRadio: canRadio,
        canShare: canShare && !isLocal && !isNarration,
      );

  TrackPermissions applyWriteGate(bool allowWriting) {
    if (allowWriting || isLocal) return this;
    return copyWith(
      canLike: false,
      canUnlike: false,
      canRemoveFromPlaylist: false,
      canReorderInPlaylist: false,
      canExcludeFromTaste: false,
    );
  }

  TrackPermissions copyWith({
    bool? isLiked,
    bool? isExcludedFromTaste,
    bool? isLocal,
    bool? isNarration,
    bool? canLike,
    bool? canUnlike,
    bool? canAddToPlaylist,
    bool? canRemoveFromPlaylist,
    bool? canReorderInPlaylist,
    bool? canExcludeFromTaste,
    bool? canViewCredits,
    bool? canRadio,
    bool? canShare,
  }) =>
      TrackPermissions(
        isLiked: isLiked ?? this.isLiked,
        isExcludedFromTaste: isExcludedFromTaste ?? this.isExcludedFromTaste,
        isLocal: isLocal ?? this.isLocal,
        isNarration: isNarration ?? this.isNarration,
        canLike: canLike ?? this.canLike,
        canUnlike: canUnlike ?? this.canUnlike,
        canAddToPlaylist: canAddToPlaylist ?? this.canAddToPlaylist,
        canRemoveFromPlaylist:
            canRemoveFromPlaylist ?? this.canRemoveFromPlaylist,
        canReorderInPlaylist: canReorderInPlaylist ?? this.canReorderInPlaylist,
        canExcludeFromTaste: canExcludeFromTaste ?? this.canExcludeFromTaste,
        canViewCredits: canViewCredits ?? this.canViewCredits,
        canRadio: canRadio ?? this.canRadio,
        canShare: canShare ?? this.canShare,
      );

  Map<String, dynamic> toJson() => {
    'is_liked': isLiked,
    'is_excluded_from_taste': isExcludedFromTaste,
    'is_local': isLocal,
    'is_narration': isNarration,
    'can_like': canLike,
    'can_unlike': canUnlike,
    'can_add_to_playlist': canAddToPlaylist,
    'can_remove_from_playlist': canRemoveFromPlaylist,
    'can_reorder_in_playlist': canReorderInPlaylist,
    'can_exclude_from_taste': canExcludeFromTaste,
    'can_view_credits': canViewCredits,
    'can_radio': canRadio,
    'can_share': canShare,
  };

  factory TrackPermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    return TrackPermissions(
      isLiked: b('is_liked', 'isLiked'),
      isExcludedFromTaste: b('is_excluded_from_taste', 'isExcludedFromTaste'),
      isLocal: b('is_local', 'isLocal'),
      isNarration: b('is_narration', 'isNarration'),
      canLike: b('can_like', 'canLike'),
      canUnlike: b('can_unlike', 'canUnlike'),
      canAddToPlaylist: b('can_add_to_playlist', 'canAddToPlaylist', true),
      canRemoveFromPlaylist:
          b('can_remove_from_playlist', 'canRemoveFromPlaylist'),
      canReorderInPlaylist:
          b('can_reorder_in_playlist', 'canReorderInPlaylist'),
      canExcludeFromTaste: b('can_exclude_from_taste', 'canExcludeFromTaste'),
      canViewCredits: b('can_view_credits', 'canViewCredits'),
      canRadio: b('can_radio', 'canRadio'),
      canShare: b('can_share', 'canShare', true),
    );
  }
}

class ShowPermissions {
  final bool inLibrary;
  final bool isPinned;
  final bool canSaveToLibrary;
  final bool canRemoveFromLibrary;
  final bool canPin;
  final bool canShare;

  const ShowPermissions({
    this.inLibrary = false,
    this.isPinned = false,
    this.canSaveToLibrary = false,
    this.canRemoveFromLibrary = false,
    this.canPin = false,
    this.canShare = true,
  });

  factory ShowPermissions.readOnly({
    bool inLibrary = false,
    bool isPinned = false,
    bool canShare = true,
  }) =>
      ShowPermissions(
        inLibrary: inLibrary,
        isPinned: isPinned,
        canShare: canShare,
      );

  ShowPermissions applyWriteGate(bool allowWriting) {
    if (allowWriting) return this;
    return copyWith(
      canSaveToLibrary: false,
      canRemoveFromLibrary: false,
      canPin: false,
    );
  }

  ShowPermissions copyWith({
    bool? inLibrary,
    bool? isPinned,
    bool? canSaveToLibrary,
    bool? canRemoveFromLibrary,
    bool? canPin,
    bool? canShare,
  }) =>
      ShowPermissions(
        inLibrary: inLibrary ?? this.inLibrary,
        isPinned: isPinned ?? this.isPinned,
        canSaveToLibrary: canSaveToLibrary ?? this.canSaveToLibrary,
        canRemoveFromLibrary: canRemoveFromLibrary ?? this.canRemoveFromLibrary,
        canPin: canPin ?? this.canPin,
        canShare: canShare ?? this.canShare,
      );

  Map<String, dynamic> toJson() => {
    'in_library': inLibrary,
    'is_pinned': isPinned,
    'can_save_to_library': canSaveToLibrary,
    'can_remove_from_library': canRemoveFromLibrary,
    'can_pin': canPin,
    'can_share': canShare,
  };

  factory ShowPermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    return ShowPermissions(
      inLibrary: b('in_library', 'inLibrary'),
      isPinned: b('is_pinned', 'isPinned'),
      canSaveToLibrary: b('can_save_to_library', 'canSaveToLibrary'),
      canRemoveFromLibrary: b('can_remove_from_library', 'canRemoveFromLibrary'),
      canPin: b('can_pin', 'canPin'),
      canShare: b('can_share', 'canShare', true),
    );
  }
}

class EpisodePermissions {
  final bool inLibrary;
  final bool isFinished;
  final bool isVideoOnly;
  final bool canSaveToLibrary;
  final bool canRemoveFromLibrary;
  final bool canPlay;
  final bool canMarkPlayed;
  final bool canAddToPlaylist;
  final bool canShare;

  const EpisodePermissions({
    this.inLibrary = false,
    this.isFinished = false,
    this.isVideoOnly = false,
    this.canSaveToLibrary = false,
    this.canRemoveFromLibrary = false,
    this.canPlay = true,
    this.canMarkPlayed = true,
    this.canAddToPlaylist = true,
    this.canShare = true,
  });

  factory EpisodePermissions.readOnly({
    bool inLibrary = false,
    bool isFinished = false,
    bool isVideoOnly = false,
    bool canShare = true,
  }) =>
      EpisodePermissions(
        inLibrary: inLibrary,
        isFinished: isFinished,
        isVideoOnly: isVideoOnly,
        canPlay: !isVideoOnly,
        canMarkPlayed: true, // local EpisodeProgressStore
        canAddToPlaylist: true,
        canShare: canShare,
      );

  EpisodePermissions applyWriteGate(bool allowWriting) {
    if (allowWriting) return this;
    return copyWith(canSaveToLibrary: false, canRemoveFromLibrary: false);
  }

  EpisodePermissions copyWith({
    bool? inLibrary,
    bool? isFinished,
    bool? isVideoOnly,
    bool? canSaveToLibrary,
    bool? canRemoveFromLibrary,
    bool? canPlay,
    bool? canMarkPlayed,
    bool? canAddToPlaylist,
    bool? canShare,
  }) =>
      EpisodePermissions(
        inLibrary: inLibrary ?? this.inLibrary,
        isFinished: isFinished ?? this.isFinished,
        isVideoOnly: isVideoOnly ?? this.isVideoOnly,
        canSaveToLibrary: canSaveToLibrary ?? this.canSaveToLibrary,
        canRemoveFromLibrary: canRemoveFromLibrary ?? this.canRemoveFromLibrary,
        canPlay: canPlay ?? this.canPlay,
        canMarkPlayed: canMarkPlayed ?? this.canMarkPlayed,
        canAddToPlaylist: canAddToPlaylist ?? this.canAddToPlaylist,
        canShare: canShare ?? this.canShare,
      );

  Map<String, dynamic> toJson() => {
    'in_library': inLibrary,
    'is_finished': isFinished,
    'is_video_only': isVideoOnly,
    'can_save_to_library': canSaveToLibrary,
    'can_remove_from_library': canRemoveFromLibrary,
    'can_play': canPlay,
    'can_mark_played': canMarkPlayed,
    'can_add_to_playlist': canAddToPlaylist,
    'can_share': canShare,
  };

  factory EpisodePermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    final videoOnly = b('is_video_only', 'isVideoOnly');
    return EpisodePermissions(
      inLibrary: b('in_library', 'inLibrary'),
      isFinished: b('is_finished', 'isFinished'),
      isVideoOnly: videoOnly,
      canSaveToLibrary: b('can_save_to_library', 'canSaveToLibrary'),
      canRemoveFromLibrary: b('can_remove_from_library', 'canRemoveFromLibrary'),
      canPlay: b('can_play', 'canPlay', !videoOnly),
      canMarkPlayed: b('can_mark_played', 'canMarkPlayed', true),
      canAddToPlaylist: b('can_add_to_playlist', 'canAddToPlaylist', true),
      canShare: b('can_share', 'canShare', true),
    );
  }
}

class FolderPermissions {
  final bool isRemote;
  final bool isPinned;
  final bool canRename;
  final bool canDelete;
  final bool canPin;
  final bool canChangeThumbnail;
  final bool canMoveItems;

  const FolderPermissions({
    this.isRemote = false,
    this.isPinned = false,
    this.canRename = true,
    this.canDelete = true,
    this.canPin = true,
    this.canChangeThumbnail = true,
    this.canMoveItems = true,
  });

  factory FolderPermissions.local({bool isPinned = false}) => FolderPermissions(
    isRemote: false,
    isPinned: isPinned,
    canRename: true,
    canDelete: true,
    canPin: true,
    canChangeThumbnail: true,
    canMoveItems: true,
  );

  FolderPermissions applyWriteGate(bool allowWriting) {
    if (allowWriting || !isRemote) return this;
    return copyWith(
      canRename: false,
      canDelete: false,
      canPin: false,
      canMoveItems: false,
    );
  }

  FolderPermissions copyWith({
    bool? isRemote,
    bool? isPinned,
    bool? canRename,
    bool? canDelete,
    bool? canPin,
    bool? canChangeThumbnail,
    bool? canMoveItems,
  }) =>
      FolderPermissions(
        isRemote: isRemote ?? this.isRemote,
        isPinned: isPinned ?? this.isPinned,
        canRename: canRename ?? this.canRename,
        canDelete: canDelete ?? this.canDelete,
        canPin: canPin ?? this.canPin,
        canChangeThumbnail: canChangeThumbnail ?? this.canChangeThumbnail,
        canMoveItems: canMoveItems ?? this.canMoveItems,
      );

  Map<String, dynamic> toJson() => {
    'is_remote': isRemote,
    'is_pinned': isPinned,
    'can_rename': canRename,
    'can_delete': canDelete,
    'can_pin': canPin,
    'can_change_thumbnail': canChangeThumbnail,
    'can_move_items': canMoveItems,
  };

  factory FolderPermissions.fromJson(Map<String, dynamic> json) {
    bool b(String snake, String camel, [bool fallback = false]) =>
        (json[snake] ?? json[camel]) as bool? ?? fallback;
    return FolderPermissions(
      isRemote: b('is_remote', 'isRemote'),
      isPinned: b('is_pinned', 'isPinned'),
      canRename: b('can_rename', 'canRename', true),
      canDelete: b('can_delete', 'canDelete', true),
      canPin: b('can_pin', 'canPin', true),
      canChangeThumbnail: b('can_change_thumbnail', 'canChangeThumbnail', true),
      canMoveItems: b('can_move_items', 'canMoveItems', true),
    );
  }
}
