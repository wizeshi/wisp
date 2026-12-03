import 'package:wisp_installer/installation/models/installer_provider_item.dart';

enum InstallerMode {
  express,
  custom,
  update,
  modify,
  uninstall,
}

enum WindowsInstallScope {
  currentUser,
  allUsers,
}

enum InstallationComponent {
  // ignore: constant_identifier_names
  Core,
  // ignore: constant_identifier_names
  EdgeWebView2,
  // ignore: constant_identifier_names
  JavaRuntime,
  // ignore: constant_identifier_names
  NewPipeExtractor,
  // ignore: constant_identifier_names
  InnerTubeX,
  // ignore: constant_identifier_names
  YT_DLP,
}

class InstallOptions {
  final InstallerMode mode;
  final WindowsInstallScope windowsScope;
  final String installDirectory;
  final bool createDesktopShortcut;
  final bool createStartMenuShortcut;
  final Map<InstallationComponent, bool> selectedComponents;
  final List<InstallerProviderItem> selectedProviders;
  final bool autoInstallAllProviders;
  final bool removeUserDataOnUninstall;
  final String? supportDirOverride;

  const InstallOptions({
    required this.mode,
    this.windowsScope = WindowsInstallScope.currentUser,
    required this.installDirectory,
    this.createDesktopShortcut = true,
    this.createStartMenuShortcut = true,
    required this.selectedComponents,
    this.selectedProviders = const [],
    this.autoInstallAllProviders = false,
    this.removeUserDataOnUninstall = false,
    this.supportDirOverride,
  });

  InstallOptions copyWith({
    InstallerMode? mode,
    WindowsInstallScope? windowsScope,
    String? installDirectory,
    bool? createDesktopShortcut,
    bool? createStartMenuShortcut,
    Map<InstallationComponent, bool>? selectedComponents,
    List<InstallerProviderItem>? selectedProviders,
    bool? autoInstallAllProviders,
    bool? removeUserDataOnUninstall,
    String? supportDirOverride,
  }) {
    return InstallOptions(
      mode: mode ?? this.mode,
      windowsScope: windowsScope ?? this.windowsScope,
      installDirectory: installDirectory ?? this.installDirectory,
      createDesktopShortcut:
          createDesktopShortcut ?? this.createDesktopShortcut,
      createStartMenuShortcut:
          createStartMenuShortcut ?? this.createStartMenuShortcut,
      selectedComponents: selectedComponents ?? this.selectedComponents,
      selectedProviders: selectedProviders ?? this.selectedProviders,
      autoInstallAllProviders:
          autoInstallAllProviders ?? this.autoInstallAllProviders,
      removeUserDataOnUninstall:
          removeUserDataOnUninstall ?? this.removeUserDataOnUninstall,
      supportDirOverride: supportDirOverride ?? this.supportDirOverride,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'mode': mode.name,
      'windowsScope': windowsScope.name,
      'installDirectory': installDirectory,
      'createDesktopShortcut': createDesktopShortcut,
      'createStartMenuShortcut': createStartMenuShortcut,
      'selectedComponents': {
        for (final entry in selectedComponents.entries)
          entry.key.name: entry.value,
      },
      'selectedProviders': selectedProviders.map((p) => p.toJson()).toList(),
      'autoInstallAllProviders': autoInstallAllProviders,
      'removeUserDataOnUninstall': removeUserDataOnUninstall,
      if (supportDirOverride != null) 'supportDirOverride': supportDirOverride,
    };
  }

  factory InstallOptions.fromJson(Map<String, dynamic> json) {
    final rawMode = json['mode'] as String? ?? InstallerMode.express.name;
    final mode = InstallerMode.values.firstWhere(
      (m) => m.name == rawMode,
      orElse: () => InstallerMode.express,
    );

    final rawScope =
        json['windowsScope'] as String? ?? WindowsInstallScope.currentUser.name;
    final scope = WindowsInstallScope.values.firstWhere(
      (s) => s.name == rawScope,
      orElse: () => WindowsInstallScope.currentUser,
    );

    final rawComponents =
        (json['selectedComponents'] as Map<String, dynamic>?) ?? const {};
    final selectedComponents = <InstallationComponent, bool>{};
    for (final component in InstallationComponent.values) {
      selectedComponents[component] =
          rawComponents[component.name] as bool? ?? false;
    }

    final providersJson =
        (json['selectedProviders'] as List<dynamic>?) ?? const [];
    final selectedProviders = providersJson
        .whereType<Map<String, dynamic>>()
        .map(InstallerProviderItem.fromJson)
        .toList();

    return InstallOptions(
      mode: mode,
      windowsScope: scope,
      installDirectory: json['installDirectory'] as String? ?? '',
      createDesktopShortcut: json['createDesktopShortcut'] as bool? ?? true,
      createStartMenuShortcut: json['createStartMenuShortcut'] as bool? ?? true,
      selectedComponents: selectedComponents,
      selectedProviders: selectedProviders,
      autoInstallAllProviders: json['autoInstallAllProviders'] as bool? ?? false,
      removeUserDataOnUninstall:
          json['removeUserDataOnUninstall'] as bool? ?? false,
      supportDirOverride: json['supportDirOverride'] as String?,
    );
  }
}
