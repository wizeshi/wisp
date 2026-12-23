import 'dart:io';

class WispPlatformInfo {
  const WispPlatformInfo({
    required this.osSlug,
    required this.archSlug,
    required this.displayOs,
    required this.displayArch,
  });

  final String osSlug;
  final String archSlug;
  final String displayOs;
  final String displayArch;

  String get javaOsSlug => switch (osSlug) {
        'macos' => 'mac',
        'linux' => 'linux',
        'windows' => 'windows',
        _ => throw UnsupportedError('Unsupported operating system: $osSlug'),
      };

  String get javaArchSlug => switch (archSlug) {
        'arm64' => 'aarch64',
        'x86' => 'x86',
        _ => 'x64',
      };

  String get javaArchiveExtension => osSlug == 'windows' ? 'zip' : 'tar.gz';

  String get javaExecutableRelativePath => switch (osSlug) {
        'macos' => 'Contents/Home/bin/java',
        'windows' => 'bin/java.exe',
        _ => 'bin/java',
      };

  /// The suffix used by yt-dlp's release assets. macOS and Linux assets do not
  /// have an extension; the Windows asset is an executable.
  String get ytDlpAssetSuffix => switch (osSlug) {
        'macos' => '_macos',
        'linux' => '_linux',
        'windows' => '.exe',
        _ => throw UnsupportedError('Unsupported operating system: $osSlug'),
      };

  String get nodeOsSlug => switch (osSlug) {
        'macos' => 'darwin',
        'linux' => 'linux',
        'windows' => 'win',
        _ => throw UnsupportedError('Unsupported operating system: $osSlug'),
      };

  String get nodeArchSlug => archSlug;

  String get archiveExtension => osSlug == 'windows' ? 'zip' : 'tar.gz';

  static WispPlatformInfo current() {
    if (Platform.isMacOS) {
      final arch = _detectMacArch();
      return WispPlatformInfo(
        osSlug: 'macos',
        archSlug: arch,
        displayOs: 'macOS',
        displayArch: arch,
      );
    }

    if (Platform.isWindows) {
      final arch = _normalizeArchitecture();
      return WispPlatformInfo(
        osSlug: 'windows',
        archSlug: arch,
        displayOs: 'Windows',
        displayArch: arch,
      );
    }

    if (Platform.isLinux) {
      final arch = _normalizeArchitecture();
      return WispPlatformInfo(
        osSlug: 'linux',
        archSlug: arch,
        displayOs: 'Linux',
        displayArch: arch,
      );
    }

    throw UnsupportedError('Unsupported operating system.');
  }

  static String _detectMacArch() {
    final versionToken = Platform.version
        .trim()
        .split(' ')
        .last
        .replaceAll('"', '')
        .split('_')
        .last
        .toLowerCase();

    if (versionToken == 'arm64' ||
        versionToken == 'arm64e' ||
        versionToken == 'aarch64') {
      return 'arm64';
    }
    if (versionToken == 'x64' || versionToken == 'x86_64') return 'x64';

    try {
      final uname = Process.runSync('uname', ['-m']).stdout.toString().trim().toLowerCase();
      if (uname == 'arm64' || uname == 'aarch64') return 'arm64';
      if (uname == 'x86_64' || uname == 'amd64') return 'x64';
    } catch (_) {}

    throw UnsupportedError('Unsupported macOS architecture: $versionToken');
  }

  static String _normalizeArchitecture() {
    final versionToken = Platform.version
        .split(' ')
        .last
        .replaceAll('"', '')
        .split('_')
        .last
        .toLowerCase();

    if (versionToken == 'arm64' || versionToken == 'aarch64') return 'arm64';
    if (versionToken == 'x64' || versionToken == 'x86_64') return 'x64';

    final arch = Platform.environment['PROCESSOR_ARCHITECTURE']?.toLowerCase() ??
        Platform.environment['MACHTYPE']?.toLowerCase() ??
        '';

    if (arch.contains('arm64') || arch.contains('aarch64')) return 'arm64';
    if (arch.contains('x86_64') || arch.contains('x64') || arch.contains('amd64')) {
      return 'x64';
    }
    if (arch.contains('x86') || arch.contains('i386') || arch.contains('i686')) {
      return 'x86';
    }

    throw UnsupportedError('Unsupported architecture: $versionToken');
  }
}
