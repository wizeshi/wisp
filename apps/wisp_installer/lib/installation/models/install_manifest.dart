import 'dart:convert';
import 'dart:io';

import 'package:wisp_installer/installation/models/install_config.dart';

class InstallManifest {
  static const String fileName = 'install_manifest.json';

  final String version;
  final DateTime installedAt;
  final WindowsInstallScope scope;
  final String installDirectory;
  final bool desktopShortcut;
  final bool startMenuShortcut;
  final List<String> installedComponents;
  final List<String> installedCartridges;

  const InstallManifest({
    required this.version,
    required this.installedAt,
    required this.scope,
    required this.installDirectory,
    required this.desktopShortcut,
    required this.startMenuShortcut,
    required this.installedComponents,
    required this.installedCartridges,
  });

  Map<String, dynamic> toJson() {
    return {
      'version': version,
      'installedAt': installedAt.toIso8601String(),
      'scope': scope.name,
      'installDirectory': installDirectory,
      'desktopShortcut': desktopShortcut,
      'startMenuShortcut': startMenuShortcut,
      'installedComponents': installedComponents,
      'installedCartridges': installedCartridges,
    };
  }

  factory InstallManifest.fromJson(Map<String, dynamic> json) {
    final rawScope =
        json['scope'] as String? ?? WindowsInstallScope.currentUser.name;
    final scope = WindowsInstallScope.values.firstWhere(
      (s) => s.name == rawScope,
      orElse: () => WindowsInstallScope.currentUser,
    );

    return InstallManifest(
      version: json['version'] as String? ?? 'unknown',
      installedAt:
          DateTime.tryParse(json['installedAt'] as String? ?? '') ??
          DateTime.now(),
      scope: scope,
      installDirectory: json['installDirectory'] as String? ?? '',
      desktopShortcut: json['desktopShortcut'] as bool? ?? true,
      startMenuShortcut: json['startMenuShortcut'] as bool? ?? true,
      installedComponents:
          (json['installedComponents'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      installedCartridges:
          (json['installedCartridges'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }

  static Future<InstallManifest?> tryReadFromFile(File file) async {
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return InstallManifest.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }
}
