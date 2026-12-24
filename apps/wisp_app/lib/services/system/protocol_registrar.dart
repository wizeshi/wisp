// Copyright © 2026 wizeshi

import 'dart:io';

import 'package:win32_registry/win32_registry.dart';

class ProtocolRegistrar {
  static String _linuxDesktopFilePath(String scheme) {
    final home = Platform.environment['HOME'] ?? '';
    return '$home/.local/share/applications/wisp-$scheme.desktop';
  }

  static String _resolveLinuxExecutable(String? executablePath) {
    final appImage = Platform.environment['APPIMAGE'];
    if (executablePath != null && executablePath.isNotEmpty) {
      return executablePath;
    }
    if (appImage != null && appImage.isNotEmpty) {
      return appImage;
    }
    return Platform.resolvedExecutable;
  }

  static Future<bool> isRegistered(String scheme) async {
    String? executablePath = Platform.resolvedExecutable;

    if (Platform.isWindows) {
      RegistryKey? key;
      RegistryKey? commandKey;
      try {
        key = CURRENT_USER.open(
          'Software\\Classes\\$scheme',
          config: RegistryOpenConfig(
            create: false,
            access: RegistryAccess.read,
          ),
        );

        final firstValue = key.getString('');

        final hasURLValue =
            firstValue != null && firstValue.startsWith('URL:$scheme');

        commandKey = key.open(
          'shell\\open\\command',
          config: RegistryOpenConfig(
            create: false,
            access: RegistryAccess.read,
          ),
        );

        final isCorrectExecutable =
            commandKey.getString('') == '"$executablePath" "%1"';

        return hasURLValue && isCorrectExecutable;
      } catch (e) {
        return false;
      } finally {
        commandKey?.close();
        key?.close();
      }
    }

    if (Platform.isMacOS) {
      // macOS scheme handlers are declared in Info.plist CFBundleURLTypes.
      return true;
    }

    if (Platform.isLinux) {
      try {
        final desktopFile = File(_linuxDesktopFilePath(scheme));
        if (!await desktopFile.exists()) return false;
        final result = await Process.run(
          'xdg-mime',
          ['query', 'default', 'x-scheme-handler/$scheme'],
        );
        return result.exitCode == 0 &&
            result.stdout.toString().trim() == 'wisp-$scheme.desktop';
      } catch (_) {
        return false;
      }
    }

    return false;
  }

  static Future<void> register({
    required String scheme,
    String? executablePath,
  }) async {
    if (Platform.isWindows) {
      executablePath ??= Platform.resolvedExecutable;
      RegistryKey? initialKey;
      RegistryKey? key;
      try {
        initialKey = CURRENT_USER.create('Software\\Classes\\$scheme');

        initialKey.setValue('', RegistryValue.string("URL:$scheme"));

        initialKey.setValue("URL Protocol", RegistryValue.string(''));

        key = initialKey.create("shell\\open\\command");
        key.setValue('', RegistryValue.string('"$executablePath" "%1"'));
      } finally {
        key?.close();
        initialKey?.close();
      }
      return;
    }

    if (Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home == null || home.isEmpty) return;
      final exec = _resolveLinuxExecutable(executablePath);
      final escapedExec = exec.contains(' ') ? '"$exec"' : exec;
      final desktopFile = File(_linuxDesktopFilePath(scheme));
      try {
        await desktopFile.parent.create(recursive: true);
        await desktopFile.writeAsString(
          '[Desktop Entry]\n'
          'Type=Application\n'
          'Name=wisp\n'
          'Exec=$escapedExec %u\n'
          'Terminal=false\n'
          'NoDisplay=true\n'
          'MimeType=x-scheme-handler/$scheme;\n',
        );
        await Process.run(
          'xdg-mime',
          ['default', 'wisp-$scheme.desktop', 'x-scheme-handler/$scheme'],
        );
      } catch (_) {}
    }
  }

  static Future<void> unregister(String scheme) async {
    if (Platform.isWindows) {
      try {
        CURRENT_USER.removeSubkey('Software\\Classes\\$scheme');
      } catch (_) {}
      return;
    }

    if (Platform.isLinux) {
      try {
        final desktopFile = File(_linuxDesktopFilePath(scheme));
        if (await desktopFile.exists()) {
          await desktopFile.delete();
        }
      } catch (_) {}
    }
  }
}
