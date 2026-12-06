import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_manifest.dart';

class ExistingInstallation {
  final String installDirectory;
  final String executablePath;
  final String? version;
  final WindowsInstallScope scope;
  final InstallManifest? manifest;

  const ExistingInstallation({
    required this.installDirectory,
    required this.executablePath,
    this.version,
    this.scope = WindowsInstallScope.currentUser,
    this.manifest,
  });
}

class PreflightReport {
  final ExistingInstallation? existingInstallation;
  final Map<InstallationComponent, bool> installedComponents;
  final Set<String> installedCartridgeKeys;
  final bool isWispRunning;
  final bool isElevated;
  final String defaultUserInstallDir;
  final String defaultSystemInstallDir;

  const PreflightReport({
    this.existingInstallation,
    this.installedComponents = const {},
    this.installedCartridgeKeys = const {},
    this.isWispRunning = false,
    this.isElevated = false,
    required this.defaultUserInstallDir,
    required this.defaultSystemInstallDir,
  });

  bool isComponentInstalled(InstallationComponent component) =>
      installedComponents[component] ?? false;

  PreflightReport copyWith({
    ExistingInstallation? existingInstallation,
    Map<InstallationComponent, bool>? installedComponents,
    Set<String>? installedCartridgeKeys,
    bool? isWispRunning,
    bool? isElevated,
    String? defaultUserInstallDir,
    String? defaultSystemInstallDir,
  }) {
    return PreflightReport(
      existingInstallation: existingInstallation ?? this.existingInstallation,
      installedComponents: installedComponents ?? this.installedComponents,
      installedCartridgeKeys:
          installedCartridgeKeys ?? this.installedCartridgeKeys,
      isWispRunning: isWispRunning ?? this.isWispRunning,
      isElevated: isElevated ?? this.isElevated,
      defaultUserInstallDir:
          defaultUserInstallDir ?? this.defaultUserInstallDir,
      defaultSystemInstallDir:
          defaultSystemInstallDir ?? this.defaultSystemInstallDir,
    );
  }
}
