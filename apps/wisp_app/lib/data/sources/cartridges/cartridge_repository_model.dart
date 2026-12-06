// Copyright © 2026 wizeshi

library;

import 'package:wisp_assets/wisp_assets.dart';

enum CartridgeRepositoryKind {
  github,
  indexUrl;

  static CartridgeRepositoryKind fromString(String? raw) {
    if (raw == 'indexUrl') return CartridgeRepositoryKind.indexUrl;
    return CartridgeRepositoryKind.github;
  }
}

/// Represents a built-in or user-added remote cartridge repository.
class CartridgeRepository {
  static const String officialRepoId = 'official';
  static const String officialSlug = '${WispInfo.author}/wisp';

  static const CartridgeRepository official = CartridgeRepository(
    id: officialRepoId,
    name: 'Official',
    description: 'Official wisp cartridges repository',
    kind: CartridgeRepositoryKind.github,
    url: 'https://github.com/$officialSlug',
    owner: WispInfo.author,
    repo: 'wisp',
    branch: 'main',
    isOfficial: true,
    isEnabled: true,
    isTrusted: true,
  );

  final String id;
  final String name;
  final String? description;
  final CartridgeRepositoryKind kind;
  final String url;
  final String? owner;
  final String? repo;
  final String branch;
  final String? subpath;
  final bool isOfficial;
  final bool isEnabled;
  final bool isTrusted;

  const CartridgeRepository({
    required this.id,
    required this.name,
    this.description,
    required this.kind,
    required this.url,
    this.owner,
    this.repo,
    this.branch = 'main',
    this.subpath,
    this.isOfficial = false,
    this.isEnabled = true,
    this.isTrusted = false,
  });

  String get displayLabel => name.isNotEmpty ? name : shortLocation;

  String get shortLocation {
    if (kind == CartridgeRepositoryKind.github && owner != null && repo != null) {
      final base = '$owner/$repo';
      if (subpath != null && subpath!.isNotEmpty) {
        return '$base@$branch/${subpath!}';
      }
      return branch == 'main' ? base : '$base@$branch';
    }
    return url;
  }

  /// Normalized subpath with trailing slash or empty string.
  String get normalizedSubpathPrefix {
    final sub = subpath?.trim().replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '') ?? '';
    return sub.isEmpty ? '' : '$sub/';
  }

  /// Raw GitHub base URL for the repository root (plus optional subpath).
  String? get githubRawRootUrl {
    if (kind != CartridgeRepositoryKind.github || owner == null || repo == null) {
      return null;
    }
    final prefix = normalizedSubpathPrefix;
    return 'https://raw.githubusercontent.com/$owner/$repo/$branch/$prefix';
  }

  /// Candidate `cartridges.json` index URLs to probe.
  List<String> get candidateIndexUrls {
    if (kind == CartridgeRepositoryKind.indexUrl) {
      return [url];
    }
    final root = githubRawRootUrl;
    if (root == null) return const [];
    return [
      '${root}cartridges.json',
      '${root}cartridges/cartridges.json',
    ];
  }

  CartridgeRepository copyWith({
    String? name,
    String? description,
    bool? isEnabled,
    bool? isTrusted,
  }) {
    return CartridgeRepository(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      kind: kind,
      url: url,
      owner: owner,
      repo: repo,
      branch: branch,
      subpath: subpath,
      isOfficial: isOfficial,
      isEnabled: isEnabled ?? this.isEnabled,
      isTrusted: isOfficial ? true : (isTrusted ?? this.isTrusted),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (description != null) 'description': description,
    'kind': kind.name,
    'url': url,
    if (owner != null) 'owner': owner,
    if (repo != null) 'repo': repo,
    'branch': branch,
    if (subpath != null) 'subpath': subpath,
    'isOfficial': isOfficial,
    'isEnabled': isEnabled,
    'isTrusted': isTrusted,
  };

  factory CartridgeRepository.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    if (id == officialRepoId) return official;
    return CartridgeRepository(
      id: id,
      name: json['name'] as String? ?? id,
      description: json['description'] as String?,
      kind: CartridgeRepositoryKind.fromString(json['kind'] as String?),
      url: json['url'] as String? ?? '',
      owner: json['owner'] as String?,
      repo: json['repo'] as String?,
      branch: json['branch'] as String? ?? 'main',
      subpath: json['subpath'] as String?,
      isOfficial: json['isOfficial'] == true,
      isEnabled: json['isEnabled'] as bool? ?? true,
      isTrusted: json['isTrusted'] as bool? ?? false,
    );
  }

  /// Parses user input such as:
  /// - `owner/repo`
  /// - `owner/repo@branch`
  /// - `owner/repo@branch/subpath`
  /// - `https://github.com/owner/repo`
  /// - `https://github.com/owner/repo/tree/branch/subpath`
  /// - `https://example.com/cartridges.json`
  ///
  /// Throws [FormatException] if invalid or unsupported.
  static CartridgeRepository parseUserInput(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Repository URL or GitHub slug cannot be empty.');
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null || uri.host.isEmpty) {
        throw const FormatException('Invalid repository URL.');
      }
      final isLocalhost =
          uri.host == 'localhost' ||
          uri.host == '127.0.0.1' ||
          uri.host == '[::1]';
      if (uri.scheme != 'https' && !isLocalhost) {
        throw const FormatException(
          'Only HTTPS repository URLs are supported (except localhost).',
        );
      }

      if (uri.host.toLowerCase() == 'github.com' ||
          uri.host.toLowerCase() == 'www.github.com') {
        final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
        if (segments.length >= 2) {
          final owner = segments[0];
          var repo = segments[1];
          if (repo.endsWith('.git')) {
            repo = repo.substring(0, repo.length - 4);
          }
          var branch = 'main';
          String? subpath;
          if (segments.length >= 4 && segments[2] == 'tree') {
            branch = segments[3];
            if (segments.length > 4) {
              subpath = segments.sublist(4).join('/');
            }
          }
          return _fromGitHubParts(
            owner: owner,
            repo: repo,
            branch: branch,
            subpath: subpath,
          );
        }
      }

      final canonicalUrl = uri.toString();
      final nameGuess = uri.host;
      return CartridgeRepository(
        id: 'url:$canonicalUrl',
        name: nameGuess,
        kind: CartridgeRepositoryKind.indexUrl,
        url: canonicalUrl,
        isOfficial: false,
        isEnabled: true,
        isTrusted: false,
      );
    }

    // Parse GitHub shorthand: owner/repo[@branch[/subpath]]
    var slugPart = trimmed;
    var branch = 'main';
    String? subpath;

    final atIdx = trimmed.indexOf('@');
    if (atIdx != -1) {
      slugPart = trimmed.substring(0, atIdx).trim();
      final refPart = trimmed.substring(atIdx + 1).trim();
      if (refPart.isEmpty) {
        throw const FormatException('Branch after @ cannot be empty.');
      }
      final slashIdx = refPart.indexOf('/');
      if (slashIdx != -1) {
        branch = refPart.substring(0, slashIdx).trim();
        final sub = refPart.substring(slashIdx + 1).trim();
        if (sub.isNotEmpty) subpath = sub;
      } else {
        branch = refPart;
      }
    }

    final slugSegments = slugPart.split('/').where((s) => s.isNotEmpty).toList();
    if (slugSegments.length < 2) {
      throw const FormatException(
        'Enter a GitHub repo (e.g. owner/repo or owner/repo@branch) or an HTTPS cartridges.json URL.',
      );
    }

    final owner = slugSegments[0];
    final repo = slugSegments[1].endsWith('.git')
        ? slugSegments[1].substring(0, slugSegments[1].length - 4)
        : slugSegments[1];
    if (slugSegments.length > 2) {
      final extraSub = slugSegments.sublist(2).join('/');
      subpath = subpath != null ? '$extraSub/$subpath' : extraSub;
    }

    return _fromGitHubParts(
      owner: owner,
      repo: repo,
      branch: branch,
      subpath: subpath,
    );
  }

  static CartridgeRepository _fromGitHubParts({
    required String owner,
    required String repo,
    String branch = 'main',
    String? subpath,
  }) {
    final cleanOwner = owner.trim();
    final cleanRepo = repo.trim();
    final cleanBranch = branch.trim().isEmpty ? 'main' : branch.trim();
    final cleanSub = subpath?.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final effectiveSub = (cleanSub == null || cleanSub.isEmpty) ? null : cleanSub;

    if (cleanOwner.toLowerCase() == WispInfo.author.toLowerCase() &&
        cleanRepo.toLowerCase() == 'wisp' &&
        cleanBranch == 'main' &&
        effectiveSub == null) {
      return official;
    }

    final idSuffix = effectiveSub != null
        ? '$cleanOwner/$cleanRepo@$cleanBranch/$effectiveSub'
        : '$cleanOwner/$cleanRepo@$cleanBranch';

    return CartridgeRepository(
      id: 'github:${idSuffix.toLowerCase()}',
      name: '$cleanOwner/$cleanRepo',
      kind: CartridgeRepositoryKind.github,
      url: 'https://github.com/$cleanOwner/$cleanRepo',
      owner: cleanOwner,
      repo: cleanRepo,
      branch: cleanBranch,
      subpath: effectiveSub,
      isOfficial: false,
      isEnabled: true,
      isTrusted: false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CartridgeRepository &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
