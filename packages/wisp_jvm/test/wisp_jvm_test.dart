import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wisp_jvm/wisp_jvm.dart';

void main() {
  group('JvmPlatformInfo & WispPlatformInfo Tests', () {
    test('returns valid platform info for current environment', () {
      final platform = JvmPlatformInfo.current();
      expect(platform.osSlug, isIn(['windows', 'macos', 'linux']));
      expect(platform.archSlug, isIn(['x64', 'arm64', 'x86']));
      expect(platform.javaOsSlug, isIn(['windows', 'mac', 'linux']));
      expect(platform.javaArchSlug, isIn(['x64', 'aarch64', 'x86']));
      expect(platform.javaArchiveExtension, isIn(['zip', 'tar.gz']));
      expect(platform.javaExecutableRelativePath, isNotEmpty);
      expect(platform.ytDlpAssetSuffix, isIn(['.exe', '_macos', '_linux']));
    });

    test('resolveWispSupportDirectory resolves dev.wizeshi.wisp consistently', () {
      final temp = Directory.systemTemp.createTempSync('wisp_shared_dir_');
      addTearDown(() => temp.deleteSync(recursive: true));

      final sampleAppSupport = Directory(
        p.join(temp.path, 'dev.wizeshi', 'wisp_installer'),
      )..createSync(recursive: true);

      final resolved = resolveWispSupportDirectory(sampleAppSupport);
      expect(p.basename(resolved.path), equals('wisp'));
    });

    test('ExtractService extracts zip archives', () async {
      final temp = Directory.systemTemp.createTempSync('wisp_shared_extract_');
      addTearDown(() => temp.deleteSync(recursive: true));

      final archive = Archive()
        ..addFile(ArchiveFile.bytes('bin/tool.txt', utf8.encode('ok')));
      final zipFile = File(p.join(temp.path, 'test.zip'))
        ..writeAsBytesSync(ZipEncoder().encode(archive));
      final zipOut = Directory(p.join(temp.path, 'out_zip'));

      await ExtractService().extractZipArchive(
        archiveFile: zipFile,
        destinationDir: zipOut,
      );
      expect(
        File(p.join(zipOut.path, 'bin', 'tool.txt')).readAsStringSync(),
        equals('ok'),
      );
    });

    test('manual platform configuration matches specifications', () {
      const macArm = JvmPlatformInfo(
        osSlug: 'macos',
        archSlug: 'arm64',
        displayOs: 'macOS',
        displayArch: 'arm64',
      );
      expect(macArm.javaOsSlug, 'mac');
      expect(macArm.javaArchSlug, 'aarch64');
      expect(macArm.javaArchiveExtension, 'tar.gz');

      const winX64 = JvmPlatformInfo(
        osSlug: 'windows',
        archSlug: 'x64',
        displayOs: 'Windows',
        displayArch: 'x64',
      );
      expect(winX64.javaOsSlug, 'windows');
      expect(winX64.javaArchSlug, 'x64');
      expect(winX64.javaArchiveExtension, 'zip');
    });
  });

  group('JvmRuntimeManager Tests', () {
    test('singleton instance is persistent', () {
      final instance1 = JvmRuntimeManager.instance;
      final instance2 = JvmRuntimeManager.instance;
      expect(identical(instance1, instance2), isTrue);
    });
  });
}

