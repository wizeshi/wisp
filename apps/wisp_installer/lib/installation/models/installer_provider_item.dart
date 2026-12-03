import 'package:path/path.dart' as p;
import 'package:wisp_assets/wisp_assets.dart';

const String wispRepo = '${WispInfo.author}/wisp';
const String providersRawBaseUrl =
    'https://raw.githubusercontent.com/$wispRepo/main/providers';

class InstallerProviderItem {
  final String id;
  final String name;
  final String type;
  final String version;
  final String description;
  final String author;
  final String path;
  final List<String> files;
  final List<String> capabilities;
  final List<String> dependencies;
  final String? iconFile;
  final String? localBasePath;
  bool isSelected;

  InstallerProviderItem({
    required this.id,
    required this.name,
    required this.type,
    required this.version,
    required this.description,
    required this.author,
    required this.path,
    required this.files,
    required this.capabilities,
    this.dependencies = const [],
    this.iconFile,
    this.localBasePath,
    this.isSelected = true,
  });

  /// Unique key distinguishing providers that share an id across types
  /// (e.g. `audio/spotify`, `auth/spotify`, `lyrics/spotify`, `metadata/spotify`).
  String get uniqueKey => '${type.toLowerCase()}/${id.toLowerCase()}';

  String? get remoteIconUrl =>
      iconFile != null ? '$providersRawBaseUrl/$path/$iconFile' : null;

  String? get localIconPath => localBasePath != null && iconFile != null
      ? p.join(localBasePath!, iconFile!)
      : null;

  InstallerProviderItem copyWith({
    bool? isSelected,
    String? localBasePath,
  }) {
    return InstallerProviderItem(
      id: id,
      name: name,
      type: type,
      version: version,
      description: description,
      author: author,
      path: path,
      files: List<String>.from(files),
      capabilities: List<String>.from(capabilities),
      dependencies: List<String>.from(dependencies),
      iconFile: iconFile,
      localBasePath: localBasePath ?? this.localBasePath,
      isSelected: isSelected ?? this.isSelected,
    );
  }

  factory InstallerProviderItem.fromJson(Map<String, dynamic> json) {
    final filesList = (json['files'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const ['manifest.json', 'index.js'];

    String? detectedIcon = json['iconFile'] as String?;
    if (detectedIcon == null) {
      for (final file in filesList) {
        final lower = file.toLowerCase();
        if (lower == 'icon.svg' || lower == 'icon.png' || lower == 'icon.jpg') {
          detectedIcon = file;
          break;
        }
      }
    }

    final caps = (json['supportedSyncModes'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        (json['supportedQualities'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        (json['capabilities'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];

    final deps = (json['dependencies'] as List<dynamic>?)
            ?.map((e) => e.toString().trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];

    return InstallerProviderItem(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      type: (json['type'] as String? ?? 'lyrics').toLowerCase(),
      version: json['version'] as String? ?? '1.0.0',
      description: json['description'] as String? ?? '',
      author: json['author'] as String? ?? '',
      path: json['path'] as String? ?? '',
      files: filesList,
      capabilities: caps,
      dependencies: deps,
      iconFile: detectedIcon,
      localBasePath: json['localBasePath'] as String?,
      isSelected: json['isSelected'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'version': version,
      'description': description,
      'author': author,
      'path': path,
      'files': files,
      'capabilities': capabilities,
      'dependencies': dependencies,
      if (iconFile != null) 'iconFile': iconFile,
      if (localBasePath != null) 'localBasePath': localBasePath,
      'isSelected': isSelected,
    };
  }
}
