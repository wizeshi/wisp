// Copyright © 2026 wizeshi

// ignore_for_file: non_constant_identifier_names

/// Generic metadata models for multi-source music cartridges
library;

export 'package:wisp/data/models/dj_models.dart';
export 'package:wisp/data/models/metadata_capability.dart';

String normalizeSource(dynamic source, {String fallback = ''}) {
  if (source == null) return fallback;
  final str = source.toString().trim();
  if (str.isEmpty) return fallback;
  if (str.toLowerCase() == 'spotifyinternal') return 'spotify';
  return str;
}

enum SearchBestMatchKind {
  track,
  artist,
  album,
  playlist;

  String toJson() => name;

  static SearchBestMatchKind fromJson(String json) {
    return SearchBestMatchKind.values.firstWhere(
      (e) => e.name == json,
      orElse: () => SearchBestMatchKind.track,
    );
  }
}

class SearchBestMatch {
  final SearchBestMatchKind kind;
  final GenericSong? track;
  final GenericSimpleArtist? artist;
  final GenericAlbum? album;
  final GenericPlaylist? playlist;

  const SearchBestMatch._({
    required this.kind,
    this.track,
    this.artist,
    this.album,
    this.playlist,
  });

  const SearchBestMatch.track(GenericSong track)
    : this._(kind: SearchBestMatchKind.track, track: track);

  const SearchBestMatch.artist(GenericSimpleArtist artist)
    : this._(kind: SearchBestMatchKind.artist, artist: artist);

  const SearchBestMatch.album(GenericAlbum album)
    : this._(kind: SearchBestMatchKind.album, album: album);

  const SearchBestMatch.playlist(GenericPlaylist playlist)
    : this._(kind: SearchBestMatchKind.playlist, playlist: playlist);

  Map<String, dynamic> toJson() => {
    'kind': kind.toJson(),
    'track': track?.toJson(),
    'artist': artist?.toJson(),
    'album': album?.toJson(),
    'playlist': playlist?.toJson(),
  };

  factory SearchBestMatch.fromJson(Map<String, dynamic> json) {
    final kind = SearchBestMatchKind.fromJson(json['kind'] as String);
    switch (kind) {
      case SearchBestMatchKind.track:
        final track = json['track'] as Map<String, dynamic>?;
        if (track != null) {
          return SearchBestMatch.track(GenericSong.fromJson(track));
        }
        break;
      case SearchBestMatchKind.artist:
        final artist = json['artist'] as Map<String, dynamic>?;
        if (artist != null) {
          return SearchBestMatch.artist(GenericSimpleArtist.fromJson(artist));
        }
        break;
      case SearchBestMatchKind.album:
        final album = json['album'] as Map<String, dynamic>?;
        if (album != null) {
          return SearchBestMatch.album(GenericAlbum.fromJson(album));
        }
        break;
      case SearchBestMatchKind.playlist:
        final playlist = json['playlist'] as Map<String, dynamic>?;
        if (playlist != null) {
          return SearchBestMatch.playlist(GenericPlaylist.fromJson(playlist));
        }
        break;
    }
    throw const FormatException('Invalid SearchBestMatch payload');
  }
}

class SearchResults {
  final List<GenericSong> tracks;
  final List<GenericSimpleArtist> artists;
  final List<GenericAlbum> albums;
  final List<GenericPlaylist> playlists;
  final SearchBestMatch? bestMatch;

  SearchResults({
    required this.tracks,
    required this.artists,
    required this.albums,
    required this.playlists,
    this.bestMatch,
  });

  Map<String, dynamic> toJson() => {
    'tracks': tracks.map((t) => t.toJson()).toList(),
    'artists': artists.map((a) => a.toJson()).toList(),
    'albums': albums.map((a) => a.toJson()).toList(),
    'playlists': playlists.map((p) => p.toJson()).toList(),
    'best_match': bestMatch?.toJson(),
  };

  factory SearchResults.fromJson(Map<String, dynamic> json) {
    final bestMatchJson = json['best_match'] as Map<String, dynamic>?;
    final tracks = (json['tracks'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(GenericSong.fromJson)
        .toList();
    return SearchResults(
      tracks: tracks,
      artists: (json['artists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleArtist.fromJson)
          .toList(),
      albums: (json['albums'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericAlbum.fromJson)
          .toList(),
      playlists: (json['playlists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericPlaylist.fromJson)
          .toList(),
      bestMatch: bestMatchJson == null
          ? (tracks.isNotEmpty ? SearchBestMatch.track(tracks.first) : null)
          : SearchBestMatch.fromJson(bestMatchJson),
    );
  }
}

class GenericSimpleArtist {
  final String id;
  final String source;
  final String name;
  final String thumbnailUrl;
  final bool isPinned;

  GenericSimpleArtist({
    required this.id,
    required this.source,
    required this.name,
    required this.thumbnailUrl,
    this.isPinned = false,
  });

  GenericSimpleArtist copyWith({
    String? id,
    String? source,
    String? name,
    String? thumbnailUrl,
    bool? isPinned,
  }) {
    return GenericSimpleArtist(
      id: id ?? this.id,
      source: source ?? this.source,
      name: name ?? this.name,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'name': name,
    'thumbnail_url': thumbnailUrl,
    'is_pinned': isPinned,
  };

  factory GenericSimpleArtist.fromJson(Map<String, dynamic> json) {
    return GenericSimpleArtist(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      name: json['name'] as String,
      thumbnailUrl: json['thumbnail_url'] as String? ?? '',
      isPinned: json['is_pinned'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericSimpleArtist &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source &&
          name == other.name &&
          thumbnailUrl == other.thumbnailUrl;

  @override
  int get hashCode =>
      id.hashCode ^ source.hashCode ^ name.hashCode ^ thumbnailUrl.hashCode;
}

class GenericSimpleAlbum {
  final String id;
  final String source;
  final String title;
  final String thumbnailUrl;
  final List<GenericSimpleArtist> artists;
  final String label;
  final DateTime releaseDate;
  final bool isPinned;

  GenericSimpleAlbum({
    required this.id,
    required this.source,
    required this.title,
    required this.thumbnailUrl,
    required this.artists,
    required this.label,
    required this.releaseDate,
    this.isPinned = false,
  });

  GenericSimpleAlbum copyWith({
    String? id,
    String? source,
    String? title,
    String? thumbnailUrl,
    List<GenericSimpleArtist>? artists,
    String? label,
    DateTime? releaseDate,
    bool? isPinned,
  }) {
    return GenericSimpleAlbum(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      artists: artists ?? this.artists,
      label: label ?? this.label,
      releaseDate: releaseDate ?? this.releaseDate,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'thumbnail_url': thumbnailUrl,
    'artists': artists.map((a) => a.toJson()).toList(),
    'label': label,
    'release_date': releaseDate.toIso8601String(),
    'is_pinned': isPinned,
  };

  factory GenericSimpleAlbum.fromJson(Map<String, dynamic> json) {
    return GenericSimpleAlbum(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      title: json['title'] as String,
      thumbnailUrl: json['thumbnail_url'] as String? ?? '',
      artists: (json['artists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleArtist.fromJson)
          .toList(),
      label: json['label'] as String? ?? '',
      releaseDate:
          DateTime.tryParse(json['release_date'] as String? ?? '') ??
          DateTime(1970),
      isPinned: json['is_pinned'] as bool? ?? false,
    );
  }

  GenericAlbum toAlbum() {
    return GenericAlbum(
      id: id,
      source: source,
      title: title,
      thumbnailUrl: thumbnailUrl,
      artists: artists,
      label: label,
      releaseDate: releaseDate,
      explicit: false,
      durationSecs: 0,
      isPinned: isPinned,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericSimpleAlbum &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source;

  @override
  int get hashCode => id.hashCode ^ source.hashCode;
}

class GenericSong {
  final String id;
  final String source;
  final String title;
  final List<GenericSimpleArtist> artists;
  final String thumbnailUrl;
  final bool explicit;
  final GenericSimpleAlbum? album;
  final int durationSecs;
  final List<String>? languages;
  final bool isNarration;
  final String? narrationText;
  final String? directStreamUrl;
  final String? narrationAudioBase64;

  GenericSong({
    required this.id,
    required this.source,
    required this.title,
    required this.artists,
    required this.thumbnailUrl,
    required this.explicit,
    required this.durationSecs,
    this.album,
    this.languages,
    this.isNarration = false,
    this.narrationText,
    this.directStreamUrl,
    this.narrationAudioBase64,
  });

  /// Returns the spoken narration caption when this is a DJ speech clip with
  /// transcript text; otherwise returns [title].
  String get displayTitle =>
      (isNarration &&
              narrationText != null &&
              narrationText!.trim().isNotEmpty)
          ? narrationText!.trim()
          : title;

  GenericSong copyWith({
    String? id,
    String? source,
    String? title,
    List<GenericSimpleArtist>? artists,
    String? thumbnailUrl,
    bool? explicit,
    GenericSimpleAlbum? album,
    int? durationSecs,
    List<String>? languages,
    bool? isNarration,
    String? narrationText,
    String? directStreamUrl,
    String? narrationAudioBase64,
  }) {
    return GenericSong(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      artists: artists ?? this.artists,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      explicit: explicit ?? this.explicit,
      album: album ?? this.album,
      durationSecs: durationSecs ?? this.durationSecs,
      languages: languages ?? this.languages,
      isNarration: isNarration ?? this.isNarration,
      narrationText: narrationText ?? this.narrationText,
      directStreamUrl: directStreamUrl ?? this.directStreamUrl,
      narrationAudioBase64:
          narrationAudioBase64 ?? this.narrationAudioBase64,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'artists': artists.map((a) => a.toJson()).toList(),
    'thumbnail_url': thumbnailUrl,
    'explicit': explicit,
    'album': album?.toJson(),
    'duration_secs': durationSecs,
    'languages': languages,
    if (isNarration) 'is_narration': true,
    if (narrationText != null) 'narration_text': narrationText,
    if (directStreamUrl != null) 'direct_stream_url': directStreamUrl,
    if (narrationAudioBase64 != null)
      'narration_audio_base64': narrationAudioBase64,
  };

  factory GenericSong.fromJson(Map<String, dynamic> json) {
    final isNarration = (json['is_narration'] ?? json['isNarration']) == true;
    return GenericSong(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      title: json['title'] as String,
      artists: (json['artists'] as List? ?? const [])
          .whereType<Map>()
          .map((a) => GenericSimpleArtist.fromJson(a.cast<String, dynamic>()))
          .toList(),
      thumbnailUrl: json['thumbnail_url'] as String? ?? '',
      explicit: json['explicit'] as bool? ?? false,
      album: json['album'] != null
          ? GenericSimpleAlbum.fromJson(
              (json['album'] as Map).cast<String, dynamic>(),
            )
          : null,
      durationSecs: (json['duration_secs'] as num?)?.toInt() ??
          (((json['duration_ms'] ?? json['durationMs'] ?? json['duration']) as num?)?.toInt() ?? 0) ~/ 1000,
      languages: json['languages'] != null
          ? (json['languages'] as List).map((l) => l as String).toList()
          : null,
      isNarration: isNarration,
      narrationText: (json['narration_text'] ?? json['narrationText'])
          ?.toString(),
      directStreamUrl: (json['direct_stream_url'] ?? json['directStreamUrl'])
          ?.toString(),
      narrationAudioBase64:
          (json['narration_audio_base64'] ?? json['narrationAudioBase64'])
              ?.toString(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericSong &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source;

  @override
  int get hashCode => id.hashCode ^ source.hashCode;
}

class GenericAlbum {
  final String id;
  final String source;
  final String title;
  final String thumbnailUrl;
  final List<GenericSimpleArtist> artists;
  final String label;
  final DateTime releaseDate;
  final bool explicit;
  final List<GenericSong>? songs;
  final int durationSecs;
  final int? total;
  final bool? hasMore;
  final bool isPinned;

  GenericAlbum({
    required this.id,
    required this.source,
    required this.title,
    required this.thumbnailUrl,
    required this.artists,
    required this.label,
    required this.releaseDate,
    required this.explicit,
    this.songs,
    required this.durationSecs,
    this.total,
    this.hasMore,
    this.isPinned = false,
  });

  GenericAlbum copyWith({
    String? id,
    String? source,
    String? title,
    String? thumbnailUrl,
    List<GenericSimpleArtist>? artists,
    String? label,
    DateTime? releaseDate,
    bool? explicit,
    List<GenericSong>? songs,
    int? durationSecs,
    int? total,
    bool? hasMore,
    bool? isPinned,
  }) {
    return GenericAlbum(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      artists: artists ?? this.artists,
      label: label ?? this.label,
      releaseDate: releaseDate ?? this.releaseDate,
      explicit: explicit ?? this.explicit,
      songs: songs ?? this.songs,
      durationSecs: durationSecs ?? this.durationSecs,
      total: total ?? this.total,
      hasMore: hasMore ?? this.hasMore,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'thumbnail_url': thumbnailUrl,
    'artists': artists.map((a) => a.toJson()).toList(),
    'label': label,
    'release_date': releaseDate.toIso8601String(),
    'explicit': explicit,
    'songs': songs?.map((s) => s.toJson()).toList(),
    'duration_secs': durationSecs,
    'total': total,
    'has_more': hasMore,
    'is_pinned': isPinned,
  };

  factory GenericAlbum.fromJson(Map<String, dynamic> json) {
    return GenericAlbum(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      title: json['title'] as String,
      thumbnailUrl: json['thumbnail_url'] as String? ?? '',
      artists: (json['artists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleArtist.fromJson)
          .toList(),
      label: json['label'] as String? ?? '',
      releaseDate:
          DateTime.tryParse(json['release_date'] as String? ?? '') ??
          DateTime(1970),
      explicit: json['explicit'] as bool? ?? false,
      songs: json['songs'] != null
          ? (json['songs'] as List)
                .map((s) => GenericSong.fromJson(s as Map<String, dynamic>))
                .toList()
          : null,
      durationSecs: (json['duration_secs'] as num?)?.toInt() ?? 0,
      total: json['total'] as int?,
      hasMore: json['has_more'] as bool?,
      isPinned: json['is_pinned'] as bool? ?? false,
    );
  }
}

class GenericSimpleUser {
  final String id;
  final String source;
  final String displayName;
  final String? avatarUrl;
  final int? followerCount;
  final bool? isFollowing;
  final bool? isFollowed;
  final int? color;
  final String? profileUrl;
  final bool isArtist;

  GenericSimpleUser({
    required this.id,
    required this.source,
    required this.displayName,
    this.avatarUrl,
    this.followerCount,
    this.isFollowing,
    this.isFollowed,
    this.color,
    this.profileUrl,
    this.isArtist = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'display_name': displayName,
    'avatar_url': avatarUrl,
    'follower_count': followerCount,
    'is_following': isFollowing,
    'is_followed': isFollowed,
    'color': color,
    'profile_url': profileUrl,
    'is_artist': isArtist,
  };

  factory GenericSimpleUser.fromJson(Map<String, dynamic> json) {
    return GenericSimpleUser(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      displayName: json['display_name'] as String,
      avatarUrl: json['avatar_url'] as String?,
      followerCount: json['follower_count'] as int?,
      isFollowing: json['is_following'] as bool?,
      isFollowed: json['is_followed'] as bool?,
      color: json['color'] as int?,
      profileUrl: json['profile_url'] as String?,
      isArtist: json['is_artist'] == true,
    );
  }
}

class GenericSimplePlaylist {
  final String id;
  final String source;
  final String title;
  final String? thumbnailUrl;
  final GenericSimpleUser? owner;
  final int? followerCount;
  final String? profileUrl;

  GenericSimplePlaylist({
    required this.id,
    required this.source,
    required this.title,
    this.thumbnailUrl,
    this.owner,
    this.followerCount,
    this.profileUrl,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'thumbnail_url': thumbnailUrl,
    'owner': owner?.toJson(),
    'follower_count': followerCount,
    'profile_url': profileUrl,
  };

  factory GenericSimplePlaylist.fromJson(Map<String, dynamic> json) {
    return GenericSimplePlaylist(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      title: json['title'] as String,
      thumbnailUrl: json['thumbnail_url'] as String?,
      owner: json['owner'] != null
          ? GenericSimpleUser.fromJson(json['owner'] as Map<String, dynamic>)
          : null,
      followerCount: json['follower_count'] as int?,
      profileUrl: json['profile_url'] as String?,
    );
  }

  GenericPlaylist toPlaylist() {
    return GenericPlaylist(
      id: id,
      source: source,
      title: title,
      thumbnailUrl: thumbnailUrl ?? '',
      author: owner ?? GenericSimpleUser(id: '', source: source, displayName: ''),
      songs: null,
      durationSecs: 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericSimplePlaylist &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source &&
          title == other.title &&
          thumbnailUrl == other.thumbnailUrl &&
          owner == other.owner &&
          followerCount == other.followerCount &&
          profileUrl == other.profileUrl;

  @override
  int get hashCode =>
      id.hashCode ^
      source.hashCode ^
      title.hashCode ^
      thumbnailUrl.hashCode ^
      owner.hashCode ^
      followerCount.hashCode ^
      profileUrl.hashCode;
}

class GenericUser {
  final String id;
  final String source;
  final String displayName;
  final String? avatarUrl;
  final int? followerCount;
  final int? followingCount;
  final List<GenericSimpleArtist> recentArtists;
  final List<GenericSimplePlaylist> publicPlaylists;
  final List<GenericSimpleUser> followers;
  final List<GenericSimpleUser> following;

  GenericUser({
    required this.id,
    required this.source,
    required this.displayName,
    this.avatarUrl,
    this.followerCount,
    this.followingCount,
    required this.recentArtists,
    required this.publicPlaylists,
    required this.followers,
    required this.following,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'display_name': displayName,
    'avatar_url': avatarUrl,
    'follower_count': followerCount,
    'following_count': followingCount,
    'recent_artists': recentArtists.map((artist) => artist.toJson()).toList(),
    'public_playlists': publicPlaylists
        .map((playlist) => playlist.toJson())
        .toList(),
    'followers': followers.map((user) => user.toJson()).toList(),
    'following': following.map((user) => user.toJson()).toList(),
  };

  factory GenericUser.fromJson(Map<String, dynamic> json) {
    return GenericUser(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      displayName: json['display_name'] as String,
      avatarUrl: json['avatar_url'] as String?,
      followerCount: json['follower_count'] as int?,
      followingCount: json['following_count'] as int?,
      recentArtists: (json['recent_artists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleArtist.fromJson)
          .toList(),
      publicPlaylists: (json['public_playlists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimplePlaylist.fromJson)
          .toList(),
      followers: (json['followers'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleUser.fromJson)
          .toList(),
      following: (json['following'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleUser.fromJson)
          .toList(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericUser &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source &&
          displayName == other.displayName &&
          avatarUrl == other.avatarUrl &&
          followerCount == other.followerCount &&
          followingCount == other.followingCount &&
          recentArtists == other.recentArtists &&
          publicPlaylists == other.publicPlaylists &&
          followers == other.followers &&
          following == other.following;

  @override
  int get hashCode =>
      id.hashCode ^
      source.hashCode ^
      displayName.hashCode ^
      avatarUrl.hashCode ^
      followerCount.hashCode ^
      followingCount.hashCode ^
      recentArtists.hashCode ^
      publicPlaylists.hashCode ^
      followers.hashCode ^
      following.hashCode;
}

class PlaylistItem {
  final String id;
  final String? uid;
  final String source;
  final String title;
  final List<GenericSimpleArtist> artists;
  final String thumbnailUrl;
  final bool explicit;
  final GenericSimpleAlbum? album;
  final int durationSecs;
  final DateTime addedAt;
  final int trackNumber;

  PlaylistItem({
    required this.id,
    this.uid,
    required this.source,
    required this.title,
    required this.artists,
    required this.thumbnailUrl,
    required this.explicit,
    this.album,
    required this.durationSecs,
    required this.addedAt,
    required this.trackNumber,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'uid': uid,
    'source': source,
    'title': title,
    'artists': artists.map((a) => a.toJson()).toList(),
    'thumbnail_url': thumbnailUrl,
    'explicit': explicit,
    'album': album?.toJson(),
    'duration_secs': durationSecs,
    'added_at': addedAt.toIso8601String(),
    'track_number': trackNumber,
  };

  factory PlaylistItem.fromJson(Map<String, dynamic> json) {
    return PlaylistItem(
      id: json['id'] as String,
      uid: json['uid'] as String?,
      source: normalizeSource(json['source']),
      title: json['title'] as String,
      artists: (json['artists'] as List)
          .map((a) => GenericSimpleArtist.fromJson(a as Map<String, dynamic>))
          .toList(),
      thumbnailUrl: json['thumbnail_url'] as String,
      explicit: json['explicit'] as bool,
      album: json['album'] != null
          ? GenericSimpleAlbum.fromJson(json['album'] as Map<String, dynamic>)
          : null,
      durationSecs: (json['duration_secs'] as num?)?.toInt() ??
          (((json['duration_ms'] ?? json['durationMs'] ?? json['duration']) as num?)?.toInt() ?? 0) ~/ 1000,
      addedAt: json['added_at'] != null
          ? (DateTime.tryParse(json['added_at'] as String) ?? DateTime.now())
          : DateTime.now(),
      trackNumber: (json['track_number'] as num?)?.toInt() ?? 0,
    );
  }
}

class GenericPlaylist {
  final String id;
  final String source;
  final String title;
  final String? description;
  final String thumbnailUrl;
  final GenericSimpleUser author;
  final List<PlaylistItem>? songs;
  final int durationSecs;
  final int? total;
  final bool? hasMore;
  final bool isPinned;

  GenericPlaylist({
    required this.id,
    required this.source,
    required this.title,
    required this.thumbnailUrl,
    required this.author,
    this.songs,
    required this.durationSecs,
    this.total,
    this.hasMore,
    this.description,
    this.isPinned = false,
  });

  GenericPlaylist copyWith({
    String? id,
    String? source,
    String? title,
    String? description,
    String? thumbnailUrl,
    GenericSimpleUser? author,
    List<PlaylistItem>? songs,
    int? durationSecs,
    int? total,
    bool? hasMore,
    bool? isPinned,
  }) {
    return GenericPlaylist(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      description: description ?? this.description,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      author: author ?? this.author,
      songs: songs ?? this.songs,
      durationSecs: durationSecs ?? this.durationSecs,
      total: total ?? this.total,
      hasMore: hasMore ?? this.hasMore,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'description': description,
    'thumbnail_url': thumbnailUrl,
    'author': author.toJson(),
    'songs': songs?.map((s) => s.toJson()).toList(),
    'duration_secs': durationSecs,
    'total': total,
    'has_more': hasMore,
    'is_pinned': isPinned,
  };

  factory GenericPlaylist.fromJson(Map<String, dynamic> json) {
    return GenericPlaylist(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      title: json['title'] as String,
      description: json['description'] as String?,
      thumbnailUrl: json['thumbnail_url'] as String,
      author: GenericSimpleUser.fromJson(
        json['author'] as Map<String, dynamic>,
      ),
      songs: json['songs'] != null
          ? (json['songs'] as List)
                .map((s) => PlaylistItem.fromJson(s as Map<String, dynamic>))
                .toList()
          : null,
      durationSecs: json['duration_secs'] as int,
      total: json['total'] as int?,
      hasMore: json['has_more'] as bool?,
      isPinned:
          (json['is_pinned'] as bool?) ?? (json['isPinned'] as bool?) ?? false,
    );
  }
}

class GenericArtist {
  final String id;
  final String source;
  final String name;
  final String? description;
  final String thumbnailUrl;
  final int followers;
  final int? monthlyListeners;
  final List<GenericSong> topSongs;
  final List<GenericSimpleAlbum> albums;
  final bool isPinned;

  GenericArtist({
    required this.id,
    required this.source,
    required this.name,
    required this.thumbnailUrl,
    required this.followers,
    required this.topSongs,
    required this.albums,
    this.description,
    this.monthlyListeners,
    this.isPinned = false,
  });

  GenericArtist copyWith({
    String? id,
    String? source,
    String? name,
    String? description,
    String? thumbnailUrl,
    int? followers,
    int? monthlyListeners,
    List<GenericSong>? topSongs,
    List<GenericSimpleAlbum>? albums,
    bool? isPinned,
  }) {
    return GenericArtist(
      id: id ?? this.id,
      source: source ?? this.source,
      name: name ?? this.name,
      description: description ?? this.description,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      followers: followers ?? this.followers,
      monthlyListeners: monthlyListeners ?? this.monthlyListeners,
      topSongs: topSongs ?? this.topSongs,
      albums: albums ?? this.albums,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'name': name,
    'thumbnail_url': thumbnailUrl,
    'monthly_listeners': monthlyListeners,
    'top_songs': topSongs.map((s) => s.toJson()).toList(),
    'albums': albums.map((a) => a.toJson()).toList(),
    'description': description,
    'followers': followers,
    'is_pinned': isPinned,
  };

  factory GenericArtist.fromJson(Map<String, dynamic> json) {
    return GenericArtist(
      id: json['id'] as String,
      source: normalizeSource(json['source']),
      name: json['name'] as String,
      thumbnailUrl: json['thumbnail_url'] as String? ?? '',
      monthlyListeners: json['monthly_listeners'] as int?,
      followers: (json['followers'] as num?)?.toInt() ?? 0,
      topSongs: (json['top_songs'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSong.fromJson)
          .toList(),
      albums: (json['albums'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleAlbum.fromJson)
          .toList(),
      description: json['description'] as String?,
      isPinned: json['is_pinned'] as bool? ?? false,
    );
  }
}

enum LyricsSyncMode {
  word,
  line,
  unsynced;

  String get label => this == LyricsSyncMode.word
      ? 'Word'
      : this == LyricsSyncMode.line
      ? 'Line'
      : 'Unsynced';
}

enum LyricSpeaker {
  left,
  right;

  static LyricSpeaker fromString(String? val) {
    if (val == null) return LyricSpeaker.left;
    final lower = val.toLowerCase().trim();
    if (lower == 'right' || lower == 'secondary' || lower == 'opposite') {
      return LyricSpeaker.right;
    }
    return LyricSpeaker.left;
  }
}

class LyricsWord {
  final String content;
  final int startTimeMs;
  final int? endTimeMs;
  final bool partOfWord;

  const LyricsWord({
    required this.content,
    required this.startTimeMs,
    this.endTimeMs,
    this.partOfWord = false,
  });

  Map<String, dynamic> toJson() => {
    'content': content,
    'startTimeMs': startTimeMs,
    if (endTimeMs != null) 'endTimeMs': endTimeMs,
    if (partOfWord) 'partOfWord': true,
  };

  factory LyricsWord.fromJson(Map<String, dynamic> json) {
    return LyricsWord(
      content: (json['content'] ?? json['text'] ?? '').toString(),
      startTimeMs: (json['startTimeMs'] ?? json['startMs'] as num?)?.toInt() ?? 0,
      endTimeMs: (json['endTimeMs'] ?? json['endMs'] as num?)?.toInt(),
      partOfWord: json['partOfWord'] == true || json['isPartOfWord'] == true,
    );
  }
}

class BackgroundVocalLine {
  final String content;
  final int startTimeMs;
  final int? endTimeMs;
  final List<LyricsWord> words;

  const BackgroundVocalLine({
    required this.content,
    required this.startTimeMs,
    this.endTimeMs,
    this.words = const [],
  });

  bool get hasWordTiming => words.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'content': content,
    'startTimeMs': startTimeMs,
    if (endTimeMs != null) 'endTimeMs': endTimeMs,
    'words': words.map((w) => w.toJson()).toList(),
  };

  factory BackgroundVocalLine.fromJson(Map<String, dynamic> json) {
    final rawWords = (json['words'] as List?) ?? const [];
    return BackgroundVocalLine(
      content: (json['content'] ?? json['text'] ?? '').toString(),
      startTimeMs: (json['startTimeMs'] ?? json['startMs'] as num?)?.toInt() ?? 0,
      endTimeMs: (json['endTimeMs'] ?? json['endMs'] as num?)?.toInt(),
      words: rawWords
          .whereType<Map>()
          .map((w) => LyricsWord.fromJson(w.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class LyricsLine {
  final String content;
  final int startTimeMs;
  final int? endTimeMs;
  final List<LyricsWord> words;
  final LyricSpeaker speaker;
  final List<BackgroundVocalLine> background;

  const LyricsLine({
    required this.content,
    required this.startTimeMs,
    this.endTimeMs,
    this.words = const [],
    this.speaker = LyricSpeaker.left,
    this.background = const [],
  });

  bool get hasWordTiming => words.isNotEmpty;
  bool get isRightSpeaker => speaker == LyricSpeaker.right;
  bool get hasBackground => background.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'content': content,
    'startTimeMs': startTimeMs,
    if (endTimeMs != null) 'endTimeMs': endTimeMs,
    'words': words.map((w) => w.toJson()).toList(),
    if (speaker != LyricSpeaker.left) 'speaker': speaker.name,
    if (background.isNotEmpty)
      'background': background.map((b) => b.toJson()).toList(),
  };

  factory LyricsLine.fromJson(Map<String, dynamic> json) {
    final rawWords = (json['words'] as List?) ?? const [];
    final rawBg = (json['background'] as List?) ?? const [];
    final speakerStr = json['speaker'] as String?;
    final opposite = json['oppositeAligned'] == true;

    return LyricsLine(
      content: (json['content'] ?? json['text'] ?? '').toString(),
      startTimeMs: (json['startTimeMs'] ?? json['startMs'] as num?)?.toInt() ?? 0,
      endTimeMs: (json['endTimeMs'] ?? json['endMs'] as num?)?.toInt(),
      words: rawWords
          .whereType<Map>()
          .map((w) => LyricsWord.fromJson(w.cast<String, dynamic>()))
          .toList(),
      speaker: opposite
          ? LyricSpeaker.right
          : LyricSpeaker.fromString(speakerStr),
      background: rawBg
          .whereType<Map>()
          .map((b) => BackgroundVocalLine.fromJson(b.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class LyricsResult {
  final String cartridge;
  final String? customCartridgeName;
  final LyricsSyncMode syncMode;
  final String? attribution;
  final List<LyricsLine> lines;

  const LyricsResult({
    required this.cartridge,
    this.customCartridgeName,
    required this.syncMode,
    this.attribution,
    required this.lines,
  });

  String get cartridgeLabel {
    if (customCartridgeName != null &&
        customCartridgeName!.trim().isNotEmpty &&
        customCartridgeName != 'Custom') {
      return customCartridgeName!;
    }
    final trimmed = cartridge.trim();
    if (trimmed.isNotEmpty && trimmed.toLowerCase() != 'custom') {
      return trimmed[0].toUpperCase() + trimmed.substring(1);
    }
    return 'Custom';
  }

  bool get hasWordTiming => lines.any((line) => line.hasWordTiming);

  bool get isWordSynced => syncMode == LyricsSyncMode.word || hasWordTiming;

  bool get isLineSynced =>
      syncMode == LyricsSyncMode.line ||
      (!isWordSynced && lines.any((line) => line.startTimeMs > 0));

  bool get isSynced => isWordSynced || isLineSynced;

  Map<String, dynamic> toWlfJson() => {
    'version': '1.0',
    'cartridge': cartridge,
    if (customCartridgeName != null &&
        customCartridgeName!.trim().isNotEmpty &&
        customCartridgeName != cartridgeLabel &&
        customCartridgeName != 'Custom')
      'customCartridgeName': customCartridgeName,
    'syncMode': syncMode.name,
    if (attribution != null && attribution!.isNotEmpty)
      'attribution': attribution,
    'lines': lines.map((l) => l.toJson()).toList(),
  };

  factory LyricsResult.fromWlfJson(
    Map<String, dynamic> json, {
    String? fallbackCartridge,
    String? fallbackName,
  }) {
    final rawCartridgeStr =
        (json['cartridge'] as String?) ??
        fallbackCartridge ??
        'custom';
    final cartridgeId = rawCartridgeStr.trim().isEmpty
        ? 'custom'
        : rawCartridgeStr.trim().toLowerCase();

    final rawCustomName = json['customCartridgeName'] as String?;
    final String? customName;
    if (rawCustomName != null &&
        rawCustomName.trim().isNotEmpty &&
        rawCustomName != 'Custom') {
      customName = rawCustomName.trim();
    } else if (fallbackName != null &&
        fallbackName.trim().isNotEmpty &&
        fallbackName != 'Custom') {
      customName = fallbackName.trim();
    } else if (cartridgeId != 'custom') {
      customName = rawCartridgeStr.trim();
    } else {
      customName = null;
    }

    final syncModeStr = json['syncMode'] as String? ?? 'line';
    var syncMode = LyricsSyncMode.values.firstWhere(
      (m) => m.name == syncModeStr,
      orElse: () => LyricsSyncMode.line,
    );

    final attribution = json['attribution'] as String?;

    final rawLines = (json['lines'] as List?) ?? const [];
    final lines = rawLines
        .whereType<Map>()
        .map((l) => LyricsLine.fromJson(l.cast<String, dynamic>()))
        .toList();

    if (lines.any((l) => l.hasWordTiming)) {
      syncMode = LyricsSyncMode.word;
    } else if (syncMode == LyricsSyncMode.word &&
        lines.every((l) => !l.hasWordTiming)) {
      syncMode = LyricsSyncMode.line;
    }

    return LyricsResult(
      cartridge: cartridgeId,
      customCartridgeName: customName,
      syncMode: syncMode,
      attribution: attribution,
      lines: lines,
    );
  }
}

class GenericLibrary {
  final List<GenericAlbum> saved_albums;
  final List<GenericPlaylist> saved_playlists;
  final List<GenericArtist> saved_artists;

  final List<dynamic>? all_organized;
  final Map<String, String>? folderAssignments;

  const GenericLibrary({
    required this.saved_albums,
    required this.saved_playlists,
    required this.saved_artists,
    this.all_organized,
    this.folderAssignments,
  });

  Map<String, dynamic> toJson() => {
    'saved_albums': saved_albums.map((a) => a.toJson()).toList(),
    'saved_playlists': saved_playlists.map((p) => p.toJson()).toList(),
    'saved_artists': saved_artists.map((a) => a.toJson()).toList(),
    'all_organized': all_organized?.map(_serializeLibraryItem).toList(),
    'folderAssignments': folderAssignments,
  };

  static dynamic _serializeLibraryItem(dynamic item) {
    if (item is GenericAlbum) {
      return {'__wispType': 'GenericAlbum', 'data': item.toJson()};
    }
    if (item is GenericPlaylist) {
      return {'__wispType': 'GenericPlaylist', 'data': item.toJson()};
    }
    if (item is GenericArtist) {
      return {'__wispType': 'GenericArtist', 'data': item.toJson()};
    }
    if (item is GenericSimpleAlbum) {
      return {'__wispType': 'GenericSimpleAlbum', 'data': item.toJson()};
    }
    if (item is GenericSimpleArtist) {
      return {'__wispType': 'GenericSimpleArtist', 'data': item.toJson()};
    }
    if (item is GenericSong) {
      return {'__wispType': 'GenericSong', 'data': item.toJson()};
    }
    return item;
  }

  static dynamic _deserializeLibraryItem(dynamic item) {
    if (item is! Map<String, dynamic>) return item;
    final type = item['__wispType'] as String?;
    final data = item['data'] as Map<String, dynamic>?;
    if (type != null && data != null) {
      switch (type) {
        case 'GenericAlbum':
          return GenericAlbum.fromJson(data);
        case 'GenericPlaylist':
          return GenericPlaylist.fromJson(data);
        case 'GenericArtist':
          return GenericArtist.fromJson(data);
        case 'GenericSimpleAlbum':
          return GenericSimpleAlbum.fromJson(data);
        case 'GenericSimpleArtist':
          return GenericSimpleArtist.fromJson(data);
        case 'GenericSong':
          return GenericSong.fromJson(data);
        default:
          return item;
      }
    }
    if (item['__typename'] == 'Folder') {
      return item;
    }
    if (item.containsKey('author') && item.containsKey('title')) {
      return GenericPlaylist.fromJson(item);
    }
    if (item.containsKey('artists') && item.containsKey('title')) {
      return GenericSimpleAlbum.fromJson(item);
    }
    if (item.containsKey('name') && !item.containsKey('title')) {
      return GenericSimpleArtist.fromJson(item);
    }
    return item;
  }

  factory GenericLibrary.fromJson(Map<String, dynamic> json) {
    return GenericLibrary(
      saved_albums: (json['saved_albums'] as List)
          .map((a) => GenericAlbum.fromJson(a as Map<String, dynamic>))
          .toList(),
      saved_playlists: (json['saved_playlists'] as List)
          .map((p) => GenericPlaylist.fromJson(p as Map<String, dynamic>))
          .toList(),
      saved_artists: (json['saved_artists'] as List)
          .map((a) => GenericArtist.fromJson(a as Map<String, dynamic>))
          .toList(),
      all_organized: (json['all_organized'] as List?)
          ?.map(_deserializeLibraryItem)
          .toList(),
      folderAssignments: json['folderAssignments'] != null
          ? Map<String, String>.from(json['folderAssignments'] as Map)
          : null,
    );
  }
}

class GenericHome {
  final Map<String, List<dynamic>> sections;

  const GenericHome({required this.sections});

  Map<String, dynamic> toJson() => {
    'sections': sections.map(
      (key, value) => MapEntry(
        key,
        value.map((item) {
          if (item is GenericPlaylist) return {'__wispType': 'GenericPlaylist', 'data': item.toJson()};
          if (item is GenericAlbum) return {'__wispType': 'GenericAlbum', 'data': item.toJson()};
          if (item is GenericArtist) return {'__wispType': 'GenericArtist', 'data': item.toJson()};
          if (item is GenericSimpleArtist) return {'__wispType': 'GenericSimpleArtist', 'data': item.toJson()};
          if (item is GenericSong) return {'__wispType': 'GenericSong', 'data': item.toJson()};
          return item;
        }).toList(),
      ),
    ),
  };

  static dynamic _deserializeHomeItem(dynamic item) {
    if (item is! Map) return item;
    final map = item is Map<String, dynamic> ? item : item.cast<String, dynamic>();
    final type = map['__wispType'] as String?;
    final data = map['data'] as Map<String, dynamic>?;
    if (type != null && data != null) {
      switch (type) {
        case 'GenericAlbum':
          return GenericAlbum.fromJson(data);
        case 'GenericPlaylist':
          return GenericPlaylist.fromJson(data);
        case 'GenericArtist':
          return GenericArtist.fromJson(data);
        case 'GenericSimpleArtist':
          return GenericSimpleArtist.fromJson(data);
        case 'GenericSong':
          return GenericSong.fromJson(data);
        default:
          return item;
      }
    }
    final typename = map['__typename'] as String? ?? map['type'] as String?;
    if (typename != null) {
      switch (typename) {
        case 'Playlist':
        case 'PlaylistResponseWrapper':
          return GenericPlaylist.fromJson(map);
        case 'Album':
        case 'AlbumResponseWrapper':
          return GenericAlbum.fromJson(map);
        case 'Artist':
        case 'ArtistResponseWrapper':
          return GenericSimpleArtist.fromJson(map);
        case 'Track':
        case 'TrackResponseWrapper':
          return GenericSong.fromJson(map);
      }
    }
    return item;
  }

  factory GenericHome.fromJson(Map<String, dynamic> json) {
    final rawSections = (json['sections'] as Map?) ?? const {};
    return GenericHome(
      sections: rawSections.map(
        (key, value) => MapEntry(
          key.toString(),
          (value is List)
              ? value.map(_deserializeHomeItem).toList()
              : const <dynamic>[],
        ),
      ),
    );
  }
}
