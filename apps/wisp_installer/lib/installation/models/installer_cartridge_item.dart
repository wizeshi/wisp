import 'package:path/path.dart' as p;
import 'package:wisp_assets/wisp_assets.dart';

const String wispRepo = '${WispInfo.author}/wisp';
const String cartridgesRawBaseUrl =
    'https://raw.githubusercontent.com/$wispRepo/main/cartridges';

class InstallerCartridgeItem {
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
  final String? rawBaseUrl;
  bool isSelected;

  InstallerCartridgeItem({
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
    this.rawBaseUrl,
    this.isSelected = true,
  });

  /// Unique key distinguishing cartridges that share an id across types
  /// (e.g. `audio/spotify`, `auth/spotify`, `lyrics/spotify`, `metadata/spotify`).
  String get uniqueKey => '${type.toLowerCase()}/${id.toLowerCase()}';

  String? get remoteIconUrl {
    if (iconFile == null) return null;
    final base = rawBaseUrl ?? cartridgesRawBaseUrl;
    return '$base/$path/$iconFile';
  }

  String? get localIconPath => localBasePath != null && iconFile != null
      ? p.join(localBasePath!, iconFile!)
      : null;

  InstallerCartridgeItem copyWith({
    bool? isSelected,
    String? localBasePath,
    String? rawBaseUrl,
  }) {
    return InstallerCartridgeItem(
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
      rawBaseUrl: rawBaseUrl ?? this.rawBaseUrl,
      isSelected: isSelected ?? this.isSelected,
    );
  }

  static List<String> _parseDependencies(dynamic raw) {
    if (raw is! List) return const <String>[];
    final result = <String>[];
    for (final entry in raw) {
      String? depId;
      if (entry is String) {
        depId = entry.trim().toLowerCase();
      } else if (entry is Map) {
        depId = (entry['id'] ?? entry['cartridge'] ?? entry['package'])
            ?.toString()
            .trim()
            .toLowerCase();
      }
      if (depId != null && depId.isNotEmpty) {
        result.add(depId);
      }
    }
    return result;
  }

  factory InstallerCartridgeItem.fromJson(Map<String, dynamic> json) {
    final entry = (json['entry'] as String?)?.trim() ?? 'index.js';
    final filesList =
        (json['files'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
        ['manifest.json', entry];

    String? detectedIcon =
        json['icon'] as String? ?? json['iconFile'] as String?;
    if (detectedIcon == null) {
      for (final file in filesList) {
        final lower = file.toLowerCase();
        if (lower == 'icon.svg' || lower == 'icon.png' || lower == 'icon.jpg') {
          detectedIcon = file;
          break;
        }
      }
    }

    final caps =
        (json['supportedSyncModes'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        (json['supportedQualities'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        (json['capabilities'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];

    final deps = _parseDependencies(json['dependencies']);

    return InstallerCartridgeItem(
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
      rawBaseUrl: json['rawBaseUrl'] as String?,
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
      if (rawBaseUrl != null) 'rawBaseUrl': rawBaseUrl,
      'isSelected': isSelected,
    };
  }
}
