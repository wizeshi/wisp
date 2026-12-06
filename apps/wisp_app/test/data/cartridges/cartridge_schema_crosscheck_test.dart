// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';

void main() {
  group('CLI Fixture <-> Dart Model Schema Cross-Check', () {
    late Directory fixturesDir;

    setUpAll(() {
      final candidate = Directory(
        p.join(Directory.current.path, '..', '..', 'tools', 'cartridge-cli', 'fixtures'),
      );
      if (candidate.existsSync()) {
        fixturesDir = candidate;
      } else {
        fixturesDir = Directory(
          p.join(Directory.current.path, 'tools', 'cartridge-cli', 'fixtures'),
        );
      }
      expect(fixturesDir.existsSync(), isTrue, reason: 'Expected fixtures dir at ${fixturesDir.path}');
    });

    Map<String, dynamic> loadMap(String name) {
      final file = File(p.join(fixturesDir.path, name));
      expect(file.existsSync(), isTrue, reason: 'Missing fixture $name');
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    }

    test('generic_song.json parses with GenericSong.fromJson', () {
      final song = GenericSong.fromJson(loadMap('generic_song.json'));
      expect(song.id, 'track_001');
      expect(song.source, 'spotify');
      expect(song.title, 'Digital Love');
      expect(song.artists.single.name, 'Daft Punk');
      expect(song.album?.title, 'Discovery');
      expect(song.durationSecs, 301);
    });

    test('generic_album.json parses with GenericAlbum.fromJson', () {
      final album = GenericAlbum.fromJson(loadMap('generic_album.json'));
      expect(album.id, 'album_discovery');
      expect(album.source, 'spotify');
      expect(album.title, 'Discovery');
      expect(album.songs?.single.title, 'One More Time');
      expect(album.total, 14);
    });

    test('generic_artist.json parses with GenericArtist.fromJson', () {
      final artist = GenericArtist.fromJson(loadMap('generic_artist.json'));
      expect(artist.id, 'artist_daft');
      expect(artist.source, 'spotify');
      expect(artist.name, 'Daft Punk');
      expect(artist.topSongs.single.title, 'Get Lucky');
      expect(artist.albums.single.title, 'Discovery');
    });

    test('generic_playlist.json parses with GenericPlaylist.fromJson', () {
      final playlist = GenericPlaylist.fromJson(loadMap('generic_playlist.json'));
      expect(playlist.id, 'playlist_001');
      expect(playlist.source, 'spotify');
      expect(playlist.author.displayName, 'Alex');
      expect(playlist.songs?.single.trackNumber, 1);
    });

    test('search_results.json parses with SearchResults.fromJson', () {
      final results = SearchResults.fromJson(loadMap('search_results.json'));
      expect(results.tracks.single.title, 'One More Time');
      expect(results.artists.single.name, 'Daft Punk');
      expect(results.bestMatch?.kind, SearchBestMatchKind.artist);
      expect(results.bestMatch?.artist?.name, 'Daft Punk');
    });

    test('generic_library.json parses with GenericLibrary.fromJson', () {
      final library = GenericLibrary.fromJson(loadMap('generic_library.json'));
      expect(library.saved_albums.single.title, 'Discovery');
      expect(library.saved_playlists.single.title, 'Night Drive');
      expect(library.saved_artists.single.name, 'Daft Punk');
    });

    test('generic_home.json parses with GenericHome.fromJson', () {
      final home = GenericHome.fromJson(loadMap('generic_home.json'));
      expect(home.sections.containsKey('Featured'), isTrue);
      expect(home.sections['Featured'], hasLength(1));
    });

    test('wlf_word.json parses with LyricsResult.fromWlfJson', () {
      final lyrics = LyricsResult.fromWlfJson(loadMap('wlf_word.json'));
      expect(lyrics.syncMode, LyricsSyncMode.word);
      expect(lyrics.cartridge, LyricsCartridgeType.custom);
      expect(lyrics.customCartridgeName, 'spicylyrics');
      expect(lyrics.lines.single.words, hasLength(3));
      expect(lyrics.lines.single.background.single.content, 'Gonna celebrate');
    });

    test('audio_candidates.json aligns with AudioTrackCandidate fields', () {
      final file = File(p.join(fixturesDir.path, 'audio_candidates.json'));
      final list = (jsonDecode(file.readAsStringSync()) as List).cast<Map<String, dynamic>>();
      final item = list.single;
      final candidate = AudioTrackCandidate(
        mediaId: item['id']?.toString() ?? item['mediaId']?.toString() ?? '',
        cartridgeId: 'qobuz',
        title: item['title'] as String,
        artist: item['artist'] as String,
        album: item['album'] as String?,
        duration: Duration(seconds: (item['durationSecs'] as num).toInt()),
        thumbnailUrl: item['thumbnailUrl'] as String?,
        qualityLabel: item['qualityLabel'] as String?,
        score: (item['score'] as num).toDouble(),
      );
      expect(candidate.mediaId, 'qobuz_12345');
      expect(candidate.qualityLabel, '24-bit / 96kHz FLAC');
      expect(candidate.duration.inSeconds, 320);
    });

    test('audio_stream.json aligns with AudioStreamResult fields', () {
      final res = loadMap('audio_stream.json');
      final stream = AudioStreamResult(
        url: res['url'] as String,
        headers: (res['headers'] as Map?)?.cast<String, String>(),
        format: res['format'] as String?,
        bitrate: (res['bitrate'] as num?)?.toInt(),
        sampleRate: (res['sampleRate'] as num?)?.toInt(),
        bitDepth: (res['bitDepth'] as num?)?.toInt(),
        customData: (res['customData'] as Map?)?.cast<String, dynamic>(),
      );
      expect(stream.url, 'https://cdn.example.com/streams/qobuz_12345.flac');
      expect(stream.format, 'flac');
      expect(stream.sampleRate, 96000);
      expect(stream.bitDepth, 24);
    });
  });
}
