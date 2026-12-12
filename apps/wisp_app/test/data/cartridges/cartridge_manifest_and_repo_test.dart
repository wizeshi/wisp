// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/data/sources/cartridges/cartridge_package_model.dart';
import 'package:wisp/data/sources/cartridges/cartridge_repository_model.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CartridgeRepository & Manifest v2 Models', () {
    test('parseUserInput parses GitHub shorthand, branches, subpaths, and HTTPS index URLs', () {
      final ghSimple = CartridgeRepository.parseUserInput('alice/wisp-cartridges');
      expect(ghSimple.kind, CartridgeRepositoryKind.github);
      expect(ghSimple.owner, 'alice');
      expect(ghSimple.repo, 'wisp-cartridges');
      expect(ghSimple.branch, 'main');
      expect(ghSimple.isOfficial, isFalse);

      final ghBranchSubpath = CartridgeRepository.parseUserInput('bob/music@dev/packs/extra');
      expect(ghBranchSubpath.kind, CartridgeRepositoryKind.github);
      expect(ghBranchSubpath.owner, 'bob');
      expect(ghBranchSubpath.repo, 'music');
      expect(ghBranchSubpath.branch, 'dev');
      expect(ghBranchSubpath.subpath, 'packs/extra');

      final ghUrl = CartridgeRepository.parseUserInput('https://github.com/carol/cartridges/tree/v2');
      expect(ghUrl.kind, CartridgeRepositoryKind.github);
      expect(ghUrl.owner, 'carol');
      expect(ghUrl.repo, 'cartridges');
      expect(ghUrl.branch, 'v2');

      final indexUrl = CartridgeRepository.parseUserInput('https://example.com/repo/cartridges.json');
      expect(indexUrl.kind, CartridgeRepositoryKind.indexUrl);
      expect(indexUrl.url, 'https://example.com/repo/cartridges.json');

      expect(() => CartridgeRepository.parseUserInput('http://insecure.example.com/cartridges.json'),
          throwsFormatException);
      expect(() => CartridgeRepository.parseUserInput('not valid input'), throwsFormatException);
    });

    test('CartridgeDependency.parseList parses mixed string and object dependencies', () {
      final deps = CartridgeDependency.parseList([
        'auth/spotify',
        {'id': 'auth/apple-music', 'repo': 'bob/cartridges@main', 'minVersion': '1.2.0'},
      ]);
      expect(deps, hasLength(2));
      expect(deps[0].id, 'auth/spotify');
      expect(deps[0].repo, isNull);
      expect(deps[1].id, 'auth/apple-music');
      expect(deps[1].repo, 'bob/cartridges@main');
      expect(deps[1].minVersion, '1.2.0');
    });

    test('AppVersionUtils compares semantic & calendar versions accurately', () {
      addTearDown(() {
        AppVersionUtils.bypassMinAppVersion = false;
      });
      expect(AppVersionUtils.isAppVersionCompatible('26.1.0', currentAppVersion: 'pre-26.12.1'), isTrue);
      expect(AppVersionUtils.isAppVersionCompatible('99.0.0', currentAppVersion: 'pre-26.12.1'), isFalse);
      expect(AppVersionUtils.meetsMinVersion('1.4.0', '1.2.0'), isTrue);
      expect(AppVersionUtils.meetsMinVersion('1.1.0', '1.2.0'), isFalse);

      final futurePkg = CartridgePackage.fromJson({
        'id': 'future-audio',
        'name': 'Future Audio',
        'type': 'audio',
        'version': '1.0.0',
        'minAppVersion': '99.0.0',
      });
      expect(futurePkg.isCompatible, isFalse);

      AppVersionUtils.bypassMinAppVersion = true;
      expect(AppVersionUtils.isAppVersionCompatible('99.0.0', currentAppVersion: 'pre-26.12.1'), isTrue);
      expect(
        AppVersionUtils.isAppVersionCompatible('99.0.0', currentAppVersion: 'pre-26.12.1', respectBypass: false),
        isFalse,
      );
      expect(futurePkg.isCompatible, isTrue);
      expect(futurePkg.copyWith(isEnabled: false).isCompatible, isTrue);

      AppVersionUtils.bypassMinAppVersion = false;
      expect(futurePkg.isCompatible, isFalse);
      expect(futurePkg.copyWith(isEnabled: false).isCompatible, isFalse);
    });
  });

  group('CartridgesRepositoryService Fetch, ETag Cache, & Install Plan', () {
    late Directory tempBase;
    late Directory tempCache;

    setUp(() {
      tempBase = Directory.systemTemp.createTempSync('wisp_repo_base_');
      tempCache = Directory.systemTemp.createTempSync('wisp_repo_cache_');
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() {
      if (tempBase.existsSync()) tempBase.deleteSync(recursive: true);
      if (tempCache.existsSync()) tempCache.deleteSync(recursive: true);
    });

    test('uses ETag 304 caching and fetches cartridges.json & GitHub Trees fallback', () async {
      final aliceRepo = CartridgeRepository.parseUserInput('alice/mods');
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await prefs.addCartridgeRepository(aliceRepo);
      await prefs.setCartridgeRepositoryEnabled(CartridgeRepository.officialRepoId, false);

      var indexCalls = 0;
      String? capturedIfNoneMatch;

      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://raw.githubusercontent.com/alice/mods/main/cartridges.json') {
          indexCalls++;
          capturedIfNoneMatch = req.headers['If-None-Match'];
          if (capturedIfNoneMatch == '"etag-1"') {
            return http.Response('', 304, headers: {'etag': '"etag-1"'});
          }
          return http.Response(
            jsonEncode({
              'indexVersion': 1,
              'name': 'Alice Cartridges',
              'description': 'Community pack',
              'cartridges': [
                {
                  'id': 'tidal',
                  'name': 'Tidal Audio',
                  'type': 'audio',
                  'version': '1.1.0',
                  'path': 'audio/tidal',
                  'entry': 'index.js',
                  'files': ['manifest.json', 'index.js'],
                },
              ],
            }),
            200,
            headers: {'etag': '"etag-1"', 'content-type': 'application/json'},
          );
        }
        return http.Response('Not found', 404);
      });

      final firstCatalog = await CartridgesRepositoryService.instance.fetchCatalog(
        preferences: prefs,
        forceRefresh: true,
        httpClientOverride: client,
        baseDirOverride: tempBase,
        cacheDirOverride: tempCache,
        includeLocalWorkspace: false,
      );
      expect(indexCalls, 1);
      expect(capturedIfNoneMatch, isNull);
      expect(firstCatalog.map((c) => c.packageKey), contains('audio/tidal'));

      // Second fetch sends If-None-Match and reuses cached 200 body on 304
      final secondCatalog = await CartridgesRepositoryService.instance.fetchCatalog(
        preferences: prefs,
        forceRefresh: true,
        httpClientOverride: client,
        baseDirOverride: tempBase,
        cacheDirOverride: tempCache,
        includeLocalWorkspace: false,
      );
      expect(indexCalls, 2);
      expect(capturedIfNoneMatch, '"etag-1"');
      expect(secondCatalog.map((c) => c.packageKey), contains('audio/tidal'));
    });

    test('resolves cross-repo dependency, flags unadded external repo & repo collision, and writes .source.json', () async {
      // Pre-install an official auth/custom-auth cartridge on disk so replacement collision fires
      final existingAuthDir = Directory(p.join(tempBase.path, 'auth', 'custom-auth'))
        ..createSync(recursive: true);
      File(p.join(existingAuthDir.path, 'manifest.json')).writeAsStringSync(
        jsonEncode({'id': 'custom-auth', 'name': 'Custom Auth', 'type': 'auth', 'version': '1.0.0'}),
      );
      File(p.join(existingAuthDir.path, 'index.js')).writeAsStringSync('module.exports = {};');

      final mainRepo = CartridgeRepository.parseUserInput('alice/main-pack');
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await prefs.addCartridgeRepository(mainRepo);
      await prefs.setCartridgeRepositoryEnabled(CartridgeRepository.officialRepoId, false);

      final metaPkg = CartridgePackage(
        id: 'apple-music',
        name: 'Apple Music',
        version: '1.0.0',
        type: 'metadata',
        author: 'alice',
        description: 'Metadata',
        path: 'metadata/apple-music',
        repoId: mainRepo.id,
        repoName: 'Alice Main',
        isOfficial: false,
        rawBaseUrl: 'https://raw.githubusercontent.com/alice/main-pack/main',
        files: const ['manifest.json', 'index.js'],
        dependencies: const [
          CartridgeDependency(
            id: 'auth/custom-auth',
            repo: 'bob/auth-pack@main',
            minVersion: '2.0.0',
          ),
        ],
      );

      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://raw.githubusercontent.com/bob/auth-pack/main/cartridges.json') {
          return http.Response(
            jsonEncode({
              'name': 'Bob Auth',
              'cartridges': [
                {
                  'id': 'custom-auth',
                  'name': 'Custom Auth Alt',
                  'type': 'auth',
                  'version': '2.1.0',
                  'path': 'auth/custom-auth',
                  'entry': 'index.js',
                  'files': ['manifest.json', 'index.js'],
                },
              ],
            }),
            200,
          );
        }
        if (url == 'https://raw.githubusercontent.com/bob/auth-pack/main/auth/custom-auth/manifest.json') {
          return http.Response(
            jsonEncode({'id': 'custom-auth', 'name': 'Custom Auth Alt', 'type': 'auth', 'version': '2.1.0'}),
            200,
          );
        }
        if (url == 'https://raw.githubusercontent.com/bob/auth-pack/main/auth/custom-auth/index.js') {
          return http.Response('module.exports = { login: async () => true };', 200);
        }
        if (url == 'https://raw.githubusercontent.com/alice/main-pack/main/metadata/apple-music/manifest.json') {
          return http.Response(
            jsonEncode({'id': 'apple-music', 'name': 'Apple Music', 'type': 'metadata', 'version': '1.0.0'}),
            200,
          );
        }
        if (url == 'https://raw.githubusercontent.com/alice/main-pack/main/metadata/apple-music/index.js') {
          return http.Response('module.exports = { search: async () => ({ tracks: [], artists: [], albums: [], playlists: [] }) };', 200);
        }
        return http.Response('Not found', 404);
      });

      final plan = await CartridgesRepositoryService.instance.resolveInstallPlan(
        metaPkg,
        catalog: [metaPkg],
        preferences: prefs,
        httpClientOverride: client,
        baseDirOverride: tempBase,
        cacheDirOverride: tempCache,
      );

      expect(plan.missingDependencies, isEmpty);
      expect(plan.externalReposToAdd.map((r) => r.shortLocation), ['bob/auth-pack']);
      expect(plan.replacements.single.nextPackage.packageKey, 'auth/custom-auth');
      expect(plan.packagesToInstall.map((p) => p.packageKey), [
        'auth/custom-auth',
        'metadata/apple-music',
      ]);

      final ok = await CartridgesRepositoryService.instance.executeInstallPlan(
        plan,
        preferences: prefs,
        trustTargetRepo: true,
        httpClientOverride: client,
        baseDirOverride: tempBase,
        reloadManagers: false,
      );
      expect(ok, isTrue);

      final provFile = File(p.join(tempBase.path, 'metadata', 'apple-music', '.source.json'));
      expect(provFile.existsSync(), isTrue);
      final prov = jsonDecode(provFile.readAsStringSync()) as Map<String, dynamic>;
      expect(prov['repoId'], mainRepo.id);
    });
  });
}
