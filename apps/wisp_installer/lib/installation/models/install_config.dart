import 'package:wisp_installer/installation/models/installer_cartridge_item.dart';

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
  final List<InstallerCartridgeItem> selectedCartridges;
  final bool autoInstallAllCartridges;
  final bool removeUserDataOnUninstall;
  final String? supportDirOverride;

  const InstallOptions({
    required this.mode,
    this.windowsScope = WindowsInstallScope.currentUser,
    required this.installDirectory,
    this.createDesktopShortcut = true,
    this.createStartMenuShortcut = true,
    required this.selectedComponents,
    this.selectedCartridges = const [],
    this.autoInstallAllCartridges = false,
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
    List<InstallerCartridgeItem>? selectedCartridges,
    bool? autoInstallAllCartridges,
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
      selectedCartridges: selectedCartridges ?? this.selectedCartridges,
      autoInstallAllCartridges:
          autoInstallAllCartridges ?? this.autoInstallAllCartridges,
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
      'selectedCartridges': selectedCartridges.map((p) => p.toJson()).toList(),
      'autoInstallAllCartridges': autoInstallAllCartridges,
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

    final cartridgesJson =
        (json['selectedCartridges'] as List<dynamic>?) ??
        const [];
    final selectedCartridges = cartridgesJson
        .whereType<Map<String, dynamic>>()
        .map(InstallerCartridgeItem.fromJson)
        .toList();

    return InstallOptions(
      mode: mode,
      windowsScope: scope,
      installDirectory: json['installDirectory'] as String? ?? '',
      createDesktopShortcut: json['createDesktopShortcut'] as bool? ?? true,
      createStartMenuShortcut: json['createStartMenuShortcut'] as bool? ?? true,
      selectedComponents: selectedComponents,
      selectedCartridges: selectedCartridges,
      autoInstallAllCartridges:
          (json['autoInstallAllCartridges'] as bool?) ?? false,
      removeUserDataOnUninstall:
          json['removeUserDataOnUninstall'] as bool? ?? false,
      supportDirOverride: json['supportDirOverride'] as String?,
    );
  }
}
