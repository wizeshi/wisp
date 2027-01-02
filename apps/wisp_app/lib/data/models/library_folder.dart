// Copyright © 2026 wizeshi

/// Local playlist folder model (scoped per cartridge)
library;

class PlaylistFolder {
  final String id;
  final String title;
  final String? thumbnailPath;
  final DateTime createdAt;
  final bool isPinned;
  final String? cartridgeId;

  const PlaylistFolder({
    required this.id,
    required this.title,
    required this.createdAt,
    this.thumbnailPath,
    this.isPinned = false,
    this.cartridgeId,
  });

  bool belongsToCartridge(String? targetCartridgeId) {
    final target = (targetCartridgeId ?? '').trim().toLowerCase();
    if (target.isEmpty) return true;
    final owner = (cartridgeId ?? '').trim().toLowerCase();
    return owner == target;
  }

  PlaylistFolder copyWith({
    String? id,
    String? title,
    String? thumbnailPath,
    DateTime? createdAt,
    bool? isPinned,
    String? cartridgeId,
  }) {
    return PlaylistFolder(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      isPinned: isPinned ?? this.isPinned,
      cartridgeId: cartridgeId ?? this.cartridgeId,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'thumbnail_path': thumbnailPath,
    'created_at': createdAt.toIso8601String(),
    'is_pinned': isPinned,
    if (cartridgeId != null && cartridgeId!.trim().isNotEmpty)
      'cartridge_id': cartridgeId!.trim().toLowerCase(),
  };

  factory PlaylistFolder.fromJson(Map<String, dynamic> json) {
    final rawCartridgeId =
        (json['cartridge_id'] ?? json['cartridgeId'])?.toString().trim();
    final normalizedCartridgeId =
        (rawCartridgeId != null && rawCartridgeId.isNotEmpty)
            ? rawCartridgeId.toLowerCase()
            : null;
    return PlaylistFolder(
      id: json['id'] as String,
      title: json['title'] as String,
      thumbnailPath: json['thumbnail_path'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      isPinned:
          (json['is_pinned'] as bool?) ?? (json['isPinned'] as bool?) ?? false,
      cartridgeId: normalizedCartridgeId,
    );
  }
}
