// Copyright © 2026 wizeshi

/// Defines discrete capabilities supported by metadata cartridges.
enum MetadataCapability {
  search('search'),
  home('home'),
  canvas('canvas'),
  npv('npv'),
  library('library'),
  libraryWrite('library_write'),
  playlistManagement('playlist_management'),
  folderManagement('folder_management'),
  recommendations('recommendations'),
  radio('radio'),
  userProfile('user_profile'),
  userSocial('user_social'),
  trackCredits('track_credits'),
  tasteProfile('taste_profile'),
  dj('dj'),
  podcasts('podcasts');

  final String id;
  const MetadataCapability(this.id);

  String toJson() => id;

  /// Parse capability from manifest string identifier.
  static MetadataCapability? fromString(String raw) {
    final lower = raw.trim().toLowerCase();
    final normalized = lower.replaceAll('-', '_');
    for (final cap in MetadataCapability.values) {
      if (cap.id == lower ||
          cap.id == normalized ||
          cap.name.toLowerCase() == lower ||
          cap.name.toLowerCase() == normalized) {
        return cap;
      }
    }
    return null;
  }
}
