import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:wisp_shared/wisp_shared.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('wisp_engine_utils_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  File writeJar(String name, Map<String, String> entries) {
    final archive = Archive();
    for (final entry in entries.entries) {
      final bytes = utf8.encode(entry.value);
      archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
    }
    final zipBytes = ZipEncoder().encode(archive);
    final file = File(p.join(tempDir.path, name));
    file.writeAsBytesSync(zipBytes);
    return file;
  }

  group('EngineFileUtils.inspectJarFile', () {
    test('parses valid JAR manifest headers', () async {
      final jar = writeJar('valid.jar', {
        'META-INF/MANIFEST.MF': 'Manifest-Version: 1.0\r\n'
            'Main-Class: dev.wizeshi.MainKt\r\n'
            'Implementation-Version: 26.12.1\r\n'
            'Metrolist-Version: v0.13.2\r\n',
      });

      final result = await EngineFileUtils.inspectJarFile(jar);
      expect(result.isValid, isTrue);
      expect(result.mainClass, 'dev.wizeshi.MainKt');
      expect(result.implementationVersion, '26.12.1');
      expect(result.metrolistVersion, 'v0.13.2');
      expect(result.detectedVersion, '26.12.1');
    });

    test('rejects ZIP without META-INF/MANIFEST.MF', () async {
      final jar = writeJar('no_manifest.jar', {
        'hello.txt': 'world',
      });

      final result = await EngineFileUtils.inspectJarFile(jar);
      expect(result.isValid, isFalse);
      expect(result.error, contains('MANIFEST.MF'));
    });

    test('rejects non-ZIP file', () async {
      final bad = File(p.join(tempDir.path, 'bad.jar'));
      await bad.writeAsString('definitely not a zip file');

      final result = await EngineFileUtils.inspectJarFile(bad);
      expect(result.isValid, isFalse);
    });
  });

  group('EngineInstallMetadata sidecar', () {
    test('round-trips metadata JSON', () async {
      final engineFile = File(p.join(tempDir.path, 'innertubex.jar'));
      await engineFile.writeAsBytes([1, 2, 3, 4]);
      final meta = EngineInstallMetadata(
        version: '26.12.1',
        sha256: 'abc123',
        installedAt: DateTime.utc(2026, 12, 23, 12, 0),
        source: 'manual',
        fileName: 'custom.jar',
        manifestVersion: 'v0.13.2',
      );

      await EngineInstallMetadata.writeSidecar(engineFile, meta);
      final read = await EngineInstallMetadata.readSidecar(engineFile);

      expect(read, isNotNull);
      expect(read!.version, '26.12.1');
      expect(read.sha256, 'abc123');
      expect(read.source, 'manual');
      expect(read.fileName, 'custom.jar');
      expect(read.manifestVersion, 'v0.13.2');
      expect(
        EngineInstallMetadata.sidecarFileFor(engineFile).path,
        p.join(tempDir.path, 'innertubex.meta.json'),
      );
    });
  });

  group('EngineFileUtils.computeFileSha256 & isSameVersion', () {
    test('computes deterministic sha256', () async {
      final file = File(p.join(tempDir.path, 'data.bin'));
      await file.writeAsString('hello');
      final digest = await EngineFileUtils.computeFileSha256(file);
      expect(
        digest,
        '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824',
      );
    });

    test('compares versions ignoring leading v', () {
      expect(EngineFileUtils.isSameVersion('v0.13.2', '0.13.2'), isTrue);
      expect(EngineFileUtils.isSameVersion('26.12.1', '26.12.2'), isFalse);
      expect(EngineFileUtils.isSameVersion(null, '1.0.0'), isFalse);
    });
  });

  group('GitHubReleaseChecker', () {
    test('parses latest release and normalizes sha256 digest', () async {
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.github.com/repos/wizeshi/InnerTubeXStreamExtractor/releases/latest',
        );
        return http.Response(
          jsonEncode({
            'tag_name': '26.12.1',
            'name': 'Release 26.12.1',
            'published_at': '2026-12-07T12:25:33Z',
            'body': 'Notes',
            'assets': [
              {
                'name': 'innertubex.jar',
                'browser_download_url': 'https://example.com/innertubex.jar',
                'size': 20327023,
                'digest': 'sha256:ABCDEF1234',
              },
            ],
          }),
          200,
        );
      });

      final release = await GitHubReleaseChecker.fetchLatestRelease(
        'wizeshi/InnerTubeXStreamExtractor',
        client: client,
      );
      expect(release.tagName, '26.12.1');
      final asset = release.findAsset('innertubex.jar');
      expect(asset, isNotNull);
      expect(asset!.sha256Digest, 'abcdef1234');
    });

    test('throws GitHubRateLimitException on 403 rate limit', () async {
      final client = MockClient((request) async {
        return http.Response(
          '{"message":"API rate limit exceeded"}',
          403,
          headers: {'x-ratelimit-remaining': '0'},
        );
      });

      await expectLater(
        GitHubReleaseChecker.fetchLatestRelease(
          'wizeshi/InnerTubeXStreamExtractor',
          client: client,
        ),
        throwsA(isA<GitHubRateLimitException>()),
      );
    });
  });
}
