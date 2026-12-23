import 'dart:convert';
import 'dart:ffi';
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
      final expectedBasename =
          (Platform.isMacOS || Platform.isLinux) ? 'dev.wizeshi.wisp' : 'wisp';
      expect(p.basename(resolved.path), equals(expectedBasename));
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

    test('ExtractService preserves execute bits when extracting tar.gz on POSIX', () async {
      if (Platform.isWindows) return;
      final temp = Directory.systemTemp.createTempSync('wisp_shared_targz_');
      addTearDown(() => temp.deleteSync(recursive: true));

      final srcDir = Directory(p.join(temp.path, 'src', 'bin'))
        ..createSync(recursive: true);
      final script = File(p.join(srcDir.path, 'run.sh'))
        ..writeAsStringSync('#!/bin/sh\necho ok\n');
      final chmodRes = Process.runSync('chmod', ['755', script.path]);
      expect(chmodRes.exitCode, equals(0));

      final archiveFile = File(p.join(temp.path, 'tool.tar.gz'));
      final tarRes = Process.runSync('tar', [
        '-czf',
        archiveFile.path,
        '-C',
        p.join(temp.path, 'src'),
        'bin',
      ]);
      expect(tarRes.exitCode, equals(0));

      final outDir = Directory(p.join(temp.path, 'out'));
      await ExtractService().extractTarGzArchive(
        archiveFile: archiveFile,
        destinationDir: outDir,
      );

      final extracted = File(p.join(outDir.path, 'bin', 'run.sh'));
      expect(extracted.existsSync(), isTrue);
      final mode = extracted.statSync().mode & 0x111;
      expect(mode, isNonZero);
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

  group('JvmDaemonProcess & WindowsProcessJobObject Tests', () {
    test(
      'WindowsProcessJobObject struct size and attachPid work on 64-bit Windows',
      () async {
        if (!Platform.isWindows) return;
        if (sizeOf<IntPtr>() == 8) {
          expect(WindowsProcessJobObject.structSize, equals(144));
        }

        final proc = await Process.start('cmd', ['/c', 'ping -n 6 127.0.0.1 >nul']);
        final daemon = JvmDaemonProcess(proc, bindToParentLifecycle: false);
        try {
          expect(WindowsProcessJobObject.instance.attachPid(proc.pid), isTrue);
          expect(JvmDaemonProcess.activeCount, greaterThanOrEqualTo(1));
        } finally {
          await daemon.shutdown();
        }
        expect(daemon.isRunning, isFalse);
      },
    );

    test('shutdownAll and concurrent shutdown terminate tracked processes', () async {
      final proc1 = await Process.start(
        Platform.isWindows ? 'cmd' : 'sh',
        Platform.isWindows ? ['/c', 'ping -n 6 127.0.0.1 >nul'] : ['-c', 'sleep 5'],
      );
      final proc2 = await Process.start(
        Platform.isWindows ? 'cmd' : 'sh',
        Platform.isWindows ? ['/c', 'ping -n 6 127.0.0.1 >nul'] : ['-c', 'sleep 5'],
      );

      final d1 = JvmDaemonProcess(proc1);
      final d2 = JvmDaemonProcess(proc2);
      expect(JvmDaemonProcess.activeCount, greaterThanOrEqualTo(2));

      // Concurrent shutdown calls on the same daemon should be idempotent.
      await Future.wait([
        d1.shutdown(),
        d1.shutdown(),
        JvmDaemonProcess.shutdownAll(),
      ]);

      expect(d1.isRunning, isFalse);
      expect(d2.isRunning, isFalse);
      expect(JvmDaemonProcess.activeCount, equals(0));
    });
  });
}

