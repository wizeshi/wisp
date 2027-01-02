// Copyright © 2026 wizeshi

// ignore_for_file: non_constant_identifier_names

/// Generic metadata models for multi-source music cartridges
library;

export 'package:wisp/data/models/dj_models.dart';
export 'package:wisp/data/models/entity_permissions.dart';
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
  playlist,
  show,
  episode;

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
  final GenericShow? show;
  final GenericEpisode? episode;

  const SearchBestMatch._({
    required this.kind,
    this.track,
    this.artist,
    this.album,
    this.playlist,
    this.show,
    this.episode,
  });

  const SearchBestMatch.track(GenericSong track)
    : this._(kind: SearchBestMatchKind.track, track: track);

  const SearchBestMatch.artist(GenericSimpleArtist artist)
    : this._(kind: SearchBestMatchKind.artist, artist: artist);

  const SearchBestMatch.album(GenericAlbum album)
    : this._(kind: SearchBestMatchKind.album, album: album);

  const SearchBestMatch.playlist(GenericPlaylist playlist)
    : this._(kind: SearchBestMatchKind.playlist, playlist: playlist);

  const SearchBestMatch.show(GenericShow show)
    : this._(kind: SearchBestMatchKind.show, show: show);

  const SearchBestMatch.episode(GenericEpisode episode)
    : this._(kind: SearchBestMatchKind.episode, episode: episode);

  Map<String, dynamic> toJson() => {
    'kind': kind.toJson(),
    'track': track?.toJson(),
    'artist': artist?.toJson(),
    'album': album?.toJson(),
    'playlist': playlist?.toJson(),
    if (show != null) 'show': show!.toJson(),
    if (episode != null) 'episode': episode!.toJson(),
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
      case SearchBestMatchKind.show:
        final show = json['show'] as Map?;
        if (show != null) {
          return SearchBestMatch.show(
            GenericShow.fromJson(show.cast<String, dynamic>()),
          );
        }
        break;
      case SearchBestMatchKind.episode:
        final episode = json['episode'] as Map?;
        if (episode != null) {
          return SearchBestMatch.episode(
            GenericEpisode.fromJson(episode.cast<String, dynamic>()),
          );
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
  final List<GenericShow> shows;
  final List<GenericEpisode> episodes;
  final SearchBestMatch? bestMatch;

  SearchResults({
    required this.tracks,
    required this.artists,
    required this.albums,
    required this.playlists,
    this.shows = const [],
    this.episodes = const [],
    this.bestMatch,
  });

  Map<String, dynamic> toJson() => {
    'tracks': tracks.map((t) => t.toJson()).toList(),
    'artists': artists.map((a) => a.toJson()).toList(),
    'albums': albums.map((a) => a.toJson()).toList(),
    'playlists': playlists.map((p) => p.toJson()).toList(),
    if (shows.isNotEmpty) 'shows': shows.map((s) => s.toJson()).toList(),
    if (episodes.isNotEmpty)
      'episodes': episodes.map((e) => e.toJson()).toList(),
    'best_match': bestMatch?.toJson(),
  };

  factory SearchResults.fromJson(Map<String, dynamic> json) {
    final rawBest = json['best_match'];
    final bestMatchJson =
        rawBest is Map ? rawBest.cast<String, dynamic>() : null;
    final tracks = (json['tracks'] as List? ?? const [])
        .whereType<Map>()
        .map((t) => GenericSong.fromJson(t.cast<String, dynamic>()))
        .toList();
    return SearchResults(
      tracks: tracks,
      artists: (json['artists'] as List? ?? const [])
          .whereType<Map>()
          .map((a) => GenericSimpleArtist.fromJson(a.cast<String, dynamic>()))
          .toList(),
      albums: (json['albums'] as List? ?? const [])
          .whereType<Map>()
          .map((a) => GenericAlbum.fromJson(a.cast<String, dynamic>()))
          .toList(),
      playlists: (json['playlists'] as List? ?? const [])
          .whereType<Map>()
          .map((p) => GenericPlaylist.fromJson(p.cast<String, dynamic>()))
          .toList(),
      shows: (json['shows'] as List? ?? const [])
          .whereType<Map>()
          .map((s) => GenericShow.fromJson(s.cast<String, dynamic>()))
          .toList(),
      episodes: (json['episodes'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => GenericEpisode.fromJson(e.cast<String, dynamic>()))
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
  final String? albumType;
  final bool isPinned;

  GenericSimpleAlbum({
    required this.id,
    required this.source,
    required this.title,
    required this.thumbnailUrl,
    required this.artists,
    required this.label,
    required this.releaseDate,
    this.albumType,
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
    String? albumType,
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
      albumType: albumType ?? this.albumType,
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
    if (albumType != null) 'album_type': albumType,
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
      albumType: json['album_type'] as String? ?? json['type'] as String?,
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
  final bool isEpisode;
  final String? showId;
  final String? showName;
  final String? releaseDate;
  final String? description;
  final int playedMs;
  final bool finished;
  final bool isVideoOnly;
  final String? transcriptUrl;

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
    this.isEpisode = false,
    this.showId,
    this.showName,
    this.releaseDate,
    this.description,
    this.playedMs = 0,
    this.finished = false,
    this.isVideoOnly = false,
    this.transcriptUrl,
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
    bool? isEpisode,
    String? showId,
    String? showName,
    String? releaseDate,
    String? description,
    int? playedMs,
    bool? finished,
    bool? isVideoOnly,
    String? transcriptUrl,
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
      isEpisode: isEpisode ?? this.isEpisode,
      showId: showId ?? this.showId,
      showName: showName ?? this.showName,
      releaseDate: releaseDate ?? this.releaseDate,
      description: description ?? this.description,
      playedMs: playedMs ?? this.playedMs,
      finished: finished ?? this.finished,
      isVideoOnly: isVideoOnly ?? this.isVideoOnly,
      transcriptUrl: transcriptUrl ?? this.transcriptUrl,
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
    if (isEpisode) 'is_episode': true,
    if (showId != null) 'show_id': showId,
    if (showName != null) 'show_name': showName,
    if (releaseDate != null) 'release_date': releaseDate,
    if (description != null) 'description': description,
    if (playedMs > 0) 'played_ms': playedMs,
    if (finished) 'finished': true,
    if (isVideoOnly) 'is_video_only': true,
    if (transcriptUrl != null) 'transcript_url': transcriptUrl,
  };

  factory GenericSong.fromJson(Map<String, dynamic> json) {
    final isNarration = (json['is_narration'] ?? json['isNarration']) == true;
    final isEpisode = (json['is_episode'] ?? json['isEpisode']) == true;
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
      isEpisode: isEpisode,
      showId: (json['show_id'] ?? json['showId'])?.toString(),
      showName: (json['show_name'] ?? json['showName'])?.toString(),
      releaseDate: (json['release_date'] ?? json['releaseDate'])?.toString(),
      description: json['description']?.toString(),
      playedMs: ((json['played_ms'] ?? json['playedMs']) as num?)?.toInt() ?? 0,
      finished: json['finished'] == true,
      isVideoOnly: (json['is_video_only'] ?? json['isVideoOnly']) == true,
      transcriptUrl: (json['transcript_url'] ?? json['transcriptUrl'])
          ?.toString(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! GenericSong || runtimeType != other.runtimeType) return false;
    if (id != other.id ||
        source != other.source ||
        title != other.title ||
        thumbnailUrl != other.thumbnailUrl ||
        durationSecs != other.durationSecs ||
        album?.title != other.album?.title ||
        artists.length != other.artists.length) {
      return false;
    }
    for (var i = 0; i < artists.length; i++) {
      if (artists[i].id != other.artists[i].id ||
          artists[i].name != other.artists[i].name) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    source,
    title,
    thumbnailUrl,
    durationSecs,
    album?.title,
    Object.hashAll(artists.map((a) => Object.hash(a.id, a.name))),
  );
}

class GenericAlbum {
  final String id;
  final String source;
  final String title;
  final String thumbnailUrl;
  final List<GenericSimpleArtist> artists;
  final String label;
  final DateTime releaseDate;
  final String? releaseDatePrecision;
  final List<String> copyrights;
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
    this.releaseDatePrecision,
    this.copyrights = const [],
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
    String? releaseDatePrecision,
    List<String>? copyrights,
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
      releaseDatePrecision: releaseDatePrecision ?? this.releaseDatePrecision,
      copyrights: copyrights ?? this.copyrights,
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
    if (releaseDatePrecision != null)
      'release_date_precision': releaseDatePrecision,
    'copyrights': copyrights,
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
      releaseDatePrecision: json['release_date_precision'] as String?,
      copyrights: (json['copyrights'] as List? ?? const [])
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .toList(),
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
  final String? description;
  final GenericSimpleUser? owner;
  final int? followerCount;
  final String? profileUrl;

  GenericSimplePlaylist({
    required this.id,
    required this.source,
    required this.title,
    this.thumbnailUrl,
    this.description,
    this.owner,
    this.followerCount,
    this.profileUrl,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'thumbnail_url': thumbnailUrl,
    if (description != null) 'description': description,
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
      description: json['description'] as String?,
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
      description: description ?? '',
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
          description == other.description &&
          owner == other.owner &&
          followerCount == other.followerCount &&
          profileUrl == other.profileUrl;

  @override
  int get hashCode =>
      id.hashCode ^
      source.hashCode ^
      title.hashCode ^
      thumbnailUrl.hashCode ^
      description.hashCode ^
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
  final bool? isPublic;
  final List<GenericSimpleUser> collaborators;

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
    this.isPublic,
    this.collaborators = const [],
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
    bool? isPublic,
    bool clearIsPublic = false,
    List<GenericSimpleUser>? collaborators,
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
      isPublic: clearIsPublic ? null : (isPublic ?? this.isPublic),
      collaborators: collaborators ?? this.collaborators,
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
    if (isPublic != null) 'is_public': isPublic,
    if (collaborators.isNotEmpty)
      'collaborators': collaborators.map((c) => c.toJson()).toList(),
  };

  factory GenericPlaylist.fromJson(Map<String, dynamic> json) {
    final rawCollabs = json['collaborators'];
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
      isPublic: (json['is_public'] ?? json['isPublic']) as bool?,
      collaborators: rawCollabs is List
          ? rawCollabs
                .whereType<Map>()
                .map((c) => GenericSimpleUser.fromJson(c.cast<String, dynamic>()))
                .toList()
          : const [],
    );
  }
}

class GenericArtist {
  final String id;
  final String source;
  final String name;
  final String? description;
  final String thumbnailUrl;
  final String? headerImageUrl;
  final List<String> galleryImages;
  final int followers;
  final int? monthlyListeners;
  final List<GenericSong> topSongs;
  final List<GenericSimpleAlbum> albums;
  final List<GenericSimpleAlbum> singles;
  final List<GenericSimpleAlbum> compilations;
  final List<GenericSimplePlaylist> featuring;
  final List<GenericSimpleAlbum> appearsOn;
  final bool isPinned;

  GenericArtist({
    required this.id,
    required this.source,
    required this.name,
    required this.thumbnailUrl,
    this.headerImageUrl,
    this.galleryImages = const [],
    required this.followers,
    required this.topSongs,
    required this.albums,
    this.singles = const [],
    this.compilations = const [],
    this.featuring = const [],
    this.appearsOn = const [],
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
    String? headerImageUrl,
    List<String>? galleryImages,
    int? followers,
    int? monthlyListeners,
    List<GenericSong>? topSongs,
    List<GenericSimpleAlbum>? albums,
    List<GenericSimpleAlbum>? singles,
    List<GenericSimpleAlbum>? compilations,
    List<GenericSimplePlaylist>? featuring,
    List<GenericSimpleAlbum>? appearsOn,
    bool? isPinned,
  }) {
    return GenericArtist(
      id: id ?? this.id,
      source: source ?? this.source,
      name: name ?? this.name,
      description: description ?? this.description,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      headerImageUrl: headerImageUrl ?? this.headerImageUrl,
      galleryImages: galleryImages ?? this.galleryImages,
      followers: followers ?? this.followers,
      monthlyListeners: monthlyListeners ?? this.monthlyListeners,
      topSongs: topSongs ?? this.topSongs,
      albums: albums ?? this.albums,
      singles: singles ?? this.singles,
      compilations: compilations ?? this.compilations,
      featuring: featuring ?? this.featuring,
      appearsOn: appearsOn ?? this.appearsOn,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'name': name,
    'thumbnail_url': thumbnailUrl,
    if (headerImageUrl != null) 'header_image_url': headerImageUrl,
    'gallery_images': galleryImages,
    'monthly_listeners': monthlyListeners,
    'top_songs': topSongs.map((s) => s.toJson()).toList(),
    'albums': albums.map((a) => a.toJson()).toList(),
    'singles': singles.map((a) => a.toJson()).toList(),
    'compilations': compilations.map((a) => a.toJson()).toList(),
    'featuring': featuring.map((p) => p.toJson()).toList(),
    'appears_on': appearsOn.map((a) => a.toJson()).toList(),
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
      headerImageUrl: json['header_image_url'] as String?,
      galleryImages: (json['gallery_images'] as List? ?? const [])
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .toList(),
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
      singles: (json['singles'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleAlbum.fromJson)
          .toList(),
      compilations: (json['compilations'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimpleAlbum.fromJson)
          .toList(),
      featuring: (json['featuring'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GenericSimplePlaylist.fromJson)
          .toList(),
      appearsOn: (json['appears_on'] as List? ?? const [])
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
  final List<GenericShow> saved_shows;

  final List<dynamic>? all_organized;
  final Map<String, String>? folderAssignments;

  const GenericLibrary({
    required this.saved_albums,
    required this.saved_playlists,
    required this.saved_artists,
    this.saved_shows = const [],
    this.all_organized,
    this.folderAssignments,
  });

  Map<String, dynamic> toJson() => {
    'saved_albums': saved_albums.map((a) => a.toJson()).toList(),
    'saved_playlists': saved_playlists.map((p) => p.toJson()).toList(),
    'saved_artists': saved_artists.map((a) => a.toJson()).toList(),
    'saved_shows': saved_shows.map((s) => s.toJson()).toList(),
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
    if (item is GenericShow) {
      return {'__wispType': 'GenericShow', 'data': item.toJson()};
    }
    if (item is GenericSimpleShow) {
      return {'__wispType': 'GenericSimpleShow', 'data': item.toJson()};
    }
    if (item is GenericEpisode) {
      return {'__wispType': 'GenericEpisode', 'data': item.toJson()};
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
        case 'GenericShow':
          return GenericShow.fromJson(data);
        case 'GenericSimpleShow':
          return GenericSimpleShow.fromJson(data);
        case 'GenericEpisode':
          return GenericEpisode.fromJson(data);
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
    if (item.containsKey('publisher') && item.containsKey('title')) {
      return GenericShow.fromJson(item);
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
      saved_shows: (json['saved_shows'] as List? ?? const [])
          .whereType<Map>()
          .map((s) => GenericShow.fromJson(s.cast<String, dynamic>()))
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
          if (item is GenericShow) return {'__wispType': 'GenericShow', 'data': item.toJson()};
          if (item is GenericSimpleShow) return {'__wispType': 'GenericSimpleShow', 'data': item.toJson()};
          if (item is GenericEpisode) return {'__wispType': 'GenericEpisode', 'data': item.toJson()};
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
        case 'GenericShow':
          return GenericShow.fromJson(data);
        case 'GenericSimpleShow':
          return GenericSimpleShow.fromJson(data);
        case 'GenericEpisode':
          return GenericEpisode.fromJson(data);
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
        case 'Podcast':
        case 'Audiobook':
        case 'Show':
        case 'PodcastResponseWrapper':
          return GenericShow.fromJson(map);
        case 'Episode':
        case 'Chapter':
        case 'EpisodeResponseWrapper':
          return GenericEpisode.fromJson(map);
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

class GenericShowTopic {
  final String title;
  final String uri;

  const GenericShowTopic({required this.title, this.uri = ''});

  Map<String, dynamic> toJson() => {'title': title, 'uri': uri};

  factory GenericShowTopic.fromJson(Map<String, dynamic> json) =>
      GenericShowTopic(
        title: json['title']?.toString() ?? '',
        uri: json['uri']?.toString() ?? '',
      );
}

class GenericSimpleShow {
  final String id;
  final String source;
  final String title;
  final String publisher;
  final String thumbnailUrl;
  final bool isAudiobook;

  const GenericSimpleShow({
    required this.id,
    required this.source,
    required this.title,
    this.publisher = '',
    this.thumbnailUrl = '',
    this.isAudiobook = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'publisher': publisher,
    'thumbnail_url': thumbnailUrl,
    'is_audiobook': isAudiobook,
  };

  factory GenericSimpleShow.fromJson(Map<String, dynamic> json) {
    return GenericSimpleShow(
      id: json['id']?.toString() ?? '',
      source: normalizeSource(json['source'], fallback: 'spotify'),
      title: (json['title'] ?? json['name'])?.toString() ?? '',
      publisher: json['publisher']?.toString() ?? '',
      thumbnailUrl:
          (json['thumbnail_url'] ?? json['thumbnailUrl'])?.toString() ?? '',
      isAudiobook: (json['is_audiobook'] ?? json['isAudiobook']) == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericSimpleShow &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source;

  @override
  int get hashCode => id.hashCode ^ source.hashCode;
}

class GenericShow {
  final String id;
  final String source;
  final String title;
  final String publisher;
  final String description;
  final String thumbnailUrl;
  final String mediaType;
  final bool playable;
  final bool isAudiobook;
  final bool isPodcast;
  final double? ratingAverage;
  final int? ratingCount;
  final List<GenericShowTopic> topics;
  final GenericEpisode? trailer;
  final bool isPinned;

  const GenericShow({
    required this.id,
    required this.source,
    required this.title,
    this.publisher = '',
    this.description = '',
    this.thumbnailUrl = '',
    this.mediaType = '',
    this.playable = true,
    this.isAudiobook = false,
    this.isPodcast = true,
    this.ratingAverage,
    this.ratingCount,
    this.topics = const [],
    this.trailer,
    this.isPinned = false,
  });

  GenericSimpleShow toSimple() => GenericSimpleShow(
    id: id,
    source: source,
    title: title,
    publisher: publisher,
    thumbnailUrl: thumbnailUrl,
    isAudiobook: isAudiobook,
  );

  GenericShow copyWith({
    String? id,
    String? source,
    String? title,
    String? publisher,
    String? description,
    String? thumbnailUrl,
    String? mediaType,
    bool? playable,
    bool? isAudiobook,
    bool? isPodcast,
    double? ratingAverage,
    int? ratingCount,
    List<GenericShowTopic>? topics,
    GenericEpisode? trailer,
    bool? isPinned,
  }) {
    return GenericShow(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      publisher: publisher ?? this.publisher,
      description: description ?? this.description,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      mediaType: mediaType ?? this.mediaType,
      playable: playable ?? this.playable,
      isAudiobook: isAudiobook ?? this.isAudiobook,
      isPodcast: isPodcast ?? this.isPodcast,
      ratingAverage: ratingAverage ?? this.ratingAverage,
      ratingCount: ratingCount ?? this.ratingCount,
      topics: topics ?? this.topics,
      trailer: trailer ?? this.trailer,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'publisher': publisher,
    'description': description,
    'thumbnail_url': thumbnailUrl,
    'media_type': mediaType,
    'playable': playable,
    'is_audiobook': isAudiobook,
    'is_podcast': isPodcast,
    if (ratingAverage != null) 'rating_average': ratingAverage,
    if (ratingCount != null) 'rating_count': ratingCount,
    if (topics.isNotEmpty) 'topics': topics.map((t) => t.toJson()).toList(),
    if (trailer != null) 'trailer': trailer!.toJson(),
    if (isPinned) 'is_pinned': true,
  };

  factory GenericShow.fromJson(Map<String, dynamic> json) {
    final isAudiobook = (json['is_audiobook'] ?? json['isAudiobook']) == true;
    final rawTopics = json['topics'];
    final topics = rawTopics is List
        ? rawTopics
            .whereType<Map>()
            .map((t) => GenericShowTopic.fromJson(t.cast<String, dynamic>()))
            .where((t) => t.title.isNotEmpty)
            .toList()
        : const <GenericShowTopic>[];
    final rawTrailer = json['trailer'];
    return GenericShow(
      id: json['id']?.toString() ?? '',
      source: normalizeSource(json['source'], fallback: 'spotify'),
      title: (json['title'] ?? json['name'])?.toString() ?? '',
      publisher: json['publisher']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      thumbnailUrl:
          (json['thumbnail_url'] ?? json['thumbnailUrl'])?.toString() ?? '',
      mediaType: (json['media_type'] ?? json['mediaType'])?.toString() ?? '',
      playable: json['playable'] != false,
      isAudiobook: isAudiobook,
      isPodcast: json['is_podcast'] is bool
          ? json['is_podcast'] as bool
          : !isAudiobook,
      ratingAverage: ((json['rating_average'] ?? json['ratingAverage']) as num?)
          ?.toDouble(),
      ratingCount: ((json['rating_count'] ?? json['ratingCount']) as num?)
          ?.toInt(),
      topics: topics,
      trailer: rawTrailer is Map
          ? GenericEpisode.fromJson(rawTrailer.cast<String, dynamic>())
          : null,
      isPinned: (json['is_pinned'] ?? json['isPinned']) == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericShow &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source;

  @override
  int get hashCode => id.hashCode ^ source.hashCode;
}

class GenericEpisode {
  final String id;
  final String source;
  final String title;
  final String showId;
  final String showName;
  final String publisher;
  final String description;
  final String thumbnailUrl;
  final int durationSecs;
  final int durationMs;
  final String? releaseDate;
  final bool explicit;
  final bool playable;
  final List<String> mediaTypes;
  final bool isVideo;
  final bool isVideoOnly;
  final String? transcriptUrl;
  final int playedMs;
  final bool finished;

  const GenericEpisode({
    required this.id,
    required this.source,
    required this.title,
    required this.showId,
    required this.showName,
    this.publisher = '',
    this.description = '',
    this.thumbnailUrl = '',
    this.durationSecs = 0,
    this.durationMs = 0,
    this.releaseDate,
    this.explicit = false,
    this.playable = true,
    this.mediaTypes = const [],
    this.isVideo = false,
    this.isVideoOnly = false,
    this.transcriptUrl,
    this.playedMs = 0,
    this.finished = false,
  });

  GenericSong toSong() {
    final effectiveDurationSecs =
        durationSecs > 0 ? durationSecs : (durationMs ~/ 1000);
    final artistLabel = showName.isNotEmpty ? showName : publisher;
    return GenericSong(
      id: id,
      source: source,
      title: title,
      artists: [
        if (artistLabel.isNotEmpty)
          GenericSimpleArtist(
            id: showId,
            source: source,
            name: artistLabel,
            thumbnailUrl: thumbnailUrl,
          ),
      ],
      thumbnailUrl: thumbnailUrl,
      explicit: explicit,
      durationSecs: effectiveDurationSecs,
      isEpisode: true,
      showId: showId.isNotEmpty ? showId : null,
      showName: showName.isNotEmpty ? showName : null,
      releaseDate: releaseDate,
      description: description.isNotEmpty ? description : null,
      playedMs: playedMs,
      finished: finished,
      isVideoOnly: isVideoOnly,
      transcriptUrl: transcriptUrl,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'title': title,
    'show_id': showId,
    'show_name': showName,
    'publisher': publisher,
    'description': description,
    'thumbnail_url': thumbnailUrl,
    'duration_secs': durationSecs,
    'duration_ms': durationMs > 0 ? durationMs : durationSecs * 1000,
    if (releaseDate != null) 'release_date': releaseDate,
    'explicit': explicit,
    'playable': playable,
    if (mediaTypes.isNotEmpty) 'media_types': mediaTypes,
    if (isVideo) 'is_video': true,
    if (isVideoOnly) 'is_video_only': true,
    if (transcriptUrl != null) 'transcript_url': transcriptUrl,
    if (playedMs > 0) 'played_ms': playedMs,
    if (finished) 'finished': true,
  };

  factory GenericEpisode.fromJson(Map<String, dynamic> json) {
    final durationMs =
        ((json['duration_ms'] ?? json['durationMs']) as num?)?.toInt() ?? 0;
    final durationSecs =
        ((json['duration_secs'] ?? json['durationSecs']) as num?)?.toInt() ??
        (durationMs ~/ 1000);
    final rawMediaTypes = json['media_types'] ?? json['mediaTypes'];
    final mediaTypes = rawMediaTypes is List
        ? rawMediaTypes.map((e) => e.toString()).toList()
        : const <String>[];
    final isVideo = (json['is_video'] ?? json['isVideo']) == true ||
        mediaTypes.any((m) => m.toUpperCase() == 'VIDEO');
    final isVideoOnly = (json['is_video_only'] ?? json['isVideoOnly']) == true ||
        (isVideo && !mediaTypes.any((m) => m.toUpperCase() == 'AUDIO'));
    return GenericEpisode(
      id: json['id']?.toString() ?? '',
      source: normalizeSource(json['source'], fallback: 'spotify'),
      title: (json['title'] ?? json['name'])?.toString() ?? '',
      showId: (json['show_id'] ?? json['showId'])?.toString() ?? '',
      showName: (json['show_name'] ?? json['showName'])?.toString() ?? '',
      publisher: json['publisher']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      thumbnailUrl:
          (json['thumbnail_url'] ?? json['thumbnailUrl'])?.toString() ?? '',
      durationSecs: durationSecs,
      durationMs: durationMs > 0 ? durationMs : durationSecs * 1000,
      releaseDate: (json['release_date'] ?? json['releaseDate'])?.toString(),
      explicit: json['explicit'] == true,
      playable: json['playable'] != false,
      mediaTypes: mediaTypes,
      isVideo: isVideo,
      isVideoOnly: isVideoOnly,
      transcriptUrl: (json['transcript_url'] ?? json['transcriptUrl'])
          ?.toString(),
      playedMs: ((json['played_ms'] ?? json['playedMs']) as num?)?.toInt() ?? 0,
      finished: json['finished'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenericEpisode &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          source == other.source;

  @override
  int get hashCode => id.hashCode ^ source.hashCode;
}

class GenericShowPage {
  final GenericShow show;
  final List<GenericEpisode> episodes;
  final int totalEpisodes;
  final int? nextOffset;

  const GenericShowPage({
    required this.show,
    required this.episodes,
    required this.totalEpisodes,
    this.nextOffset,
  });

  Map<String, dynamic> toJson() => {
    'show': show.toJson(),
    'episodes': episodes.map((e) => e.toJson()).toList(),
    'total_episodes': totalEpisodes,
    if (nextOffset != null) 'next_offset': nextOffset,
  };

  factory GenericShowPage.fromJson(Map<String, dynamic> json) {
    final showJson = json['show'] is Map
        ? (json['show'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final rawEpisodes = json['episodes'];
    return GenericShowPage(
      show: GenericShow.fromJson(showJson),
      episodes: rawEpisodes is List
          ? rawEpisodes
              .whereType<Map>()
              .map((e) => GenericEpisode.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
      totalEpisodes:
          ((json['total_episodes'] ?? json['totalEpisodes']) as num?)?.toInt() ??
          0,
      nextOffset: ((json['next_offset'] ?? json['nextOffset']) as num?)?.toInt(),
    );
  }
}

class TranscriptSegment {
  final int startMs;
  final String text;
  final bool isSpeaker;

  const TranscriptSegment({
    required this.startMs,
    required this.text,
    this.isSpeaker = false,
  });

  Map<String, dynamic> toJson() => {
    'start_ms': startMs,
    'text': text,
    if (isSpeaker) 'is_speaker': true,
  };

  factory TranscriptSegment.fromJson(Map<String, dynamic> json) {
    return TranscriptSegment(
      startMs: ((json['start_ms'] ?? json['startMs']) as num?)?.toInt() ?? 0,
      text: json['text']?.toString() ?? '',
      isSpeaker: (json['is_speaker'] ?? json['isSpeaker']) == true,
    );
  }
}

class EpisodeTranscript {
  final bool byAuthor;
  final List<TranscriptSegment> segments;

  const EpisodeTranscript({
    this.byAuthor = false,
    this.segments = const [],
  });

  Map<String, dynamic> toJson() => {
    'by_author': byAuthor,
    'segments': segments.map((s) => s.toJson()).toList(),
  };

  factory EpisodeTranscript.fromJson(Map<String, dynamic> json) {
    final rawSegments = json['segments'];
    return EpisodeTranscript(
      byAuthor: (json['by_author'] ?? json['byAuthor']) == true,
      segments: rawSegments is List
          ? rawSegments
              .whereType<Map>()
              .map((s) => TranscriptSegment.fromJson(s.cast<String, dynamic>()))
              .where((s) => s.text.isNotEmpty)
              .toList()
          : const [],
    );
  }
}

// ---------------------------------------------------------------------------
// Playlist / Rootlist Move Positions
// ---------------------------------------------------------------------------

enum PlaylistMoveType {
  top,
  bottom,
  beforeUid,
  afterUid;

  String toWireName() => switch (this) {
    PlaylistMoveType.top => 'TOP_OF_PLAYLIST',
    PlaylistMoveType.bottom => 'BOTTOM_OF_PLAYLIST',
    PlaylistMoveType.beforeUid => 'BEFORE_UID',
    PlaylistMoveType.afterUid => 'AFTER_UID',
  };
}

class PlaylistMovePosition {
  final PlaylistMoveType moveType;
  final String? fromUid;

  const PlaylistMovePosition.top()
    : moveType = PlaylistMoveType.top,
      fromUid = null;

  const PlaylistMovePosition.bottom()
    : moveType = PlaylistMoveType.bottom,
      fromUid = null;

  const PlaylistMovePosition.beforeUid(String uid)
    : moveType = PlaylistMoveType.beforeUid,
      fromUid = uid;

  const PlaylistMovePosition.afterUid(String uid)
    : moveType = PlaylistMoveType.afterUid,
      fromUid = uid;

  Map<String, dynamic> toJson() => {
    'moveType': moveType.toWireName(),
    'fromUid': fromUid,
  };
}

enum RootlistMoveType { top, bottom, beforeUri, afterUri }

class RootlistPosition {
  final RootlistMoveType moveType;
  final String? targetUri;

  const RootlistPosition.top()
    : moveType = RootlistMoveType.top,
      targetUri = null;

  const RootlistPosition.bottom()
    : moveType = RootlistMoveType.bottom,
      targetUri = null;

  const RootlistPosition.beforeUri(String uri)
    : moveType = RootlistMoveType.beforeUri,
      targetUri = uri;

  const RootlistPosition.afterUri(String uri)
    : moveType = RootlistMoveType.afterUri,
      targetUri = uri;

  Map<String, dynamic> toJson() => {
    'moveType': moveType.name,
    if (targetUri != null) 'targetUri': targetUri,
  };
}

// ---------------------------------------------------------------------------
// Track Credits
// ---------------------------------------------------------------------------

class TrackCreditPerson {
  final String name;
  final String role;
  final String? artistId;
  final String? uri;

  const TrackCreditPerson({
    required this.name,
    this.role = '',
    this.artistId,
    this.uri,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'role': role,
    if (artistId != null) 'artist_id': artistId,
    if (uri != null) 'uri': uri,
  };

  factory TrackCreditPerson.fromJson(Map<String, dynamic> json) {
    final rawUri = json['uri']?.toString();
    final rawArtistId = (json['artist_id'] ?? json['artistId'])?.toString();
    String? artistId = rawArtistId;
    if ((artistId == null || artistId.isEmpty) &&
        rawUri != null &&
        rawUri.contains(':artist:')) {
      artistId = rawUri.split(':').last;
    }
    return TrackCreditPerson(
      name: json['name']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      artistId: artistId,
      uri: rawUri,
    );
  }
}

class TrackCreditGroup {
  final String name;
  final List<TrackCreditPerson> people;

  const TrackCreditGroup({required this.name, this.people = const []});

  Map<String, dynamic> toJson() => {
    'name': name,
    'people': people.map((p) => p.toJson()).toList(),
  };

  factory TrackCreditGroup.fromJson(Map<String, dynamic> json) {
    final rawPeople = json['people'];
    return TrackCreditGroup(
      name: json['name']?.toString() ?? 'Credits',
      people: rawPeople is List
          ? rawPeople
              .whereType<Map>()
              .map((p) => TrackCreditPerson.fromJson(p.cast<String, dynamic>()))
              .where((p) => p.name.isNotEmpty)
              .toList()
          : const [],
    );
  }
}

class TrackCredits {
  final List<TrackCreditGroup> groups;
  final List<String> sources;

  const TrackCredits({this.groups = const [], this.sources = const []});

  Map<String, dynamic> toJson() => {
    'groups': groups.map((g) => g.toJson()).toList(),
    'sources': sources,
  };

  factory TrackCredits.fromJson(Map<String, dynamic> json) {
    final rawGroups = json['groups'];
    final rawSources = json['sources'];
    return TrackCredits(
      groups: rawGroups is List
          ? rawGroups
              .whereType<Map>()
              .map((g) => TrackCreditGroup.fromJson(g.cast<String, dynamic>()))
              .where((g) => g.people.isNotEmpty)
              .toList()
          : const [],
      sources: rawSources is List
          ? rawSources.map((s) => s.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
    );
  }
}

// ---------------------------------------------------------------------------
// Social & Discovery Models (Friends Activity, What's New, Recent Searches)
// ---------------------------------------------------------------------------

class FriendActivityItem {
  final String userId;
  final String source;
  final String userName;
  final String avatarUrl;
  final int timestampMs;
  final bool isPlaying;
  final String trackId;
  final String trackTitle;
  final String artistName;
  final String artistId;
  final String coverUrl;

  const FriendActivityItem({
    required this.userId,
    required this.source,
    required this.userName,
    this.avatarUrl = '',
    required this.timestampMs,
    this.isPlaying = false,
    required this.trackId,
    required this.trackTitle,
    this.artistName = '',
    this.artistId = '',
    this.coverUrl = '',
  });

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'source': source,
    'user_name': userName,
    'avatar_url': avatarUrl,
    'timestamp_ms': timestampMs,
    'is_playing': isPlaying,
    'track_id': trackId,
    'track_title': trackTitle,
    'artist_name': artistName,
    'artist_id': artistId,
    'cover_url': coverUrl,
  };

  factory FriendActivityItem.fromJson(Map<String, dynamic> json) {
    String clean(dynamic v) {
      final s = v?.toString() ?? '';
      return s.contains(':') ? s.split(':').last : s;
    }

    return FriendActivityItem(
      userId: clean(json['user_id'] ?? json['userId'] ?? json['user_uri']),
      source: normalizeSource(json['source']),
      userName: (json['user_name'] ?? json['userName'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] ?? json['avatarUrl'] ?? '').toString(),
      timestampMs: ((json['timestamp_ms'] ?? json['timestampMs']) as num?)?.toInt() ?? 0,
      isPlaying: (json['is_playing'] ?? json['isPlaying']) == true,
      trackId: clean(json['track_id'] ?? json['trackId'] ?? json['track_uri']),
      trackTitle: (json['track_title'] ?? json['trackTitle'] ?? json['track_name'] ?? '').toString(),
      artistName: (json['artist_name'] ?? json['artistName'] ?? '').toString(),
      artistId: clean(json['artist_id'] ?? json['artistId'] ?? json['artist_uri']),
      coverUrl: (json['cover_url'] ?? json['coverUrl'] ?? '').toString(),
    );
  }
}

class WhatsNewItem {
  final String id;
  final String source;
  final String type; // 'album' | 'episode' | 'show' | 'track'
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final String? releaseDate;
  final bool isNew;

  const WhatsNewItem({
    required this.id,
    required this.source,
    required this.type,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl = '',
    this.releaseDate,
    this.isNew = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'type': type,
    'title': title,
    'subtitle': subtitle,
    'thumbnail_url': thumbnailUrl,
    if (releaseDate != null) 'release_date': releaseDate,
    'is_new': isNew,
  };

  factory WhatsNewItem.fromJson(Map<String, dynamic> json) {
    final rawId = (json['id'] ?? json['uri'] ?? '').toString();
    final cleanId = rawId.contains(':') ? rawId.split(':').last : rawId;
    return WhatsNewItem(
      id: cleanId,
      source: normalizeSource(json['source']),
      type: (json['type'] ?? 'album').toString().toLowerCase(),
      title: (json['title'] ?? json['name'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      thumbnailUrl: (json['thumbnail_url'] ?? json['thumbnailUrl'] ?? '').toString(),
      releaseDate: (json['release_date'] ?? json['releaseDate'])?.toString(),
      isNew: (json['is_new'] ?? json['isNew']) == true,
    );
  }
}

class RecentSearchItem {
  final String id;
  final String source;
  final String type; // 'query' | 'track' | 'album' | 'artist' | 'playlist' | 'show' | 'episode' | 'user'
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final int timestampMs;

  const RecentSearchItem({
    required this.id,
    this.source = '',
    required this.type,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl = '',
    this.timestampMs = 0,
  });

  bool get isQuery => type == 'query';

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'type': type,
    'title': title,
    'subtitle': subtitle,
    'thumbnail_url': thumbnailUrl,
    'timestamp_ms': timestampMs,
  };

  factory RecentSearchItem.fromJson(Map<String, dynamic> json) {
    final rawId = (json['id'] ?? json['uri'] ?? '').toString();
    final type = (json['type'] ?? 'query').toString().toLowerCase();
    final cleanId = (type != 'query' && rawId.contains(':'))
        ? rawId.split(':').last
        : rawId;
    return RecentSearchItem(
      id: cleanId,
      source: normalizeSource(json['source']),
      type: type,
      title: (json['title'] ?? json['name'] ?? rawId).toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      thumbnailUrl: (json['thumbnail_url'] ?? json['thumbnailUrl'] ?? '').toString(),
      timestampMs: ((json['timestamp_ms'] ?? json['timestampMs']) as num?)?.toInt() ?? 0,
    );
  }
}
