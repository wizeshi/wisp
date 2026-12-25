// Copyright © 2026 wizeshi

library;

import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/network/app_http_client.dart';

/// Renders a modular cartridge's icon (`icon.png` or `icon.svg`),
/// with local file resolution, remote repository caching, and branded fallbacks.
class CartridgeIcon extends StatefulWidget {
  final String cartridgeId;
  final String? type;
  final String? packagePath;
  final String? repoId;
  final String? remoteIconUrl;
  final double size;
  final IconData fallbackIcon;
  final Color? color;

  const CartridgeIcon({
    super.key,
    required this.cartridgeId,
    this.type,
    this.packagePath,
    this.repoId,
    this.remoteIconUrl,
    this.size = 24,
    this.fallbackIcon = Icons.extension,
    this.color,
  });

  @visibleForTesting
  static void clearCacheForTesting() {
    _CartridgeIconState._iconPathCache.clear();
    _CartridgeIconState._inFlightResolutions.clear();
  }

  @override
  State<CartridgeIcon> createState() => _CartridgeIconState();
}

class _CartridgeIconState extends State<CartridgeIcon> {
  static final Map<String, String?> _iconPathCache = {};
  static final Map<String, Future<String?>> _inFlightResolutions = {};
  static const List<String> _officialRawBaseUrls = [
    'https://raw.githubusercontent.com/wizeshi/wisp/main/cartridges',
  ];

  String? _resolvedPath;
  bool _isSvg = false;

  @override
  void initState() {
    super.initState();
    _resolveIconPath();
  }

  @override
  void didUpdateWidget(covariant CartridgeIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cartridgeId != widget.cartridgeId ||
        oldWidget.type != widget.type ||
        oldWidget.packagePath != widget.packagePath ||
        oldWidget.repoId != widget.repoId ||
        oldWidget.remoteIconUrl != widget.remoteIconUrl) {
      _resolveIconPath();
    }
  }

  String get _sanitizedRepoId {
    final raw = (widget.repoId ?? 'official').trim().toLowerCase();
    return raw.replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
  }

  String get _cacheKey {
    final cleanId = widget.cartridgeId.toLowerCase();
    final pth = widget.packagePath?.toLowerCase();
    final base = (pth != null && pth.isNotEmpty)
        ? pth
        : '${widget.type ?? "any"}_$cleanId'.toLowerCase();
    return '$_sanitizedRepoId::$base';
  }

  Future<void> _resolveIconPath() async {
    final key = _cacheKey;
    if (_iconPathCache.containsKey(key)) {
      final cached = _iconPathCache[key];
      if (mounted) {
        setState(() {
          _resolvedPath = cached;
          _isSvg = cached != null && cached.toLowerCase().endsWith('.svg');
        });
      }
      return;
    }

    final future = _inFlightResolutions.putIfAbsent(
      key,
      () => _findOrDownloadIcon(),
    );

    final path = await future;
    _inFlightResolutions.remove(key);
    _iconPathCache[key] = path;

    if (mounted) {
      setState(() {
        _resolvedPath = path;
        _isSvg = path != null && path.toLowerCase().endsWith('.svg');
      });
    }
  }

  static Future<Directory?>? _cachedSupportDirFuture;
  static Future<List<Directory>>? _cachedDevDirsFuture;

  static Future<Directory?> _getCachedSupportDir() {
    return _cachedSupportDirFuture ??= getApplicationSupportDirectory().then<Directory?>(
      (d) => d,
      onError: (_) => null,
    );
  }

  static Future<List<Directory>> _getCachedDevDirs() {
    return _cachedDevDirsFuture ??= () async {
      final result = <Directory>[];
      final devBases = [
        p.join(Directory.current.path, 'cartridges'),
        p.join(Directory.current.path, '..', 'cartridges'),
        p.join(Directory.current.path, '..', '..', 'cartridges'),
      ];
      for (final base in devBases) {
        final d = Directory(base);
        if (await d.exists()) {
          result.add(d);
        }
      }
      return result;
    }();
  }

  Future<String?> _findOrDownloadIcon() async {
    final cleanId = widget.cartridgeId.toLowerCase();
    final candidateTypes = widget.type != null
        ? [widget.type!.toLowerCase()]
        : ['metadata', 'audio', 'lyrics', 'auth'];
    final isOfficialOrInstalledLookup =
        widget.repoId == null || widget.repoId == 'official';

    final supportDir = await _getCachedSupportDir();

    // 1. If explicit remoteIconUrl is provided for a third-party repo, check its repo-scoped icon cache first
    if (supportDir != null && !isOfficialOrInstalledLookup) {
      final relPath = (widget.packagePath != null && widget.packagePath!.isNotEmpty)
          ? widget.packagePath!
          : '${candidateTypes.first}/$cleanId';
      final cacheDir = Directory(
        p.join(supportDir.path, 'cartridge_icons', _sanitizedRepoId, relPath),
      );
      if (await cacheDir.exists()) {
        for (final ext in const ['svg', 'png', 'jpg']) {
          final f = File(p.join(cacheDir.path, 'icon.$ext'));
          if (await f.exists()) return f.path;
        }
      }
    }

    // 2. Search local filesystem in support directory and workspace (for installed/official cartridges)
    final searchDirs = <Directory>[];
    if (supportDir != null && isOfficialOrInstalledLookup) {
      searchDirs.add(Directory(p.join(supportDir.path, 'cartridges')));
      searchDirs.add(
        Directory(p.join(supportDir.path, 'cartridge_icons', _sanitizedRepoId)),
      );
      searchDirs.add(Directory(p.join(supportDir.path, 'cartridge_icons')));
    }

    if (isOfficialOrInstalledLookup) {
      searchDirs.addAll(await _getCachedDevDirs());
    }

    if (widget.packagePath != null && widget.packagePath!.isNotEmpty) {
      for (final baseDir in searchDirs) {
        final targetDir = Directory(p.join(baseDir.path, widget.packagePath));
        if (await targetDir.exists()) {
          final svg = File(p.join(targetDir.path, 'icon.svg'));
          if (await svg.exists()) return svg.path;
          final png = File(p.join(targetDir.path, 'icon.png'));
          if (await png.exists()) return png.path;
        }
      }
    }

    final idVariants = <String>{
      cleanId,
      cleanId.replaceAll('_', '-'),
      cleanId.replaceAll('-', ''),
      if (cleanId == 'spicylyrics') 'spicy-lyrics',
      if (cleanId == 'spicy-lyrics') 'spicylyrics',
    };

    for (final baseDir in searchDirs) {
      for (final t in candidateTypes) {
        for (final idVar in idVariants) {
          final targetDir = Directory(p.join(baseDir.path, t, idVar));
          if (await targetDir.exists()) {
            final svg = File(p.join(targetDir.path, 'icon.svg'));
            if (await svg.exists()) return svg.path;
            final png = File(p.join(targetDir.path, 'icon.png'));
            if (await png.exists()) return png.path;
          }
        }
      }
    }

    // 3. Download explicit remoteIconUrl if provided
    if (supportDir != null &&
        widget.remoteIconUrl != null &&
        widget.remoteIconUrl!.isNotEmpty) {
      try {
        final res = await AppHttpClient.instance.client
            .get(Uri.parse(widget.remoteIconUrl!))
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          final lowerUrl = widget.remoteIconUrl!.toLowerCase();
          final ext = lowerUrl.endsWith('.svg')
              ? 'svg'
              : (lowerUrl.endsWith('.jpg') || lowerUrl.endsWith('.jpeg'))
              ? 'jpg'
              : 'png';
          final relPath =
              (widget.packagePath != null && widget.packagePath!.isNotEmpty)
                  ? widget.packagePath!
                  : '${candidateTypes.first}/$cleanId';
          final cacheDir = Directory(
            p.join(
              supportDir.path,
              'cartridge_icons',
              _sanitizedRepoId,
              relPath,
            ),
          );
          if (!await cacheDir.exists()) {
            await cacheDir.create(recursive: true);
          }
          final file = File(p.join(cacheDir.path, 'icon.$ext'));
          await file.writeAsBytes(res.bodyBytes);
          return file.path;
        }
      } catch (_) {}
    }

    // 4. Fall back to downloading from Official GitHub raw and caching locally
    if (supportDir != null && isOfficialOrInstalledLookup) {
      final candidatePaths = <String>[];
      if (widget.packagePath != null && widget.packagePath!.isNotEmpty) {
        candidatePaths.add(widget.packagePath!);
      }
      for (final t in candidateTypes) {
        final path = '$t/$cleanId';
        if (!candidatePaths.contains(path)) {
          candidatePaths.add(path);
        }
      }

      for (final baseRawUrl in _officialRawBaseUrls) {
        for (final relPath in candidatePaths) {
          for (final ext in ['svg', 'png']) {
            final url = '$baseRawUrl/$relPath/icon.$ext';
            try {
              final res = await AppHttpClient.instance.client
                  .get(Uri.parse(url))
                  .timeout(const Duration(seconds: 4));
              if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
                final cacheDir = Directory(
                  p.join(
                    supportDir.path,
                    'cartridge_icons',
                    _sanitizedRepoId,
                    relPath,
                  ),
                );
                if (!await cacheDir.exists()) {
                  await cacheDir.create(recursive: true);
                }
                final file = File(p.join(cacheDir.path, 'icon.$ext'));
                await file.writeAsBytes(res.bodyBytes);
                return file.path;
              }
            } catch (_) {}
          }
        }
      }
    }

    return null;
  }

  Widget _buildFallbackIcon() {
    final cleanId = widget.cartridgeId.toLowerCase();
    if (cleanId == 'spotify') {
      return Icon(
        Icons.graphic_eq_rounded,
        size: widget.size,
        color: const Color(0xFF1DB954),
      );
    } else if (cleanId == 'youtube') {
      return Icon(
        Icons.play_circle_fill,
        size: widget.size,
        color: const Color(0xFFFF0000),
      );
    }
    return Icon(
      widget.fallbackIcon,
      size: widget.size,
      color: widget.color,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_resolvedPath != null) {
      if (_isSvg) {
        return SvgPicture.file(
          File(_resolvedPath!),
          width: widget.size,
          height: widget.size,
          fit: BoxFit.contain,
        );
      } else {
        final decodeSize =
            (widget.size * MediaQuery.devicePixelRatioOf(context))
                .round()
                .clamp(1, 512);
        return Image.file(
          File(_resolvedPath!),
          width: widget.size,
          height: widget.size,
          cacheWidth: decodeSize,
          cacheHeight: decodeSize,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) {
            _iconPathCache.remove(_cacheKey);
            return _buildFallbackIcon();
          },
        );
      }
    }

    return _buildFallbackIcon();
  }
}
