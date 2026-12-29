// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_storage_service.dart';
import 'package:wisp/data/cache/folder_thumbnail_store.dart';
import 'package:wisp/data/cache/models/audio_cache_entry.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/services/lan_connect_service.dart';
import 'package:wisp/features/navigation/router/app_router.dart';
import 'package:wisp/features/navigation/router/app_routes.dart';
import 'package:wisp/services/audio/streaming_server.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart';

class _FakePathProviderPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final Directory root;
  _FakePathProviderPlatform(this.root);

  @override
  Future<String?> getApplicationCachePath() async => root.path;

  @override
  Future<String?> getApplicationSupportPath() async => root.path;

  @override
  Future<String?> getApplicationDocumentsPath() async => root.path;
}

class _FakePlaybackEngine implements WispPlaybackEngine {
  PlaybackEngineSettings _settings = PlaybackEngineSettings();
  PlaybackEngineState _state = PlaybackEngineState.initial;
  final StreamController<PlaybackEngineState> _states =
      StreamController<PlaybackEngineState>.broadcast();
  final StreamController<void> _completed = StreamController<void>.broadcast();
  final StreamController<List<AudioOutputDevice>> _devices =
      StreamController<List<AudioOutputDevice>>.broadcast();
  final StreamController<AudioOutputDevice?> _activeDevice =
      StreamController<AudioOutputDevice?>.broadcast();

  void emitState(PlaybackEngineState next) {
    _state = next;
    _states.add(next);
  }

  void emitCompleted() => _completed.add(null);

  @override
  PlaybackEngineSettings get settings => _settings;

  @override
  PlaybackEngineState get state => _state;

  @override
  Stream<PlaybackEngineState> get states => _states.stream;

  @override
  Stream<void> get completed => _completed.stream;

  @override
  Stream<List<AudioOutputDevice>> get outputDevices => _devices.stream;

  @override
  Stream<AudioOutputDevice?> get activeOutputDevice => _activeDevice.stream;

  @override
  Future<void> updateSettings(PlaybackEngineSettings settings) async {
    _settings = settings;
  }

  @override
  Future<void> loadCurrent(
    PlaybackSource source, {
    Duration position = Duration.zero,
    bool play = false,
  }) async {
    emitState(
      _state.copyWith(
        source: source,
        position: position,
        isPlaying: play,
        isBuffering: false,
      ),
    );
  }

  @override
  Future<void> preloadNext(PlaybackSource source) async {
    _state = _state.copyWith(preloadedSource: source);
  }

  @override
  Future<void> clearPreload() async {}

  @override
  Future<void> transitionToPreloaded({bool play = true}) async {}

  @override
  Future<void> play() async {
    emitState(_state.copyWith(isPlaying: true));
  }

  @override
  Future<void> pause() async {
    emitState(_state.copyWith(isPlaying: false));
  }

  @override
  Future<void> seek(Duration position) async {
    emitState(_state.copyWith(position: position));
  }

  @override
  Future<void> setVolume(double volume) async {
    _state = _state.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    _state = _state.copyWith(playbackRate: rate);
  }

  @override
  Future<void> setOutputDevice(String deviceId) async {}

  @override
  Future<void> stop() async {
    emitState(_state.copyWith(isPlaying: false));
  }

  @override
  Future<void> dispose() async {
    await _states.close();
    await _completed.close();
    await _devices.close();
    await _activeDevice.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('wisp_ios_compat_test_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(tempRoot);
    SharedPreferences.setMockInitialValues({});
    AudioStorageService.instance.resetForTesting();
  });

  tearDown(() async {
    AudioStorageService.instance.resetForTesting();
    await AudioStreamingProxy.instance.stop();
    try {
      if (tempRoot.existsSync()) {
        tempRoot.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('AudioStorageService sandbox UUID rotation', () {
    test('rebases legacy absolute /audio_cache/ paths and saves portable filenames', () async {
      final cacheContainer = Directory(p.join(tempRoot.path, 'new_uuid'));
      final audioCacheDir = Directory(p.join(cacheContainer.path, 'audio_cache'));
      audioCacheDir.createSync(recursive: true);

      final trackFile = File(p.join(audioCacheDir.path, 'track_abc123.m4a'))
        ..writeAsBytesSync(List.filled(64, 7));

      final staleUuidPath =
          '/var/mobile/Containers/Data/Application/OLD-UUID-1111/Library/Application Support/audio_cache/track_abc123.m4a';
      final now = DateTime.now();
      final indexFile = File(p.join(cacheContainer.path, 'audio_cache_index.json'));
      indexFile.writeAsStringSync(
        jsonEncode({
          'track_1': AudioCacheEntry(
            trackId: 'track_1',
            videoId: 'vid_1',
            filePath: staleUuidPath,
            fileSize: 64,
            trackTitle: 'Song',
            artistName: 'Artist',
            downloadDate: now,
            lastPlayedDate: now,
            isUserDownload: true,
          ).toJson(),
        }),
      );

      await AudioStorageService.instance.initialize(
        supportDirectory: cacheContainer,
        cacheDirectory: cacheContainer,
      );

      expect(AudioStorageService.instance.cachedTrackCount, 1);
      expect(
        p.normalize(AudioStorageService.instance.getCachedPath('track_1')!),
        p.normalize(trackFile.path),
      );

      // Re-saved index should store portable relative filename.
      final persisted =
          jsonDecode(indexFile.readAsStringSync()) as Map<String, dynamic>;
      final savedEntry = persisted['track_1'] as Map<String, dynamic>;
      expect(savedEntry['filePath'], 'track_abc123.m4a');
    });

    test('loads portable relative filenames and leaves external paths untouched', () async {
      final cacheContainer = Directory(p.join(tempRoot.path, 'uuid_2'));
      final audioCacheDir = Directory(p.join(cacheContainer.path, 'audio_cache'));
      audioCacheDir.createSync(recursive: true);
      final managedFile = File(p.join(audioCacheDir.path, 'track_rel.ogg'))
        ..writeAsBytesSync(List.filled(32, 1));
      final externalFile = File(p.join(tempRoot.path, 'external.flac'))
        ..writeAsBytesSync(List.filled(48, 2));

      final now = DateTime.now();
      final indexFile = File(p.join(cacheContainer.path, 'audio_cache_index.json'));
      indexFile.writeAsStringSync(
        jsonEncode({
          'managed': AudioCacheEntry(
            trackId: 'managed',
            videoId: 'v1',
            filePath: 'track_rel.ogg',
            fileSize: 32,
            downloadDate: now,
            lastPlayedDate: now,
          ).toJson(),
          'external': AudioCacheEntry(
            trackId: 'external',
            videoId: 'v2',
            filePath: externalFile.path,
            fileSize: 48,
            downloadDate: now,
            lastPlayedDate: now,
          ).toJson(),
        }),
      );

      await AudioStorageService.instance.initialize(
        supportDirectory: cacheContainer,
        cacheDirectory: cacheContainer,
      );

      expect(AudioStorageService.instance.cachedTrackCount, 2);
      expect(
        p.normalize(AudioStorageService.instance.getCachedPath('managed')!),
        p.normalize(managedFile.path),
      );
      expect(
        p.normalize(AudioStorageService.instance.getCachedPath('external')!),
        p.normalize(externalFile.path),
      );
      expect(
        AudioStorageService.instance.toStoredFilePath(externalFile.path),
        externalFile.path,
      );
    });
  });

  group('FolderThumbnailStore portability', () {
    test('converts, resolves, and deletes relative and stale UUID paths', () async {
      final newBase = Directory(p.join(tempRoot.path, 'new_docs'));
      final thumbsDir = Directory(p.join(newBase.path, 'folder_thumbs'))
        ..createSync(recursive: true);
      final thumbFile = File(p.join(thumbsDir.path, 'folder_1.png'))
        ..writeAsBytesSync([1, 2, 3, 4]);

      const stalePath =
          '/var/mobile/Containers/Data/Application/OLD-UUID/Documents/folder_thumbs/folder_1.png';
      expect(
        FolderThumbnailStore.instance.toPortableThumbnailPath(stalePath),
        'folder_1.png',
      );
      expect(
        FolderThumbnailStore.instance
            .toPortableThumbnailPath('https://example.com/art.png'),
        'https://example.com/art.png',
      );

      final resolvedFromStale = await FolderThumbnailStore.instance
          .resolveThumbnailPath(stalePath, baseDirectory: newBase);
      expect(p.normalize(resolvedFromStale!), p.normalize(thumbFile.path));

      final resolvedFromRel = await FolderThumbnailStore.instance
          .resolveThumbnailPath('folder_1.png', baseDirectory: newBase);
      expect(p.normalize(resolvedFromRel!), p.normalize(thumbFile.path));

      final resolvedUrl = await FolderThumbnailStore.instance
          .resolveThumbnailPath(
            'https://example.com/art.png',
            baseDirectory: newBase,
          );
      expect(resolvedUrl, 'https://example.com/art.png');

      await FolderThumbnailStore.instance
          .deleteThumbnail(stalePath, baseDirectory: newBase);
      expect(thumbFile.existsSync(), isFalse);
    });
  });

  group('AppRouter.resolveDeepLinkLocation', () {
    test('ignores native OAuth callback schemes and unknown URIs', () {
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('discord-1467666801369288923:/authorize/callback?code=abc'),
        ),
        isNull,
      );
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp-login://callback?token=xyz'),
        ),
        isNull,
      );
      expect(
        AppRouter.resolveDeepLinkLocation(Uri.parse('https://example.com/foo')),
        isNull,
      );
      expect(
        AppRouter.resolveDeepLinkLocation(Uri.parse('wisp://unknown/path')),
        isNull,
      );
    });

    test('maps wisp://play/<type>/<id> deep links to GoRouter routes', () {
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp://play/album/123?source=spotify'),
        ),
        '${AppRoutes.list}?id=123&type=album&source=spotify',
      );
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp://play/playlist/pl_1?source=apple'),
        ),
        '${AppRoutes.list}?id=pl_1&type=playlist&source=apple',
      );
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp://play/artist/art%201?source=spotify'),
        ),
        '${AppRoutes.artist}?id=art+1&source=spotify',
      );
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp://play/show/sh_1?source=spotify'),
        ),
        '${AppRoutes.show}?id=sh_1&source=spotify',
      );
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp://play/episode/ep_1'),
        ),
        '${AppRoutes.episode}?id=ep_1',
      );
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp://play/user/u_1?source=spotify'),
        ),
        '${AppRoutes.user}?id=u_1&source=spotify',
      );
      expect(
        AppRouter.resolveDeepLinkLocation(
          Uri.parse('wisp://play/track/t_1?source=spotify'),
        ),
        AppRoutes.home,
      );
    });
  });

  group('LanConnectService iOS /24 helpers', () {
    test('detects RFC 1918 private IPv4 addresses', () {
      expect(LanConnectService.isPrivateIpv4('10.0.0.5'), isTrue);
      expect(LanConnectService.isPrivateIpv4('172.16.0.1'), isTrue);
      expect(LanConnectService.isPrivateIpv4('172.31.255.254'), isTrue);
      expect(LanConnectService.isPrivateIpv4('192.168.1.42'), isTrue);
      expect(LanConnectService.isPrivateIpv4('172.15.0.1'), isFalse);
      expect(LanConnectService.isPrivateIpv4('172.32.0.1'), isFalse);
      expect(LanConnectService.isPrivateIpv4('8.8.8.8'), isFalse);
      expect(LanConnectService.isPrivateIpv4('169.254.1.2'), isFalse);
      expect(LanConnectService.isPrivateIpv4('invalid'), isFalse);
    });

    test('prefers en0 private IPv4 and falls back to other private interfaces', () {
      final chosen = LanConnectService.selectLocalPrivateIpv4([
        (name: 'pdp_ip0', addresses: ['10.1.2.3']),
        (name: 'en0', addresses: ['192.168.1.20']),
      ]);
      expect(chosen, '192.168.1.20');

      final fallback = LanConnectService.selectLocalPrivateIpv4([
        (name: 'en0', addresses: ['169.254.10.20']),
        (name: 'en1', addresses: ['10.0.0.15']),
      ]);
      expect(fallback, '10.0.0.15');
    });

    test('buildSlash24Targets produces 253 hosts excluding self, .0, and .255', () {
      final targets = LanConnectService.buildSlash24Targets('192.168.1.42');
      expect(targets.length, 253);
      expect(targets, isNot(contains('192.168.1.42')));
      expect(targets, isNot(contains('192.168.1.0')));
      expect(targets, isNot(contains('192.168.1.255')));
      expect(targets.first, '192.168.1.1');
      expect(targets.last, '192.168.1.254');
    });
  });

  group('WispAudioHandler.parseArtUri', () {
    test('supports https, file:// URIs, and bare local paths', () {
      expect(
        WispAudioHandler.parseArtUri('https://cdn.example.com/cover.jpg', null)
            .toString(),
        'https://cdn.example.com/cover.jpg',
      );
      final fileUri = WispAudioHandler.parseArtUri(
        'file:///var/mobile/Containers/Data/Application/ABC/Documents/art.png',
        null,
      );
      expect(fileUri, isNotNull);
      expect(fileUri!.scheme, 'file');
      expect(
        fileUri.path,
        '/var/mobile/Containers/Data/Application/ABC/Documents/art.png',
      );

      final bareUnix = WispAudioHandler.parseArtUri(
        '',
        '/var/mobile/art.png',
      );
      expect(bareUnix, isNotNull);
      expect(bareUnix!.scheme, 'file');

      expect(WispAudioHandler.parseArtUri('', 'not-a-uri'), isNull);
      expect(WispAudioHandler.parseArtUri(null, null), isNull);
    });
  });

  group('AudioStreamingProxy.ensureRunning', () {
    test('keeps healthy port and rebinds after underlying socket close', () async {
      final proxy = AudioStreamingProxy.instance;
      expect(await proxy.ensureRunning(), isTrue);
      final initialPort = proxy.port;
      expect(initialPort, greaterThan(0));

      // Healthy server keeps the same port.
      expect(await proxy.ensureRunning(), isTrue);
      expect(proxy.port, initialPort);

      // Simulate iOS reclaiming the listening socket while suspended.
      await proxy.closeServerForTesting();
      expect(await proxy.ensureRunning(), isTrue);
      expect(proxy.port, greaterThan(0));

      // Verify the rebound server actually accepts TCP loopback connections.
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        proxy.port,
        timeout: const Duration(seconds: 1),
      );
      socket.destroy();
    });
  });

  group('MetadataManager without YouTube cartridge', () {
    test('does not register youtube metadata cartridge when omitted', () {
      final manager = MetadataManager(youtubeCartridge: null);
      expect(
        manager.allCartridges.where((c) => c.cartridgeId == 'youtube'),
        isEmpty,
      );
      manager.dispose();
    });
  });

  group('WispAudioHandler native playback error handling', () {
    test('does not auto-skip normal track on spurious completed event after error', () async {
      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      final track1 = GenericSong(
        id: 'track_1',
        source: 'spotify',
        title: 'First Song',
        artists: [
          GenericSimpleArtist(
            id: 'artist_1',
            source: 'spotify',
            name: 'Artist 1',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 200,
      );
      final track2 = GenericSong(
        id: 'track_2',
        source: 'spotify',
        title: 'Second Song',
        artists: [
          GenericSimpleArtist(
            id: 'artist_2',
            source: 'spotify',
            name: 'Artist 2',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 180,
      );

      await audio.setQueue([track1, track2], startIndex: 0, play: false);
      expect(audio.currentIndex, 0);

      // Simulate the source being loaded in the engine before `_init()` finishes
      // attaching listeners so `_prepareCurrentTrackOnStartup()` doesn't overwrite
      // the error state with paused.
      await engine.loadCurrent(
        PlaybackSource(
          uri: Uri.parse('http://127.0.0.1:8080/track_1'),
          debugLabel: 'track_1',
        ),
        play: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      audio.handleEngineStateForTesting(
        engine.state.copyWith(
          error: const PlaybackEngineError(
            operation: 'nativePlayback',
            message: 'Could not open/initialize audio device -> no sound.',
          ),
          isPlaying: false,
        ),
      );
      expect(audio.state, PlaybackState.error);

      // Spurious completion emitted by mpv after audio device init failure
      // must not auto-skip normal tracks.
      engine.emitCompleted();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(audio.state, PlaybackState.error);
      expect(audio.currentIndex, 0);
      expect(audio.currentTrack?.id, 'track_1');

      audio.dispose();
    });
  });
}
