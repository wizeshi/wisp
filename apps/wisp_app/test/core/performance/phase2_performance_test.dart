// Copyright © 2026 wizeshi

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/dj/widgets/dj_now_playing_banner.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/cards/folder_card.dart';
import 'package:wisp/shared/widgets/connect/connect_device_indicator.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/inputs/owned_text_controller_builder.dart';
import 'package:wisp/shared/widgets/rows/folder_row.dart';
import 'package:wisp_audio_output_info/models/types.dart';

class _FakePathProviderPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final Directory tempDir;
  _FakePathProviderPlatform(this.tempDir);

  @override
  Future<String?> getApplicationCachePath() async => tempDir.path;

  @override
  Future<String?> getApplicationSupportPath() async => tempDir.path;

  @override
  Future<String?> getApplicationDocumentsPath() async => tempDir.path;
}

class _FakeAudioHandler extends Fake implements WispAudioHandler {
  @override
  bool get isPlaying => false;

  @override
  GenericSong? get currentTrack => null;

  @override
  PlaybackContext? get playbackContext => null;
}

class _MutableConnectSessionProvider extends ChangeNotifier
    implements ConnectSessionProvider {
  ConnectionKind _kind = ConnectionKind.none;
  HandoffDeviceType? _handoffType;
  String? _peerName;
  AudioOutputDevice? _audioDevice;

  @override
  ConnectionKind get activeConnectionKind => _kind;

  @override
  HandoffDeviceType? get linkedDeviceType => _handoffType;

  @override
  String? get linkedPeerName => _peerName;

  @override
  AudioOutputDevice? get activeAudioOutputDevice => _audioDevice;

  void setHandoff(String peerName, HandoffDeviceType type) {
    _kind = ConnectionKind.handoff;
    _peerName = peerName;
    _handoffType = type;
    _audioDevice = null;
    notifyListeners();
  }

  void setAudioDevice(AudioOutputDevice device) {
    _kind = ConnectionKind.audio;
    _audioDevice = device;
    _peerName = null;
    _handoffType = null;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapWithApp({
  required Widget child,
  List<ChangeNotifierProvider>? extraProviders,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => PreferencesProvider()),
      Provider<WispAudioHandler>(create: (_) => _FakeAudioHandler()),
      ...?extraProviders,
    ],
    child: MaterialApp(
      theme: AppTheme.dark(appStyle: AppStyle.Spotify),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('wisp_perf_test_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir);
    SharedPreferences.setMockInitialValues({});
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('MetadataCacheStore reliability and L1 bypass', () {
    test(
      'full_album bypasses L1 cache, coalesces concurrent init, and prunes expired files',
      () async {
        final store = MetadataCacheStore.instance;
        await store.clearAll();

        // Concurrent writes coalesce initialization and both hit disk.
        await Future.wait([
          store.writeEntry(
            cartridge: 'spotify',
            type: 'full_album',
            id: 'album_1',
            payload: {'name': 'Album One'},
            ttl: const Duration(hours: 1),
          ),
          store.writeEntry(
            cartridge: 'spotify',
            type: 'track',
            id: 'expired_track',
            payload: {'name': 'Old Track'},
            ttl: const Duration(milliseconds: 1),
          ),
        ]);

        // full_album should NOT populate L1 RAM cache.
        expect(
          store.readL1Entry(
            cartridge: 'spotify',
            type: 'full_album',
            id: 'album_1',
          ),
          isNull,
        );
        final albumFromDisk = await store.readEntry(
          cartridge: 'spotify',
          type: 'full_album',
          id: 'album_1',
        );
        expect(albumFromDisk?.payload['name'], 'Album One');
        expect(
          store.readL1Entry(
            cartridge: 'spotify',
            type: 'full_album',
            id: 'album_1',
          ),
          isNull,
        );

        await Future<void>.delayed(const Duration(milliseconds: 20));
        await store.pruneExpired();

        final expiredAfterPrune = await store.readEntry(
          cartridge: 'spotify',
          type: 'track',
          id: 'expired_track',
        );
        expect(expiredAfterPrune, isNull);

        final albumStillPresent = await store.readEntry(
          cartridge: 'spotify',
          type: 'full_album',
          id: 'album_1',
        );
        expect(albumStillPresent, isNotNull);
      },
    );
  });

  group('DJNowPlayingBanner', () {
    testWidgets('does not run pulsing ticker while idle', (tester) async {
      await tester.pumpWidget(
        _wrapWithApp(
          child: const DJNowPlayingBanner(
            track: null,
            isPlaying: false,
          ),
        ),
      );
      // Completes immediately without timing out if no repeat ticker is active.
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _wrapWithApp(
          child: const DJNowPlayingBanner(
            track: null,
            isPlaying: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      await tester.pumpWidget(
        _wrapWithApp(
          child: const DJNowPlayingBanner(
            track: null,
            isPlaying: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DJNowPlayingBanner), findsOneWidget);
    });
  });

  group('OwnedTextControllerBuilder', () {
    testWidgets('disposes controller cleanly after dialog pops', (tester) async {
      String? savedValue;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  savedValue = await showDialog<String>(
                    context: context,
                    builder: (dialogContext) => OwnedTextControllerBuilder(
                      initialText: 'initial',
                      builder: (dialogContext, controller) => AlertDialog(
                        content: TextField(controller: controller),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, controller.text),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'updated');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(savedValue, 'updated');
      expect(tester.takeException(), isNull);
    });
  });

  group('FolderCard & FolderRow reactivity', () {
    testWidgets('update playlist count and collapsed chevron reactively', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final libraryState = LibraryState();
      final folderState = LibraryFolderState();
      const folderId = 'folder_1';
      final folder = PlaylistFolder(
        id: folderId,
        title: 'Favorites',
        createdAt: DateTime(2026, 1, 1),
      );
      final playlist = GenericPlaylist(
        id: 'pl_1',
        source: 'local',
        title: 'Mix',
        thumbnailUrl: '',
        author: GenericSimpleUser(
          id: 'u1',
          source: 'local',
          displayName: 'User',
        ),
        durationSecs: 120,
      );
      libraryState.setLocalPlaylists([playlist]);

      await tester.pumpWidget(
        _wrapWithApp(
          extraProviders: [
            ChangeNotifierProvider<LibraryState>.value(value: libraryState),
            ChangeNotifierProvider<LibraryFolderState>.value(
              value: folderState,
            ),
          ],
          child: Column(
            children: [
              SizedBox(
                width: 180,
                child: FolderCard(folder: folder, onTap: () {}),
              ),
              FolderRow(folder: folder, width: 240, onTap: () {}),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 playlists'), findsNWidgets(2));
      expect(find.byIcon(Icons.expand_more), findsOneWidget);

      await folderState.assignPlaylistToFolder(playlist.id, folderId);
      await folderState.toggleFolderCollapsed(folderId);
      await tester.pumpAndSettle();

      expect(find.text('1 playlist'), findsNWidgets(2));
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });
  });

  group('ConnectDeviceIndicator', () {
    testWidgets(
      'renders inside bounded Row with Expanded without overflow or layout errors',
      (tester) async {
        final connect = _MutableConnectSessionProvider();

        await tester.pumpWidget(
          _wrapWithApp(
            extraProviders: [
              ChangeNotifierProvider<ConnectSessionProvider>.value(
                value: connect,
              ),
            ],
            child: Center(
              child: SizedBox(
                width: 180,
                child: ConnectDeviceIndicator(
                  builder: (context, showConnectStatus, connectStatusWidget) {
                    return Row(
                      children: [
                        if (showConnectStatus)
                          Expanded(child: connectStatusWidget)
                        else
                          const Text('Idle'),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Idle'), findsOneWidget);

        connect.setHandoff(
          'Very Long Living Room Speaker Name For Layout Testing',
          HandoffDeviceType.desktop,
        );
        await tester.pump();
        expect(find.byIcon(Icons.computer), findsOneWidget);
        expect(tester.takeException(), isNull);

        connect.setAudioDevice(
          const AudioOutputDevice(
            id: 'dev_1',
            name: 'Sony WH-1000XM5 Wireless Headphones',
            kind: AudioOutputKind.headphones,
          ),
        );
        await tester.pump();
        expect(find.byIcon(Icons.headphones), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('CartridgeIcon', () {
    testWidgets('renders fallback cleanly after clearing cache', (
      tester,
    ) async {
      CartridgeIcon.clearCacheForTesting();
      await tester.pumpWidget(
        _wrapWithApp(
          child: const CartridgeIcon(
            cartridgeId: 'unknown_cartridge_no_icon',
            type: 'metadata',
            repoId: 'third_party_missing',
            size: 24,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.extension), findsOneWidget);
    });
  });
}
