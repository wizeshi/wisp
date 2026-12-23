import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

class ExtractService {
  Future<Directory> extractZipArchive({
    required File archiveFile,
    required Directory destinationDir,
  }) async {
    if (!await destinationDir.exists()) {
      await destinationDir.create(recursive: true);
    }

    final archivePath = archiveFile.path;
    final destPath = destinationDir.path;
    await Isolate.run(() => extractFileToDisk(archivePath, destPath));
    return destinationDir;
  }

  Future<Directory> extractTarGzArchive({
    required File archiveFile,
    required Directory destinationDir,
  }) async {
    if (!await destinationDir.exists()) {
      await destinationDir.create(recursive: true);
    }

    final archivePath = archiveFile.path;
    final destPath = destinationDir.path;
    if (!Platform.isWindows) {
      // Use system tar on POSIX so execute bits and symlinks are preserved.
      final result = await Process.run('tar', [
        '-xzf',
        archivePath,
        '-C',
        destPath,
      ]);
      if (result.exitCode != 0) {
        final stderr = result.stderr.toString().trim();
        throw ProcessException(
          'tar',
          ['-xzf', archivePath, '-C', destPath],
          stderr.isEmpty ? 'Failed to extract tar.gz archive.' : stderr,
          result.exitCode,
        );
      }
      return destinationDir;
    }

    await Isolate.run(() => extractFileToDisk(archivePath, destPath));
    return destinationDir;
  }

  Future<Directory> findAppBundle(Directory root) async {
    final matches = <Directory>[];

    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! Directory) continue;
      if (!entity.path.endsWith('.app')) continue;
      if (p.basename(entity.path).startsWith('._')) continue;
      if (entity.path.contains(
        '${Platform.pathSeparator}__MACOSX${Platform.pathSeparator}',
      )) {
        continue;
      }
      matches.add(entity);
    }

    if (matches.isEmpty) {
      throw StateError('No .app bundle found in extracted archive.');
    }

    matches.sort((a, b) => a.path.length.compareTo(b.path.length));
    return matches.first;
  }
}
