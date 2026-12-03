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
  final Set<String> installedProviderKeys;
  final bool isWispRunning;
  final bool isElevated;
  final String defaultUserInstallDir;
  final String defaultSystemInstallDir;

  const PreflightReport({
    this.existingInstallation,
    this.installedComponents = const {},
    this.installedProviderKeys = const {},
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
    Set<String>? installedProviderKeys,
    bool? isWispRunning,
    bool? isElevated,
    String? defaultUserInstallDir,
    String? defaultSystemInstallDir,
  }) {
    return PreflightReport(
      existingInstallation: existingInstallation ?? this.existingInstallation,
      installedComponents: installedComponents ?? this.installedComponents,
      installedProviderKeys:
          installedProviderKeys ?? this.installedProviderKeys,
      isWispRunning: isWispRunning ?? this.isWispRunning,
      isElevated: isElevated ?? this.isElevated,
      defaultUserInstallDir:
          defaultUserInstallDir ?? this.defaultUserInstallDir,
      defaultSystemInstallDir:
          defaultSystemInstallDir ?? this.defaultSystemInstallDir,
    );
  }
}
