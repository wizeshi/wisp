// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonSave => 'Save';

  @override
  String get commonDone => 'Done';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonSearch => 'Search';

  @override
  String get commonSystemDefault => 'System default';

  @override
  String commonSystemDefaultWithValue(String value) {
    return 'System default ($value)';
  }

  @override
  String get commonAutomatic => 'Automatic';

  @override
  String get commonAutomaticAccountSystem => 'Automatic (Account / System)';

  @override
  String get settingsAppearanceSubtitle =>
      'Customize language, region, style, theme, scaling, and visual effects';

  @override
  String get settingsLanguageRegionGroupTitle => 'Language & Region';

  @override
  String get settingsLanguageTitle => 'Language';

  @override
  String get settingsLanguageSubtitle => 'Choose the display language for wisp';

  @override
  String get settingsContentRegionTitle => 'Content region';

  @override
  String get settingsContentRegionSubtitle =>
      'Region hint passed to connected services like Spotify and Qobuz';

  @override
  String settingsLocaleActiveStatus(
    String tag,
    String region,
    String timezone,
  ) {
    return 'Active: $tag · Region: $region · Timezone: $timezone';
  }

  @override
  String get settingsLocaleRegionAutoShort => 'Auto';

  @override
  String get settingsLanguagePickerTitle => 'Choose language';

  @override
  String get settingsContentRegionPickerTitle => 'Choose content region';

  @override
  String get onboardingLanguageLabel => 'Language';

  @override
  String get commonBack => 'Back';

  @override
  String get commonDismiss => 'Dismiss';

  @override
  String get commonCreate => 'Create';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonRename => 'Rename';

  @override
  String get commonExit => 'Exit';

  @override
  String get commonClear => 'Clear';

  @override
  String get commonClearAll => 'Clear all';

  @override
  String get commonPlay => 'Play';

  @override
  String get commonPause => 'Pause';

  @override
  String get commonResume => 'Resume';

  @override
  String get commonShare => 'Share';

  @override
  String get commonMore => 'More';

  @override
  String get commonDownload => 'Download';

  @override
  String get commonSong => 'Song';

  @override
  String get commonArtist => 'Artist';

  @override
  String get commonArtists => 'Artists';

  @override
  String get commonAlbum => 'Album';

  @override
  String get commonAlbums => 'Albums';

  @override
  String get commonPlaylist => 'Playlist';

  @override
  String get commonPlaylists => 'Playlists';

  @override
  String get commonPodcast => 'Podcast';

  @override
  String get commonPodcasts => 'Podcasts';

  @override
  String get commonAudiobook => 'Audiobook';

  @override
  String get commonEpisode => 'Episode';

  @override
  String get commonUser => 'User';

  @override
  String get commonUnknownArtist => 'Unknown Artist';

  @override
  String get commonFollow => 'Follow';

  @override
  String get commonUnfollow => 'Unfollow';

  @override
  String get commonFollowsYou => 'Follows you';

  @override
  String commonFollowerCount(int count, String formatted) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$formatted followers',
      one: '$formatted follower',
    );
    return '$_temp0';
  }

  @override
  String commonPlaylistCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
      zero: '0 playlists',
    );
    return '$_temp0';
  }

  @override
  String commonMonthlyListeners(String formatted) {
    return '$formatted monthly listeners';
  }

  @override
  String commonArtworkFor(String title) {
    return 'Artwork for $title';
  }

  @override
  String commonPhotoOf(String name) {
    return 'Photo of $name';
  }

  @override
  String commonFolderSemantics(String title) {
    return 'Folder $title';
  }

  @override
  String commonAudiobookPublisher(String publisher) {
    return 'Audiobook • $publisher';
  }

  @override
  String commonKindPublisher(String kind, String publisher) {
    return '$kind • $publisher';
  }

  @override
  String get timeJustNow => 'Just now';

  @override
  String timeMinutesAgo(int count) {
    return '${count}m ago';
  }

  @override
  String timeHoursAgo(int count) {
    return '${count}h ago';
  }

  @override
  String timeDaysAgo(int count) {
    return '${count}d ago';
  }

  @override
  String durationHoursMinutes(int hours, int minutes) {
    return '$hours hr $minutes min';
  }

  @override
  String durationHours(int hours) {
    return '$hours hr';
  }

  @override
  String durationMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String durationSeconds(int seconds) {
    return '$seconds sec';
  }

  @override
  String durationRemaining(String duration) {
    return '$duration left';
  }

  @override
  String get episodePlayed => 'Played';

  @override
  String get episodeVideoOnly => 'Video only';

  @override
  String get episodeVideoOnlyTooltip => 'Video-only episode';

  @override
  String get episodeVideoOnlyUnsupported =>
      'Video-only episodes are not supported for audio playback.';

  @override
  String get cartridgeDisabledDefaultMessage =>
      'You\'ve disabled the cartridge for this page.';

  @override
  String get cartridgeGoToSettings => 'Go to Settings';

  @override
  String get menuAddToLikes => 'Add to Likes';

  @override
  String get menuRemoveFromLikes => 'Remove from Likes';

  @override
  String get menuAddToPlaylist => 'Add to Playlist';

  @override
  String get menuNewPlaylist => 'New playlist';

  @override
  String get menuAddToQueue => 'Add to Queue';

  @override
  String get menuAddToTastes => 'Add to Tastes';

  @override
  String get menuAddToLibrary => 'Add to Library';

  @override
  String get menuRemoveFromLibrary => 'Remove from Library';

  @override
  String get menuSearchAlternatives => 'Search Alternatives';

  @override
  String get menuGoToAlbum => 'Go to Album';

  @override
  String get menuGoToArtist => 'Go to Artist';

  @override
  String get menuEditDetails => 'Edit Details';

  @override
  String get menuMoveToFolder => 'Move to Folder';

  @override
  String get menuChangeThumbnail => 'Change thumbnail';

  @override
  String get menuNoFolder => 'No Folder';

  @override
  String get menuDownloadMetadata => 'Download Metadata';

  @override
  String get menuDownloadAudio => 'Download Audio';

  @override
  String get menuPin => 'Pin';

  @override
  String get menuUnpin => 'Unpin';

  @override
  String get menuSkipSpeech => 'Skip speech';

  @override
  String get menuSwitchVibe => 'Switch vibe';

  @override
  String get menuOpenDj => 'Open DJ';

  @override
  String get menuInspectElement => 'Inspect Element';

  @override
  String get menuInspectTrack => 'Inspect Track';

  @override
  String get menuInspectPlaylist => 'Inspect Playlist';

  @override
  String get menuInspectAlbum => 'Inspect Album';

  @override
  String get menuInspectArtist => 'Inspect Artist';

  @override
  String get menuInspectFolder => 'Inspect Folder';

  @override
  String get menuInspectUser => 'Inspect User';

  @override
  String get menuNoData => '(No data)';

  @override
  String get menuCopyAllJson => 'Copy all as JSON';

  @override
  String get menuCopiedAllClipboard => 'Copied all data to clipboard';

  @override
  String get menuShareUnsupported =>
      'Share URL is not supported by this cartridge';

  @override
  String get menuLinkCopied => 'Link copied to clipboard';

  @override
  String get menuNoTracksAvailable => 'No tracks available';

  @override
  String get menuAllTracksInQueue => 'All tracks are already in queue';

  @override
  String menuAddedTracksToQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $count tracks to queue',
      one: 'Added 1 track to queue',
    );
    return '$_temp0';
  }

  @override
  String menuCreatedAndAddedTo(String title) {
    return 'Created and added to $title';
  }

  @override
  String menuRemovedFrom(String title) {
    return 'Removed from $title';
  }

  @override
  String menuAddedTo(String title) {
    return 'Added to $title';
  }

  @override
  String menuFailedRemoveFrom(String title, String error) {
    return 'Failed to remove from $title: $error';
  }

  @override
  String menuFailedAddTo(String title, String error) {
    return 'Failed to add to $title: $error';
  }

  @override
  String get menuRemovedFromAudioCache => 'Removed from audio cache';

  @override
  String get menuFailedUpdatePinned => 'Failed to update pinned status';

  @override
  String get menuPlaylistMetadataCached => 'Playlist metadata cached';

  @override
  String get menuAlbumMetadataCached => 'Album metadata cached';

  @override
  String get menuArtistMetadataRefreshed => 'Artist metadata refreshed';

  @override
  String menuFailedCacheMetadata(String error) {
    return 'Failed to cache metadata: $error';
  }

  @override
  String menuFailedRefreshArtist(String error) {
    return 'Failed to refresh artist metadata: $error';
  }

  @override
  String get menuNoTracksInPlaylist => 'No tracks available in playlist';

  @override
  String get menuNoTracksInAlbum => 'No tracks available in album';

  @override
  String get menuNoTracksToDownload => 'No tracks available to download';

  @override
  String get menuPlaylistDeleted => 'Playlist deleted';

  @override
  String menuFailedDeletePlaylist(String error) {
    return 'Failed to delete playlist: $error';
  }

  @override
  String get menuCartridgeNotConnected => 'Cartridge is not connected.';

  @override
  String menuFailedUpdateAlbum(String error) {
    return 'Failed to update album: $error';
  }

  @override
  String menuFailedUpdateArtistFollow(String error) {
    return 'Failed to update artist follow state: $error';
  }

  @override
  String get modalCreateFolder => 'Create folder';

  @override
  String get modalCreateFolderEllipsis => 'Create folder…';

  @override
  String get modalFolderTitleHint => 'Folder title';

  @override
  String get modalCreatePlaylist => 'Create playlist';

  @override
  String get modalPlaylistNameHint => 'Playlist name';

  @override
  String get modalRenamePlaylist => 'Rename playlist';

  @override
  String get modalRenameFolder => 'Rename folder';

  @override
  String get modalChooseThumbnail => 'Choose thumbnail';

  @override
  String get modalRemoveFromFolder => 'Remove from folder';

  @override
  String get modalWriteDisabled =>
      'Cartridge writing is disabled in Preferences.';

  @override
  String get modalActiveCartridgeDisconnected =>
      'Active cartridge is not connected.';

  @override
  String get modalNoActiveMetadataCartridge =>
      'No active metadata cartridge is enabled.';

  @override
  String modalFailedRenameCartridge(String error) {
    return 'Failed to rename on cartridge: $error';
  }

  @override
  String modalFailedDeleteCartridge(String error) {
    return 'Failed to delete on cartridge: $error';
  }

  @override
  String modalFailedCreatePlaylist(String error) {
    return 'Failed to create playlist: $error';
  }

  @override
  String get modalFailedCreateRemotePlaylist =>
      'Failed to create remote playlist.';

  @override
  String get menuEnableAnimatedCanvas => 'Enable Animated Canvas';

  @override
  String get menuDisableAnimatedCanvas => 'Disable Animated Canvas';

  @override
  String menuDownloadingPercent(String percent) {
    return 'Downloading ($percent%)';
  }

  @override
  String get menuAddToAudioCache => 'Add to Audio Cache';

  @override
  String get menuRemoveFromAudioCache => 'Remove from Audio Cache';

  @override
  String get menuQueuedTrackForDownload => 'Queued track for download';

  @override
  String get menuTrackAlreadyCached => 'Track already cached';

  @override
  String get menuTrackAlreadyQueued => 'Track already in download queue';

  @override
  String get menuDownloadsBlockedNetworkOnly =>
      'Downloads blocked because Network-only mode is enabled';

  @override
  String get menuDownloadStorageLimitReached =>
      'Download failed: Storage limit reached';

  @override
  String menuMappingCleared(String cartridgeId) {
    return '$cartridgeId mapping cleared';
  }

  @override
  String menuAlternativeSaved(String cartridgeId) {
    return 'Alternative saved for $cartridgeId';
  }

  @override
  String get menuPinToLibrary => 'Pin to your library';

  @override
  String get menuUnpinFromLibrary => 'Unpin from your library';

  @override
  String get menuDeletePlaylistTitle => 'Delete playlist?';

  @override
  String menuDeletePlaylistBody(String title) {
    return 'Are you sure you want to delete \"$title\"? This cannot be undone.';
  }

  @override
  String get menuAlbumSaved => 'Album saved';

  @override
  String get menuAlbumRemovedFromLibrary => 'Album removed from library';

  @override
  String get menuArtistFollowed => 'Followed artist';

  @override
  String get menuArtistUnfollowed => 'Unfollowed artist';

  @override
  String menuAddingToTastes(int count) {
    return 'Adding $count songs to your tastes in the background...';
  }

  @override
  String menuQueuedTracksForDownload(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Queued $count tracks for download',
      one: 'Queued 1 track for download',
    );
    return '$_temp0';
  }

  @override
  String get navHome => 'Home';

  @override
  String get navSearch => 'Search';

  @override
  String get navLibrary => 'Library';

  @override
  String get navYourLibrary => 'Your Library';

  @override
  String get navBackToYourLibrary => 'Back to Your Library';

  @override
  String get navRefreshLibrary => 'Refresh library';

  @override
  String get navCollapseYourLibrary => 'Collapse Your Library';

  @override
  String get navExpandYourLibrary => 'Expand Your Library';

  @override
  String get navCollapseSidebar => 'Collapse Sidebar';

  @override
  String get navExpandSidebar => 'Expand Sidebar';

  @override
  String get navSort => 'Sort';

  @override
  String get navSortLibrary => 'Sort library';

  @override
  String get navSortRecent => 'Recent';

  @override
  String get navSortRecentlyAdded => 'Recently added';

  @override
  String get navSortAlphabetical => 'Alphabetical';

  @override
  String navSearchInScope(String scope) {
    return 'Search in $scope';
  }

  @override
  String get navClearSearch => 'Clear search';

  @override
  String get navNoMatchingItems => 'No matching items found';

  @override
  String get navFolderEmpty => 'This folder is empty';

  @override
  String get navLibraryEmpty => 'Your library is empty';

  @override
  String get navNoPlaylists => 'No playlists in your library';

  @override
  String get navNoAlbums => 'No saved albums in your library';

  @override
  String get navNoArtists => 'No followed artists in your library';

  @override
  String get navNoPodcasts => 'No saved podcasts in your library';

  @override
  String get shellExitAppTitle => 'Exit App';

  @override
  String get shellExitAppMessage => 'Do you want to exit wisp?';

  @override
  String get titleBarListeningHabits => 'Listening Habits';

  @override
  String get titleBarDj => 'DJ';

  @override
  String get titleBarMinimize => 'Minimize';

  @override
  String get titleBarMaximize => 'Maximize';

  @override
  String get titleBarRestore => 'Restore';

  @override
  String get titleBarSearchPlaceholder => 'Search songs, albums, artists...';

  @override
  String get titleBarRecentSearches => 'Recent searches';

  @override
  String get titleBarNotifications => 'Notifications';

  @override
  String get titleBarNoNotifications => 'No notifications';

  @override
  String get titleBarCompleted => 'Completed';

  @override
  String get sidebarHide => 'Hide sidebar';

  @override
  String get sidebarNowPlaying => 'Now Playing';

  @override
  String get sidebarNothingPlaying => 'Nothing playing';

  @override
  String get sidebarNothingPlayingBody =>
      'Play a track to see artwork, lyrics, artist info, and what’s up next.';

  @override
  String get sidebarAboutShow => 'About the show';

  @override
  String get sidebarOpenShow => 'Open show';

  @override
  String get sidebarEpisodeTranscript => 'Episode & transcript';

  @override
  String get sidebarAboutArtist => 'About the artist';

  @override
  String get sidebarLoadingArtist => 'Loading artist info…';

  @override
  String get sidebarArtistUnavailable => 'Artist info unavailable';

  @override
  String get sidebarLyricsPreview => 'Lyrics Preview';

  @override
  String get sidebarLoadingLyrics => 'Loading lyrics…';

  @override
  String sidebarLyricsProvidedBy(String provider) {
    return 'Lyrics provided by $provider';
  }

  @override
  String get sidebarUpNext => 'Up next';

  @override
  String get sidebarQueueEmpty => 'Queue is empty';

  @override
  String get paletteDismiss => 'Dismiss command palette';

  @override
  String get palettePlaceholder =>
      'Type a command, song, playlist... (>, @, #)';

  @override
  String get paletteNoMatches => 'No matching commands or items';

  @override
  String get paletteCatPlayback => 'Playback';

  @override
  String get paletteCatNavigation => 'Navigation';

  @override
  String get paletteCatWindow => 'Window & UI';

  @override
  String get paletteCatLibrary => 'Library';

  @override
  String get paletteCatRecentTracks => 'Recent Tracks';

  @override
  String get paletteCatSearch => 'Search';

  @override
  String get paletteActive => 'Active';

  @override
  String get palettePausePlayback => 'Pause Playback';

  @override
  String get paletteNextTrack => 'Next Track';

  @override
  String get palettePreviousTrack => 'Previous Track';

  @override
  String get paletteDisableShuffle => 'Disable Shuffle';

  @override
  String get paletteEnableShuffle => 'Enable Shuffle';

  @override
  String get paletteCycleRepeat => 'Cycle Repeat Mode';

  @override
  String paletteCurrentValue(String value) {
    return 'Current: $value';
  }

  @override
  String get paletteUnmuteAudio => 'Unmute Audio';

  @override
  String get paletteMuteAudio => 'Mute Audio';

  @override
  String palettePlaybackSpeed(String speed) {
    return 'Playback Speed: ${speed}x';
  }

  @override
  String get paletteSyncsWithHandoff => 'Syncs with Handoff';

  @override
  String get paletteDisableEqualizer => 'Disable Equalizer';

  @override
  String get paletteEnableEqualizer => 'Enable Equalizer';

  @override
  String palettePresetValue(String preset) {
    return 'Preset: $preset';
  }

  @override
  String get paletteDisableLoudness => 'Disable Loudness Normalization';

  @override
  String get paletteEnableLoudness => 'Enable Loudness Normalization';

  @override
  String get paletteClearQueue => 'Clear Queue';

  @override
  String get paletteGoHome => 'Go to Home';

  @override
  String get paletteGoSearch => 'Go to Search';

  @override
  String get paletteGoLibrary => 'Go to Library';

  @override
  String get paletteOpenHabits => 'Open Listening Habits';

  @override
  String get paletteOpenDj => 'Open DJ Mode';

  @override
  String get paletteOpenLyrics => 'Open Lyrics';

  @override
  String get paletteOpenQueue => 'Open Queue';

  @override
  String get paletteOpenSettings => 'Open Settings';

  @override
  String paletteSettingsSection(String section) {
    return 'Settings: $section';
  }

  @override
  String get paletteOpenMarketplace => 'Open Marketplace';

  @override
  String get paletteOpenDownloads => 'Open Downloads';

  @override
  String get paletteOpenDebug => 'Open Debug Screen';

  @override
  String get paletteCollapseLeftLibrary => 'Collapse Left Library';

  @override
  String get paletteExpandLeftLibrary => 'Expand Left Library';

  @override
  String get paletteHideRightSidebar => 'Hide Right Sidebar';

  @override
  String get paletteShowRightSidebar => 'Show Right Sidebar';

  @override
  String get paletteShowConnect => 'Show Handoff';

  @override
  String get paletteOpenFullPlayer => 'Open Fullscreen Player';

  @override
  String paletteSwitchStyle(String style) {
    return 'Switch Style to $style';
  }

  @override
  String get paletteZoomIn => 'Zoom In';

  @override
  String get paletteZoomOut => 'Zoom Out';

  @override
  String get paletteResetZoom => 'Reset Zoom';

  @override
  String paletteAlbumSubtitle(String artists) {
    return 'Album · $artists';
  }

  @override
  String get paletteRecentTrack => 'Recent Track';

  @override
  String paletteSearchFor(String query) {
    return 'Search for \"$query\"';
  }

  @override
  String get paletteRunCatalogSearch => 'Run full catalog search';

  @override
  String get settingsCatAccounts => 'Accounts';

  @override
  String get settingsCatAccountsSub =>
      'Manage connected services and library permissions';

  @override
  String get settingsCatAppearance => 'Appearance';

  @override
  String get settingsCatPlayback => 'Playback';

  @override
  String get settingsCatPlaybackSub =>
      'Audio quality, playback behavior, and YouTube engines';

  @override
  String get settingsCatConnections => 'Connections';

  @override
  String get settingsCatConnectionsSub =>
      'LAN handoff and Discord listening activity';

  @override
  String get settingsCatStorage => 'Storage & Downloads';

  @override
  String get settingsCatStorageSub =>
      'Audio cache, downloads, limits, and trashed playlists';

  @override
  String get settingsCatDeveloper => 'Developer';

  @override
  String get settingsCatDeveloperSub =>
      'Debug options and advanced cartridge utilities';

  @override
  String get settingsCatAbout => 'About';

  @override
  String get settingsCatAboutSub => 'Version, updates, and project information';

  @override
  String get settingsThemeStyleGroup => 'Theme & Style';

  @override
  String get settingsStyleTitle => 'Style';

  @override
  String get settingsStyleSubtitle => 'Switch layout and visual language';

  @override
  String get settingsThemeTitle => 'Theme';

  @override
  String get settingsThemeSubtitle => 'Match your system or pick Light / Dark';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsUiScaleTitle => 'UI scale';

  @override
  String settingsUiScaleSubtitle(String shortcut) {
    return 'Adjust interface size ($shortcut +/- to zoom, $shortcut 0 to reset)';
  }

  @override
  String get settingsVisualEffectsGroup => 'Visual Effects & Performance';

  @override
  String get settingsAnimatedCanvasTitle => 'Animated canvas';

  @override
  String get settingsAnimatedCanvasSubtitleDesktop =>
      'Animated backgrounds during playback (uses more CPU)';

  @override
  String get settingsAnimatedCanvasSubtitleMobile =>
      'Animated backgrounds (uses more battery)';

  @override
  String get settingsBackgroundWidgetsTitle => 'Background widgets';

  @override
  String get settingsBackgroundPause => 'Pause';

  @override
  String get settingsBackgroundThrottle => 'Throttle';

  @override
  String get settingsManage => 'Manage';

  @override
  String get settingsThrottleFocusedTitle =>
      'Throttle playback animations when focused';

  @override
  String get settingsThrottleFocusedSubtitle =>
      'Limit waveform, word-fill lyrics, marquee, progress bar, and rotating cover FPS while focused';

  @override
  String get settingsAnimationFrameRate => 'Animation frame rate';

  @override
  String get settingsBgWidgetsNone => 'No widgets affected when unfocused';

  @override
  String settingsBgWidgetsAll(int total, String action) {
    return 'All $total widgets $action when unfocused';
  }

  @override
  String settingsBgWidgetsSome(int count, int total, String action) {
    return '$count of $total $action when unfocused';
  }

  @override
  String get settingsBgActionPaused => 'paused';

  @override
  String settingsBgActionThrottled(int fps) {
    return 'throttled to $fps FPS';
  }

  @override
  String get settingsServicesGroup => 'Services';

  @override
  String get settingsLibraryGroup => 'Library';

  @override
  String get settingsAllowWritingTitle => 'Allow writing';

  @override
  String get settingsAllowWritingSubtitle =>
      'Allow modifications to playlists and library';

  @override
  String get settingsConnected => 'Connected';

  @override
  String get settingsNotConnected => 'Not connected';

  @override
  String get settingsSignIn => 'Sign in';

  @override
  String get settingsSignOut => 'Sign out';

  @override
  String get settingsBrowseCartridgesTitle => 'Browse cartridges';

  @override
  String get settingsBrowseCartridgesSubtitle =>
      'Install Spotify, Deezer, or other music cartridges';

  @override
  String get settingsAudioGroup => 'Audio';

  @override
  String get settingsStreamingQualityTitle => 'Streaming quality';

  @override
  String get settingsKeepPositionTitle => 'Keep position on restart';

  @override
  String get settingsKeepPositionSubtitle =>
      'Resume playback from where you left off';

  @override
  String get settingsGaplessTitle => 'Gapless playback';

  @override
  String get settingsGaplessSubtitle =>
      'Remove silence between consecutive tracks';

  @override
  String get settingsCrossfadeTitle => 'Crossfade';

  @override
  String get settingsCrossfadeSubtitle => 'Smoothly fade between tracks';

  @override
  String get settingsCrossfadeDurationTitle => 'Crossfade duration';

  @override
  String get settingsCrossfadeDurationSubtitle =>
      'Length of the overlap between tracks';

  @override
  String get settingsLoudnessNormTitle => 'Loudness normalization';

  @override
  String get settingsLoudnessNormSubtitle =>
      'Keep perceived volume consistent across tracks';

  @override
  String get settingsEqualizerTitle => 'Equalizer';

  @override
  String get settingsEqualizerSubtitle => '5-band graphic equalizer curve';

  @override
  String get settingsYoutubeEnginesTitle => 'YouTube engines';

  @override
  String get settingsDjProviderTitle => 'DJ provider';

  @override
  String get settingsDjProviderSubtitle =>
      'Choose a cartridge DJ override or wisp\'s built-in DJ';

  @override
  String get settingsDjAutoBest => 'Auto (best available)';

  @override
  String get settingsDjBuiltin => 'wisp DJ (Built-in)';

  @override
  String get settingsAutoSkipDjVoiceTitle => 'Auto-skip DJ voice';

  @override
  String get settingsLanHandoffGroup => 'LAN Handoff';

  @override
  String get settingsLanConnectTitle => 'LAN Handoff';

  @override
  String get settingsLanConnectSubtitle =>
      'Discover and hand off playback on your local network';

  @override
  String get settingsSecurityLevelTitle => 'Security level';

  @override
  String get settingsSecurityLevelSubtitle =>
      'How devices authenticate for handoff';

  @override
  String get settingsSecurityKeyExchange => 'Key-Exchange';

  @override
  String get settingsSecurityKeyExchangeSub => 'Easiest, recommended';

  @override
  String get settingsSecurityPin => 'PIN-based';

  @override
  String get settingsSecurityPinSub => 'Safer, requires PIN';

  @override
  String get settingsTrustedDevicesTitle => 'Trusted devices';

  @override
  String get settingsNoTrustedDevices => 'No trusted devices yet';

  @override
  String get settingsHandoffCartridgesGroup => 'Handoff Cartridges';

  @override
  String get settingsHandoffCartridgesTitle => 'Handoff cartridges';

  @override
  String get settingsHandoffCartridgesSubtitle =>
      'Enable cloud/external remote playback cartridges (e.g. Spotify Connect)';

  @override
  String get settingsActiveServicesTitle => 'Active services';

  @override
  String get settingsNoHandoffCartridges => 'No handoff cartridges enabled';

  @override
  String get settingsScrobblingGroup => 'Scrobbling';

  @override
  String get settingsScrobblingSubtitle =>
      'Sync listening history and now-playing activity to enabled scrobbling cartridges';

  @override
  String get settingsNoScrobblingCartridges =>
      'No scrobbling cartridges enabled';

  @override
  String get settingsFlushQueue => 'Flush queue';

  @override
  String get settingsConnectDiscord => 'Connect Discord';

  @override
  String get settingsReconnectDiscord => 'Reconnect';

  @override
  String get settingsDisconnectDiscord => 'Disconnect';

  @override
  String get settingsOverviewGroup => 'Overview';

  @override
  String get settingsOpenFolder => 'Open folder';

  @override
  String get settingsClearCache => 'Clear cache';

  @override
  String get settingsCachingBehaviorGroup => 'Caching Behavior';

  @override
  String get settingsAutoCacheTitle => 'Auto-cache while playing';

  @override
  String get settingsAutoCacheSubtitle =>
      'Download tracks automatically as you listen';

  @override
  String get settingsNetworkOnlyTitle => 'Network-only mode';

  @override
  String get settingsNetworkOnlySubtitle =>
      'Only stream tracks without caching locally';

  @override
  String get settingsLimitsGroup => 'Limits';

  @override
  String get settingsMaxCacheSizeTitle => 'Max cache size';

  @override
  String get settingsPreCacheCountTitle => 'Pre-cache next tracks';

  @override
  String get settingsConcurrentDownloadsTitle => 'Concurrent downloads';

  @override
  String get settingsTrashGroup => 'Trash';

  @override
  String get settingsRestore => 'Restore';

  @override
  String get settingsDeletePermanently => 'Delete permanently';

  @override
  String get settingsDebugModeTitle => 'Debug mode';

  @override
  String get settingsDebugModeSubtitle => 'Show debug tools and titlebar menu';

  @override
  String get settingsAutoRegisterCartridgesTitle =>
      'Auto-register local cartridges';

  @override
  String get settingsBypassMinVersionTitle =>
      'Bypass cartridge minimum version';

  @override
  String get settingsCartridgeToolsGroup => 'Cartridge Tools';

  @override
  String get settingsRecoverPlaylistTitle => 'Recover playlist by ID';

  @override
  String get settingsRecoverPlaylistSubtitle =>
      'Unhide a hidden cartridge playlist using its ID';

  @override
  String get settingsUnhide => 'Unhide';

  @override
  String get settingsDeveloperModeEnabled => 'Developer mode enabled';

  @override
  String get settingsLinksUpdatesGroup => 'Links & Updates';

  @override
  String get settingsVersionUpdatesTitle => 'Version & updates';

  @override
  String get settingsChecking => 'Checking…';

  @override
  String get settingsPreRelease => 'Pre-Release';

  @override
  String get settingsUpToDate => 'Up to date';

  @override
  String get settingsUpdateAvailable => 'Update available';

  @override
  String get marketplaceTitle => 'Marketplace';

  @override
  String marketplaceWithUpdates(int count) {
    return 'Marketplace ($count)';
  }

  @override
  String get marketplaceSearchHint => 'Search cartridges...';

  @override
  String get marketplaceManageRepos => 'Manage Repositories';

  @override
  String get marketplacePriorityOrder => 'Cartridge Priority Order';

  @override
  String get marketplaceRefreshCatalog => 'Refresh catalog';

  @override
  String get marketplaceAllRepos => 'All Repos';

  @override
  String get marketplaceTryAgain => 'Try Again';

  @override
  String get marketplaceAllUpToDate =>
      'All installed cartridges are up to date.';

  @override
  String get marketplaceNoCartridges => 'No cartridges found.';

  @override
  String get marketplaceTrustBanner =>
      'Cartridges run JavaScript code inside wisp. Only install cartridges and add repositories from authors you trust.';

  @override
  String get marketplaceUpdateAll => 'Update All';

  @override
  String get marketplaceInstall => 'Install';

  @override
  String get marketplaceUninstall => 'Uninstall';

  @override
  String get marketplaceUpdate => 'Update';

  @override
  String get marketplaceSwitch => 'Switch';

  @override
  String get marketplaceIncompatible => 'Incompatible';

  @override
  String get marketplaceOfficial => 'Official';

  @override
  String get marketplaceEnabled => 'Enabled';

  @override
  String get marketplaceDisabled => 'Disabled';

  @override
  String get eqPresetFlat => 'Flat';

  @override
  String get eqPresetBassBoost => 'Bass Boost';

  @override
  String get eqPresetTrebleBoost => 'Treble Boost';

  @override
  String get eqPresetVocal => 'Vocal';

  @override
  String get eqPresetRock => 'Rock';

  @override
  String get eqPresetPop => 'Pop';

  @override
  String get eqPresetElectronic => 'Electronic';

  @override
  String get eqPresetAcoustic => 'Acoustic';

  @override
  String get eqPresetCustom => 'Custom';

  @override
  String get pausedWidgetLyricsView => 'Lyrics View';

  @override
  String get pausedWidgetLyricsPreview => 'Lyrics Preview';

  @override
  String get pausedWidgetLyricsFullscreen => 'Lyrics View - Fullscreen';

  @override
  String get pausedWidgetProgressBar => 'Player Progress Bar';

  @override
  String get pausedWidgetWaveform => 'Animated Waveform';

  @override
  String get pausedWidgetCanvasSidebar => 'Animated Canvas - Sidebar';

  @override
  String get pausedWidgetCanvasFullscreen => 'Animated Canvas - Fullscreen';

  @override
  String get pausedWidgetRotatingArt => 'Rotating Album Art - Fullscreen';

  @override
  String get pausedWidgetMarquee => 'Scrolling Marquee Text';

  @override
  String get onboardingInstallCartridgesProgress =>
      'Installing selected cartridges...';

  @override
  String onboardingInstallingItem(String name, int current, int total) {
    return 'Installing $name ($current/$total)...';
  }

  @override
  String get onboardingInitServices => 'Initializing services...';

  @override
  String onboardingConnectedTo(String name) {
    return 'Connected to $name!';
  }

  @override
  String onboardingLoginFailed(String error) {
    return 'Login failed: $error';
  }

  @override
  String onboardingLoggedOutFrom(String name) {
    return 'Logged out from $name';
  }

  @override
  String onboardingLogoutFailed(String error) {
    return 'Logout failed: $error';
  }

  @override
  String get onboardingFinalizing => 'Finalizing setup...';

  @override
  String get onboardingDownloadingSubtitle =>
      'Downloading and configuring extensions';

  @override
  String get onboardingReadySubtitle => 'Getting everything ready for you';

  @override
  String get onboardingWelcomeTitle => 'Welcome to wisp';

  @override
  String get onboardingWelcomeBody =>
      'wisp uses modular cartridges for streaming metadata, synchronized lyrics, and accounts. Select the cartridges you want to install.';

  @override
  String get onboardingDiscovering => 'Discovering available extensions...';

  @override
  String get onboardingNoExtensionsTitle => 'No online extensions found.';

  @override
  String get onboardingNoExtensionsBody =>
      'You can still stream music using the built-in YouTube engine.';

  @override
  String onboardingCartridgesCount(int selected, int total) {
    return 'CARTRIDGES ($selected/$total)';
  }

  @override
  String get onboardingDeselectAll => 'Deselect All';

  @override
  String get onboardingSelectAll => 'Select All';

  @override
  String get onboardingContinueWithout => 'Continue without Cartridges';

  @override
  String onboardingInstallAndContinue(int count) {
    return 'Install & Continue ($count)';
  }

  @override
  String get onboardingSkipInstall => 'Skip extension installation';

  @override
  String get onboardingConnectAccountsTitle => 'Connect Your Accounts';

  @override
  String get onboardingConnectAccountsBody =>
      'Log in to sync your library, playlists, and synchronized lyrics. You can also sign in anytime later in Settings.';

  @override
  String get onboardingNoAccountsTitle => 'No Accounts Required';

  @override
  String get onboardingNoAccountsBody =>
      'Your installed extensions stream music and lyrics anonymously without an account login.';

  @override
  String get onboardingAccountConnected => 'Connected and synchronized';

  @override
  String get onboardingAccountSubtitle =>
      'Import playlists, library, and lyrics';

  @override
  String get onboardingDisconnectSwitch => 'Disconnect / Switch Account';

  @override
  String get onboardingConnecting => 'Connecting...';

  @override
  String onboardingSignInWith(String name) {
    return 'Sign in with $name';
  }

  @override
  String get onboardingStartListening => 'Start Listening';

  @override
  String get onboardingSkipForNow => 'Skip for now';

  @override
  String marketplaceLoadError(String error) {
    return 'Failed to load cartridges: $error';
  }

  @override
  String marketplaceRequiresVersion(String name, String version) {
    return '$name requires wisp v$version.';
  }

  @override
  String marketplaceInstalledSuccess(String name) {
    return '$name installed successfully!';
  }

  @override
  String marketplaceInstallFailed(String name) {
    return 'Failed to install $name';
  }

  @override
  String marketplaceInstallFailedError(String name, String error) {
    return 'Failed to install $name: $error';
  }

  @override
  String marketplaceMissingDep(String id, String repoSuffix) {
    return '• Missing dependency: $id$repoSuffix';
  }

  @override
  String marketplaceFromRepoSuffix(String repo) {
    return ' (from $repo)';
  }

  @override
  String marketplaceIncompatibleBullet(String name, String version) {
    return '• $name requires wisp v$version';
  }

  @override
  String marketplaceMinVersionNotMet(String name, String version) {
    return '• $name v$version does not meet the required minimum version';
  }

  @override
  String marketplaceCannotInstallTitle(String name) {
    return 'Cannot Install $name';
  }

  @override
  String marketplaceUpdatedCount(int count, int total) {
    return 'Updated $count of $total cartridges.';
  }

  @override
  String marketplaceUpdatedCountSkipped(int count, int total, int skipped) {
    return 'Updated $count of $total cartridges ($skipped skipped).';
  }

  @override
  String marketplaceNoneUpdatedSkipped(int skipped) {
    return 'No cartridges updated ($skipped skipped).';
  }

  @override
  String marketplaceUpdateAllFailed(int total) {
    return 'Failed to update cartridges (0 of $total updated).';
  }

  @override
  String marketplaceUninstallTitle(String name) {
    return 'Uninstall $name?';
  }

  @override
  String marketplaceUninstallDepsBody(String name, String deps) {
    return 'Warning: The following active cartridges depend on $name and will stop functioning:\n\n$deps\n\nAre you sure you want to remove $name?';
  }

  @override
  String marketplaceUninstallConfirmBody(String name) {
    return 'Are you sure you want to remove $name?';
  }

  @override
  String marketplaceUninstalled(String name) {
    return '$name uninstalled.';
  }

  @override
  String marketplaceUninstallFailed(String name) {
    return 'Failed to uninstall $name';
  }

  @override
  String get marketplaceFilterAll => 'All';

  @override
  String marketplaceFilterUpdates(int count) {
    return 'Updates ($count)';
  }

  @override
  String get marketplaceFilterMetadata => 'Metadata';

  @override
  String get marketplaceFilterAudio => 'Audio';

  @override
  String get marketplaceFilterLyrics => 'Lyrics';

  @override
  String get marketplaceFilterAuth => 'Auth';

  @override
  String get marketplaceFilterScrobbling => 'Scrobbling';

  @override
  String get marketplaceFilterHandoff => 'Handoff';

  @override
  String get marketplaceFilterInstalled => 'Installed';

  @override
  String marketplaceRepoLoadError(int count, String error) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count repositories',
      one: '1 repository',
    );
    return 'Could not load $_temp0: $error';
  }

  @override
  String get marketplaceManage => 'Manage';

  @override
  String marketplaceUpdatesAvailableBanner(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cartridge updates available',
      one: '1 cartridge update available',
    );
    return '$_temp0';
  }

  @override
  String get marketplaceUpdatesAvailableSubtitle =>
      'Install updates to get the latest sources and fixes.';

  @override
  String marketplaceDisableTitle(String name) {
    return 'Disable $name?';
  }

  @override
  String marketplaceDisableDepsBody(String name, String deps) {
    return 'The following active cartridges depend on $name and will also be disabled:\n\n$deps\n\nDo you want to proceed?';
  }

  @override
  String get marketplaceDisableAll => 'Disable All';

  @override
  String marketplaceVersionAvailable(String version) {
    return 'v$version available';
  }

  @override
  String marketplaceRepoVersion(String version) {
    return 'repo: v$version';
  }

  @override
  String marketplaceRequiresShort(String version) {
    return 'Requires wisp v$version';
  }

  @override
  String marketplaceByAuthor(String author) {
    return 'by $author';
  }

  @override
  String marketplacePriorityBadge(int priority) {
    return 'Priority: $priority';
  }

  @override
  String marketplaceInstalledFrom(String repo) {
    return 'Installed from $repo';
  }

  @override
  String get marketplaceAnotherRepo => 'another repo';

  @override
  String get marketplaceUpdating => 'Updating...';

  @override
  String get marketplaceInstalling => 'Installing...';

  @override
  String marketplaceReviewSwitchTitle(String name) {
    return 'Switch to $name?';
  }

  @override
  String marketplaceReviewInstallTitle(String name) {
    return 'Install $name?';
  }

  @override
  String get marketplaceReviewWarning =>
      'Cartridges execute actual JavaScript code inside wisp. Only install cartridges from authors and repositories you trust.';

  @override
  String marketplaceReviewAuthor(String author) {
    return 'Author: $author';
  }

  @override
  String marketplaceReviewRepo(String repo, String kind) {
    return 'Repository: $repo ($kind)';
  }

  @override
  String get marketplaceThirdParty => 'Third-Party';

  @override
  String marketplaceReviewVersion(String version) {
    return 'Version: v$version';
  }

  @override
  String marketplaceReviewVault(String service) {
    return 'Vault / Auth Service Access: $service';
  }

  @override
  String get marketplaceReviewDeps => 'Dependencies to install:';

  @override
  String get marketplaceReviewExternalRepos =>
      'External dependency repositories to add:';

  @override
  String get marketplaceReviewReplacements =>
      'Will replace existing installed cartridge(s):';

  @override
  String marketplaceTrustRepoCheckbox(String repo) {
    return 'Trust repository \"$repo\" (don\'t prompt again for its cartridges)';
  }

  @override
  String get marketplaceSwitchAndInstall => 'Switch & Install';

  @override
  String get marketplaceRepoAlreadyAdded => 'This repository is already added.';

  @override
  String get marketplaceAddThirdPartyRepoTitle => 'Add Third-Party Repository?';

  @override
  String marketplaceAddThirdPartyRepoBody(String location) {
    return 'Repository: $location\n\nCartridges installed from external repositories execute actual JavaScript code inside wisp. Only add repositories maintained by authors you trust.';
  }

  @override
  String get marketplaceAddRepository => 'Add Repository';

  @override
  String get marketplaceRepositoriesTitle => 'Cartridge Repositories';

  @override
  String get marketplaceRepositoriesSubtitle =>
      'Add a GitHub repository (owner/repo or owner/repo@branch) or an HTTPS cartridges.json index URL.';

  @override
  String get marketplaceRepositoriesHint =>
      'e.g. alice/wisp-cartridges or https://.../cartridges.json';

  @override
  String get marketplaceAdd => 'Add';

  @override
  String get marketplaceTrusted => 'Trusted';

  @override
  String get marketplaceRevokeTrust => 'Revoke trust';

  @override
  String get marketplaceMarkTrusted => 'Mark as trusted';

  @override
  String get marketplaceRemoveRepo => 'Remove repository';

  @override
  String get marketplacePriorityTitle => 'Cartridge Priority & Fallbacks';

  @override
  String get marketplacePrioritySubtitle =>
      'Drag items to set priority order. The top cartridge is the active one; subsequent cartridges act as fallbacks.';

  @override
  String get marketplaceTabMetadataLong => 'Metadata Cartridges';

  @override
  String get marketplaceTabAudioLong => 'Audio Cartridges';

  @override
  String get marketplaceTabLyricsLong => 'Lyrics Cartridges';

  @override
  String marketplaceNoInstalledOfType(String type) {
    return 'No installed $type cartridges found.';
  }

  @override
  String get marketplaceActivePrimary => 'Active / Primary';

  @override
  String marketplaceFallbackIndex(int index) {
    return 'Fallback #$index';
  }

  @override
  String get marketplaceResetDefaults => 'Reset to Defaults';

  @override
  String get ytEnginesTitle => 'YouTube Engines';

  @override
  String ytEnginesUpdatesCountAlert(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count engine updates available',
      one: '1 engine update available',
    );
    return '$_temp0';
  }

  @override
  String get ytEnginesAllUpToDateAlert =>
      'All checkable engines are up to date';

  @override
  String ytEnginesUpdatedSuccess(String name) {
    return '$name updated successfully';
  }

  @override
  String ytEnginesUpdateFailed(String name, String error) {
    return 'Failed to update $name: $error';
  }

  @override
  String ytEnginesSelectJarTitle(String name) {
    return 'Select $name JAR file';
  }

  @override
  String get ytEnginesSelectYtDlpTitle => 'Select yt-dlp executable';

  @override
  String ytEnginesReplaceTitle(String name) {
    return 'Replace $name?';
  }

  @override
  String ytEnginesReplaceBody(String name, String path) {
    return 'This will replace the currently installed $name file with:\n\n$path';
  }

  @override
  String get ytEnginesReplace => 'Replace';

  @override
  String ytEnginesManualInstalled(String name) {
    return '$name installed from local file';
  }

  @override
  String ytEnginesManualInstallFailed(String name, String error) {
    return 'Manual install failed for $name: $error';
  }

  @override
  String ytEnginesDaemonRestarted(String name) {
    return '$name daemon restarted';
  }

  @override
  String ytEnginesRestartFailed(String name, String error) {
    return 'Failed to restart $name: $error';
  }

  @override
  String get ytEnginesJavaRepaired => 'Java 21 runtime installed/repaired';

  @override
  String ytEnginesJavaRepairFailed(String error) {
    return 'Java 21 repair failed: $error';
  }

  @override
  String get ytEnginesNodeRepaired => 'Node.js runtime installed/repaired';

  @override
  String ytEnginesNodeRepairFailed(String error) {
    return 'Node.js repair failed: $error';
  }

  @override
  String get ytEnginesPathCopied => 'Path copied to clipboard';

  @override
  String get ytEnginesCheckAllTooltip => 'Check all for updates';

  @override
  String get ytEnginesRefreshTooltip => 'Refresh status';

  @override
  String get ytEnginesPrioritySection => 'PRIORITY & ENGINES';

  @override
  String get ytEnginesPrioritySectionMobile => 'Priority & Engines';

  @override
  String get ytEnginesPriorityDescription =>
      'Drag engines to change fallback order. wisp tries enabled engines from top to bottom until a valid audio stream is returned.';

  @override
  String get ytEnginesAtLeastOneWarning =>
      'At least one YouTube engine must remain enabled.';

  @override
  String get ytEnginesSharedRuntimes => 'SHARED RUNTIMES';

  @override
  String get ytEnginesSharedRuntimesMobile => 'Shared Runtimes';

  @override
  String ytEnginesSingleUpdateAvailable(String name) {
    return '$name update available';
  }

  @override
  String get ytEnginesView => 'View';

  @override
  String get ytEnginesReset => 'Reset';

  @override
  String get ytEnginesMobileHint =>
      'Drag to reorder • Tap an engine for details & actions';

  @override
  String get ytEnginesUnavailableSection => 'Unavailable on this platform';

  @override
  String ytEnginesUnavailableSectionCount(int count) {
    return 'Unavailable on this platform ($count)';
  }

  @override
  String get ytEnginesNotSupported => 'Not supported on this platform.';

  @override
  String ytEnginesUpdateColon(String version) {
    return 'Update: $version';
  }

  @override
  String ytEnginesLatestColon(String version) {
    return 'Latest: $version';
  }

  @override
  String ytEnginesUpToDateBullet(String version) {
    return '$version • Up to date';
  }

  @override
  String ytEnginesInstalledWithLatest(String installed, String latest) {
    return '$installed (latest: $latest)';
  }

  @override
  String ytEnginesTestPrefix(String result) {
    return 'Test: $result';
  }

  @override
  String ytEnginesSourcePrefix(String source) {
    return 'Source: $source';
  }

  @override
  String get ytEnginesPrimaryBadge => '#1 Primary';

  @override
  String ytEnginesUpdateTo(String version) {
    return 'Update to $version';
  }

  @override
  String get ytEnginesTesting => 'Testing...';

  @override
  String get ytEnginesTestEngine => 'Test Engine';

  @override
  String get ytEnginesTest => 'Test';

  @override
  String get ytEnginesChecking => 'Checking...';

  @override
  String get ytEnginesCheckForUpdate => 'Check for Update';

  @override
  String get ytEnginesCheckUpdate => 'Check Update';

  @override
  String get ytEnginesReinstall => 'Reinstall';

  @override
  String get ytEnginesManualInstall => 'Manual Install...';

  @override
  String get ytEnginesRestarting => 'Restarting...';

  @override
  String get ytEnginesRestartDaemon => 'Restart Daemon';

  @override
  String get ytEnginesRestart => 'Restart';

  @override
  String get ytEnginesCopyPath => 'Copy Path';

  @override
  String ytEnginesCopyPathTooltip(String path) {
    return 'Copy path ($path)';
  }

  @override
  String ytEnginesHeaderUpdatesSubtitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count engine updates are available to install.',
      one: '1 engine update is available to install.',
    );
    return '$_temp0';
  }

  @override
  String get ytEnginesHeaderIdleSubtitle =>
      'Inspect versions, update engines individually, repair runtimes, or install local binaries/JARs.';

  @override
  String get ytEnginesResetDefaultOrder => 'Reset Default Order';

  @override
  String get ytEnginesCheckAllUpdates => 'Check All for Updates';

  @override
  String get ytEnginesWorking => 'Working...';

  @override
  String get ytEnginesMissing => 'Missing';

  @override
  String get ytEnginesRepair => 'Repair';

  @override
  String get ytEnginesSourceManual => 'Manual';

  @override
  String get ytEnginesSourceBundled => 'Bundled';

  @override
  String get ytEnginesSourceManaged => 'Managed';

  @override
  String get ytEnginesStatusUpdateAvailable => 'Update Available';

  @override
  String get ytEnginesStatusRunning => 'Running';

  @override
  String get ytEnginesStatusReady => 'Ready';

  @override
  String get ytEnginesStatusRuntimeMissing => 'Runtime Missing';

  @override
  String get ytEnginesStatusError => 'Error';

  @override
  String get ytEnginesStatusUnavailable => 'Unavailable';

  @override
  String get downloadsTitle => 'Downloads';

  @override
  String get downloadsEmpty => 'No downloads yet';

  @override
  String get downloadsDownloadingHeader => 'DOWNLOADING';

  @override
  String get downloadsDownloadedHeader => 'DOWNLOADED';

  @override
  String get downloadsStatusDownloading => 'Downloading';

  @override
  String get downloadsStatusQueued => 'Queued';

  @override
  String get downloadsCancelTooltip => 'Cancel download';

  @override
  String get downloadsRemoveTooltip => 'Remove download';

  @override
  String get cacheDialogTitle => 'Clear cache';

  @override
  String get cacheDialogSubtitle => 'Choose what to remove';

  @override
  String get cacheDialogClearAll => 'Clear all';

  @override
  String get cacheDialogSelectAll => 'Select all';

  @override
  String cacheDialogDeleteCount(int count) {
    return 'Delete ($count)';
  }

  @override
  String get cacheCatAutoAudioTitle => 'Streaming Audio Cache';

  @override
  String cacheCatAutoAudioSub(int size) {
    return 'Cached while streaming · $size MB';
  }

  @override
  String get cacheCatUserAudioTitle => 'Offline Downloads';

  @override
  String cacheCatUserAudioSub(int size) {
    return 'Saved offline tracks · $size MB';
  }

  @override
  String get cacheCatArtworkTitle => 'Artwork & Cover Images';

  @override
  String get cacheCatArtworkSub => 'Album art and thumbnails';

  @override
  String get cacheCatLyricsTitle => 'Lyrics & Sync Offsets';

  @override
  String get cacheCatLyricsSub => 'Saved synced and plain lyrics';

  @override
  String get cacheCatMetadataTitle => 'Metadata & Catalog Data';

  @override
  String get cacheCatMetadataSub => 'Cached playlists and track info';

  @override
  String get cacheCatYtLinkTitle => 'YouTube Audio Match Cache';

  @override
  String get cacheCatYtLinkSub => 'Saved track-to-video matches';

  @override
  String get cacheDeletePartialFailure =>
      'Some selected caches could not be deleted.';

  @override
  String get cacheDeleteSuccess => 'Selected caches cleared.';

  @override
  String get trustedDevicesTitle => 'Trusted Devices';

  @override
  String get trustedDevicesEmpty => 'No trusted devices yet.';

  @override
  String trustedDevicesTrustedAt(String dateTime) {
    return 'Trusted: $dateTime';
  }

  @override
  String trustedDevicesLastConnection(String dateTime) {
    return 'Last connection: $dateTime';
  }

  @override
  String get trustedDevicesForgetTitle => 'Forget device?';

  @override
  String trustedDevicesForgetBody(String name) {
    return 'Remove $name from trusted devices?';
  }

  @override
  String get trustedDevicesForget => 'Forget';

  @override
  String settingsAuthSuccess(String name) {
    return 'Successfully authenticated with $name!';
  }

  @override
  String get settingsLoggedOut => 'Logged out successfully';

  @override
  String get settingsYtLoginTitle => 'YouTube Music Login';

  @override
  String get settingsYtLoginChoose =>
      'Choose how you want to sign in to YouTube Music:';

  @override
  String get settingsYtSignInWebview => 'Sign in with Webview';

  @override
  String get settingsYtImportCookiesBtn => 'Import Cookies / Session';

  @override
  String get settingsYtConnected => 'Successfully connected to YouTube Music!';

  @override
  String settingsYtLoginFailed(String error) {
    return 'YouTube login failed: $error';
  }

  @override
  String get settingsYtImportCookiesTitle => 'Import YouTube Cookies';

  @override
  String get settingsYtImportCookiesPrompt =>
      'Paste your YouTube cookies (e.g. \"SAPISID=...; SID=...\" or multi-line \"SAPISID: ...\"):';

  @override
  String get settingsYtNoValidCookies => 'No valid cookies found in text';

  @override
  String get settingsYtInvalidCookies =>
      'Could not authenticate with provided cookies';

  @override
  String get settingsYtDisconnected => 'Disconnected from YouTube Music';

  @override
  String get settingsDeletePermanentBody =>
      'This will permanently delete the playlist and its thumbnail. This cannot be undone.';

  @override
  String get settingsUnhidePlaylistTitle => 'Unhide Cartridge Playlist';

  @override
  String get settingsUnhidePlaylistLabel => 'Cartridge playlist ID';

  @override
  String get settingsUnhidePlaylistHint =>
      'e.g. spotify:playlist:... or playlist ID';

  @override
  String get settingsNoIdEntered => 'No ID entered';

  @override
  String get settingsCartridgeIdUnhidden =>
      'Cartridge ID unhidden - open cartridge playlist to restore';

  @override
  String get settingsPausedWidgetsTitle => 'Paused Background Widgets';

  @override
  String get settingsPausedWidgetsBody =>
      'Selected widgets are paused or throttled when the app is not in focus.\nThis saves CPU performance while you\'re doing other things, like gaming or streaming.\nIf you want some widgets to stay fully active (for example on a multi-monitor setup), uncheck them below.';

  @override
  String settingsOpenCacheFolderError(String error) {
    return 'Could not open cache folder: $error';
  }

  @override
  String get settingsDiscordConnected => 'Connected to Discord!';

  @override
  String settingsDiscordConnectFailed(String error) {
    return 'Discord connection failed: $error';
  }

  @override
  String get settingsDiscordDisconnected => 'Disconnected from Discord';

  @override
  String settingsDiscordDisconnectFailed(String error) {
    return 'Failed to disconnect Discord: $error';
  }

  @override
  String get settingsDiscordStatusPaused => 'Paused';

  @override
  String get settingsDiscordStatusConnected => 'Connected';

  @override
  String get settingsDiscordStatusConnecting => 'Connecting';

  @override
  String get settingsDiscordStatusOffline => 'Offline';

  @override
  String get settingsDiscordStatusIdle => 'Idle';

  @override
  String get settingsDiscordShareSubtitle =>
      'Share what you are listening to on Discord';

  @override
  String get settingsDiscordShareMobileSubtitle =>
      'Share listening activity on Discord';

  @override
  String get settingsDiscordExpiredBanner =>
      'Account disconnected. Reconnect to resume sharing your listening activity.';

  @override
  String get settingsDiscordExpiredShort =>
      'Session expired · Reconnect to resume';

  @override
  String get settingsDiscordAuthorizing => 'Authorizing...';

  @override
  String get settingsDiscordActivityTitle => 'Share listening activity';

  @override
  String get settingsDiscordActivitySubtitle =>
      'Display your current track and progress on your Discord profile';

  @override
  String get settingsDiscordActivityMobileSubtitle =>
      'Show current track on your profile';

  @override
  String get settingsDiscordReconnectMobile => 'Reconnect Discord';

  @override
  String get settingsDiscordDisconnectMobile => 'Disconnect Discord';

  @override
  String get settingsLanHandOffShort => 'Hand off playback on local network';

  @override
  String get settingsTrustedAutoAllowed => 'Auto-allowed handoff devices';

  @override
  String settingsDeviceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count devices',
      one: '1 device',
    );
    return '$_temp0';
  }

  @override
  String get settingsScrobblingShortSub =>
      'Sync listening history and now-playing activity';

  @override
  String get settingsQualityFallbackNote =>
      'Falls back to highest available if unsupported.';

  @override
  String get settingsDjAutoSelectNote =>
      'Auto-selects the highest-priority available DJ cartridge.';

  @override
  String get settingsKeepPositionShort => 'Resume where you left off';

  @override
  String get settingsGaplessShort => 'Remove silence between tracks';

  @override
  String get settingsCrossfadeShort => 'Fade between tracks';

  @override
  String get settingsLoudnessTitle => 'Loudness normalization';

  @override
  String get settingsLoudnessShort => 'Keep perceived volume consistent';

  @override
  String get settingsEqualizerShort => '5-band graphic equalizer curve';

  @override
  String get settingsAutoSkipDjShort =>
      'Skip spoken intros while keeping chat transcripts';

  @override
  String get settingsBackgroundPlaybackTitle => 'Background playback';

  @override
  String get settingsBatteryUnrestricted => 'Unrestricted battery enabled';

  @override
  String get settingsBatteryAllow => 'Allow unrestricted battery usage';

  @override
  String get settingsAllow => 'Allow';

  @override
  String settingsStorageUsedOf(int used, int max) {
    return '$used MB of $max MB used';
  }

  @override
  String settingsTracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
    );
    return '$_temp0';
  }

  @override
  String settingsLegendDownloaded(int size) {
    return 'Downloaded ($size MB)';
  }

  @override
  String settingsLegendCached(int size) {
    return 'Cached ($size MB)';
  }

  @override
  String settingsLegendFree(int size) {
    return 'Free ($size MB)';
  }

  @override
  String get settingsStorageFullBanner =>
      'Cache limit reached. Auto-caching is paused to protect downloads.';

  @override
  String get settingsStorageWarningBanner =>
      'Storage is nearly full. Oldest cached tracks will be pruned.';

  @override
  String settingsDownloadedTracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count downloaded tracks',
      one: '1 downloaded track',
    );
    return '$_temp0';
  }

  @override
  String get settingsClearCacheShort => 'Free up cached audio';

  @override
  String get settingsAutoCacheShort => 'Save tracks as you listen';

  @override
  String get settingsNetworkOnlyShort => 'Stream only, disable caching';

  @override
  String get settingsPreCacheNextTitle => 'Pre-cache next tracks';

  @override
  String get settingsTrashSection => 'Trash';

  @override
  String get settingsNoTrashedPlaylists => 'No trashed playlists';

  @override
  String get settingsPlaylistRestored => 'Playlist restored';

  @override
  String get settingsDebugShort => 'Show debug tools and menus';

  @override
  String get settingsAutoRegisterShort =>
      'Register cartridges from local repo automatically';

  @override
  String get settingsBypassMinVersionShort =>
      'Allow cartridges requiring a newer wisp version';

  @override
  String get settingsDebugGroup => 'Debug';

  @override
  String homeGreetingMorning(String name) {
    return 'Good morning, $name';
  }

  @override
  String homeGreetingAfternoon(String name) {
    return 'Good afternoon, $name';
  }

  @override
  String homeGreetingEvening(String name) {
    return 'Good evening, $name';
  }

  @override
  String homeGreetingNight(String name) {
    return 'Good night, $name';
  }

  @override
  String homeGreetingHeya(String name) {
    return 'Heya, $name!';
  }

  @override
  String get homeGreetingGreatToSeeYou => 'Great to see you again!';

  @override
  String get homeGreetingWelcomeBack => 'Welcome back!';

  @override
  String get homeGreetingMissedYou => 'Missed you!';

  @override
  String get homeGreetingUserFallback => 'user';

  @override
  String get homeTitle => 'Home';

  @override
  String get homeRecentlyPlayed => 'Recently Played';

  @override
  String get homeRecents => 'Recents';

  @override
  String get homePickUpWhereLeftOff => 'Pick up where you left off';

  @override
  String get homeNoMetadataCartridge => 'No metadata cartridge is enabled.';

  @override
  String get homeUnsupportedTitle => 'Home feed not supported';

  @override
  String homeUnsupportedBody(String name) {
    return '$name does not support a personalized home feed. You can still search for and play tracks, or switch your primary metadata cartridge in Settings.';
  }

  @override
  String get homeActiveCartridgeFallback => 'The active cartridge';

  @override
  String get homeMusicServiceFallback => 'music service';

  @override
  String get homeGoToSearch => 'Go to Search';

  @override
  String get homeOpenSettings => 'Open Settings';

  @override
  String homeNotConnectedTitle(String name) {
    return 'Not connected to $name';
  }

  @override
  String homeNotConnectedBody(String name) {
    return 'Sign in to $name in Settings to view your personalized home feed.';
  }

  @override
  String homeFailedToLoad(String error) {
    return 'Failed to load data: $error';
  }

  @override
  String get libraryTitle => 'Library';

  @override
  String get libraryYourLibrary => 'Your Library';

  @override
  String get libraryAll => 'All';

  @override
  String get libraryPlaylists => 'Playlists';

  @override
  String get libraryAlbums => 'Albums';

  @override
  String get libraryArtists => 'Artists';

  @override
  String get libraryPodcasts => 'Podcasts';

  @override
  String get libraryHabitsTooltip => 'Listening Habits';

  @override
  String get libraryRefreshTooltip => 'Refresh library';

  @override
  String get librarySortTooltip => 'Sort';

  @override
  String get librarySortRecent => 'Recent';

  @override
  String get librarySortRecentlyAdded => 'Recently added';

  @override
  String get librarySortAlphabetical => 'Alphabetical';

  @override
  String get libraryCreateTooltip => 'Create';

  @override
  String get libraryEmptyAll => 'Your library is empty';

  @override
  String get libraryEmptyPlaylists => 'No playlists in your library';

  @override
  String get libraryEmptyAlbums => 'No saved albums in your library';

  @override
  String get libraryEmptyArtists => 'No followed artists in your library';

  @override
  String get libraryEmptyPodcasts => 'No saved podcasts in your library';

  @override
  String get libraryFailedToLoad => 'Failed to load';

  @override
  String get searchInputHint => 'What do you want to listen to?';

  @override
  String get searchDisabledError =>
      'All metadata cartridges are disabled in Preferences.';

  @override
  String get searchNoResults => 'No results found';

  @override
  String get searchBestMatch => 'Best Match';

  @override
  String searchNoTabResults(String tab) {
    return 'No $tab found';
  }

  @override
  String get searchNoBestMatch => 'No best match';

  @override
  String get searchNoTopResult => 'No top result';

  @override
  String get searchNoSongsFound => 'No songs found';

  @override
  String get searchTabTracks => 'Tracks';

  @override
  String get searchTabEpisodes => 'Episodes';

  @override
  String get searchPodcastsAndShows => 'Podcasts & Shows';

  @override
  String get searchSongs => 'Songs';

  @override
  String get searchShowLess => 'Show less';

  @override
  String get searchSeeAll => 'See all';

  @override
  String get searchRecentSearches => 'Recent searches';

  @override
  String get searchPrompt => 'Search for songs, artists, albums, or playlists';

  @override
  String get searchSomethingWentWrong => 'Something went wrong';

  @override
  String showFailedToUpdateSaved(String error) {
    return 'Failed to update saved state: $error';
  }

  @override
  String get showLinkCopied => 'Show link copied to clipboard';

  @override
  String get showFailedToLoad => 'Failed to load show';

  @override
  String get showKindAudiobook => 'Audiobook';

  @override
  String get showKindPodcast => 'Podcast';

  @override
  String get showFollowing => 'Following';

  @override
  String get showFollow => 'Follow';

  @override
  String get showTrailer => 'Trailer';

  @override
  String get showShareTooltip => 'Share show';

  @override
  String get showShowMore => 'Show more';

  @override
  String showChaptersCount(int count) {
    return 'Chapters ($count)';
  }

  @override
  String showAllEpisodesCount(int count) {
    return 'All Episodes ($count)';
  }

  @override
  String get showSortNewest => 'Newest';

  @override
  String get showSortOldest => 'Oldest';

  @override
  String get showLoadMoreEpisodes => 'Load more episodes';

  @override
  String get episodeLinkCopied => 'Episode link copied to clipboard';

  @override
  String get episodeFailedToLoad => 'Failed to load episode';

  @override
  String get episodePause => 'Pause';

  @override
  String get episodeResume => 'Resume';

  @override
  String get episodePlay => 'Play';

  @override
  String get episodeMarkPlayed => 'Mark played';

  @override
  String get episodeRemoveFromLibrary => 'Remove from library';

  @override
  String get episodeSave => 'Save episode';

  @override
  String get episodeShareTooltip => 'Share episode';

  @override
  String episodeTimeLeft(String duration) {
    return '$duration left';
  }

  @override
  String get episodeDescriptionHeading => 'Episode Description';

  @override
  String get episodeTranscriptHeading => 'Transcript';

  @override
  String get episodeCreatorProvided => 'Creator provided';

  @override
  String get alternativesCurrentTrack => 'Current Track';

  @override
  String get alternativesNoCartridge => 'No audio cartridge selected';

  @override
  String alternativesCartridgeNotFound(String id) {
    return 'Cartridge \"$id\" not found';
  }

  @override
  String alternativesCustomIdTitle(String id) {
    return 'Custom $id Media ID';
  }

  @override
  String alternativesCustomIdPrompt(String id) {
    return 'Enter a custom media/track ID for cartridge \"$id\". Leave empty to clear mapping.';
  }

  @override
  String get alternativesPageTitle => 'Search Audio Alternatives';

  @override
  String get alternativesManualOverride => 'Manual Override';

  @override
  String get alternativesMapped => 'Mapped';

  @override
  String get alternativesUseManualId => 'Use manual ID';

  @override
  String alternativesUseManualIdSub(String id) {
    return 'Enter a custom $id media ID manually';
  }

  @override
  String alternativesArtworkLabel(String title) {
    return 'Artwork for $title';
  }

  @override
  String get habitsClearTitle => 'Clear listening history?';

  @override
  String get habitsClearBody =>
      'This will permanently remove all recorded listening habits and reset your streaks and DJ profile progress.';

  @override
  String get habitsClearAction => 'Clear history';

  @override
  String get habitsCleared => 'Listening history cleared';

  @override
  String get habitsSubtitle => 'Your plays, streaks, and taste profile';

  @override
  String get habitsClearShort => 'Clear';

  @override
  String habitsEmptyRangeTitle(String range) {
    return 'No plays recorded for $range';
  }

  @override
  String get habitsEmptyAllTitle => 'Start listening to build your habits';

  @override
  String get habitsEmptyRangeBody =>
      'Try switching to All time to view older listening history.';

  @override
  String get habitsEmptyAllBody =>
      'Finish songs to unlock play stats, streaks, charts, and personalized DJ recommendations.';

  @override
  String get habitsShowAllTime => 'Show all time';

  @override
  String get habitsTotalPlays => 'Total Plays';

  @override
  String habitsImportedExcluded(int count) {
    return '$count imported excluded';
  }

  @override
  String get habitsListeningTime => 'Listening Time';

  @override
  String get habitsUniqueTracks => 'Unique Tracks';

  @override
  String habitsArtistsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artists',
      one: '1 artist',
    );
    return '$_temp0';
  }

  @override
  String get habitsDayStreak => 'Day Streak';

  @override
  String habitsBestStreak(int days) {
    return 'Best ${days}d';
  }

  @override
  String get habitsDjReadiness => 'DJ Readiness';

  @override
  String get habitsKeepListening => 'Keep listening';

  @override
  String get habitsByWeekdayTitle => 'By Day of Week';

  @override
  String get habitsByWeekdaySub => 'Completed plays across weekdays';

  @override
  String get habitsByHourTitle => 'By Time of Day';

  @override
  String get habitsByHourSub => 'Local hour distribution';

  @override
  String get habitsWeekdayMon => 'Mon';

  @override
  String get habitsWeekdayTue => 'Tue';

  @override
  String get habitsWeekdayWed => 'Wed';

  @override
  String get habitsWeekdayThu => 'Thu';

  @override
  String get habitsWeekdayFri => 'Fri';

  @override
  String get habitsWeekdaySat => 'Sat';

  @override
  String get habitsWeekdaySun => 'Sun';

  @override
  String get habitsTopArtists => 'Top Artists';

  @override
  String get habitsNoArtistsYet => 'No artists yet';

  @override
  String get habitsTopTracks => 'Top Tracks';

  @override
  String get habitsNoTracksYet => 'No tracks yet';

  @override
  String get habitsTopAlbums => 'Top Albums';

  @override
  String get habitsNoAlbumsYet => 'No albums yet';

  @override
  String get habitsTopGenres => 'Top Genres';

  @override
  String get habitsNoGenresYet => 'No genre metadata yet';

  @override
  String get habitsRecentHistory => 'Recent History';

  @override
  String get habitsNoRecentPlays => 'No completed plays in this range';

  @override
  String get artistPopular => 'Popular';

  @override
  String artistFeaturing(String name) {
    return 'Featuring $name';
  }

  @override
  String get artistAppearsOn => 'Appears on';

  @override
  String artistPhotoLabel(String name) {
    return 'Photo of $name';
  }

  @override
  String get artistPrevImage => 'Previous image';

  @override
  String get artistNextImage => 'Next image';

  @override
  String get artistUnavailableInDj => 'Unavailable in DJ mode';

  @override
  String get artistUnfollow => 'Unfollow';

  @override
  String get artistDownloadMetadata => 'Download Metadata';

  @override
  String get artistShare => 'Share';

  @override
  String get artistInspectElement => 'Inspect Element';

  @override
  String get artistInspectTitle => 'Inspect Artist';

  @override
  String get listFilterInList => 'Filter in list';

  @override
  String get listClearFilter => 'Clear filter';

  @override
  String get listSearchInList => 'Search in list...';

  @override
  String get listSortBy => 'Sort by';

  @override
  String get listShuffle => 'Shuffle';

  @override
  String get listRepeat => 'Repeat';

  @override
  String get listRefresh => 'Refresh';

  @override
  String get listAdded => 'Added';

  @override
  String get listAdd => 'Add';

  @override
  String get listDownload => 'Download';

  @override
  String get listDownloadAudio => 'Download Audio';

  @override
  String get listNoFolder => 'No Folder';

  @override
  String get listAddToQueue => 'Add to Queue';

  @override
  String get listAddToTastes => 'Add to Tastes';

  @override
  String get listEditDetails => 'Edit Details';

  @override
  String get listMoveToFolder => 'Move to Folder';

  @override
  String get listRemoveFromLibrary => 'Remove from Library';

  @override
  String get listAddToLibrary => 'Add to Library';

  @override
  String get listInspectPlaylist => 'Inspect Playlist';

  @override
  String get listInspectAlbum => 'Inspect Album';

  @override
  String get listRemoveFromPlaylist => 'Remove from this playlist';

  @override
  String get listSortTitle => 'Title';

  @override
  String get listSortArtist => 'Artist';

  @override
  String get listSortAlbum => 'Album';

  @override
  String get listSortDateAdded => 'Date added';

  @override
  String get listSortDuration => 'Duration';

  @override
  String get userAvatarLabel => 'User avatar';

  @override
  String get userPublicPlaylists => 'Public Playlists';

  @override
  String get userRecentArtists => 'Recently Played Artists';

  @override
  String get userFollowers => 'Followers';

  @override
  String get userFollowing => 'Following';

  @override
  String get playerSkipSpeech => 'Skip speech';

  @override
  String get playerSwitchVibe => 'Switch vibe';

  @override
  String get playerDjLabel => 'DJ';

  @override
  String get playerMute => 'Mute';

  @override
  String get playerUnmute => 'Unmute';

  @override
  String get playerHandoff => 'Handoff';

  @override
  String get playerVolume => 'Volume';

  @override
  String get playerSidebar => 'Sidebar';

  @override
  String get playerQueue => 'Queue';

  @override
  String get playerFullScreen => 'Full Screen';

  @override
  String get playerExitFullscreen => 'Exit fullscreen';

  @override
  String get playerCollapse => 'Collapse';

  @override
  String get playerMoreOptions => 'More options';

  @override
  String get playerPrevious => 'Previous';

  @override
  String get playerNext => 'Next';

  @override
  String get playerUpNext => 'Up next';

  @override
  String get playerRestart => 'Restart';

  @override
  String get playerDisc => 'Disc';

  @override
  String get playerLyrics => 'Lyrics';

  @override
  String get playerUnavailableDuringDjSpeech => 'Unavailable during DJ speech';

  @override
  String get playerLyricsPreview => 'Lyrics Preview';

  @override
  String get playerNextInQueue => 'Next in queue';

  @override
  String get playerAboutArtist => 'About the artist';

  @override
  String playerSpeedTooltip(String speed) {
    return 'Playback speed ($speed)';
  }

  @override
  String get playerDismissSpeed => 'Dismiss playback speed';

  @override
  String get playerQualityCodec => 'Container / Codec';

  @override
  String get playerQualityBitDepth => 'Bit Depth';

  @override
  String get playerQualitySampleRate => 'Sample Rate';

  @override
  String get playerQualityNominalBitrate => 'Nominal Bitrate';

  @override
  String get playerQualityRenderedBitrate => 'Rendered Bitrate';

  @override
  String get playerQualityOutputRate => 'Output Rate';

  @override
  String get lyricsSelectTtmlTitle => 'Select TTML Lyrics File';

  @override
  String get lyricsResetDelay => 'Reset Delay';

  @override
  String get lyricsRevertOnline => 'Revert to online lyrics';

  @override
  String get lyricsActionsTooltip => 'Lyrics actions';

  @override
  String get lyricsSyncWord => 'Word/Syllable synced';

  @override
  String get lyricsSyncLine => 'Line synced';

  @override
  String get lyricsSyncUnsynced => 'Unsynced';

  @override
  String get lyricsShareAsImage => 'Share lyrics as image';

  @override
  String get lyricsNoneToShare => 'No lyrics available to share';

  @override
  String lyricsExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get lyricsSaveImageTitle => 'Save Lyrics Image';

  @override
  String get queueClearQueue => 'Clear queue';

  @override
  String get queueNextUpFrom => 'Next up from:';

  @override
  String get queueNextUp => 'Next up';

  @override
  String get connectSecurityWarning => 'Security warning';

  @override
  String get connectRequestFailed => 'Request Failed';

  @override
  String get connectSwitchSystemOutput => 'Switch System Output';

  @override
  String get connectRefreshDevices => 'Refresh devices';

  @override
  String get connectUnlink => 'Unlink';

  @override
  String get connectFullHandoff => 'Full handoff';

  @override
  String get connectControlsOnly => 'Controls only';

  @override
  String get djSelectProviderTooltip => 'Select DJ provider';

  @override
  String djAutoProviderLabel(String name) {
    return 'Auto ($name)';
  }

  @override
  String get djAutoSkipVoice => 'Auto-skip voice';

  @override
  String get djInfoDialogTitle => 'DJ Feature Info';

  @override
  String get authDefaultApiKeyLabel => 'API Key';

  @override
  String get authGetApiKeyLink => 'Get API Key';

  @override
  String get authDefaultLoginTitle => 'Login';

  @override
  String get authDeviceCodeInstructions =>
      'Open the verification link in your browser and confirm the code below to link your account.';

  @override
  String get authCopied => 'Copied';

  @override
  String get authCopy => 'Copy';

  @override
  String authWaitingApproval(String countdown) {
    return 'Waiting for approval... ($countdown)';
  }

  @override
  String get authOpenBrowser => 'Open Browser';

  @override
  String get authCodeExpired =>
      'The authorization code expired. Close and try again.';

  @override
  String get authAccessDenied => 'Authorization was denied in the browser.';

  @override
  String get authMissingAccessToken =>
      'Authorization response was missing an access token.';

  @override
  String get authFailed => 'Authorization failed.';

  @override
  String authFailedHttp(int statusCode) {
    return 'Authorization failed (HTTP $statusCode).';
  }

  @override
  String discordFromAlbum(String album) {
    return 'From $album';
  }

  @override
  String get discordPlaying => 'Playing';

  @override
  String get discordPaused => 'Paused';

  @override
  String get discordListenOnWispButton => 'Listen on wisp';

  @override
  String discordListenOnSourceButton(String source) {
    return 'Listen on $source';
  }

  @override
  String get discordViewShowButton => 'View Show';

  @override
  String get discordViewAlbumButton => 'View Album';

  @override
  String get discordViewPlaylistButton => 'View Playlist';

  @override
  String get discordSourceFallback => 'Source';

  @override
  String get mediaShuffleLabel => 'Shuffle';

  @override
  String get mediaRepeatLabel => 'Repeat';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsAccountsYtConnectedFallback =>
      'Connected to YouTube Music';

  @override
  String get settingsAccountsYtSyncSubtitle =>
      'Sync your YouTube Music library and liked tracks';

  @override
  String get settingsAccountsCartridgeSynced => 'Library and lyrics synced';

  @override
  String get settingsAccountsCartridgeSignInSub =>
      'Sign in to sync your library and lyrics';

  @override
  String get settingsMobileAccountsSubIos => 'Cartridges, library writes';

  @override
  String get settingsMobileAccountsSub =>
      'YouTube Music, cartridges, library writes';

  @override
  String get settingsMobileAppearanceSub => 'Style, theme, animated canvas';

  @override
  String get settingsMobilePlaybackSub => 'Audio quality, gapless, crossfade';

  @override
  String get settingsMobileConnectionsSub => 'LAN handoff, Discord';

  @override
  String get settingsMobileStorageSub => 'Cache, downloads, trash';

  @override
  String get settingsMobileDeveloperSub => 'Debug mode, cartridge tools';

  @override
  String get settingsMobileAboutSub => 'Version, updates, credits';

  @override
  String get settingsMobileMarketplaceSub => 'Browse and update cartridges';

  @override
  String settingsUpdateCountBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count updates',
      one: '1 update',
    );
    return '$_temp0';
  }

  @override
  String get settingsStreamingQualityDesktopSub =>
      'Preferred stream quality (falls back if unsupported)';

  @override
  String get settingsAutoRegisterDesktopSub =>
      'Automatically register cartridges found in the local repository';

  @override
  String get settingsBypassMinVersionDesktopSub =>
      'Allow installing cartridges that require a newer wisp version';

  @override
  String get settingsAutoSkipDjDesktopSub =>
      'Skip spoken DJ commentary while keeping transcripts in DJ chat';

  @override
  String get settingsAllowWritingShort => 'Modify playlists and library';

  @override
  String settingsLoginFailed(String error) {
    return 'Login failed: $error';
  }

  @override
  String settingsLogoutFailed(String error) {
    return 'Logout failed: $error';
  }

  @override
  String settingsVersionLabel(String version) {
    return 'Version $version';
  }

  @override
  String settingsVersionWithStatus(String version, String status) {
    return 'Version $version · $status';
  }

  @override
  String get settingsDebugModeEnabled => 'Debug mode enabled';

  @override
  String get ytEngineSwiftSubtitle =>
      'Native Swift package bundled on Apple platforms';

  @override
  String get ytEngineDartSubtitle =>
      'Built-in Dart fallback engine (all platforms)';

  @override
  String commonSongCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String get commonYou => 'You';

  @override
  String get commonSingle => 'Single';

  @override
  String get commonCompilation => 'Compilation';

  @override
  String get listSortIndex => 'Index';

  @override
  String get listSortSource => 'Source';

  @override
  String get listRecommended => 'Recommended';

  @override
  String get listRecommendedTracks => 'Recommended Tracks';

  @override
  String get listRecommendedSubtitle => 'Based on what\'s in this playlist';

  @override
  String get listDownloadAllTitle => 'Download All';

  @override
  String get listAllTracksCached => 'All tracks are already cached';

  @override
  String get listAddedToPlaylist => 'Added to playlist';

  @override
  String listFailedAddTrack(String error) {
    return 'Failed to add track: $error';
  }

  @override
  String listFailedRemoveTrack(String error) {
    return 'Failed to remove track: $error';
  }

  @override
  String listFailedDownloadMetadata(String error) {
    return 'Failed to download metadata: $error';
  }

  @override
  String listFailedLoadLikedSongs(String error) {
    return 'Failed to load liked songs: $error';
  }

  @override
  String listFailedLoadPlaylist(String error) {
    return 'Failed to load playlist: $error';
  }

  @override
  String listFailedLoadAlbum(String error) {
    return 'Failed to load album: $error';
  }

  @override
  String get listEditNotAvailable => 'Edit not available for this item';

  @override
  String get artistTopSongs => 'Top Songs';

  @override
  String get artistDiscography => 'Discography';

  @override
  String get artistSinglesEps => 'Singles & EPs';

  @override
  String get artistCompilations => 'Compilations';

  @override
  String get artistSortNewest => 'Newest';

  @override
  String get artistSortOldest => 'Oldest';

  @override
  String get artistNoDescriptionYet =>
      'No description available for this artist yet.';

  @override
  String get artistInformation => 'Information';

  @override
  String artistFailedLoad(String error) {
    return 'Failed to load artist: $error';
  }

  @override
  String artistFailedUpdateFollow(String error) {
    return 'Failed to update follow: $error';
  }

  @override
  String get userFollowerSingular => 'Follower';

  @override
  String menuInspectKeyCopied(String key) {
    return '\"$key\" copied to clipboard';
  }

  @override
  String get playerNoTrackPlaying => 'No track playing';

  @override
  String get playerNoArtist => 'No Artist';

  @override
  String get playerTabPlayer => 'Player';

  @override
  String get playerOfflineNotCached => 'Offline: track not cached';

  @override
  String get playerPlayingFrom => 'Playing from';

  @override
  String get playerContinuePlayingFrom => 'Continue playing from';

  @override
  String get playerArtistProfile => 'Artist Profile';

  @override
  String get playerNoArtistDescription =>
      'No description available for this artist.';

  @override
  String get playerNoArtistInfo => 'No artist info available.';

  @override
  String get playerOpenLyrics => 'Open lyrics';

  @override
  String get playerNotAvailableForTrack => 'Not available for this track';

  @override
  String get playerPlaybackSpeed => 'Playback Speed';

  @override
  String get playerAudioFidelity => 'AUDIO FIDELITY';

  @override
  String get playerPlaybackEngineOutput => 'Playback Engine Output';

  @override
  String get playerEngineTelemetrySyncing => 'Engine telemetry syncing...';

  @override
  String get playerAudioSource => 'Audio Source';

  @override
  String get playerQualityHiResLossless => 'Hi-Res Lossless';

  @override
  String get playerQualityLossless => 'Lossless';

  @override
  String get playerQualityHigh => 'High Quality';

  @override
  String get playerQualityStandard => 'Standard';

  @override
  String get playerConnectedDevice => 'Connected Device';

  @override
  String get playerLinkedDevice => 'Linked device';

  @override
  String get playerHostDevice => 'Host device';

  @override
  String get playerIncomingPairing => 'Incoming pairing request';

  @override
  String get playerWaitingForDevice => 'Waiting for device...';

  @override
  String get playerDeviceLabel => 'Device';

  @override
  String get lyricsNoneFound => 'No lyrics found';

  @override
  String get lyricsUnavailableDj =>
      'Lyrics are unavailable during DJ commentary';

  @override
  String get lyricsTranscriptInEpisode =>
      'Transcripts are available in the episode view.';

  @override
  String get lyricsOpenEpisodeTranscript =>
      'Open the episode view to read its transcript.';

  @override
  String get lyricsSyncLabel => 'Sync';

  @override
  String get lyricsDelayPrefix => 'Delay:';

  @override
  String get lyricsReplaceTtml => 'Replace TTML lyrics';

  @override
  String get lyricsImportTtml => 'Import TTML lyrics';

  @override
  String get lyricsWordSyncedShort => 'Word-synced';

  @override
  String get lyricsLineSyncedShort => 'Line-synced';

  @override
  String get lyricsFileEmpty => 'Selected file is empty or could not be read.';

  @override
  String get lyricsInvalidFile => 'Please select a valid .ttml or .xml file.';

  @override
  String lyricsImportFailed(String error) {
    return 'Failed to import TTML: $error';
  }

  @override
  String lyricsRevertedOnline(String title) {
    return 'Reverted to online lyrics for \"$title\"';
  }

  @override
  String lyricsRevertFailed(String error) {
    return 'Failed to revert lyrics: $error';
  }

  @override
  String get lyricsShareTitle => 'Share Lyrics';

  @override
  String get lyricsShareLinesTab => 'Lines';

  @override
  String get lyricsShareCardTab => 'Card';

  @override
  String get lyricsShareBackingVocals => 'Backing vocals';

  @override
  String get lyricsSharePreviewCard => 'Preview Card';

  @override
  String get lyricsShareCopyImage => 'Copy Image';

  @override
  String get lyricsShareSavePng => 'Save PNG';

  @override
  String get lyricsShareCopied => 'Lyrics image copied to clipboard';

  @override
  String get lyricsShareSaved => 'Lyrics image saved';

  @override
  String get lyricsShareStyleBlurred => 'Blurred Cover';

  @override
  String get lyricsShareStyleGradient => 'Palette Gradient';

  @override
  String get queueEmptySubtitle => 'Play some music to start your queue';

  @override
  String get djNeedsMoreVibes => 'DJ needs more vibes';

  @override
  String get djLetDjPick => 'Let DJ pick';

  @override
  String get djIsSpeaking => 'DJ is speaking';

  @override
  String get djIsThinking => 'DJ is thinking...';

  @override
  String get djPromptsUnavailable => 'Prompts unavailable for this DJ';

  @override
  String get connectHandoffMode => 'Handoff mode';

  @override
  String get connectRememberNextSession => 'Remember for next session';

  @override
  String get connectIncomingRequest => 'Incoming handoff request';

  @override
  String get connectDecline => 'Decline';

  @override
  String get connectAccept => 'Accept';

  @override
  String get connectTrustDeviceTitle => 'Trust device?';

  @override
  String get connectNotNow => 'Not now';

  @override
  String get connectTrustDeviceAction => 'Trust device';

  @override
  String get connectThisDevice => 'This Device';

  @override
  String connectThisDeviceSubtitle(String kind) {
    return '$kind - This Device';
  }

  @override
  String get connectAudioOutputs => 'Audio outputs';

  @override
  String get connectHandoffDevices => 'Handoff devices';

  @override
  String get connectNoHandoffDevices =>
      'No handoff devices found on this network.';

  @override
  String get connectStatusNotConnected => 'Not connected';

  @override
  String get connectStatusConnected => 'Connected';

  @override
  String get connectStatusError => 'Connection error';

  @override
  String get connectActionConnect => 'Connect';

  @override
  String get connectAudioDevice => 'Audio device';

  @override
  String get connectHandoffOnMobile => 'Handoff on mobile';

  @override
  String get connectHandoffOnDesktop => 'Handoff on desktop';

  @override
  String get connectHandoffDevice => 'Handoff device';

  @override
  String get connectRemoteDevice => 'Remote device';

  @override
  String get connectThisDeviceLower => 'This device';

  @override
  String get menuPlayNext => 'Play Next';

  @override
  String get menuSleepTimer => 'Sleep Timer';

  @override
  String menuSleepTimerWithStatus(String status) {
    return 'Sleep Timer ($status)';
  }

  @override
  String get menuSleepTimerEndOfTrack => 'End of track';

  @override
  String get menuSleepTimerTurnOff => 'Turn off timer';

  @override
  String menuSleepTimerMinutes(int minutes) {
    return '$minutes minutes';
  }

  @override
  String menuSleepTimerHours(int hours) {
    return '$hours hour';
  }

  @override
  String menuSleepTimerSetMinutes(int minutes) {
    return 'Sleep timer set for $minutes minutes';
  }

  @override
  String menuSleepTimerSetHours(int hours) {
    return 'Sleep timer set for $hours hour';
  }

  @override
  String get menuSleepTimerSetEndOfTrack => 'Sleep timer set for end of track';

  @override
  String get menuSleepTimerTurnedOff => 'Sleep timer turned off';

  @override
  String get menuPlayingNextSingle => 'Playing next';

  @override
  String menuPlayingNextMultiple(int count) {
    return 'Playing $count tracks next';
  }

  @override
  String get menuGoToTrackRadio => 'Go to Track Radio';

  @override
  String get menuGoToAlbumRadio => 'Go to Album Radio';

  @override
  String get menuGoToArtistRadio => 'Go to Artist Radio';

  @override
  String get menuRadioUnavailable => 'Radio is not available for this item';

  @override
  String get menuPlayingTrackRadio => 'Playing Track Radio';

  @override
  String menuRadioFailed(String error) {
    return 'Failed to open radio: $error';
  }

  @override
  String get menuViewCredits => 'View Credits';

  @override
  String get menuExcludeFromTaste => 'Exclude from Taste Profile';

  @override
  String get menuIncludeInTaste => 'Include in Taste Profile';

  @override
  String get menuExcludedFromTaste => 'Excluded from your taste profile';

  @override
  String get menuIncludedInTaste => 'Included in your taste profile';

  @override
  String get menuSetCustomCover => 'Set custom cover';

  @override
  String get menuResetOriginalCover => 'Reset to original cover';

  @override
  String get menuCustomCoverUpdated => 'Custom cover updated';

  @override
  String get menuCustomCoverFailed => 'Failed to save custom cover';

  @override
  String get menuCustomCoverRemoved => 'Custom cover removed';

  @override
  String get menuMakePublic => 'Make Public';

  @override
  String get menuMakePrivate => 'Make Private';

  @override
  String get menuPlaylistNowPublic => 'Playlist is now public';

  @override
  String get menuPlaylistNowPrivate => 'Playlist is now private';

  @override
  String get menuHideFromSidebar => 'Hide from sidebar';

  @override
  String get menuHiddenFromSidebar => 'Hidden from sidebar';

  @override
  String get menuShowHiddenItems => 'Show hidden items';

  @override
  String menuShowAllHidden(int count) {
    return 'Show all ($count)';
  }

  @override
  String get menuTopOfLibrary => 'Top of library';

  @override
  String get menuBottomOfLibrary => 'Bottom of library';

  @override
  String get menuMoveTrack => 'Move track';

  @override
  String get menuMoveToTop => 'Move to top';

  @override
  String get menuMoveUp => 'Move up';

  @override
  String get menuMoveDown => 'Move down';

  @override
  String get menuMoveToBottom => 'Move to bottom';

  @override
  String get menuOnlyLikedSongs => 'Only liked songs';

  @override
  String get menuDontPlayArtist => 'Don\'t play this artist';

  @override
  String get menuAllowArtist => 'Allow this artist';

  @override
  String menuArtistAllowedAgain(String name) {
    return '$name allowed again';
  }

  @override
  String menuWontPlayArtist(String name) {
    return 'Won\'t play $name';
  }

  @override
  String get menuEditProfile => 'Edit Profile';

  @override
  String get menuHideListeningActivity => 'Hide listening activity';

  @override
  String get menuShowListeningActivity => 'Show listening activity';

  @override
  String get menuListeningActivityHidden => 'Listening activity hidden';

  @override
  String get menuListeningActivityShown => 'Listening activity shown';

  @override
  String menuActivityVisibilityFailed(String error) {
    return 'Failed to update activity visibility: $error';
  }

  @override
  String get menuBlockUser => 'Block user';

  @override
  String get menuUnblockUser => 'Unblock user';

  @override
  String get menuUserBlocked => 'User blocked';

  @override
  String get menuUserUnblocked => 'User unblocked';

  @override
  String menuBlockStatusFailed(String error) {
    return 'Failed to update block status: $error';
  }

  @override
  String get menuSaveToYourEpisodes => 'Save to Your Episodes';

  @override
  String get menuRemoveFromYourEpisodes => 'Remove from Your Episodes';

  @override
  String get menuMarkAsPlayed => 'Mark as played';

  @override
  String get menuMarkAsUnplayed => 'Mark as unplayed';

  @override
  String get menuMarkedAsPlayed => 'Marked as played';

  @override
  String get menuMarkedAsUnplayed => 'Marked as unplayed';

  @override
  String get menuGoToShow => 'Go to Show';

  @override
  String get menuInspectShow => 'Inspect Show';

  @override
  String get menuInspectEpisode => 'Inspect Episode';

  @override
  String get menuMoreOptions => 'More options';

  @override
  String get menuAddAlbumToPlaylist => 'Add album to playlist';

  @override
  String get menuAddToPlaylistTitle => 'Add to playlist';

  @override
  String get menuClearSelection => 'Clear selection';

  @override
  String menuSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String menuSelectedHint(int count) {
    return '$count selected • Right-click for actions';
  }

  @override
  String menuAddTracksToPlaylist(int count) {
    return 'Add $count tracks to playlist';
  }

  @override
  String menuPlayNextCount(int count) {
    return 'Play Next ($count)';
  }

  @override
  String menuAddToQueueCount(int count) {
    return 'Add to Queue ($count)';
  }

  @override
  String menuAddToLikesCount(int count) {
    return 'Add to Likes ($count)';
  }

  @override
  String menuDownloadAudioCount(int count) {
    return 'Download Audio ($count)';
  }

  @override
  String menuRemoveFromPlaylistCount(int count) {
    return 'Remove from this playlist ($count)';
  }

  @override
  String get menuNoTracksSelected => 'No tracks selected';

  @override
  String get menuReadOnly => 'Read-only';

  @override
  String get socialFriendsActivity => 'Friends Activity';

  @override
  String get socialWhatsNew => 'What\'s New';

  @override
  String get socialLive => 'Live';

  @override
  String get socialNow => 'Now';

  @override
  String get socialFriendFallback => 'Friend';

  @override
  String get socialFriendsLoadError => 'Could not load friends activity';

  @override
  String get socialNoRecentFriendActivity => 'No recent friend activity';

  @override
  String get socialNoRecentFriendActivityHint =>
      'Follow friends or check privacy settings to see what they are playing.';

  @override
  String get socialWhatsNewLoadError => 'Could not load What\'s New';

  @override
  String get socialNoNewReleases => 'No new releases yet';

  @override
  String get socialRefresh => 'Refresh';

  @override
  String get socialClose => 'Close';

  @override
  String get modalCreditsTitle => 'Credits';

  @override
  String get modalCreditsEmpty => 'No credits available for this track.';

  @override
  String get modalPlaybackSpeed => 'Playback speed';

  @override
  String get settingsKeyboardShortcutsGroup => 'Keyboard Shortcuts';

  @override
  String get settingsCustomShortcutsActive => 'Custom shortcuts active';

  @override
  String get settingsCustomShortcutsSubtitle =>
      'Restore all shortcuts to their default bindings.';

  @override
  String get settingsResetAll => 'Reset all';

  @override
  String get settingsReset => 'Reset';

  @override
  String get settingsShortcutsReset => 'Keyboard shortcuts reset';

  @override
  String get settingsPressKeys => 'Press keys...';

  @override
  String settingsPressShortcutFor(String action) {
    return 'Press shortcut for $action';
  }

  @override
  String get settingsPressShortcutHint =>
      'Press any key combination, or Escape to cancel.';

  @override
  String settingsShortcutConflict(String action, String displaced) {
    return 'Updated $action (cleared conflict with $displaced)';
  }

  @override
  String settingsShortcutUpdated(String action, String binding) {
    return '$action set to $binding';
  }

  @override
  String get shortcutPlayPause => 'Play or pause';

  @override
  String get shortcutPreviousTrack => 'Previous track';

  @override
  String get shortcutNextTrack => 'Next track';

  @override
  String get shortcutSeekBack => 'Seek back 5s';

  @override
  String get shortcutSeekAhead => 'Seek ahead 5s';

  @override
  String get shortcutVolumeUp => 'Volume up';

  @override
  String get shortcutVolumeDown => 'Volume down';

  @override
  String get shortcutMute => 'Mute';

  @override
  String get shortcutShuffle => 'Shuffle';

  @override
  String get shortcutRepeat => 'Repeat';

  @override
  String get shortcutLyrics => 'Lyrics';

  @override
  String get shortcutQueue => 'Queue';

  @override
  String get shortcutSearch => 'Search / Command palette';

  @override
  String get shortcutNavBack => 'Back';

  @override
  String get shortcutNavForward => 'Forward';

  @override
  String get shortcutZoomIn => 'Zoom in';

  @override
  String get shortcutZoomOut => 'Zoom out';

  @override
  String get shortcutZoomReset => 'Default size';

  @override
  String get settingsLicensesTitle => 'Open-source licenses';

  @override
  String get settingsLicensesSubtitle =>
      'GPL-3.0-or-later & third-party notices';

  @override
  String get settingsLicensesSearchHint => 'Search packages...';

  @override
  String get settingsLicensesNoResults => 'No matching packages';

  @override
  String settingsLicensesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count licenses',
      one: '1 license',
    );
    return '$_temp0';
  }

  @override
  String get settingsLicensesGplNoticeTitle => 'wisp — GNU GPL v3.0 or later';

  @override
  String get settingsLicensesGplNoticeBody =>
      'Copyright © 2026 wizeshi. This program comes with ABSOLUTELY NO WARRANTY. This is free software, and you are welcome to redistribute and modify it under the terms of the GNU General Public License v3.0 or later.';

  @override
  String get settingsLicensesViewFullGpl => 'View full license on GitHub';

  @override
  String get titleBarSearchSource => 'Search source';

  @override
  String lyricsShareSelectionHint(int max, int selected) {
    return 'Select up to $max contiguous lines ($selected selected)';
  }

  @override
  String get lyricsNoCartridgesAvailable =>
      'No lyrics cartridges available.\nAdd some in the settings!';

  @override
  String lyricsImportedCount(int count, String syncLabel, String title) {
    return 'Imported $count lines ($syncLabel) for \"$title\"';
  }

  @override
  String playerSourceStream(String source) {
    return 'Source Stream ($source)';
  }

  @override
  String get ytEngineSummaryNone => 'None';

  @override
  String ytEngineSummaryUpdates(String primary, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count updates',
      one: '1 update',
    );
    return 'Primary: $primary • $_temp0 available';
  }

  @override
  String ytEngineSummaryMissing(String primary, int count) {
    return 'Primary: $primary • $count missing';
  }

  @override
  String ytEngineSummaryActive(String primary, int count) {
    return 'Primary: $primary • $count active';
  }

  @override
  String get ytEngineInnerTubeXDesktopSubtitle =>
      'Companion Java daemon for high-quality streams & YT Music';

  @override
  String get ytEngineInnerTubeXMobileSubtitle =>
      'Bundled native Metrolist InnerTubeX engine';

  @override
  String get ytEngineNewPipeDesktopSubtitle =>
      'Companion Java daemon powered by NewPipeExtractor';

  @override
  String get ytEngineNewPipeMobileSubtitle =>
      'Bundled native NewPipeExtractor library';

  @override
  String get ytEngineYtDlpDesktopSubtitle =>
      'External yt-dlp executable with Node.js runtime';

  @override
  String get ytEngineYtDlpMobileSubtitle =>
      'Managed yt-dlp binary via youtubedl-android';

  @override
  String get ytEngineNotSupportedIos => 'Not supported on iOS.';

  @override
  String get ytEngineAppleOnly => 'Available on macOS and iOS only.';

  @override
  String get ytRuntimeJavaTitle => 'Java 21 Runtime (Temurin JRE)';

  @override
  String get ytRuntimeJavaUsedBy => 'Used by InnerTubeX & NewPipeExtractor';

  @override
  String get ytRuntimeNodeTitle => 'Node.js Runtime';

  @override
  String get ytRuntimeNodeUsedBy => 'Used by YT-DLP';

  @override
  String get ytRuntimeJavaMissing => 'Java 21 missing';

  @override
  String get ytRuntimeNodeReady => 'Node ready';

  @override
  String get ytRuntimeNodeMissing => 'Node.js missing';

  @override
  String get ytEngineSwiftBundled => 'Swift package (bundled)';

  @override
  String get ytEngineDartBundled => 'Dart package (bundled)';

  @override
  String get ytEngineProgressPreparing => 'Preparing...';

  @override
  String get ytEngineProgressUpdatingYtDlp => 'Updating yt-dlp...';

  @override
  String get ytEngineProgressValidating => 'Validating and installing...';

  @override
  String get ytEngineProgressStoppingJvm => 'Stopping JVM daemons...';

  @override
  String get ytEngineProgressDownloadingNode => 'Downloading Node.js...';

  @override
  String ytEngineTestOk(int latencyMs) {
    return 'OK (${latencyMs}ms)';
  }

  @override
  String ytEngineTestFailed(String error) {
    return 'Failed: $error';
  }

  @override
  String get handoffTitle => 'Handoff';

  @override
  String handoffTitleWithDevice(String device) {
    return 'Handoff - $device';
  }

  @override
  String get handoffStatusConnectedNoDevices =>
      'Connected — no other devices online';

  @override
  String get handoffStatusConnecting => 'Connecting...';

  @override
  String get handoffStatusReconnecting => 'Reconnecting...';

  @override
  String get handoffStatusDisconnected => 'Disconnected';

  @override
  String get handoffStatusActive => 'Active';

  @override
  String get handoffStateDisconnected => 'disconnected';

  @override
  String get handoffStateConnecting => 'connecting';

  @override
  String get handoffStateConnected => 'connected';

  @override
  String get handoffStateReconnecting => 'reconnecting';

  @override
  String get handoffStateError => 'error';

  @override
  String get handoffSecurityRetryBody =>
      'Target device\'s connection security level is too low. Retry with lower, but equal, level security?';

  @override
  String handoffFromDevice(String deviceName) {
    return 'from $deviceName';
  }

  @override
  String handoffAllowAutoConnect(String deviceName) {
    return 'Allow $deviceName to connect automatically next time.';
  }

  @override
  String get handoffBannerWaiting => 'Handoff | Waiting for approval...';

  @override
  String handoffBannerControllingFrom(String label) {
    return 'Handoff | Controlling from $label';
  }

  @override
  String handoffBannerListeningOn(String source, String label) {
    return '$source | Listening on: $label';
  }

  @override
  String get handoffDeviceKindComputer => 'Computer';

  @override
  String get handoffDeviceKindTablet => 'Tablet';

  @override
  String get handoffDeviceKindSmartphone => 'Smartphone';

  @override
  String get handoffDeviceKindSpeaker => 'Speaker';

  @override
  String get handoffDeviceKindTv => 'TV';

  @override
  String get handoffDeviceKindAvr => 'Receiver';

  @override
  String get handoffDeviceKindStb => 'Set-top box';

  @override
  String get handoffDeviceKindAudioDongle => 'Audio dongle';

  @override
  String get handoffDeviceKindGameConsole => 'Game console';

  @override
  String get handoffDeviceKindCastVideo => 'Cast video';

  @override
  String get handoffDeviceKindCastAudio => 'Cast audio';

  @override
  String get handoffDeviceKindAutomobile => 'Automobile';

  @override
  String get handoffDeviceKindSmartwatch => 'Smartwatch';

  @override
  String get handoffDeviceKindChromebook => 'Chromebook';

  @override
  String get audioOutputKindSpeakers => 'Speakers';

  @override
  String get audioOutputKindHeadphones => 'Headphones';

  @override
  String get audioOutputKindHeadset => 'Headset';

  @override
  String get audioOutputKindEarbuds => 'Earbuds';

  @override
  String get audioOutputKindHearingAid => 'Hearing Aid';

  @override
  String get audioOutputKindReceiver => 'Receiver';

  @override
  String get audioOutputKindAmplifier => 'Amplifier';

  @override
  String get audioOutputKindSoundbar => 'Soundbar';

  @override
  String get audioOutputKindTelevision => 'TV';

  @override
  String get audioOutputKindLineOut => 'Line Out';

  @override
  String get audioOutputKindDigitalOut => 'Digital Out';

  @override
  String get audioOutputKindHdmi => 'HDMI';

  @override
  String get audioOutputKindDisplayPort => 'DisplayPort';

  @override
  String get audioOutputKindVirtual => 'Virtual';

  @override
  String get audioOutputKindRemote => 'Remote';

  @override
  String settingsScrobblingActive(String services) {
    return 'Active: $services';
  }

  @override
  String settingsScrobblingActiveQueued(String services, int count) {
    return 'Active: $services · $count queued';
  }

  @override
  String get marketplaceNewerVersion => 'newer';

  @override
  String marketplaceDepFromRepo(
    String name,
    String packageKey,
    String version,
    String repoName,
  ) {
    return '• $name ($packageKey v$version) — from $repoName';
  }

  @override
  String get storageStatusFull => 'Cache full';

  @override
  String get storageStatusWarning => 'Near limit';

  @override
  String get storageStatusOperational => 'Operational';

  @override
  String storageTracksCachedTotal(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks cached total',
      one: '1 track cached total',
    );
    return '$_temp0';
  }

  @override
  String storageLegendDownloadedCount(int count, int sizeMB) {
    return '$count downloaded ($sizeMB MB)';
  }

  @override
  String storageLegendCachedCount(int count, int sizeMB) {
    return '$count cached ($sizeMB MB)';
  }

  @override
  String storageLegendFreeMb(int sizeMB) {
    return '$sizeMB MB free';
  }

  @override
  String get storageDesktopFullBanner =>
      'Storage limit reached. Playback auto-caching is paused to protect your downloaded music. Clear cache or raise limit to resume.';

  @override
  String get storageDesktopWarningBanner =>
      'Storage is nearly full. Oldest auto-cached tracks will be pruned when new music is streamed.';

  @override
  String storageDownloadsCountLabel(int count) {
    return 'Downloads ($count)';
  }
}
