import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('pt'),
    Locale('pt', 'PT'),
  ];

  /// Generic cancel action button label.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// Generic close action button label.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// Generic save action button label.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get commonSave;

  /// Generic done action button label.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// Generic retry action button label.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// Generic search label or placeholder.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get commonSearch;

  /// Option label to follow the operating system setting.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get commonSystemDefault;

  /// Option label to follow the operating system setting, displaying the detected value.
  ///
  /// In en, this message translates to:
  /// **'System default ({value})'**
  String commonSystemDefaultWithValue(String value);

  /// Option label for automatic selection.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get commonAutomatic;

  /// Option label for using the connected account region or operating system locale automatically.
  ///
  /// In en, this message translates to:
  /// **'Automatic (Account / System)'**
  String get commonAutomaticAccountSystem;

  /// Subtitle for the Appearance category in Settings.
  ///
  /// In en, this message translates to:
  /// **'Customize language, region, style, theme, scaling, and visual effects'**
  String get settingsAppearanceSubtitle;

  /// Section header for language and content region settings.
  ///
  /// In en, this message translates to:
  /// **'Language & Region'**
  String get settingsLanguageRegionGroupTitle;

  /// Row title for the app display language picker.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageTitle;

  /// Row subtitle for the app display language picker. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Choose the display language for wisp'**
  String get settingsLanguageSubtitle;

  /// Row title for the content market/region override picker.
  ///
  /// In en, this message translates to:
  /// **'Content region'**
  String get settingsContentRegionTitle;

  /// Row subtitle for the content market/region override picker.
  ///
  /// In en, this message translates to:
  /// **'Region hint passed to connected services like Spotify and Qobuz'**
  String get settingsContentRegionSubtitle;

  /// Informative status line showing the resolved locale tag, region/market, and IANA timezone.
  ///
  /// In en, this message translates to:
  /// **'Active: {tag} · Region: {region} · Timezone: {timezone}'**
  String settingsLocaleActiveStatus(String tag, String region, String timezone);

  /// Short label shown when no explicit content region is set.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get settingsLocaleRegionAutoShort;

  /// Dialog or bottom sheet title for picking the app language.
  ///
  /// In en, this message translates to:
  /// **'Choose language'**
  String get settingsLanguagePickerTitle;

  /// Dialog or bottom sheet title for picking the content region/market.
  ///
  /// In en, this message translates to:
  /// **'Choose content region'**
  String get settingsContentRegionPickerTitle;

  /// Tooltip or accessibility label for the compact language switcher on the onboarding welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get onboardingLanguageLabel;

  /// Generic back button tooltip or label.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// Accessibility label to dismiss a dialog, overlay, or menu.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get commonDismiss;

  /// Generic create action button label.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get commonCreate;

  /// Generic delete action button label.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// Generic rename action label.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get commonRename;

  /// Generic exit action label.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get commonExit;

  /// Generic clear action label.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get commonClear;

  /// Clear all items action label.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get commonClearAll;

  /// Play action label or tooltip.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get commonPlay;

  /// Pause action label or tooltip.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get commonPause;

  /// Resume playback action label or tooltip.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get commonResume;

  /// Share action label or tooltip.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get commonShare;

  /// More options button tooltip.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get commonMore;

  /// Download action label.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get commonDownload;

  /// Media entity label for a single song/track.
  ///
  /// In en, this message translates to:
  /// **'Song'**
  String get commonSong;

  /// Media entity label for an artist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get commonArtist;

  /// Plural label for artists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get commonArtists;

  /// Media entity label for an album.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get commonAlbum;

  /// Plural label for albums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get commonAlbums;

  /// Media entity label for a playlist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get commonPlaylist;

  /// Plural label for playlists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get commonPlaylists;

  /// Media entity label for a podcast show.
  ///
  /// In en, this message translates to:
  /// **'Podcast'**
  String get commonPodcast;

  /// Plural label for podcasts.
  ///
  /// In en, this message translates to:
  /// **'Podcasts'**
  String get commonPodcasts;

  /// Media entity label for an audiobook.
  ///
  /// In en, this message translates to:
  /// **'Audiobook'**
  String get commonAudiobook;

  /// Media entity label for a podcast episode.
  ///
  /// In en, this message translates to:
  /// **'Episode'**
  String get commonEpisode;

  /// Fallback label for a user profile.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get commonUser;

  /// Fallback artist name when metadata is missing.
  ///
  /// In en, this message translates to:
  /// **'Unknown Artist'**
  String get commonUnknownArtist;

  /// Follow artist/user action label.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get commonFollow;

  /// Unfollow artist/user action label.
  ///
  /// In en, this message translates to:
  /// **'Unfollow'**
  String get commonUnfollow;

  /// Subtitle indicating a user follows the current user.
  ///
  /// In en, this message translates to:
  /// **'Follows you'**
  String get commonFollowsYou;

  /// Formatted follower count label for users and artists.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{formatted} follower} other{{formatted} followers}}'**
  String commonFollowerCount(int count, String formatted);

  /// Number of playlists inside a library folder.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 playlists} =1{1 playlist} other{{count} playlists}}'**
  String commonPlaylistCount(int count);

  /// Artist monthly listeners stat label.
  ///
  /// In en, this message translates to:
  /// **'{formatted} monthly listeners'**
  String commonMonthlyListeners(String formatted);

  /// Accessibility semantic label for cover artwork.
  ///
  /// In en, this message translates to:
  /// **'Artwork for {title}'**
  String commonArtworkFor(String title);

  /// Accessibility semantic label for artist or user photo.
  ///
  /// In en, this message translates to:
  /// **'Photo of {name}'**
  String commonPhotoOf(String name);

  /// Accessibility semantic label for a library folder.
  ///
  /// In en, this message translates to:
  /// **'Folder {title}'**
  String commonFolderSemantics(String title);

  /// Subtitle for an audiobook card including publisher.
  ///
  /// In en, this message translates to:
  /// **'Audiobook • {publisher}'**
  String commonAudiobookPublisher(String publisher);

  /// Subtitle combining media kind (Podcast/Audiobook) and publisher.
  ///
  /// In en, this message translates to:
  /// **'{kind} • {publisher}'**
  String commonKindPublisher(String kind, String publisher);

  /// Relative timestamp for events less than a minute ago.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get timeJustNow;

  /// Compact relative timestamp in minutes.
  ///
  /// In en, this message translates to:
  /// **'{count}m ago'**
  String timeMinutesAgo(int count);

  /// Compact relative timestamp in hours.
  ///
  /// In en, this message translates to:
  /// **'{count}h ago'**
  String timeHoursAgo(int count);

  /// Compact relative timestamp in days.
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String timeDaysAgo(int count);

  /// Human-readable duration with hours and minutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} hr {minutes} min'**
  String durationHoursMinutes(int hours, int minutes);

  /// Human-readable duration in hours only.
  ///
  /// In en, this message translates to:
  /// **'{hours} hr'**
  String durationHours(int hours);

  /// Human-readable duration in minutes only.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String durationMinutes(int minutes);

  /// Human-readable duration in seconds only.
  ///
  /// In en, this message translates to:
  /// **'{seconds} sec'**
  String durationSeconds(int seconds);

  /// Remaining playback duration label (e.g. for podcast episodes).
  ///
  /// In en, this message translates to:
  /// **'{duration} left'**
  String durationRemaining(String duration);

  /// Label when episode is marked played.
  ///
  /// In en, this message translates to:
  /// **'Played'**
  String get episodePlayed;

  /// Badge/button label for video-only episode.
  ///
  /// In en, this message translates to:
  /// **'Video only'**
  String get episodeVideoOnly;

  /// Tooltip on disabled play button for video-only episodes.
  ///
  /// In en, this message translates to:
  /// **'Video-only episode'**
  String get episodeVideoOnlyTooltip;

  /// Snackbar when attempting to play a video-only episode.
  ///
  /// In en, this message translates to:
  /// **'Video-only episodes are not supported for audio playback.'**
  String get episodeVideoOnlyUnsupported;

  /// Default empty-state message when the required cartridge is disabled.
  ///
  /// In en, this message translates to:
  /// **'You\'\'ve disabled the cartridge for this page.'**
  String get cartridgeDisabledDefaultMessage;

  /// Button label navigating from a disabled cartridge state to Settings.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings'**
  String get cartridgeGoToSettings;

  /// Context menu and like button tooltip to like a track.
  ///
  /// In en, this message translates to:
  /// **'Add to Likes'**
  String get menuAddToLikes;

  /// Context menu and like button tooltip to unlike a track.
  ///
  /// In en, this message translates to:
  /// **'Remove from Likes'**
  String get menuRemoveFromLikes;

  /// Context menu action to add a track to a playlist.
  ///
  /// In en, this message translates to:
  /// **'Add to Playlist'**
  String get menuAddToPlaylist;

  /// Action to create a new playlist from the Add to Playlist menu.
  ///
  /// In en, this message translates to:
  /// **'New playlist'**
  String get menuNewPlaylist;

  /// Context menu action to add item(s) to the playback queue.
  ///
  /// In en, this message translates to:
  /// **'Add to Queue'**
  String get menuAddToQueue;

  /// Context menu action to include an album/playlist in listening tastes/habits.
  ///
  /// In en, this message translates to:
  /// **'Add to Tastes'**
  String get menuAddToTastes;

  /// Context menu action to save an album to the library.
  ///
  /// In en, this message translates to:
  /// **'Add to Library'**
  String get menuAddToLibrary;

  /// Context menu action to remove an album from the library.
  ///
  /// In en, this message translates to:
  /// **'Remove from Library'**
  String get menuRemoveFromLibrary;

  /// Context menu action to search alternate audio streams for a track.
  ///
  /// In en, this message translates to:
  /// **'Search Alternatives'**
  String get menuSearchAlternatives;

  /// Context menu action to navigate to a track's album.
  ///
  /// In en, this message translates to:
  /// **'Go to Album'**
  String get menuGoToAlbum;

  /// Context menu action to navigate to a track's artist.
  ///
  /// In en, this message translates to:
  /// **'Go to Artist'**
  String get menuGoToArtist;

  /// Context menu action to edit playlist details.
  ///
  /// In en, this message translates to:
  /// **'Edit Details'**
  String get menuEditDetails;

  /// Context menu action to move a playlist into a folder.
  ///
  /// In en, this message translates to:
  /// **'Move to Folder'**
  String get menuMoveToFolder;

  /// Context menu action to change a folder thumbnail image.
  ///
  /// In en, this message translates to:
  /// **'Change thumbnail'**
  String get menuChangeThumbnail;

  /// Menu item indicating a playlist is not assigned to any folder.
  ///
  /// In en, this message translates to:
  /// **'No Folder'**
  String get menuNoFolder;

  /// Context menu action to cache metadata offline.
  ///
  /// In en, this message translates to:
  /// **'Download Metadata'**
  String get menuDownloadMetadata;

  /// Context menu action to download audio tracks offline.
  ///
  /// In en, this message translates to:
  /// **'Download Audio'**
  String get menuDownloadAudio;

  /// Context menu action to pin an item in the library.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get menuPin;

  /// Context menu action to unpin an item in the library.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get menuUnpin;

  /// Context menu action during DJ narration to skip spoken intro.
  ///
  /// In en, this message translates to:
  /// **'Skip speech'**
  String get menuSkipSpeech;

  /// Context menu action to ask DJ to switch vibe.
  ///
  /// In en, this message translates to:
  /// **'Switch vibe'**
  String get menuSwitchVibe;

  /// Context menu action to open the DJ view.
  ///
  /// In en, this message translates to:
  /// **'Open DJ'**
  String get menuOpenDj;

  /// Developer context menu action to inspect raw JSON data.
  ///
  /// In en, this message translates to:
  /// **'Inspect Element'**
  String get menuInspectElement;

  /// Inspect dialog title for a track.
  ///
  /// In en, this message translates to:
  /// **'Inspect Track'**
  String get menuInspectTrack;

  /// Inspect dialog title for a playlist.
  ///
  /// In en, this message translates to:
  /// **'Inspect Playlist'**
  String get menuInspectPlaylist;

  /// Inspect dialog title for an album.
  ///
  /// In en, this message translates to:
  /// **'Inspect Album'**
  String get menuInspectAlbum;

  /// Inspect dialog title for an artist.
  ///
  /// In en, this message translates to:
  /// **'Inspect Artist'**
  String get menuInspectArtist;

  /// Inspect dialog title for a folder.
  ///
  /// In en, this message translates to:
  /// **'Inspect Folder'**
  String get menuInspectFolder;

  /// Inspect dialog title for a user.
  ///
  /// In en, this message translates to:
  /// **'Inspect User'**
  String get menuInspectUser;

  /// Empty state text inside the Inspect dialog.
  ///
  /// In en, this message translates to:
  /// **'(No data)'**
  String get menuNoData;

  /// Button label to copy inspected data as JSON.
  ///
  /// In en, this message translates to:
  /// **'Copy all as JSON'**
  String get menuCopyAllJson;

  /// Toast after copying inspected JSON to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied all data to clipboard'**
  String get menuCopiedAllClipboard;

  /// Warning toast when a cartridge cannot generate a share URL.
  ///
  /// In en, this message translates to:
  /// **'Share URL is not supported by this cartridge'**
  String get menuShareUnsupported;

  /// Success toast after copying a share URL.
  ///
  /// In en, this message translates to:
  /// **'Link copied to clipboard'**
  String get menuLinkCopied;

  /// Warning toast when trying to enqueue an empty item.
  ///
  /// In en, this message translates to:
  /// **'No tracks available'**
  String get menuNoTracksAvailable;

  /// Info toast when all tracks are already queued.
  ///
  /// In en, this message translates to:
  /// **'All tracks are already in queue'**
  String get menuAllTracksInQueue;

  /// Success toast after adding tracks to queue.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Added 1 track to queue} other{Added {count} tracks to queue}}'**
  String menuAddedTracksToQueue(int count);

  /// Toast after creating a new playlist and adding a track to it.
  ///
  /// In en, this message translates to:
  /// **'Created and added to {title}'**
  String menuCreatedAndAddedTo(String title);

  /// Toast after removing a track from a playlist.
  ///
  /// In en, this message translates to:
  /// **'Removed from {title}'**
  String menuRemovedFrom(String title);

  /// Toast after adding a track to a playlist.
  ///
  /// In en, this message translates to:
  /// **'Added to {title}'**
  String menuAddedTo(String title);

  /// Error toast when removing a track from a playlist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to remove from {title}: {error}'**
  String menuFailedRemoveFrom(String title, String error);

  /// Error toast when adding a track to a playlist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to add to {title}: {error}'**
  String menuFailedAddTo(String title, String error);

  /// Success toast after removing a track from the local audio cache.
  ///
  /// In en, this message translates to:
  /// **'Removed from audio cache'**
  String get menuRemovedFromAudioCache;

  /// Error toast when toggling pin status fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to update pinned status'**
  String get menuFailedUpdatePinned;

  /// Success toast after caching playlist metadata.
  ///
  /// In en, this message translates to:
  /// **'Playlist metadata cached'**
  String get menuPlaylistMetadataCached;

  /// Success toast after caching album metadata.
  ///
  /// In en, this message translates to:
  /// **'Album metadata cached'**
  String get menuAlbumMetadataCached;

  /// Success toast after refreshing artist metadata.
  ///
  /// In en, this message translates to:
  /// **'Artist metadata refreshed'**
  String get menuArtistMetadataRefreshed;

  /// Error toast when metadata caching fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to cache metadata: {error}'**
  String menuFailedCacheMetadata(String error);

  /// Error toast when refreshing artist metadata fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to refresh artist metadata: {error}'**
  String menuFailedRefreshArtist(String error);

  /// Warning toast when playlist has no tracks.
  ///
  /// In en, this message translates to:
  /// **'No tracks available in playlist'**
  String get menuNoTracksInPlaylist;

  /// Warning toast when album has no tracks.
  ///
  /// In en, this message translates to:
  /// **'No tracks available in album'**
  String get menuNoTracksInAlbum;

  /// Warning toast when nothing is available to download.
  ///
  /// In en, this message translates to:
  /// **'No tracks available to download'**
  String get menuNoTracksToDownload;

  /// Success toast after deleting a playlist.
  ///
  /// In en, this message translates to:
  /// **'Playlist deleted'**
  String get menuPlaylistDeleted;

  /// Error toast when deleting a playlist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete playlist: {error}'**
  String menuFailedDeletePlaylist(String error);

  /// Warning toast when an action requires a logged-in cartridge.
  ///
  /// In en, this message translates to:
  /// **'Cartridge is not connected.'**
  String get menuCartridgeNotConnected;

  /// Error toast when saving/unsaving an album fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to update album: {error}'**
  String menuFailedUpdateAlbum(String error);

  /// Error toast when following/unfollowing an artist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to update artist follow state: {error}'**
  String menuFailedUpdateArtistFollow(String error);

  /// Dialog/sheet title to create a new library folder.
  ///
  /// In en, this message translates to:
  /// **'Create folder'**
  String get modalCreateFolder;

  /// Menu item to create a new library folder.
  ///
  /// In en, this message translates to:
  /// **'Create folder…'**
  String get modalCreateFolderEllipsis;

  /// Input hint for folder title.
  ///
  /// In en, this message translates to:
  /// **'Folder title'**
  String get modalFolderTitleHint;

  /// Dialog/sheet title to create a new playlist.
  ///
  /// In en, this message translates to:
  /// **'Create playlist'**
  String get modalCreatePlaylist;

  /// Input hint for playlist name.
  ///
  /// In en, this message translates to:
  /// **'Playlist name'**
  String get modalPlaylistNameHint;

  /// Dialog title to rename a playlist.
  ///
  /// In en, this message translates to:
  /// **'Rename playlist'**
  String get modalRenamePlaylist;

  /// Dialog/sheet title to rename a folder.
  ///
  /// In en, this message translates to:
  /// **'Rename folder'**
  String get modalRenameFolder;

  /// Button label to pick a custom thumbnail image.
  ///
  /// In en, this message translates to:
  /// **'Choose thumbnail'**
  String get modalChooseThumbnail;

  /// Menu item to remove a playlist from its current folder.
  ///
  /// In en, this message translates to:
  /// **'Remove from folder'**
  String get modalRemoveFromFolder;

  /// Warning toast when cartridge write permission is turned off.
  ///
  /// In en, this message translates to:
  /// **'Cartridge writing is disabled in Preferences.'**
  String get modalWriteDisabled;

  /// Error toast when no connected cartridge is available for syncing.
  ///
  /// In en, this message translates to:
  /// **'Active cartridge is not connected.'**
  String get modalActiveCartridgeDisconnected;

  /// Error toast when no metadata cartridge is enabled.
  ///
  /// In en, this message translates to:
  /// **'No active metadata cartridge is enabled.'**
  String get modalNoActiveMetadataCartridge;

  /// Error toast when remote rename fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to rename on cartridge: {error}'**
  String modalFailedRenameCartridge(String error);

  /// Error toast when remote delete fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete on cartridge: {error}'**
  String modalFailedDeleteCartridge(String error);

  /// Error toast when playlist creation fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to create playlist: {error}'**
  String modalFailedCreatePlaylist(String error);

  /// Error toast when remote playlist creation returns empty ID.
  ///
  /// In en, this message translates to:
  /// **'Failed to create remote playlist.'**
  String get modalFailedCreateRemotePlaylist;

  /// Context menu toggle to turn on animated canvas.
  ///
  /// In en, this message translates to:
  /// **'Enable Animated Canvas'**
  String get menuEnableAnimatedCanvas;

  /// Context menu toggle to turn off animated canvas.
  ///
  /// In en, this message translates to:
  /// **'Disable Animated Canvas'**
  String get menuDisableAnimatedCanvas;

  /// Disabled menu item showing active track download progress.
  ///
  /// In en, this message translates to:
  /// **'Downloading ({percent}%)'**
  String menuDownloadingPercent(String percent);

  /// Menu item to cache track audio locally.
  ///
  /// In en, this message translates to:
  /// **'Add to Audio Cache'**
  String get menuAddToAudioCache;

  /// Menu item to delete cached track audio.
  ///
  /// In en, this message translates to:
  /// **'Remove from Audio Cache'**
  String get menuRemoveFromAudioCache;

  /// Toast when a single track is queued for download.
  ///
  /// In en, this message translates to:
  /// **'Queued track for download'**
  String get menuQueuedTrackForDownload;

  /// Toast when a track is already cached offline.
  ///
  /// In en, this message translates to:
  /// **'Track already cached'**
  String get menuTrackAlreadyCached;

  /// Toast when a track is already queued for download.
  ///
  /// In en, this message translates to:
  /// **'Track already in download queue'**
  String get menuTrackAlreadyQueued;

  /// Warning toast when downloads are disabled in Network-only mode.
  ///
  /// In en, this message translates to:
  /// **'Downloads blocked because Network-only mode is enabled'**
  String get menuDownloadsBlockedNetworkOnly;

  /// Error toast when storage limit prevents downloading.
  ///
  /// In en, this message translates to:
  /// **'Download failed: Storage limit reached'**
  String get menuDownloadStorageLimitReached;

  /// Toast after clearing a manual audio source mapping.
  ///
  /// In en, this message translates to:
  /// **'{cartridgeId} mapping cleared'**
  String menuMappingCleared(String cartridgeId);

  /// Toast after saving a manual audio alternative mapping.
  ///
  /// In en, this message translates to:
  /// **'Alternative saved for {cartridgeId}'**
  String menuAlternativeSaved(String cartridgeId);

  /// Menu action to pin an item in the user's library.
  ///
  /// In en, this message translates to:
  /// **'Pin to your library'**
  String get menuPinToLibrary;

  /// Menu action to unpin an item from the user's library.
  ///
  /// In en, this message translates to:
  /// **'Unpin from your library'**
  String get menuUnpinFromLibrary;

  /// Confirmation dialog title before deleting a playlist.
  ///
  /// In en, this message translates to:
  /// **'Delete playlist?'**
  String get menuDeletePlaylistTitle;

  /// Confirmation dialog body before deleting a playlist.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete \"{title}\"? This cannot be undone.'**
  String menuDeletePlaylistBody(String title);

  /// Success toast when saving an album to library.
  ///
  /// In en, this message translates to:
  /// **'Album saved'**
  String get menuAlbumSaved;

  /// Success toast when removing an album from library.
  ///
  /// In en, this message translates to:
  /// **'Album removed from library'**
  String get menuAlbumRemovedFromLibrary;

  /// Success toast when following an artist.
  ///
  /// In en, this message translates to:
  /// **'Followed artist'**
  String get menuArtistFollowed;

  /// Success toast when unfollowing an artist.
  ///
  /// In en, this message translates to:
  /// **'Unfollowed artist'**
  String get menuArtistUnfollowed;

  /// Info toast when ingesting album/playlist tracks into listening habits.
  ///
  /// In en, this message translates to:
  /// **'Adding {count} songs to your tastes in the background...'**
  String menuAddingToTastes(int count);

  /// Success toast after queueing multiple tracks for download.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Queued 1 track for download} other{Queued {count} tracks for download}}'**
  String menuQueuedTracksForDownload(int count);

  /// Primary navigation label for Home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// Primary navigation label for Search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get navSearch;

  /// Primary navigation label for Library.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get navLibrary;

  /// Header title for the user's library sidebar.
  ///
  /// In en, this message translates to:
  /// **'Your Library'**
  String get navYourLibrary;

  /// Tooltip to exit a folder view back to Your Library.
  ///
  /// In en, this message translates to:
  /// **'Back to Your Library'**
  String get navBackToYourLibrary;

  /// Tooltip for refreshing the library.
  ///
  /// In en, this message translates to:
  /// **'Refresh library'**
  String get navRefreshLibrary;

  /// Tooltip for collapsing the expanded library view.
  ///
  /// In en, this message translates to:
  /// **'Collapse Your Library'**
  String get navCollapseYourLibrary;

  /// Tooltip for expanding the library sidebar.
  ///
  /// In en, this message translates to:
  /// **'Expand Your Library'**
  String get navExpandYourLibrary;

  /// Tooltip for collapsing the left navigation sidebar.
  ///
  /// In en, this message translates to:
  /// **'Collapse Sidebar'**
  String get navCollapseSidebar;

  /// Tooltip for expanding the left navigation sidebar.
  ///
  /// In en, this message translates to:
  /// **'Expand Sidebar'**
  String get navExpandSidebar;

  /// Sort button tooltip.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get navSort;

  /// Sort library button tooltip.
  ///
  /// In en, this message translates to:
  /// **'Sort library'**
  String get navSortLibrary;

  /// Library sort option: most recently played/viewed.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get navSortRecent;

  /// Library sort option: recently added.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get navSortRecentlyAdded;

  /// Library sort option: alphabetical A-Z.
  ///
  /// In en, this message translates to:
  /// **'Alphabetical'**
  String get navSortAlphabetical;

  /// Placeholder text for the library search input.
  ///
  /// In en, this message translates to:
  /// **'Search in {scope}'**
  String navSearchInScope(String scope);

  /// Tooltip for clearing a search input.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get navClearSearch;

  /// Empty state text when library search returns no results.
  ///
  /// In en, this message translates to:
  /// **'No matching items found'**
  String get navNoMatchingItems;

  /// Empty state text when a library folder has no playlists.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get navFolderEmpty;

  /// Empty state text when the entire library is empty.
  ///
  /// In en, this message translates to:
  /// **'Your library is empty'**
  String get navLibraryEmpty;

  /// Empty state text when library has no playlists.
  ///
  /// In en, this message translates to:
  /// **'No playlists in your library'**
  String get navNoPlaylists;

  /// Empty state text when library has no saved albums.
  ///
  /// In en, this message translates to:
  /// **'No saved albums in your library'**
  String get navNoAlbums;

  /// Empty state text when library has no followed artists.
  ///
  /// In en, this message translates to:
  /// **'No followed artists in your library'**
  String get navNoArtists;

  /// Empty state text when library has no saved podcasts.
  ///
  /// In en, this message translates to:
  /// **'No saved podcasts in your library'**
  String get navNoPodcasts;

  /// Confirmation dialog title when pressing back to exit wisp on mobile.
  ///
  /// In en, this message translates to:
  /// **'Exit App'**
  String get shellExitAppTitle;

  /// Confirmation dialog message before exiting wisp. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Do you want to exit wisp?'**
  String get shellExitAppMessage;

  /// Tooltip for the Listening Habits button in the title bar.
  ///
  /// In en, this message translates to:
  /// **'Listening Habits'**
  String get titleBarListeningHabits;

  /// Tooltip for the DJ button in the title bar.
  ///
  /// In en, this message translates to:
  /// **'DJ'**
  String get titleBarDj;

  /// Window minimize button tooltip.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get titleBarMinimize;

  /// Window maximize button tooltip.
  ///
  /// In en, this message translates to:
  /// **'Maximize'**
  String get titleBarMaximize;

  /// Window restore button tooltip.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get titleBarRestore;

  /// Placeholder text in the desktop title bar search field.
  ///
  /// In en, this message translates to:
  /// **'Search songs, albums, artists...'**
  String get titleBarSearchPlaceholder;

  /// Section header in the title bar search dropdown.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get titleBarRecentSearches;

  /// Header for the desktop notification popover.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get titleBarNotifications;

  /// Empty state text inside the desktop notification popover.
  ///
  /// In en, this message translates to:
  /// **'No notifications'**
  String get titleBarNoNotifications;

  /// Status label for a completed notification item.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get titleBarCompleted;

  /// Tooltip to close the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'Hide sidebar'**
  String get sidebarHide;

  /// Default header title for the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'Now Playing'**
  String get sidebarNowPlaying;

  /// Empty state heading in the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'Nothing playing'**
  String get sidebarNothingPlaying;

  /// Empty state body text in the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'Play a track to see artwork, lyrics, artist info, and what’s up next.'**
  String get sidebarNothingPlayingBody;

  /// Section heading for podcast show info in the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'About the show'**
  String get sidebarAboutShow;

  /// Button label to navigate to the podcast show page.
  ///
  /// In en, this message translates to:
  /// **'Open show'**
  String get sidebarOpenShow;

  /// Button label to open the episode detail and transcript view.
  ///
  /// In en, this message translates to:
  /// **'Episode & transcript'**
  String get sidebarEpisodeTranscript;

  /// Section heading for artist bio card in the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'About the artist'**
  String get sidebarAboutArtist;

  /// Loading label for artist info in the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'Loading artist info…'**
  String get sidebarLoadingArtist;

  /// Error label when artist info cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Artist info unavailable'**
  String get sidebarArtistUnavailable;

  /// Section heading for lyrics preview card in the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Preview'**
  String get sidebarLyricsPreview;

  /// Loading label for lyrics preview.
  ///
  /// In en, this message translates to:
  /// **'Loading lyrics…'**
  String get sidebarLoadingLyrics;

  /// Attribution line under lyrics preview.
  ///
  /// In en, this message translates to:
  /// **'Lyrics provided by {provider}'**
  String sidebarLyricsProvidedBy(String provider);

  /// Section heading for next track card in the right sidebar.
  ///
  /// In en, this message translates to:
  /// **'Up next'**
  String get sidebarUpNext;

  /// Empty state label when there is no next track in queue.
  ///
  /// In en, this message translates to:
  /// **'Queue is empty'**
  String get sidebarQueueEmpty;

  /// Barrier accessibility label for command palette dialog.
  ///
  /// In en, this message translates to:
  /// **'Dismiss command palette'**
  String get paletteDismiss;

  /// Search input placeholder in the command palette.
  ///
  /// In en, this message translates to:
  /// **'Type a command, song, playlist... (>, @, #)'**
  String get palettePlaceholder;

  /// Empty state text when command palette has no matches.
  ///
  /// In en, this message translates to:
  /// **'No matching commands or items'**
  String get paletteNoMatches;

  /// Command palette category: Playback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get paletteCatPlayback;

  /// Command palette category: Navigation.
  ///
  /// In en, this message translates to:
  /// **'Navigation'**
  String get paletteCatNavigation;

  /// Command palette category: Window & UI.
  ///
  /// In en, this message translates to:
  /// **'Window & UI'**
  String get paletteCatWindow;

  /// Command palette category: Library.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get paletteCatLibrary;

  /// Command palette category: Recent Tracks.
  ///
  /// In en, this message translates to:
  /// **'Recent Tracks'**
  String get paletteCatRecentTracks;

  /// Command palette category: Search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get paletteCatSearch;

  /// Subtitle badge indicating the currently active option.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get paletteActive;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Pause Playback'**
  String get palettePausePlayback;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Next Track'**
  String get paletteNextTrack;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Previous Track'**
  String get palettePreviousTrack;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Disable Shuffle'**
  String get paletteDisableShuffle;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Enable Shuffle'**
  String get paletteEnableShuffle;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Cycle Repeat Mode'**
  String get paletteCycleRepeat;

  /// Subtitle showing current setting value in command palette.
  ///
  /// In en, this message translates to:
  /// **'Current: {value}'**
  String paletteCurrentValue(String value);

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Unmute Audio'**
  String get paletteUnmuteAudio;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Mute Audio'**
  String get paletteMuteAudio;

  /// Command palette item title for setting playback speed.
  ///
  /// In en, this message translates to:
  /// **'Playback Speed: {speed}x'**
  String palettePlaybackSpeed(String speed);

  /// Subtitle indicating playback speed syncs via Handoff.
  ///
  /// In en, this message translates to:
  /// **'Syncs with Handoff'**
  String get paletteSyncsWithHandoff;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Disable Equalizer'**
  String get paletteDisableEqualizer;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Enable Equalizer'**
  String get paletteEnableEqualizer;

  /// Subtitle showing active equalizer preset.
  ///
  /// In en, this message translates to:
  /// **'Preset: {preset}'**
  String palettePresetValue(String preset);

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Disable Loudness Normalization'**
  String get paletteDisableLoudness;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Enable Loudness Normalization'**
  String get paletteEnableLoudness;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Clear Queue'**
  String get paletteClearQueue;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Go to Home'**
  String get paletteGoHome;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Go to Search'**
  String get paletteGoSearch;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Go to Library'**
  String get paletteGoLibrary;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Listening Habits'**
  String get paletteOpenHabits;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open DJ Mode'**
  String get paletteOpenDj;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Lyrics'**
  String get paletteOpenLyrics;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Queue'**
  String get paletteOpenQueue;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get paletteOpenSettings;

  /// Command palette item title jumping to a Settings section.
  ///
  /// In en, this message translates to:
  /// **'Settings: {section}'**
  String paletteSettingsSection(String section);

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Marketplace'**
  String get paletteOpenMarketplace;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Downloads'**
  String get paletteOpenDownloads;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Debug Screen'**
  String get paletteOpenDebug;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Collapse Left Library'**
  String get paletteCollapseLeftLibrary;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Expand Left Library'**
  String get paletteExpandLeftLibrary;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Hide Right Sidebar'**
  String get paletteHideRightSidebar;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Show Right Sidebar'**
  String get paletteShowRightSidebar;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Show Handoff'**
  String get paletteShowConnect;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Open Fullscreen Player'**
  String get paletteOpenFullPlayer;

  /// Command palette item title for changing visual style.
  ///
  /// In en, this message translates to:
  /// **'Switch Style to {style}'**
  String paletteSwitchStyle(String style);

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Zoom In'**
  String get paletteZoomIn;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Zoom Out'**
  String get paletteZoomOut;

  /// Command palette item title.
  ///
  /// In en, this message translates to:
  /// **'Reset Zoom'**
  String get paletteResetZoom;

  /// Subtitle for an album entry in command palette.
  ///
  /// In en, this message translates to:
  /// **'Album · {artists}'**
  String paletteAlbumSubtitle(String artists);

  /// Fallback subtitle for a recent track in command palette.
  ///
  /// In en, this message translates to:
  /// **'Recent Track'**
  String get paletteRecentTrack;

  /// Command palette fallback search entry title.
  ///
  /// In en, this message translates to:
  /// **'Search for \"{query}\"'**
  String paletteSearchFor(String query);

  /// Subtitle for the command palette fallback search entry.
  ///
  /// In en, this message translates to:
  /// **'Run full catalog search'**
  String get paletteRunCatalogSearch;

  /// Settings category title: Accounts.
  ///
  /// In en, this message translates to:
  /// **'Accounts'**
  String get settingsCatAccounts;

  /// Settings category subtitle: Accounts.
  ///
  /// In en, this message translates to:
  /// **'Manage connected services and library permissions'**
  String get settingsCatAccountsSub;

  /// Settings category title: Appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsCatAppearance;

  /// Settings category title: Playback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get settingsCatPlayback;

  /// Settings category subtitle: Playback.
  ///
  /// In en, this message translates to:
  /// **'Audio quality, playback behavior, and YouTube engines'**
  String get settingsCatPlaybackSub;

  /// Settings category title: Connections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get settingsCatConnections;

  /// Settings category subtitle: Connections.
  ///
  /// In en, this message translates to:
  /// **'LAN handoff and Discord listening activity'**
  String get settingsCatConnectionsSub;

  /// Settings category title: Storage & Downloads.
  ///
  /// In en, this message translates to:
  /// **'Storage & Downloads'**
  String get settingsCatStorage;

  /// Settings category subtitle: Storage & Downloads.
  ///
  /// In en, this message translates to:
  /// **'Audio cache, downloads, limits, and trashed playlists'**
  String get settingsCatStorageSub;

  /// Settings category title: Developer.
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get settingsCatDeveloper;

  /// Settings category subtitle: Developer.
  ///
  /// In en, this message translates to:
  /// **'Debug options and advanced cartridge utilities'**
  String get settingsCatDeveloperSub;

  /// Settings category title: About.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsCatAbout;

  /// Settings category subtitle: About.
  ///
  /// In en, this message translates to:
  /// **'Version, updates, and project information'**
  String get settingsCatAboutSub;

  /// Settings group header for theme and UI style.
  ///
  /// In en, this message translates to:
  /// **'Theme & Style'**
  String get settingsThemeStyleGroup;

  /// Setting title for switching visual style.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get settingsStyleTitle;

  /// Setting subtitle for switching visual style.
  ///
  /// In en, this message translates to:
  /// **'Switch layout and visual language'**
  String get settingsStyleSubtitle;

  /// Setting title for light/dark/system theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsThemeTitle;

  /// Setting subtitle for light/dark/system theme.
  ///
  /// In en, this message translates to:
  /// **'Match your system or pick Light / Dark'**
  String get settingsThemeSubtitle;

  /// Theme option: follow system.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// Theme option: light mode.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// Theme option: dark mode.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// Desktop UI scale setting title.
  ///
  /// In en, this message translates to:
  /// **'UI scale'**
  String get settingsUiScaleTitle;

  /// Desktop UI scale subtitle showing keyboard shortcut modifier.
  ///
  /// In en, this message translates to:
  /// **'Adjust interface size ({shortcut} +/- to zoom, {shortcut} 0 to reset)'**
  String settingsUiScaleSubtitle(String shortcut);

  /// Settings group header for visual effects.
  ///
  /// In en, this message translates to:
  /// **'Visual Effects & Performance'**
  String get settingsVisualEffectsGroup;

  /// Toggle title for animated canvas backgrounds.
  ///
  /// In en, this message translates to:
  /// **'Animated canvas'**
  String get settingsAnimatedCanvasTitle;

  /// Desktop subtitle for animated canvas toggle.
  ///
  /// In en, this message translates to:
  /// **'Animated backgrounds during playback (uses more CPU)'**
  String get settingsAnimatedCanvasSubtitleDesktop;

  /// Mobile subtitle for animated canvas toggle.
  ///
  /// In en, this message translates to:
  /// **'Animated backgrounds (uses more battery)'**
  String get settingsAnimatedCanvasSubtitleMobile;

  /// Setting title for unfocused background widget behavior.
  ///
  /// In en, this message translates to:
  /// **'Background widgets'**
  String get settingsBackgroundWidgetsTitle;

  /// Option to pause background animations when unfocused.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get settingsBackgroundPause;

  /// Option to throttle background animations when unfocused.
  ///
  /// In en, this message translates to:
  /// **'Throttle'**
  String get settingsBackgroundThrottle;

  /// Generic manage button label in settings.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get settingsManage;

  /// Toggle title for limiting FPS while focused.
  ///
  /// In en, this message translates to:
  /// **'Throttle playback animations when focused'**
  String get settingsThrottleFocusedTitle;

  /// Subtitle describing which playback animations are throttled.
  ///
  /// In en, this message translates to:
  /// **'Limit waveform, word-fill lyrics, marquee, progress bar, and rotating cover FPS while focused'**
  String get settingsThrottleFocusedSubtitle;

  /// Slider title for animation FPS cap.
  ///
  /// In en, this message translates to:
  /// **'Animation frame rate'**
  String get settingsAnimationFrameRate;

  /// Summary when zero background widgets are selected.
  ///
  /// In en, this message translates to:
  /// **'No widgets affected when unfocused'**
  String get settingsBgWidgetsNone;

  /// Summary when all background widgets are paused/throttled.
  ///
  /// In en, this message translates to:
  /// **'All {total} widgets {action} when unfocused'**
  String settingsBgWidgetsAll(int total, String action);

  /// Summary when some background widgets are paused/throttled.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} {action} when unfocused'**
  String settingsBgWidgetsSome(int count, int total, String action);

  /// Past participle used in background widgets summary.
  ///
  /// In en, this message translates to:
  /// **'paused'**
  String get settingsBgActionPaused;

  /// Phrase used in background widgets summary when throttled.
  ///
  /// In en, this message translates to:
  /// **'throttled to {fps} FPS'**
  String settingsBgActionThrottled(int fps);

  /// Accounts settings group header.
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get settingsServicesGroup;

  /// Accounts settings library group header.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get settingsLibraryGroup;

  /// Toggle allowing write modifications to connected libraries.
  ///
  /// In en, this message translates to:
  /// **'Allow writing'**
  String get settingsAllowWritingTitle;

  /// Desktop subtitle for allow writing toggle.
  ///
  /// In en, this message translates to:
  /// **'Allow modifications to playlists and library'**
  String get settingsAllowWritingSubtitle;

  /// Status badge for a connected account/service.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get settingsConnected;

  /// Status label for a disconnected account/service.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get settingsNotConnected;

  /// Sign in button label.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get settingsSignIn;

  /// Sign out button label.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get settingsSignOut;

  /// Link title in Accounts settings to open Marketplace.
  ///
  /// In en, this message translates to:
  /// **'Browse cartridges'**
  String get settingsBrowseCartridgesTitle;

  /// Link subtitle in Accounts settings to open Marketplace.
  ///
  /// In en, this message translates to:
  /// **'Install Spotify, Deezer, or other music cartridges'**
  String get settingsBrowseCartridgesSubtitle;

  /// Playback settings Audio group header.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get settingsAudioGroup;

  /// Setting title for audio quality tier.
  ///
  /// In en, this message translates to:
  /// **'Streaming quality'**
  String get settingsStreamingQualityTitle;

  /// Toggle title for restoring playback position on restart.
  ///
  /// In en, this message translates to:
  /// **'Keep position on restart'**
  String get settingsKeepPositionTitle;

  /// Subtitle for keep position on restart toggle.
  ///
  /// In en, this message translates to:
  /// **'Resume playback from where you left off'**
  String get settingsKeepPositionSubtitle;

  /// Toggle title for gapless playback.
  ///
  /// In en, this message translates to:
  /// **'Gapless playback'**
  String get settingsGaplessTitle;

  /// Subtitle for gapless playback toggle.
  ///
  /// In en, this message translates to:
  /// **'Remove silence between consecutive tracks'**
  String get settingsGaplessSubtitle;

  /// Toggle title for crossfade.
  ///
  /// In en, this message translates to:
  /// **'Crossfade'**
  String get settingsCrossfadeTitle;

  /// Subtitle for crossfade toggle.
  ///
  /// In en, this message translates to:
  /// **'Smoothly fade between tracks'**
  String get settingsCrossfadeSubtitle;

  /// Slider title for crossfade duration.
  ///
  /// In en, this message translates to:
  /// **'Crossfade duration'**
  String get settingsCrossfadeDurationTitle;

  /// Slider subtitle for crossfade overlap duration.
  ///
  /// In en, this message translates to:
  /// **'Length of the overlap between tracks'**
  String get settingsCrossfadeDurationSubtitle;

  /// Toggle title for loudness normalization.
  ///
  /// In en, this message translates to:
  /// **'Loudness normalization'**
  String get settingsLoudnessNormTitle;

  /// Subtitle for loudness normalization toggle.
  ///
  /// In en, this message translates to:
  /// **'Keep perceived volume consistent across tracks'**
  String get settingsLoudnessNormSubtitle;

  /// Toggle title for equalizer.
  ///
  /// In en, this message translates to:
  /// **'Equalizer'**
  String get settingsEqualizerTitle;

  /// Subtitle for equalizer toggle.
  ///
  /// In en, this message translates to:
  /// **'5-band graphic equalizer curve'**
  String get settingsEqualizerSubtitle;

  /// Setting title for YouTube extraction engines.
  ///
  /// In en, this message translates to:
  /// **'YouTube engines'**
  String get settingsYoutubeEnginesTitle;

  /// Setting title for DJ provider picker.
  ///
  /// In en, this message translates to:
  /// **'DJ provider'**
  String get settingsDjProviderTitle;

  /// Subtitle for DJ provider picker. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Choose a cartridge DJ override or wisp\'\'s built-in DJ'**
  String get settingsDjProviderSubtitle;

  /// Dropdown option for automatic DJ provider.
  ///
  /// In en, this message translates to:
  /// **'Auto (best available)'**
  String get settingsDjAutoBest;

  /// Dropdown option for built-in wisp DJ. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp DJ (Built-in)'**
  String get settingsDjBuiltin;

  /// Toggle title for automatically skipping DJ narration.
  ///
  /// In en, this message translates to:
  /// **'Auto-skip DJ voice'**
  String get settingsAutoSkipDjVoiceTitle;

  /// Connections settings group header for LAN handoff.
  ///
  /// In en, this message translates to:
  /// **'LAN Handoff'**
  String get settingsLanHandoffGroup;

  /// Toggle title for LAN Connect discovery.
  ///
  /// In en, this message translates to:
  /// **'LAN Handoff'**
  String get settingsLanConnectTitle;

  /// Subtitle for LAN Connect toggle.
  ///
  /// In en, this message translates to:
  /// **'Discover and hand off playback on your local network'**
  String get settingsLanConnectSubtitle;

  /// Setting title for handoff security mode.
  ///
  /// In en, this message translates to:
  /// **'Security level'**
  String get settingsSecurityLevelTitle;

  /// Subtitle for handoff security mode.
  ///
  /// In en, this message translates to:
  /// **'How devices authenticate for handoff'**
  String get settingsSecurityLevelSubtitle;

  /// Handoff security mode label.
  ///
  /// In en, this message translates to:
  /// **'Key-Exchange'**
  String get settingsSecurityKeyExchange;

  /// Handoff security mode description.
  ///
  /// In en, this message translates to:
  /// **'Easiest, recommended'**
  String get settingsSecurityKeyExchangeSub;

  /// Handoff security mode label.
  ///
  /// In en, this message translates to:
  /// **'PIN-based'**
  String get settingsSecurityPin;

  /// Handoff security mode description.
  ///
  /// In en, this message translates to:
  /// **'Safer, requires PIN'**
  String get settingsSecurityPinSub;

  /// Setting title for trusted devices manager.
  ///
  /// In en, this message translates to:
  /// **'Trusted devices'**
  String get settingsTrustedDevicesTitle;

  /// Subtitle when there are no trusted handoff devices.
  ///
  /// In en, this message translates to:
  /// **'No trusted devices yet'**
  String get settingsNoTrustedDevices;

  /// Connections settings group header for handoff cartridges.
  ///
  /// In en, this message translates to:
  /// **'Handoff Cartridges'**
  String get settingsHandoffCartridgesGroup;

  /// Toggle title for external handoff cartridges.
  ///
  /// In en, this message translates to:
  /// **'Handoff cartridges'**
  String get settingsHandoffCartridgesTitle;

  /// Subtitle for external handoff cartridges toggle.
  ///
  /// In en, this message translates to:
  /// **'Enable cloud/external remote playback cartridges (e.g. Spotify Connect)'**
  String get settingsHandoffCartridgesSubtitle;

  /// Row title listing active handoff or scrobbling services.
  ///
  /// In en, this message translates to:
  /// **'Active services'**
  String get settingsActiveServicesTitle;

  /// Empty subtitle when no handoff cartridges are enabled.
  ///
  /// In en, this message translates to:
  /// **'No handoff cartridges enabled'**
  String get settingsNoHandoffCartridges;

  /// Connections settings group header for scrobbling.
  ///
  /// In en, this message translates to:
  /// **'Scrobbling'**
  String get settingsScrobblingGroup;

  /// Subtitle for scrobbling toggle.
  ///
  /// In en, this message translates to:
  /// **'Sync listening history and now-playing activity to enabled scrobbling cartridges'**
  String get settingsScrobblingSubtitle;

  /// Empty subtitle when no scrobbling cartridges are enabled.
  ///
  /// In en, this message translates to:
  /// **'No scrobbling cartridges enabled'**
  String get settingsNoScrobblingCartridges;

  /// Button label to flush pending scrobbles.
  ///
  /// In en, this message translates to:
  /// **'Flush queue'**
  String get settingsFlushQueue;

  /// Button label to connect Discord account.
  ///
  /// In en, this message translates to:
  /// **'Connect Discord'**
  String get settingsConnectDiscord;

  /// Button label to reconnect expired Discord session.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get settingsReconnectDiscord;

  /// Button label to disconnect Discord account.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get settingsDisconnectDiscord;

  /// Storage settings overview group header.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get settingsOverviewGroup;

  /// Button to open the audio cache folder in file explorer.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get settingsOpenFolder;

  /// Button to clear the audio cache.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get settingsClearCache;

  /// Storage settings group header.
  ///
  /// In en, this message translates to:
  /// **'Caching Behavior'**
  String get settingsCachingBehaviorGroup;

  /// Toggle title for auto-caching tracks during playback.
  ///
  /// In en, this message translates to:
  /// **'Auto-cache while playing'**
  String get settingsAutoCacheTitle;

  /// Subtitle for auto-cache toggle.
  ///
  /// In en, this message translates to:
  /// **'Download tracks automatically as you listen'**
  String get settingsAutoCacheSubtitle;

  /// Toggle title for network-only mode.
  ///
  /// In en, this message translates to:
  /// **'Network-only mode'**
  String get settingsNetworkOnlyTitle;

  /// Subtitle for network-only mode toggle.
  ///
  /// In en, this message translates to:
  /// **'Only stream tracks without caching locally'**
  String get settingsNetworkOnlySubtitle;

  /// Storage settings limits group header.
  ///
  /// In en, this message translates to:
  /// **'Limits'**
  String get settingsLimitsGroup;

  /// Slider title for max cache size.
  ///
  /// In en, this message translates to:
  /// **'Max cache size'**
  String get settingsMaxCacheSizeTitle;

  /// Slider title for pre-cache track count.
  ///
  /// In en, this message translates to:
  /// **'Pre-cache next tracks'**
  String get settingsPreCacheCountTitle;

  /// Slider title for concurrent downloads.
  ///
  /// In en, this message translates to:
  /// **'Concurrent downloads'**
  String get settingsConcurrentDownloadsTitle;

  /// Storage settings group header for trashed playlists.
  ///
  /// In en, this message translates to:
  /// **'Trash'**
  String get settingsTrashGroup;

  /// Tooltip/button to restore a trashed playlist.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get settingsRestore;

  /// Tooltip/action to permanently delete a trashed playlist.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently'**
  String get settingsDeletePermanently;

  /// Toggle title for developer debug mode.
  ///
  /// In en, this message translates to:
  /// **'Debug mode'**
  String get settingsDebugModeTitle;

  /// Subtitle for debug mode toggle.
  ///
  /// In en, this message translates to:
  /// **'Show debug tools and titlebar menu'**
  String get settingsDebugModeSubtitle;

  /// Toggle title for auto-registering local workspace cartridges.
  ///
  /// In en, this message translates to:
  /// **'Auto-register local cartridges'**
  String get settingsAutoRegisterCartridgesTitle;

  /// Toggle title for ignoring minAppVersion check.
  ///
  /// In en, this message translates to:
  /// **'Bypass cartridge minimum version'**
  String get settingsBypassMinVersionTitle;

  /// Developer settings group header.
  ///
  /// In en, this message translates to:
  /// **'Cartridge Tools'**
  String get settingsCartridgeToolsGroup;

  /// Setting title for unhiding a hidden cartridge playlist.
  ///
  /// In en, this message translates to:
  /// **'Recover playlist by ID'**
  String get settingsRecoverPlaylistTitle;

  /// Subtitle for recover playlist setting.
  ///
  /// In en, this message translates to:
  /// **'Unhide a hidden cartridge playlist using its ID'**
  String get settingsRecoverPlaylistSubtitle;

  /// Button label to unhide a playlist.
  ///
  /// In en, this message translates to:
  /// **'Unhide'**
  String get settingsUnhide;

  /// Success toast after enabling developer mode.
  ///
  /// In en, this message translates to:
  /// **'Developer mode enabled'**
  String get settingsDeveloperModeEnabled;

  /// About settings group header.
  ///
  /// In en, this message translates to:
  /// **'Links & Updates'**
  String get settingsLinksUpdatesGroup;

  /// Row title for version and update status.
  ///
  /// In en, this message translates to:
  /// **'Version & updates'**
  String get settingsVersionUpdatesTitle;

  /// Status label while checking for updates.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get settingsChecking;

  /// Badge label for pre-release builds.
  ///
  /// In en, this message translates to:
  /// **'Pre-Release'**
  String get settingsPreRelease;

  /// Badge label when app is up to date.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get settingsUpToDate;

  /// Badge label when a newer release exists.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get settingsUpdateAvailable;

  /// Marketplace screen and settings nav title.
  ///
  /// In en, this message translates to:
  /// **'Marketplace'**
  String get marketplaceTitle;

  /// Marketplace nav label showing pending update count.
  ///
  /// In en, this message translates to:
  /// **'Marketplace ({count})'**
  String marketplaceWithUpdates(int count);

  /// Placeholder text for marketplace search input.
  ///
  /// In en, this message translates to:
  /// **'Search cartridges...'**
  String get marketplaceSearchHint;

  /// Tooltip/title for repository manager dialog.
  ///
  /// In en, this message translates to:
  /// **'Manage Repositories'**
  String get marketplaceManageRepos;

  /// Tooltip/title for cartridge priority order dialog.
  ///
  /// In en, this message translates to:
  /// **'Cartridge Priority Order'**
  String get marketplacePriorityOrder;

  /// Tooltip to reload cartridge catalog.
  ///
  /// In en, this message translates to:
  /// **'Refresh catalog'**
  String get marketplaceRefreshCatalog;

  /// Dropdown option showing cartridges from all repositories.
  ///
  /// In en, this message translates to:
  /// **'All Repos'**
  String get marketplaceAllRepos;

  /// Retry button label in marketplace error state.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get marketplaceTryAgain;

  /// Empty state when no updates are available.
  ///
  /// In en, this message translates to:
  /// **'All installed cartridges are up to date.'**
  String get marketplaceAllUpToDate;

  /// Empty state when marketplace search/filter has no matches.
  ///
  /// In en, this message translates to:
  /// **'No cartridges found.'**
  String get marketplaceNoCartridges;

  /// Security warning banner in Marketplace. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Cartridges run JavaScript code inside wisp. Only install cartridges and add repositories from authors you trust.'**
  String get marketplaceTrustBanner;

  /// Button label to update all outdated cartridges.
  ///
  /// In en, this message translates to:
  /// **'Update All'**
  String get marketplaceUpdateAll;

  /// Button label to install a cartridge.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get marketplaceInstall;

  /// Button label to uninstall a cartridge.
  ///
  /// In en, this message translates to:
  /// **'Uninstall'**
  String get marketplaceUninstall;

  /// Button label to update a cartridge.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get marketplaceUpdate;

  /// Button label to switch a cartridge to another repository.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get marketplaceSwitch;

  /// Disabled button label for incompatible cartridge version.
  ///
  /// In en, this message translates to:
  /// **'Incompatible'**
  String get marketplaceIncompatible;

  /// Badge label for official wisp repository cartridges.
  ///
  /// In en, this message translates to:
  /// **'Official'**
  String get marketplaceOfficial;

  /// Status label for an enabled cartridge.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get marketplaceEnabled;

  /// Status label for a disabled cartridge.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get marketplaceDisabled;

  /// Equalizer preset display name: Flat.
  ///
  /// In en, this message translates to:
  /// **'Flat'**
  String get eqPresetFlat;

  /// Equalizer preset display name: Bass Boost.
  ///
  /// In en, this message translates to:
  /// **'Bass Boost'**
  String get eqPresetBassBoost;

  /// Equalizer preset display name: Treble Boost.
  ///
  /// In en, this message translates to:
  /// **'Treble Boost'**
  String get eqPresetTrebleBoost;

  /// Equalizer preset display name: Vocal.
  ///
  /// In en, this message translates to:
  /// **'Vocal'**
  String get eqPresetVocal;

  /// Equalizer preset display name: Rock.
  ///
  /// In en, this message translates to:
  /// **'Rock'**
  String get eqPresetRock;

  /// Equalizer preset display name: Pop.
  ///
  /// In en, this message translates to:
  /// **'Pop'**
  String get eqPresetPop;

  /// Equalizer preset display name: Electronic.
  ///
  /// In en, this message translates to:
  /// **'Electronic'**
  String get eqPresetElectronic;

  /// Equalizer preset display name: Acoustic.
  ///
  /// In en, this message translates to:
  /// **'Acoustic'**
  String get eqPresetAcoustic;

  /// Equalizer preset display name: Custom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get eqPresetCustom;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Lyrics View'**
  String get pausedWidgetLyricsView;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Preview'**
  String get pausedWidgetLyricsPreview;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Lyrics View - Fullscreen'**
  String get pausedWidgetLyricsFullscreen;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Player Progress Bar'**
  String get pausedWidgetProgressBar;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Animated Waveform'**
  String get pausedWidgetWaveform;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Animated Canvas - Sidebar'**
  String get pausedWidgetCanvasSidebar;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Animated Canvas - Fullscreen'**
  String get pausedWidgetCanvasFullscreen;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Rotating Album Art - Fullscreen'**
  String get pausedWidgetRotatingArt;

  /// Display name for paused background widget option.
  ///
  /// In en, this message translates to:
  /// **'Scrolling Marquee Text'**
  String get pausedWidgetMarquee;

  /// Progress text while installing onboarding cartridges.
  ///
  /// In en, this message translates to:
  /// **'Installing selected cartridges...'**
  String get onboardingInstallCartridgesProgress;

  /// Progress text for installing a specific cartridge during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Installing {name} ({current}/{total})...'**
  String onboardingInstallingItem(String name, int current, int total);

  /// Progress text while initializing services during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Initializing services...'**
  String get onboardingInitServices;

  /// Success alert after connecting an account.
  ///
  /// In en, this message translates to:
  /// **'Connected to {name}!'**
  String onboardingConnectedTo(String name);

  /// Error alert when login fails.
  ///
  /// In en, this message translates to:
  /// **'Login failed: {error}'**
  String onboardingLoginFailed(String error);

  /// Success alert after logging out from a service.
  ///
  /// In en, this message translates to:
  /// **'Logged out from {name}'**
  String onboardingLoggedOutFrom(String name);

  /// Error alert when logout fails.
  ///
  /// In en, this message translates to:
  /// **'Logout failed: {error}'**
  String onboardingLogoutFailed(String error);

  /// Progress text while finalizing onboarding.
  ///
  /// In en, this message translates to:
  /// **'Finalizing setup...'**
  String get onboardingFinalizing;

  /// Subtitle shown while installing onboarding cartridges.
  ///
  /// In en, this message translates to:
  /// **'Downloading and configuring extensions'**
  String get onboardingDownloadingSubtitle;

  /// Subtitle shown while finalizing onboarding.
  ///
  /// In en, this message translates to:
  /// **'Getting everything ready for you'**
  String get onboardingReadySubtitle;

  /// Welcome headline on mobile onboarding. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Welcome to wisp'**
  String get onboardingWelcomeTitle;

  /// Welcome body copy explaining cartridges. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp uses modular cartridges for streaming metadata, synchronized lyrics, and accounts. Select the cartridges you want to install.'**
  String get onboardingWelcomeBody;

  /// Loading message while fetching cartridge catalog.
  ///
  /// In en, this message translates to:
  /// **'Discovering available extensions...'**
  String get onboardingDiscovering;

  /// Empty state title when no cartridges are found.
  ///
  /// In en, this message translates to:
  /// **'No online extensions found.'**
  String get onboardingNoExtensionsTitle;

  /// Empty state subtitle when no cartridges are found.
  ///
  /// In en, this message translates to:
  /// **'You can still stream music using the built-in YouTube engine.'**
  String get onboardingNoExtensionsBody;

  /// Uppercase section label showing selected vs total cartridges.
  ///
  /// In en, this message translates to:
  /// **'CARTRIDGES ({selected}/{total})'**
  String onboardingCartridgesCount(int selected, int total);

  /// Button label to deselect all cartridges.
  ///
  /// In en, this message translates to:
  /// **'Deselect All'**
  String get onboardingDeselectAll;

  /// Button label to select all cartridges.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get onboardingSelectAll;

  /// CTA button when no cartridges are selected.
  ///
  /// In en, this message translates to:
  /// **'Continue without Cartridges'**
  String get onboardingContinueWithout;

  /// CTA button to install selected cartridges and proceed.
  ///
  /// In en, this message translates to:
  /// **'Install & Continue ({count})'**
  String onboardingInstallAndContinue(int count);

  /// Link button to skip installing cartridges.
  ///
  /// In en, this message translates to:
  /// **'Skip extension installation'**
  String get onboardingSkipInstall;

  /// Heading for the onboarding account connection step.
  ///
  /// In en, this message translates to:
  /// **'Connect Your Accounts'**
  String get onboardingConnectAccountsTitle;

  /// Body copy for onboarding account connection step.
  ///
  /// In en, this message translates to:
  /// **'Log in to sync your library, playlists, and synchronized lyrics. You can also sign in anytime later in Settings.'**
  String get onboardingConnectAccountsBody;

  /// Empty state title when installed cartridges do not require login.
  ///
  /// In en, this message translates to:
  /// **'No Accounts Required'**
  String get onboardingNoAccountsTitle;

  /// Empty state body when no login is required.
  ///
  /// In en, this message translates to:
  /// **'Your installed extensions stream music and lyrics anonymously without an account login.'**
  String get onboardingNoAccountsBody;

  /// Subtitle for a connected auth account during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Connected and synchronized'**
  String get onboardingAccountConnected;

  /// Subtitle for a disconnected auth account during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Import playlists, library, and lyrics'**
  String get onboardingAccountSubtitle;

  /// Button to log out or switch accounts during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Disconnect / Switch Account'**
  String get onboardingDisconnectSwitch;

  /// Loading label while connecting an account.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get onboardingConnecting;

  /// Button label to sign in with an auth cartridge.
  ///
  /// In en, this message translates to:
  /// **'Sign in with {name}'**
  String onboardingSignInWith(String name);

  /// Final CTA button on onboarding.
  ///
  /// In en, this message translates to:
  /// **'Start Listening'**
  String get onboardingStartListening;

  /// Button to skip connecting accounts during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get onboardingSkipForNow;

  /// Error message when loading marketplace catalog fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load cartridges: {error}'**
  String marketplaceLoadError(String error);

  /// Error when cartridge requires a newer wisp version. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'{name} requires wisp v{version}.'**
  String marketplaceRequiresVersion(String name, String version);

  /// Success alert after installing a cartridge.
  ///
  /// In en, this message translates to:
  /// **'{name} installed successfully!'**
  String marketplaceInstalledSuccess(String name);

  /// Error alert when cartridge installation fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to install {name}'**
  String marketplaceInstallFailed(String name);

  /// Error alert when cartridge installation throws.
  ///
  /// In en, this message translates to:
  /// **'Failed to install {name}: {error}'**
  String marketplaceInstallFailedError(String name, String error);

  /// Bullet item listing a missing cartridge dependency.
  ///
  /// In en, this message translates to:
  /// **'• Missing dependency: {id}{repoSuffix}'**
  String marketplaceMissingDep(String id, String repoSuffix);

  /// Optional suffix indicating which repository provides a dependency.
  ///
  /// In en, this message translates to:
  /// **' (from {repo})'**
  String marketplaceFromRepoSuffix(String repo);

  /// Bullet item when a cartridge requires a newer app version.
  ///
  /// In en, this message translates to:
  /// **'• {name} requires wisp v{version}'**
  String marketplaceIncompatibleBullet(String name, String version);

  /// Bullet item when a dependency version is too old.
  ///
  /// In en, this message translates to:
  /// **'• {name} v{version} does not meet the required minimum version'**
  String marketplaceMinVersionNotMet(String name, String version);

  /// Dialog title when install blockers exist.
  ///
  /// In en, this message translates to:
  /// **'Cannot Install {name}'**
  String marketplaceCannotInstallTitle(String name);

  /// Alert summarizing how many cartridges were updated.
  ///
  /// In en, this message translates to:
  /// **'Updated {count} of {total} cartridges.'**
  String marketplaceUpdatedCount(int count, int total);

  /// Alert summarizing updated and skipped cartridges.
  ///
  /// In en, this message translates to:
  /// **'Updated {count} of {total} cartridges ({skipped} skipped).'**
  String marketplaceUpdatedCountSkipped(int count, int total, int skipped);

  /// Alert when all updates were skipped.
  ///
  /// In en, this message translates to:
  /// **'No cartridges updated ({skipped} skipped).'**
  String marketplaceNoneUpdatedSkipped(int skipped);

  /// Error alert when update all fails completely.
  ///
  /// In en, this message translates to:
  /// **'Failed to update cartridges (0 of {total} updated).'**
  String marketplaceUpdateAllFailed(int total);

  /// Confirmation dialog title before uninstalling a cartridge.
  ///
  /// In en, this message translates to:
  /// **'Uninstall {name}?'**
  String marketplaceUninstallTitle(String name);

  /// Confirmation warning when uninstalling a cartridge with active dependents.
  ///
  /// In en, this message translates to:
  /// **'Warning: The following active cartridges depend on {name} and will stop functioning:\n\n{deps}\n\nAre you sure you want to remove {name}?'**
  String marketplaceUninstallDepsBody(String name, String deps);

  /// Confirmation body before uninstalling a cartridge.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to remove {name}?'**
  String marketplaceUninstallConfirmBody(String name);

  /// Success alert after uninstalling a cartridge.
  ///
  /// In en, this message translates to:
  /// **'{name} uninstalled.'**
  String marketplaceUninstalled(String name);

  /// Error alert when uninstalling a cartridge fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to uninstall {name}'**
  String marketplaceUninstallFailed(String name);

  /// Marketplace filter chip: All.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get marketplaceFilterAll;

  /// Marketplace filter chip showing update count.
  ///
  /// In en, this message translates to:
  /// **'Updates ({count})'**
  String marketplaceFilterUpdates(int count);

  /// Marketplace filter chip and tab: Metadata.
  ///
  /// In en, this message translates to:
  /// **'Metadata'**
  String get marketplaceFilterMetadata;

  /// Marketplace filter chip and tab: Audio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get marketplaceFilterAudio;

  /// Marketplace filter chip and tab: Lyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get marketplaceFilterLyrics;

  /// Marketplace filter chip: Auth.
  ///
  /// In en, this message translates to:
  /// **'Auth'**
  String get marketplaceFilterAuth;

  /// Marketplace filter chip: Scrobbling.
  ///
  /// In en, this message translates to:
  /// **'Scrobbling'**
  String get marketplaceFilterScrobbling;

  /// Marketplace filter chip: Handoff.
  ///
  /// In en, this message translates to:
  /// **'Handoff'**
  String get marketplaceFilterHandoff;

  /// Marketplace filter chip: Installed.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get marketplaceFilterInstalled;

  /// Error banner when one or more repositories fail to load.
  ///
  /// In en, this message translates to:
  /// **'Could not load {count, plural, =1{1 repository} other{{count} repositories}}: {error}'**
  String marketplaceRepoLoadError(int count, String error);

  /// Short button label to open repositories manager.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get marketplaceManage;

  /// Updates banner heading in marketplace.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 cartridge update available} other{{count} cartridge updates available}}'**
  String marketplaceUpdatesAvailableBanner(int count);

  /// Updates banner subtitle in marketplace.
  ///
  /// In en, this message translates to:
  /// **'Install updates to get the latest sources and fixes.'**
  String get marketplaceUpdatesAvailableSubtitle;

  /// Confirmation dialog title when disabling a cartridge with dependents.
  ///
  /// In en, this message translates to:
  /// **'Disable {name}?'**
  String marketplaceDisableTitle(String name);

  /// Confirmation dialog body when disabling a cartridge with dependents.
  ///
  /// In en, this message translates to:
  /// **'The following active cartridges depend on {name} and will also be disabled:\n\n{deps}\n\nDo you want to proceed?'**
  String marketplaceDisableDepsBody(String name, String deps);

  /// Confirm button to disable a cartridge and its dependents.
  ///
  /// In en, this message translates to:
  /// **'Disable All'**
  String get marketplaceDisableAll;

  /// Update chip showing newer cartridge version.
  ///
  /// In en, this message translates to:
  /// **'v{version} available'**
  String marketplaceVersionAvailable(String version);

  /// Chip showing repository version.
  ///
  /// In en, this message translates to:
  /// **'repo: v{version}'**
  String marketplaceRepoVersion(String version);

  /// Tooltip/badge for incompatible cartridge version. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Requires wisp v{version}'**
  String marketplaceRequiresShort(String version);

  /// Cartridge author attribution line.
  ///
  /// In en, this message translates to:
  /// **'by {author}'**
  String marketplaceByAuthor(String author);

  /// Badge showing cartridge numeric priority.
  ///
  /// In en, this message translates to:
  /// **'Priority: {priority}'**
  String marketplacePriorityBadge(int priority);

  /// Badge showing which repo currently provides the installed cartridge.
  ///
  /// In en, this message translates to:
  /// **'Installed from {repo}'**
  String marketplaceInstalledFrom(String repo);

  /// Fallback repo name when unknown.
  ///
  /// In en, this message translates to:
  /// **'another repo'**
  String get marketplaceAnotherRepo;

  /// Status text while updating a cartridge.
  ///
  /// In en, this message translates to:
  /// **'Updating...'**
  String get marketplaceUpdating;

  /// Status text while installing a cartridge.
  ///
  /// In en, this message translates to:
  /// **'Installing...'**
  String get marketplaceInstalling;

  /// Install review dialog title when replacing an existing cartridge.
  ///
  /// In en, this message translates to:
  /// **'Switch to {name}?'**
  String marketplaceReviewSwitchTitle(String name);

  /// Install review dialog title for a third-party cartridge.
  ///
  /// In en, this message translates to:
  /// **'Install {name}?'**
  String marketplaceReviewInstallTitle(String name);

  /// Security warning inside install review dialog. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Cartridges execute actual JavaScript code inside wisp. Only install cartridges from authors and repositories you trust.'**
  String get marketplaceReviewWarning;

  /// Author line in install review dialog.
  ///
  /// In en, this message translates to:
  /// **'Author: {author}'**
  String marketplaceReviewAuthor(String author);

  /// Repository line in install review dialog.
  ///
  /// In en, this message translates to:
  /// **'Repository: {repo} ({kind})'**
  String marketplaceReviewRepo(String repo, String kind);

  /// Label for third-party repositories.
  ///
  /// In en, this message translates to:
  /// **'Third-Party'**
  String get marketplaceThirdParty;

  /// Version line in install review dialog.
  ///
  /// In en, this message translates to:
  /// **'Version: v{version}'**
  String marketplaceReviewVersion(String version);

  /// Auth vault access line in install review dialog.
  ///
  /// In en, this message translates to:
  /// **'Vault / Auth Service Access: {service}'**
  String marketplaceReviewVault(String service);

  /// Heading for dependencies list in install review dialog.
  ///
  /// In en, this message translates to:
  /// **'Dependencies to install:'**
  String get marketplaceReviewDeps;

  /// Heading for external repos list in install review dialog.
  ///
  /// In en, this message translates to:
  /// **'External dependency repositories to add:'**
  String get marketplaceReviewExternalRepos;

  /// Heading for replaced cartridges list in install review dialog.
  ///
  /// In en, this message translates to:
  /// **'Will replace existing installed cartridge(s):'**
  String get marketplaceReviewReplacements;

  /// Checkbox to trust a repository for future installs.
  ///
  /// In en, this message translates to:
  /// **'Trust repository \"{repo}\" (don\'\'t prompt again for its cartridges)'**
  String marketplaceTrustRepoCheckbox(String repo);

  /// Confirm button to replace an existing cartridge.
  ///
  /// In en, this message translates to:
  /// **'Switch & Install'**
  String get marketplaceSwitchAndInstall;

  /// Validation error when adding a duplicate repository.
  ///
  /// In en, this message translates to:
  /// **'This repository is already added.'**
  String get marketplaceRepoAlreadyAdded;

  /// Trust dialog title when adding a third-party repository.
  ///
  /// In en, this message translates to:
  /// **'Add Third-Party Repository?'**
  String get marketplaceAddThirdPartyRepoTitle;

  /// Trust dialog body when adding a third-party repository. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Repository: {location}\n\nCartridges installed from external repositories execute actual JavaScript code inside wisp. Only add repositories maintained by authors you trust.'**
  String marketplaceAddThirdPartyRepoBody(String location);

  /// Confirm button to add a third-party repository.
  ///
  /// In en, this message translates to:
  /// **'Add Repository'**
  String get marketplaceAddRepository;

  /// Title of the repository manager dialog.
  ///
  /// In en, this message translates to:
  /// **'Cartridge Repositories'**
  String get marketplaceRepositoriesTitle;

  /// Subtitle explaining supported repository URLs.
  ///
  /// In en, this message translates to:
  /// **'Add a GitHub repository (owner/repo or owner/repo@branch) or an HTTPS cartridges.json index URL.'**
  String get marketplaceRepositoriesSubtitle;

  /// Hint text for repository URL input.
  ///
  /// In en, this message translates to:
  /// **'e.g. alice/wisp-cartridges or https://.../cartridges.json'**
  String get marketplaceRepositoriesHint;

  /// Short Add button label.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get marketplaceAdd;

  /// Badge for trusted third-party repository.
  ///
  /// In en, this message translates to:
  /// **'Trusted'**
  String get marketplaceTrusted;

  /// Tooltip to revoke repository trust.
  ///
  /// In en, this message translates to:
  /// **'Revoke trust'**
  String get marketplaceRevokeTrust;

  /// Tooltip to mark repository as trusted.
  ///
  /// In en, this message translates to:
  /// **'Mark as trusted'**
  String get marketplaceMarkTrusted;

  /// Tooltip to remove a repository.
  ///
  /// In en, this message translates to:
  /// **'Remove repository'**
  String get marketplaceRemoveRepo;

  /// Title of the cartridge priority dialog.
  ///
  /// In en, this message translates to:
  /// **'Cartridge Priority & Fallbacks'**
  String get marketplacePriorityTitle;

  /// Subtitle explaining drag-to-reorder priority.
  ///
  /// In en, this message translates to:
  /// **'Drag items to set priority order. The top cartridge is the active one; subsequent cartridges act as fallbacks.'**
  String get marketplacePrioritySubtitle;

  /// Desktop tab label for metadata cartridges.
  ///
  /// In en, this message translates to:
  /// **'Metadata Cartridges'**
  String get marketplaceTabMetadataLong;

  /// Desktop tab label for audio cartridges.
  ///
  /// In en, this message translates to:
  /// **'Audio Cartridges'**
  String get marketplaceTabAudioLong;

  /// Desktop tab label for lyrics cartridges.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Cartridges'**
  String get marketplaceTabLyricsLong;

  /// Empty state inside a priority tab.
  ///
  /// In en, this message translates to:
  /// **'No installed {type} cartridges found.'**
  String marketplaceNoInstalledOfType(String type);

  /// Subtitle for the highest priority cartridge.
  ///
  /// In en, this message translates to:
  /// **'Active / Primary'**
  String get marketplaceActivePrimary;

  /// Subtitle for fallback cartridges.
  ///
  /// In en, this message translates to:
  /// **'Fallback #{index}'**
  String marketplaceFallbackIndex(int index);

  /// Button to reset cartridge priority order.
  ///
  /// In en, this message translates to:
  /// **'Reset to Defaults'**
  String get marketplaceResetDefaults;

  /// YouTube Engines settings page title.
  ///
  /// In en, this message translates to:
  /// **'YouTube Engines'**
  String get ytEnginesTitle;

  /// Alert showing number of available engine updates.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 engine update available} other{{count} engine updates available}}'**
  String ytEnginesUpdatesCountAlert(int count);

  /// Alert when all engines are up to date.
  ///
  /// In en, this message translates to:
  /// **'All checkable engines are up to date'**
  String get ytEnginesAllUpToDateAlert;

  /// Success alert after updating an engine.
  ///
  /// In en, this message translates to:
  /// **'{name} updated successfully'**
  String ytEnginesUpdatedSuccess(String name);

  /// Error alert when engine update fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to update {name}: {error}'**
  String ytEnginesUpdateFailed(String name, String error);

  /// File picker title for selecting a Java engine JAR.
  ///
  /// In en, this message translates to:
  /// **'Select {name} JAR file'**
  String ytEnginesSelectJarTitle(String name);

  /// File picker title for selecting yt-dlp executable.
  ///
  /// In en, this message translates to:
  /// **'Select yt-dlp executable'**
  String get ytEnginesSelectYtDlpTitle;

  /// Confirmation dialog title before replacing an engine binary.
  ///
  /// In en, this message translates to:
  /// **'Replace {name}?'**
  String ytEnginesReplaceTitle(String name);

  /// Confirmation dialog body before replacing an engine binary.
  ///
  /// In en, this message translates to:
  /// **'This will replace the currently installed {name} file with:\n\n{path}'**
  String ytEnginesReplaceBody(String name, String path);

  /// Confirm button to replace an engine file.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get ytEnginesReplace;

  /// Success alert after manual engine install.
  ///
  /// In en, this message translates to:
  /// **'{name} installed from local file'**
  String ytEnginesManualInstalled(String name);

  /// Error alert when manual install fails.
  ///
  /// In en, this message translates to:
  /// **'Manual install failed for {name}: {error}'**
  String ytEnginesManualInstallFailed(String name, String error);

  /// Success alert after restarting engine daemon.
  ///
  /// In en, this message translates to:
  /// **'{name} daemon restarted'**
  String ytEnginesDaemonRestarted(String name);

  /// Error alert when restarting daemon fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to restart {name}: {error}'**
  String ytEnginesRestartFailed(String name, String error);

  /// Success alert after repairing Java runtime.
  ///
  /// In en, this message translates to:
  /// **'Java 21 runtime installed/repaired'**
  String get ytEnginesJavaRepaired;

  /// Error alert when repairing Java runtime fails.
  ///
  /// In en, this message translates to:
  /// **'Java 21 repair failed: {error}'**
  String ytEnginesJavaRepairFailed(String error);

  /// Success alert after repairing Node.js runtime.
  ///
  /// In en, this message translates to:
  /// **'Node.js runtime installed/repaired'**
  String get ytEnginesNodeRepaired;

  /// Error alert when repairing Node.js runtime fails.
  ///
  /// In en, this message translates to:
  /// **'Node.js repair failed: {error}'**
  String ytEnginesNodeRepairFailed(String error);

  /// Info alert after copying an engine path.
  ///
  /// In en, this message translates to:
  /// **'Path copied to clipboard'**
  String get ytEnginesPathCopied;

  /// Tooltip for checking updates for all engines.
  ///
  /// In en, this message translates to:
  /// **'Check all for updates'**
  String get ytEnginesCheckAllTooltip;

  /// Tooltip for refreshing engine statuses.
  ///
  /// In en, this message translates to:
  /// **'Refresh status'**
  String get ytEnginesRefreshTooltip;

  /// Uppercase section header on desktop YouTube engines page.
  ///
  /// In en, this message translates to:
  /// **'PRIORITY & ENGINES'**
  String get ytEnginesPrioritySection;

  /// Section header on mobile YouTube engines page.
  ///
  /// In en, this message translates to:
  /// **'Priority & Engines'**
  String get ytEnginesPrioritySectionMobile;

  /// Helper text explaining engine priority. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Drag engines to change fallback order. wisp tries enabled engines from top to bottom until a valid audio stream is returned.'**
  String get ytEnginesPriorityDescription;

  /// Warning when user tries to disable the last engine.
  ///
  /// In en, this message translates to:
  /// **'At least one YouTube engine must remain enabled.'**
  String get ytEnginesAtLeastOneWarning;

  /// Uppercase section header for shared runtimes.
  ///
  /// In en, this message translates to:
  /// **'SHARED RUNTIMES'**
  String get ytEnginesSharedRuntimes;

  /// Section header for shared runtimes on mobile.
  ///
  /// In en, this message translates to:
  /// **'Shared Runtimes'**
  String get ytEnginesSharedRuntimesMobile;

  /// Banner text when one engine has an update.
  ///
  /// In en, this message translates to:
  /// **'{name} update available'**
  String ytEnginesSingleUpdateAvailable(String name);

  /// Short action link text to view an engine.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get ytEnginesView;

  /// Short reset button label.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get ytEnginesReset;

  /// Mobile helper text explaining engine list gestures.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder • Tap an engine for details & actions'**
  String get ytEnginesMobileHint;

  /// Section header for unsupported engines.
  ///
  /// In en, this message translates to:
  /// **'Unavailable on this platform'**
  String get ytEnginesUnavailableSection;

  /// Section header showing count of unsupported engines.
  ///
  /// In en, this message translates to:
  /// **'Unavailable on this platform ({count})'**
  String ytEnginesUnavailableSectionCount(int count);

  /// Fallback message for unsupported engine.
  ///
  /// In en, this message translates to:
  /// **'Not supported on this platform.'**
  String get ytEnginesNotSupported;

  /// Short update version line.
  ///
  /// In en, this message translates to:
  /// **'Update: {version}'**
  String ytEnginesUpdateColon(String version);

  /// Short latest version label.
  ///
  /// In en, this message translates to:
  /// **'Latest: {version}'**
  String ytEnginesLatestColon(String version);

  /// Status line when engine is up to date.
  ///
  /// In en, this message translates to:
  /// **'{version} • Up to date'**
  String ytEnginesUpToDateBullet(String version);

  /// Status badge showing installed and latest versions.
  ///
  /// In en, this message translates to:
  /// **'{installed} (latest: {latest})'**
  String ytEnginesInstalledWithLatest(String installed, String latest);

  /// Prefix for engine self-test result.
  ///
  /// In en, this message translates to:
  /// **'Test: {result}'**
  String ytEnginesTestPrefix(String result);

  /// Chip prefix showing engine installation source.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String ytEnginesSourcePrefix(String source);

  /// Badge for the top-priority engine.
  ///
  /// In en, this message translates to:
  /// **'#1 Primary'**
  String get ytEnginesPrimaryBadge;

  /// Button label to update engine to a specific version.
  ///
  /// In en, this message translates to:
  /// **'Update to {version}'**
  String ytEnginesUpdateTo(String version);

  /// Busy label while testing an engine.
  ///
  /// In en, this message translates to:
  /// **'Testing...'**
  String get ytEnginesTesting;

  /// Mobile button label to test an engine.
  ///
  /// In en, this message translates to:
  /// **'Test Engine'**
  String get ytEnginesTestEngine;

  /// Desktop button label to test an engine.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get ytEnginesTest;

  /// Busy label while checking updates.
  ///
  /// In en, this message translates to:
  /// **'Checking...'**
  String get ytEnginesChecking;

  /// Mobile button to check updates for one engine.
  ///
  /// In en, this message translates to:
  /// **'Check for Update'**
  String get ytEnginesCheckForUpdate;

  /// Desktop button to check updates for one engine.
  ///
  /// In en, this message translates to:
  /// **'Check Update'**
  String get ytEnginesCheckUpdate;

  /// Button to reinstall an engine.
  ///
  /// In en, this message translates to:
  /// **'Reinstall'**
  String get ytEnginesReinstall;

  /// Button to install an engine from local file.
  ///
  /// In en, this message translates to:
  /// **'Manual Install...'**
  String get ytEnginesManualInstall;

  /// Busy label while restarting an engine daemon.
  ///
  /// In en, this message translates to:
  /// **'Restarting...'**
  String get ytEnginesRestarting;

  /// Mobile button to restart engine daemon.
  ///
  /// In en, this message translates to:
  /// **'Restart Daemon'**
  String get ytEnginesRestartDaemon;

  /// Desktop button to restart engine daemon.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get ytEnginesRestart;

  /// Button label to copy engine file path.
  ///
  /// In en, this message translates to:
  /// **'Copy Path'**
  String get ytEnginesCopyPath;

  /// Tooltip showing the path that will be copied.
  ///
  /// In en, this message translates to:
  /// **'Copy path ({path})'**
  String ytEnginesCopyPathTooltip(String path);

  /// Header subtitle when engine updates are available.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 engine update is available to install.} other{{count} engine updates are available to install.}}'**
  String ytEnginesHeaderUpdatesSubtitle(int count);

  /// Header subtitle when no engine updates are available.
  ///
  /// In en, this message translates to:
  /// **'Inspect versions, update engines individually, repair runtimes, or install local binaries/JARs.'**
  String get ytEnginesHeaderIdleSubtitle;

  /// Button to reset engine fallback order.
  ///
  /// In en, this message translates to:
  /// **'Reset Default Order'**
  String get ytEnginesResetDefaultOrder;

  /// Button to check updates for all engines.
  ///
  /// In en, this message translates to:
  /// **'Check All for Updates'**
  String get ytEnginesCheckAllUpdates;

  /// Busy status for runtime actions.
  ///
  /// In en, this message translates to:
  /// **'Working...'**
  String get ytEnginesWorking;

  /// Status badge for missing engine or runtime.
  ///
  /// In en, this message translates to:
  /// **'Missing'**
  String get ytEnginesMissing;

  /// Button to repair an installed runtime.
  ///
  /// In en, this message translates to:
  /// **'Repair'**
  String get ytEnginesRepair;

  /// Source label for manually installed engine.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get ytEnginesSourceManual;

  /// Source label for bundled engine.
  ///
  /// In en, this message translates to:
  /// **'Bundled'**
  String get ytEnginesSourceBundled;

  /// Source label for managed engine.
  ///
  /// In en, this message translates to:
  /// **'Managed'**
  String get ytEnginesSourceManaged;

  /// Status pill when engine update is available.
  ///
  /// In en, this message translates to:
  /// **'Update Available'**
  String get ytEnginesStatusUpdateAvailable;

  /// Status pill for running engine daemon.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get ytEnginesStatusRunning;

  /// Status pill for ready engine.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get ytEnginesStatusReady;

  /// Status pill when Java/Node runtime is missing.
  ///
  /// In en, this message translates to:
  /// **'Runtime Missing'**
  String get ytEnginesStatusRuntimeMissing;

  /// Status pill for engine error.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get ytEnginesStatusError;

  /// Status pill for unsupported engine.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get ytEnginesStatusUnavailable;

  /// Downloads settings page title.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get downloadsTitle;

  /// Empty state on downloads page.
  ///
  /// In en, this message translates to:
  /// **'No downloads yet'**
  String get downloadsEmpty;

  /// Uppercase section header for active downloads.
  ///
  /// In en, this message translates to:
  /// **'DOWNLOADING'**
  String get downloadsDownloadingHeader;

  /// Uppercase section header for completed downloads.
  ///
  /// In en, this message translates to:
  /// **'DOWNLOADED'**
  String get downloadsDownloadedHeader;

  /// Status label for an active download.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get downloadsStatusDownloading;

  /// Status label for a queued download.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get downloadsStatusQueued;

  /// Tooltip to cancel an active download.
  ///
  /// In en, this message translates to:
  /// **'Cancel download'**
  String get downloadsCancelTooltip;

  /// Tooltip to remove a downloaded track.
  ///
  /// In en, this message translates to:
  /// **'Remove download'**
  String get downloadsRemoveTooltip;

  /// Title of cache deletion dialog.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get cacheDialogTitle;

  /// Subtitle of cache deletion dialog.
  ///
  /// In en, this message translates to:
  /// **'Choose what to remove'**
  String get cacheDialogSubtitle;

  /// Action to deselect all cache categories.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get cacheDialogClearAll;

  /// Action to select all cache categories.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get cacheDialogSelectAll;

  /// Delete button label with selected count.
  ///
  /// In en, this message translates to:
  /// **'Delete ({count})'**
  String cacheDialogDeleteCount(int count);

  /// Cache category title.
  ///
  /// In en, this message translates to:
  /// **'Streaming Audio Cache'**
  String get cacheCatAutoAudioTitle;

  /// Cache category subtitle with size in MB.
  ///
  /// In en, this message translates to:
  /// **'Cached while streaming · {size} MB'**
  String cacheCatAutoAudioSub(int size);

  /// Cache category title.
  ///
  /// In en, this message translates to:
  /// **'Offline Downloads'**
  String get cacheCatUserAudioTitle;

  /// Cache category subtitle with size in MB.
  ///
  /// In en, this message translates to:
  /// **'Saved offline tracks · {size} MB'**
  String cacheCatUserAudioSub(int size);

  /// Cache category title.
  ///
  /// In en, this message translates to:
  /// **'Artwork & Cover Images'**
  String get cacheCatArtworkTitle;

  /// Cache category subtitle.
  ///
  /// In en, this message translates to:
  /// **'Album art and thumbnails'**
  String get cacheCatArtworkSub;

  /// Cache category title.
  ///
  /// In en, this message translates to:
  /// **'Lyrics & Sync Offsets'**
  String get cacheCatLyricsTitle;

  /// Cache category subtitle.
  ///
  /// In en, this message translates to:
  /// **'Saved synced and plain lyrics'**
  String get cacheCatLyricsSub;

  /// Cache category title.
  ///
  /// In en, this message translates to:
  /// **'Metadata & Catalog Data'**
  String get cacheCatMetadataTitle;

  /// Cache category subtitle.
  ///
  /// In en, this message translates to:
  /// **'Cached playlists and track info'**
  String get cacheCatMetadataSub;

  /// Cache category title.
  ///
  /// In en, this message translates to:
  /// **'YouTube Audio Match Cache'**
  String get cacheCatYtLinkTitle;

  /// Cache category subtitle.
  ///
  /// In en, this message translates to:
  /// **'Saved track-to-video matches'**
  String get cacheCatYtLinkSub;

  /// Warning alert when clearing caches partially fails.
  ///
  /// In en, this message translates to:
  /// **'Some selected caches could not be deleted.'**
  String get cacheDeletePartialFailure;

  /// Success alert after clearing selected caches.
  ///
  /// In en, this message translates to:
  /// **'Selected caches cleared.'**
  String get cacheDeleteSuccess;

  /// Dialog/sheet title for trusted handoff devices.
  ///
  /// In en, this message translates to:
  /// **'Trusted Devices'**
  String get trustedDevicesTitle;

  /// Empty state for trusted devices dialog.
  ///
  /// In en, this message translates to:
  /// **'No trusted devices yet.'**
  String get trustedDevicesEmpty;

  /// Timestamp label when a device was trusted.
  ///
  /// In en, this message translates to:
  /// **'Trusted: {dateTime}'**
  String trustedDevicesTrustedAt(String dateTime);

  /// Timestamp label for last connection from a trusted device.
  ///
  /// In en, this message translates to:
  /// **'Last connection: {dateTime}'**
  String trustedDevicesLastConnection(String dateTime);

  /// Confirm dialog title to forget a trusted device.
  ///
  /// In en, this message translates to:
  /// **'Forget device?'**
  String get trustedDevicesForgetTitle;

  /// Confirm dialog body to forget a trusted device.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from trusted devices?'**
  String trustedDevicesForgetBody(String name);

  /// Button label to forget a trusted device.
  ///
  /// In en, this message translates to:
  /// **'Forget'**
  String get trustedDevicesForget;

  /// Success alert after authenticating with an auth cartridge.
  ///
  /// In en, this message translates to:
  /// **'Successfully authenticated with {name}!'**
  String settingsAuthSuccess(String name);

  /// Success alert after logging out.
  ///
  /// In en, this message translates to:
  /// **'Logged out successfully'**
  String get settingsLoggedOut;

  /// Title of desktop YouTube Music login dialog.
  ///
  /// In en, this message translates to:
  /// **'YouTube Music Login'**
  String get settingsYtLoginTitle;

  /// Prompt text in YouTube Music login dialog.
  ///
  /// In en, this message translates to:
  /// **'Choose how you want to sign in to YouTube Music:'**
  String get settingsYtLoginChoose;

  /// Button to sign into YouTube Music via webview.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Webview'**
  String get settingsYtSignInWebview;

  /// Button to import YouTube Music cookies.
  ///
  /// In en, this message translates to:
  /// **'Import Cookies / Session'**
  String get settingsYtImportCookiesBtn;

  /// Success alert after connecting YouTube Music.
  ///
  /// In en, this message translates to:
  /// **'Successfully connected to YouTube Music!'**
  String get settingsYtConnected;

  /// Error alert when YouTube login fails.
  ///
  /// In en, this message translates to:
  /// **'YouTube login failed: {error}'**
  String settingsYtLoginFailed(String error);

  /// Dialog title for importing YouTube cookies.
  ///
  /// In en, this message translates to:
  /// **'Import YouTube Cookies'**
  String get settingsYtImportCookiesTitle;

  /// Instructions for pasting YouTube cookies.
  ///
  /// In en, this message translates to:
  /// **'Paste your YouTube cookies (e.g. \"SAPISID=...; SID=...\" or multi-line \"SAPISID: ...\"):'**
  String get settingsYtImportCookiesPrompt;

  /// Warning when pasted cookie text is empty/invalid.
  ///
  /// In en, this message translates to:
  /// **'No valid cookies found in text'**
  String get settingsYtNoValidCookies;

  /// Error when cookie authentication fails.
  ///
  /// In en, this message translates to:
  /// **'Could not authenticate with provided cookies'**
  String get settingsYtInvalidCookies;

  /// Success alert after disconnecting YouTube Music.
  ///
  /// In en, this message translates to:
  /// **'Disconnected from YouTube Music'**
  String get settingsYtDisconnected;

  /// Confirmation body for permanently deleting a playlist.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete the playlist and its thumbnail. This cannot be undone.'**
  String get settingsDeletePermanentBody;

  /// Dialog title to unhide a hidden cartridge playlist.
  ///
  /// In en, this message translates to:
  /// **'Unhide Cartridge Playlist'**
  String get settingsUnhidePlaylistTitle;

  /// Text field label for cartridge playlist ID.
  ///
  /// In en, this message translates to:
  /// **'Cartridge playlist ID'**
  String get settingsUnhidePlaylistLabel;

  /// Hint text for cartridge playlist ID.
  ///
  /// In en, this message translates to:
  /// **'e.g. spotify:playlist:... or playlist ID'**
  String get settingsUnhidePlaylistHint;

  /// Warning when unhide ID field is empty.
  ///
  /// In en, this message translates to:
  /// **'No ID entered'**
  String get settingsNoIdEntered;

  /// Success alert after unhiding a cartridge playlist ID.
  ///
  /// In en, this message translates to:
  /// **'Cartridge ID unhidden - open cartridge playlist to restore'**
  String get settingsCartridgeIdUnhidden;

  /// Dialog title for selecting paused background widgets.
  ///
  /// In en, this message translates to:
  /// **'Paused Background Widgets'**
  String get settingsPausedWidgetsTitle;

  /// Explanation of paused background widgets.
  ///
  /// In en, this message translates to:
  /// **'Selected widgets are paused or throttled when the app is not in focus.\nThis saves CPU performance while you\'\'re doing other things, like gaming or streaming.\nIf you want some widgets to stay fully active (for example on a multi-monitor setup), uncheck them below.'**
  String get settingsPausedWidgetsBody;

  /// Error alert when opening cache folder fails.
  ///
  /// In en, this message translates to:
  /// **'Could not open cache folder: {error}'**
  String settingsOpenCacheFolderError(String error);

  /// Success alert after linking Discord.
  ///
  /// In en, this message translates to:
  /// **'Connected to Discord!'**
  String get settingsDiscordConnected;

  /// Error alert when Discord connection fails.
  ///
  /// In en, this message translates to:
  /// **'Discord connection failed: {error}'**
  String settingsDiscordConnectFailed(String error);

  /// Success alert after unlinking Discord.
  ///
  /// In en, this message translates to:
  /// **'Disconnected from Discord'**
  String get settingsDiscordDisconnected;

  /// Error alert when disconnecting Discord fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to disconnect Discord: {error}'**
  String settingsDiscordDisconnectFailed(String error);

  /// Discord connection status badge: Paused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get settingsDiscordStatusPaused;

  /// Discord connection status badge: Connected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get settingsDiscordStatusConnected;

  /// Discord connection status badge: Connecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get settingsDiscordStatusConnecting;

  /// Discord connection status badge: Offline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get settingsDiscordStatusOffline;

  /// Discord connection status badge: Idle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get settingsDiscordStatusIdle;

  /// Subtitle for Discord card when unlinked.
  ///
  /// In en, this message translates to:
  /// **'Share what you are listening to on Discord'**
  String get settingsDiscordShareSubtitle;

  /// Short subtitle for mobile Discord card when unlinked.
  ///
  /// In en, this message translates to:
  /// **'Share listening activity on Discord'**
  String get settingsDiscordShareMobileSubtitle;

  /// Banner shown on desktop when Discord session expired.
  ///
  /// In en, this message translates to:
  /// **'Account disconnected. Reconnect to resume sharing your listening activity.'**
  String get settingsDiscordExpiredBanner;

  /// Short status line on mobile when Discord session expired.
  ///
  /// In en, this message translates to:
  /// **'Session expired · Reconnect to resume'**
  String get settingsDiscordExpiredShort;

  /// Status line while Discord authorization is in progress.
  ///
  /// In en, this message translates to:
  /// **'Authorizing...'**
  String get settingsDiscordAuthorizing;

  /// Toggle title for Discord rich presence.
  ///
  /// In en, this message translates to:
  /// **'Share listening activity'**
  String get settingsDiscordActivityTitle;

  /// Desktop subtitle for Discord rich presence toggle.
  ///
  /// In en, this message translates to:
  /// **'Display your current track and progress on your Discord profile'**
  String get settingsDiscordActivitySubtitle;

  /// Mobile subtitle for Discord rich presence toggle.
  ///
  /// In en, this message translates to:
  /// **'Show current track on your profile'**
  String get settingsDiscordActivityMobileSubtitle;

  /// Mobile button to reconnect Discord.
  ///
  /// In en, this message translates to:
  /// **'Reconnect Discord'**
  String get settingsDiscordReconnectMobile;

  /// Mobile button to disconnect Discord.
  ///
  /// In en, this message translates to:
  /// **'Disconnect Discord'**
  String get settingsDiscordDisconnectMobile;

  /// Short mobile subtitle for LAN Connect toggle.
  ///
  /// In en, this message translates to:
  /// **'Hand off playback on local network'**
  String get settingsLanHandOffShort;

  /// Short mobile subtitle when no trusted devices are saved.
  ///
  /// In en, this message translates to:
  /// **'Auto-allowed handoff devices'**
  String get settingsTrustedAutoAllowed;

  /// Device count subtitle on mobile Connections settings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 device} other{{count} devices}}'**
  String settingsDeviceCount(int count);

  /// Short mobile subtitle for scrobbling toggle.
  ///
  /// In en, this message translates to:
  /// **'Sync listening history and now-playing activity'**
  String get settingsScrobblingShortSub;

  /// Subtitle inside mobile streaming quality picker sheet.
  ///
  /// In en, this message translates to:
  /// **'Falls back to highest available if unsupported.'**
  String get settingsQualityFallbackNote;

  /// Subtitle inside mobile DJ provider picker sheet.
  ///
  /// In en, this message translates to:
  /// **'Auto-selects the highest-priority available DJ cartridge.'**
  String get settingsDjAutoSelectNote;

  /// Short mobile subtitle for keep position toggle.
  ///
  /// In en, this message translates to:
  /// **'Resume where you left off'**
  String get settingsKeepPositionShort;

  /// Short mobile subtitle for gapless playback toggle.
  ///
  /// In en, this message translates to:
  /// **'Remove silence between tracks'**
  String get settingsGaplessShort;

  /// Short mobile subtitle for crossfade toggle.
  ///
  /// In en, this message translates to:
  /// **'Fade between tracks'**
  String get settingsCrossfadeShort;

  /// Toggle title for loudness normalization.
  ///
  /// In en, this message translates to:
  /// **'Loudness normalization'**
  String get settingsLoudnessTitle;

  /// Short mobile subtitle for loudness normalization toggle.
  ///
  /// In en, this message translates to:
  /// **'Keep perceived volume consistent'**
  String get settingsLoudnessShort;

  /// Short mobile subtitle for equalizer toggle.
  ///
  /// In en, this message translates to:
  /// **'5-band graphic equalizer curve'**
  String get settingsEqualizerShort;

  /// Short mobile subtitle for auto-skip DJ voice.
  ///
  /// In en, this message translates to:
  /// **'Skip spoken intros while keeping chat transcripts'**
  String get settingsAutoSkipDjShort;

  /// Android background playback row title.
  ///
  /// In en, this message translates to:
  /// **'Background playback'**
  String get settingsBackgroundPlaybackTitle;

  /// Android status when battery optimization is disabled.
  ///
  /// In en, this message translates to:
  /// **'Unrestricted battery enabled'**
  String get settingsBatteryUnrestricted;

  /// Android prompt to allow unrestricted battery usage.
  ///
  /// In en, this message translates to:
  /// **'Allow unrestricted battery usage'**
  String get settingsBatteryAllow;

  /// Short Allow button label.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get settingsAllow;

  /// Storage usage summary line.
  ///
  /// In en, this message translates to:
  /// **'{used} MB of {max} MB used'**
  String settingsStorageUsedOf(int used, int max);

  /// Track count label.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 track} other{{count} tracks}}'**
  String settingsTracksCount(int count);

  /// Storage legend label for downloaded tracks.
  ///
  /// In en, this message translates to:
  /// **'Downloaded ({size} MB)'**
  String settingsLegendDownloaded(int size);

  /// Storage legend label for auto-cached tracks.
  ///
  /// In en, this message translates to:
  /// **'Cached ({size} MB)'**
  String settingsLegendCached(int size);

  /// Storage legend label for free cache space.
  ///
  /// In en, this message translates to:
  /// **'Free ({size} MB)'**
  String settingsLegendFree(int size);

  /// Banner when audio cache limit is reached.
  ///
  /// In en, this message translates to:
  /// **'Cache limit reached. Auto-caching is paused to protect downloads.'**
  String get settingsStorageFullBanner;

  /// Banner when audio cache is nearly full.
  ///
  /// In en, this message translates to:
  /// **'Storage is nearly full. Oldest cached tracks will be pruned.'**
  String get settingsStorageWarningBanner;

  /// Subtitle showing count of downloaded tracks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 downloaded track} other{{count} downloaded tracks}}'**
  String settingsDownloadedTracksCount(int count);

  /// Short mobile subtitle for clear cache row.
  ///
  /// In en, this message translates to:
  /// **'Free up cached audio'**
  String get settingsClearCacheShort;

  /// Short mobile subtitle for auto-cache toggle.
  ///
  /// In en, this message translates to:
  /// **'Save tracks as you listen'**
  String get settingsAutoCacheShort;

  /// Short mobile subtitle for network-only toggle.
  ///
  /// In en, this message translates to:
  /// **'Stream only, disable caching'**
  String get settingsNetworkOnlyShort;

  /// Slider title for pre-caching upcoming tracks.
  ///
  /// In en, this message translates to:
  /// **'Pre-cache next tracks'**
  String get settingsPreCacheNextTitle;

  /// Section header for trashed playlists.
  ///
  /// In en, this message translates to:
  /// **'Trash'**
  String get settingsTrashSection;

  /// Empty state for trashed playlists.
  ///
  /// In en, this message translates to:
  /// **'No trashed playlists'**
  String get settingsNoTrashedPlaylists;

  /// Success alert after restoring a trashed playlist.
  ///
  /// In en, this message translates to:
  /// **'Playlist restored'**
  String get settingsPlaylistRestored;

  /// Short mobile subtitle for debug mode toggle.
  ///
  /// In en, this message translates to:
  /// **'Show debug tools and menus'**
  String get settingsDebugShort;

  /// Short mobile subtitle for auto-register cartridges toggle.
  ///
  /// In en, this message translates to:
  /// **'Register cartridges from local repo automatically'**
  String get settingsAutoRegisterShort;

  /// Short mobile subtitle for bypass minimum version toggle. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Allow cartridges requiring a newer wisp version'**
  String get settingsBypassMinVersionShort;

  /// Debug section header in Developer settings.
  ///
  /// In en, this message translates to:
  /// **'Debug'**
  String get settingsDebugGroup;

  /// Morning greeting on home screen. Split by time of day for gendered languages like Portuguese (Bom dia).
  ///
  /// In en, this message translates to:
  /// **'Good morning, {name}'**
  String homeGreetingMorning(String name);

  /// Afternoon greeting on home screen. Split by time of day for gendered languages like Portuguese (Boa tarde).
  ///
  /// In en, this message translates to:
  /// **'Good afternoon, {name}'**
  String homeGreetingAfternoon(String name);

  /// Evening greeting on home screen. Split by time of day for gendered languages like Portuguese (Boa noite).
  ///
  /// In en, this message translates to:
  /// **'Good evening, {name}'**
  String homeGreetingEvening(String name);

  /// Late-night greeting on home screen (Boa noite).
  ///
  /// In en, this message translates to:
  /// **'Good night, {name}'**
  String homeGreetingNight(String name);

  /// Casual greeting on home screen.
  ///
  /// In en, this message translates to:
  /// **'Heya, {name}!'**
  String homeGreetingHeya(String name);

  /// Casual returning greeting on home screen.
  ///
  /// In en, this message translates to:
  /// **'Great to see you again!'**
  String get homeGreetingGreatToSeeYou;

  /// Casual returning greeting on home screen.
  ///
  /// In en, this message translates to:
  /// **'Welcome back!'**
  String get homeGreetingWelcomeBack;

  /// Casual returning greeting on home screen.
  ///
  /// In en, this message translates to:
  /// **'Missed you!'**
  String get homeGreetingMissedYou;

  /// Fallback display name in greetings when username is missing.
  ///
  /// In en, this message translates to:
  /// **'user'**
  String get homeGreetingUserFallback;

  /// Home screen heading.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeTitle;

  /// Home section heading for recently played items.
  ///
  /// In en, this message translates to:
  /// **'Recently Played'**
  String get homeRecentlyPlayed;

  /// Short home section heading for recent items.
  ///
  /// In en, this message translates to:
  /// **'Recents'**
  String get homeRecents;

  /// Original style home section heading.
  ///
  /// In en, this message translates to:
  /// **'Pick up where you left off'**
  String get homePickUpWhereLeftOff;

  /// Empty state message when no metadata cartridge is enabled.
  ///
  /// In en, this message translates to:
  /// **'No metadata cartridge is enabled.'**
  String get homeNoMetadataCartridge;

  /// Heading when active cartridge does not support home feed.
  ///
  /// In en, this message translates to:
  /// **'Home feed not supported'**
  String get homeUnsupportedTitle;

  /// Body copy when active cartridge does not support home feed.
  ///
  /// In en, this message translates to:
  /// **'{name} does not support a personalized home feed. You can still search for and play tracks, or switch your primary metadata cartridge in Settings.'**
  String homeUnsupportedBody(String name);

  /// Fallback cartridge label.
  ///
  /// In en, this message translates to:
  /// **'The active cartridge'**
  String get homeActiveCartridgeFallback;

  /// Fallback music service label.
  ///
  /// In en, this message translates to:
  /// **'music service'**
  String get homeMusicServiceFallback;

  /// Button to navigate to Search.
  ///
  /// In en, this message translates to:
  /// **'Go to Search'**
  String get homeGoToSearch;

  /// Button to open Settings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get homeOpenSettings;

  /// Heading when user is not logged into metadata cartridge.
  ///
  /// In en, this message translates to:
  /// **'Not connected to {name}'**
  String homeNotConnectedTitle(String name);

  /// Body copy when user is not logged into metadata cartridge.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {name} in Settings to view your personalized home feed.'**
  String homeNotConnectedBody(String name);

  /// Error alert when home data fails to load.
  ///
  /// In en, this message translates to:
  /// **'Failed to load data: {error}'**
  String homeFailedToLoad(String error);

  /// Short Library heading.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get libraryTitle;

  /// Full Library heading.
  ///
  /// In en, this message translates to:
  /// **'Your Library'**
  String get libraryYourLibrary;

  /// Library filter chip: All.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get libraryAll;

  /// Library filter chip: Playlists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get libraryPlaylists;

  /// Library filter chip: Albums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get libraryAlbums;

  /// Library filter chip: Artists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get libraryArtists;

  /// Library filter chip: Podcasts.
  ///
  /// In en, this message translates to:
  /// **'Podcasts'**
  String get libraryPodcasts;

  /// Tooltip for Listening Habits button.
  ///
  /// In en, this message translates to:
  /// **'Listening Habits'**
  String get libraryHabitsTooltip;

  /// Tooltip for refreshing library.
  ///
  /// In en, this message translates to:
  /// **'Refresh library'**
  String get libraryRefreshTooltip;

  /// Tooltip for library sort menu.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get librarySortTooltip;

  /// Library sort option: Recent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get librarySortRecent;

  /// Library sort option: Recently added.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get librarySortRecentlyAdded;

  /// Library sort option: Alphabetical.
  ///
  /// In en, this message translates to:
  /// **'Alphabetical'**
  String get librarySortAlphabetical;

  /// Tooltip for create playlist/folder menu.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get libraryCreateTooltip;

  /// Empty state when library has no items.
  ///
  /// In en, this message translates to:
  /// **'Your library is empty'**
  String get libraryEmptyAll;

  /// Empty state for playlists filter.
  ///
  /// In en, this message translates to:
  /// **'No playlists in your library'**
  String get libraryEmptyPlaylists;

  /// Empty state for albums filter.
  ///
  /// In en, this message translates to:
  /// **'No saved albums in your library'**
  String get libraryEmptyAlbums;

  /// Empty state for artists filter.
  ///
  /// In en, this message translates to:
  /// **'No followed artists in your library'**
  String get libraryEmptyArtists;

  /// Empty state for podcasts filter.
  ///
  /// In en, this message translates to:
  /// **'No saved podcasts in your library'**
  String get libraryEmptyPodcasts;

  /// Error heading on Library screen.
  ///
  /// In en, this message translates to:
  /// **'Failed to load'**
  String get libraryFailedToLoad;

  /// Placeholder text inside search bar.
  ///
  /// In en, this message translates to:
  /// **'What do you want to listen to?'**
  String get searchInputHint;

  /// Error message when searching with all metadata cartridges disabled.
  ///
  /// In en, this message translates to:
  /// **'All metadata cartridges are disabled in Preferences.'**
  String get searchDisabledError;

  /// Empty state when search returns no results.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get searchNoResults;

  /// Section heading for top search result.
  ///
  /// In en, this message translates to:
  /// **'Best Match'**
  String get searchBestMatch;

  /// Empty state for a specific search result category.
  ///
  /// In en, this message translates to:
  /// **'No {tab} found'**
  String searchNoTabResults(String tab);

  /// Empty card when there is no best match.
  ///
  /// In en, this message translates to:
  /// **'No best match'**
  String get searchNoBestMatch;

  /// Empty card when there is no top result.
  ///
  /// In en, this message translates to:
  /// **'No top result'**
  String get searchNoTopResult;

  /// Empty card when there are no song matches.
  ///
  /// In en, this message translates to:
  /// **'No songs found'**
  String get searchNoSongsFound;

  /// Search tab: Tracks.
  ///
  /// In en, this message translates to:
  /// **'Tracks'**
  String get searchTabTracks;

  /// Search tab: Episodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get searchTabEpisodes;

  /// Desktop search section heading.
  ///
  /// In en, this message translates to:
  /// **'Podcasts & Shows'**
  String get searchPodcastsAndShows;

  /// Desktop search section heading for songs.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get searchSongs;

  /// Collapse button label.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get searchShowLess;

  /// Expand button label.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get searchSeeAll;

  /// Heading for recent search history on mobile.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get searchRecentSearches;

  /// Placeholder prompt before entering a search query.
  ///
  /// In en, this message translates to:
  /// **'Search for songs, artists, albums, or playlists'**
  String get searchPrompt;

  /// Generic error heading on search screen.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get searchSomethingWentWrong;

  /// Error snackbar when saving/unsaving a show or episode fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to update saved state: {error}'**
  String showFailedToUpdateSaved(String error);

  /// Success alert after copying show share URL.
  ///
  /// In en, this message translates to:
  /// **'Show link copied to clipboard'**
  String get showLinkCopied;

  /// Error heading when loading a show fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load show'**
  String get showFailedToLoad;

  /// Content type label for audiobooks.
  ///
  /// In en, this message translates to:
  /// **'Audiobook'**
  String get showKindAudiobook;

  /// Content type label for podcasts.
  ///
  /// In en, this message translates to:
  /// **'Podcast'**
  String get showKindPodcast;

  /// Button label when already following a show/artist.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get showFollowing;

  /// Button label to follow a show/artist.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get showFollow;

  /// Button label to play show trailer.
  ///
  /// In en, this message translates to:
  /// **'Trailer'**
  String get showTrailer;

  /// Tooltip for share show button.
  ///
  /// In en, this message translates to:
  /// **'Share show'**
  String get showShareTooltip;

  /// Expand description button label.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get showShowMore;

  /// Heading for audiobook chapters list.
  ///
  /// In en, this message translates to:
  /// **'Chapters ({count})'**
  String showChaptersCount(int count);

  /// Heading for podcast episodes list.
  ///
  /// In en, this message translates to:
  /// **'All Episodes ({count})'**
  String showAllEpisodesCount(int count);

  /// Episode sort option: Newest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get showSortNewest;

  /// Episode sort option: Oldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get showSortOldest;

  /// Button to load next page of podcast episodes.
  ///
  /// In en, this message translates to:
  /// **'Load more episodes'**
  String get showLoadMoreEpisodes;

  /// Success alert after copying episode share URL.
  ///
  /// In en, this message translates to:
  /// **'Episode link copied to clipboard'**
  String get episodeLinkCopied;

  /// Error heading when loading an episode fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load episode'**
  String get episodeFailedToLoad;

  /// Generic Pause button label.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get episodePause;

  /// Resume episode button label.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get episodeResume;

  /// Generic Play button label.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get episodePlay;

  /// Button to mark episode played.
  ///
  /// In en, this message translates to:
  /// **'Mark played'**
  String get episodeMarkPlayed;

  /// Tooltip to remove saved episode from library.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get episodeRemoveFromLibrary;

  /// Tooltip to save episode to library.
  ///
  /// In en, this message translates to:
  /// **'Save episode'**
  String get episodeSave;

  /// Tooltip to share episode.
  ///
  /// In en, this message translates to:
  /// **'Share episode'**
  String get episodeShareTooltip;

  /// Remaining duration label on episode progress bar.
  ///
  /// In en, this message translates to:
  /// **'{duration} left'**
  String episodeTimeLeft(String duration);

  /// Heading for episode description section.
  ///
  /// In en, this message translates to:
  /// **'Episode Description'**
  String get episodeDescriptionHeading;

  /// Heading for episode transcript section.
  ///
  /// In en, this message translates to:
  /// **'Transcript'**
  String get episodeTranscriptHeading;

  /// Badge indicating transcript was provided by creator.
  ///
  /// In en, this message translates to:
  /// **'Creator provided'**
  String get episodeCreatorProvided;

  /// Fallback track title on audio alternatives page.
  ///
  /// In en, this message translates to:
  /// **'Current Track'**
  String get alternativesCurrentTrack;

  /// Error when no audio cartridge is selected.
  ///
  /// In en, this message translates to:
  /// **'No audio cartridge selected'**
  String get alternativesNoCartridge;

  /// Error when selected audio cartridge is missing.
  ///
  /// In en, this message translates to:
  /// **'Cartridge \"{id}\" not found'**
  String alternativesCartridgeNotFound(String id);

  /// Dialog title for entering a custom audio media ID.
  ///
  /// In en, this message translates to:
  /// **'Custom {id} Media ID'**
  String alternativesCustomIdTitle(String id);

  /// Dialog instructions for entering a custom audio media ID.
  ///
  /// In en, this message translates to:
  /// **'Enter a custom media/track ID for cartridge \"{id}\". Leave empty to clear mapping.'**
  String alternativesCustomIdPrompt(String id);

  /// AppBar title on audio alternatives page.
  ///
  /// In en, this message translates to:
  /// **'Search Audio Alternatives'**
  String get alternativesPageTitle;

  /// Badge when track audio mapping is manually overridden.
  ///
  /// In en, this message translates to:
  /// **'Manual Override'**
  String get alternativesManualOverride;

  /// Badge when track has an automatic audio mapping.
  ///
  /// In en, this message translates to:
  /// **'Mapped'**
  String get alternativesMapped;

  /// Row title to enter a manual audio media ID.
  ///
  /// In en, this message translates to:
  /// **'Use manual ID'**
  String get alternativesUseManualId;

  /// Row subtitle to enter a manual audio media ID.
  ///
  /// In en, this message translates to:
  /// **'Enter a custom {id} media ID manually'**
  String alternativesUseManualIdSub(String id);

  /// Accessibility label for candidate artwork.
  ///
  /// In en, this message translates to:
  /// **'Artwork for {title}'**
  String alternativesArtworkLabel(String title);

  /// Confirmation dialog title to clear listening habits.
  ///
  /// In en, this message translates to:
  /// **'Clear listening history?'**
  String get habitsClearTitle;

  /// Confirmation dialog body to clear listening habits.
  ///
  /// In en, this message translates to:
  /// **'This will permanently remove all recorded listening habits and reset your streaks and DJ profile progress.'**
  String get habitsClearBody;

  /// Confirm button label to clear listening history.
  ///
  /// In en, this message translates to:
  /// **'Clear history'**
  String get habitsClearAction;

  /// Success alert after clearing listening history.
  ///
  /// In en, this message translates to:
  /// **'Listening history cleared'**
  String get habitsCleared;

  /// Subtitle on Listening Habits screen.
  ///
  /// In en, this message translates to:
  /// **'Your plays, streaks, and taste profile'**
  String get habitsSubtitle;

  /// Short Clear button label.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get habitsClearShort;

  /// Empty state heading when selected range has no plays.
  ///
  /// In en, this message translates to:
  /// **'No plays recorded for {range}'**
  String habitsEmptyRangeTitle(String range);

  /// Empty state heading when user has no history.
  ///
  /// In en, this message translates to:
  /// **'Start listening to build your habits'**
  String get habitsEmptyAllTitle;

  /// Empty state body suggesting All time range.
  ///
  /// In en, this message translates to:
  /// **'Try switching to All time to view older listening history.'**
  String get habitsEmptyRangeBody;

  /// Empty state body encouraging playback.
  ///
  /// In en, this message translates to:
  /// **'Finish songs to unlock play stats, streaks, charts, and personalized DJ recommendations.'**
  String get habitsEmptyAllBody;

  /// Button to switch habits filter to all time.
  ///
  /// In en, this message translates to:
  /// **'Show all time'**
  String get habitsShowAllTime;

  /// KPI label: Total Plays.
  ///
  /// In en, this message translates to:
  /// **'Total Plays'**
  String get habitsTotalPlays;

  /// Hint under Total Plays showing excluded imported records.
  ///
  /// In en, this message translates to:
  /// **'{count} imported excluded'**
  String habitsImportedExcluded(int count);

  /// KPI label: Listening Time.
  ///
  /// In en, this message translates to:
  /// **'Listening Time'**
  String get habitsListeningTime;

  /// KPI label: Unique Tracks.
  ///
  /// In en, this message translates to:
  /// **'Unique Tracks'**
  String get habitsUniqueTracks;

  /// Artist count hint under Unique Tracks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 artist} other{{count} artists}}'**
  String habitsArtistsCount(int count);

  /// KPI label: Day Streak.
  ///
  /// In en, this message translates to:
  /// **'Day Streak'**
  String get habitsDayStreak;

  /// Best streak hint under Day Streak.
  ///
  /// In en, this message translates to:
  /// **'Best {days}d'**
  String habitsBestStreak(int days);

  /// KPI label: DJ Readiness.
  ///
  /// In en, this message translates to:
  /// **'DJ Readiness'**
  String get habitsDjReadiness;

  /// Hint when DJ profile needs more tracks.
  ///
  /// In en, this message translates to:
  /// **'Keep listening'**
  String get habitsKeepListening;

  /// Activity chart title: weekday distribution.
  ///
  /// In en, this message translates to:
  /// **'By Day of Week'**
  String get habitsByWeekdayTitle;

  /// Activity chart subtitle: weekday distribution.
  ///
  /// In en, this message translates to:
  /// **'Completed plays across weekdays'**
  String get habitsByWeekdaySub;

  /// Activity chart title: hour distribution.
  ///
  /// In en, this message translates to:
  /// **'By Time of Day'**
  String get habitsByHourTitle;

  /// Activity chart subtitle: hour distribution.
  ///
  /// In en, this message translates to:
  /// **'Local hour distribution'**
  String get habitsByHourSub;

  /// Short weekday label: Monday.
  ///
  /// In en, this message translates to:
  /// **'Mon'**
  String get habitsWeekdayMon;

  /// Short weekday label: Tuesday.
  ///
  /// In en, this message translates to:
  /// **'Tue'**
  String get habitsWeekdayTue;

  /// Short weekday label: Wednesday.
  ///
  /// In en, this message translates to:
  /// **'Wed'**
  String get habitsWeekdayWed;

  /// Short weekday label: Thursday.
  ///
  /// In en, this message translates to:
  /// **'Thu'**
  String get habitsWeekdayThu;

  /// Short weekday label: Friday.
  ///
  /// In en, this message translates to:
  /// **'Fri'**
  String get habitsWeekdayFri;

  /// Short weekday label: Saturday.
  ///
  /// In en, this message translates to:
  /// **'Sat'**
  String get habitsWeekdaySat;

  /// Short weekday label: Sunday.
  ///
  /// In en, this message translates to:
  /// **'Sun'**
  String get habitsWeekdaySun;

  /// Section title: Top Artists.
  ///
  /// In en, this message translates to:
  /// **'Top Artists'**
  String get habitsTopArtists;

  /// Empty text for Top Artists card.
  ///
  /// In en, this message translates to:
  /// **'No artists yet'**
  String get habitsNoArtistsYet;

  /// Section title: Top Tracks.
  ///
  /// In en, this message translates to:
  /// **'Top Tracks'**
  String get habitsTopTracks;

  /// Empty text for Top Tracks card.
  ///
  /// In en, this message translates to:
  /// **'No tracks yet'**
  String get habitsNoTracksYet;

  /// Section title: Top Albums.
  ///
  /// In en, this message translates to:
  /// **'Top Albums'**
  String get habitsTopAlbums;

  /// Empty text for Top Albums card.
  ///
  /// In en, this message translates to:
  /// **'No albums yet'**
  String get habitsNoAlbumsYet;

  /// Section title: Top Genres.
  ///
  /// In en, this message translates to:
  /// **'Top Genres'**
  String get habitsTopGenres;

  /// Empty text for Top Genres card.
  ///
  /// In en, this message translates to:
  /// **'No genre metadata yet'**
  String get habitsNoGenresYet;

  /// Section title: Recent History.
  ///
  /// In en, this message translates to:
  /// **'Recent History'**
  String get habitsRecentHistory;

  /// Empty text for Recent History card.
  ///
  /// In en, this message translates to:
  /// **'No completed plays in this range'**
  String get habitsNoRecentPlays;

  /// Artist page top tracks heading.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get artistPopular;

  /// Artist page rail featuring playlists with the artist.
  ///
  /// In en, this message translates to:
  /// **'Featuring {name}'**
  String artistFeaturing(String name);

  /// Artist page rail for albums artist appears on.
  ///
  /// In en, this message translates to:
  /// **'Appears on'**
  String get artistAppearsOn;

  /// Accessibility label for artist photo.
  ///
  /// In en, this message translates to:
  /// **'Photo of {name}'**
  String artistPhotoLabel(String name);

  /// Tooltip for previous gallery image.
  ///
  /// In en, this message translates to:
  /// **'Previous image'**
  String get artistPrevImage;

  /// Tooltip for next gallery image.
  ///
  /// In en, this message translates to:
  /// **'Next image'**
  String get artistNextImage;

  /// Tooltip when play/shuffle action is disabled in DJ mode.
  ///
  /// In en, this message translates to:
  /// **'Unavailable in DJ mode'**
  String get artistUnavailableInDj;

  /// Menu label to unfollow artist.
  ///
  /// In en, this message translates to:
  /// **'Unfollow'**
  String get artistUnfollow;

  /// Menu label to download metadata.
  ///
  /// In en, this message translates to:
  /// **'Download Metadata'**
  String get artistDownloadMetadata;

  /// Menu label to share item.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get artistShare;

  /// Debug menu label to inspect element.
  ///
  /// In en, this message translates to:
  /// **'Inspect Element'**
  String get artistInspectElement;

  /// Dialog title for inspecting artist.
  ///
  /// In en, this message translates to:
  /// **'Inspect Artist'**
  String get artistInspectTitle;

  /// Hint/tooltip for filtering tracks in a playlist/album.
  ///
  /// In en, this message translates to:
  /// **'Filter in list'**
  String get listFilterInList;

  /// Tooltip to clear list filter.
  ///
  /// In en, this message translates to:
  /// **'Clear filter'**
  String get listClearFilter;

  /// Hint text for searching inside a playlist or album.
  ///
  /// In en, this message translates to:
  /// **'Search in list...'**
  String get listSearchInList;

  /// Tooltip for sort menu inside a list.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get listSortBy;

  /// Button label: Shuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get listShuffle;

  /// Tooltip: Repeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get listRepeat;

  /// Button label: Refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get listRefresh;

  /// Button label when track is already added.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get listAdded;

  /// Short Add button label.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get listAdd;

  /// Button/menu label: Download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get listDownload;

  /// Menu label to download audio.
  ///
  /// In en, this message translates to:
  /// **'Download Audio'**
  String get listDownloadAudio;

  /// Menu label for playlist not inside a folder.
  ///
  /// In en, this message translates to:
  /// **'No Folder'**
  String get listNoFolder;

  /// Menu label to add item to queue.
  ///
  /// In en, this message translates to:
  /// **'Add to Queue'**
  String get listAddToQueue;

  /// Menu label to add item to DJ tastes.
  ///
  /// In en, this message translates to:
  /// **'Add to Tastes'**
  String get listAddToTastes;

  /// Menu label to edit playlist details.
  ///
  /// In en, this message translates to:
  /// **'Edit Details'**
  String get listEditDetails;

  /// Menu label to move playlist to a folder.
  ///
  /// In en, this message translates to:
  /// **'Move to Folder'**
  String get listMoveToFolder;

  /// Menu label to remove album from library.
  ///
  /// In en, this message translates to:
  /// **'Remove from Library'**
  String get listRemoveFromLibrary;

  /// Menu label to add album to library.
  ///
  /// In en, this message translates to:
  /// **'Add to Library'**
  String get listAddToLibrary;

  /// Debug dialog title for inspecting playlist.
  ///
  /// In en, this message translates to:
  /// **'Inspect Playlist'**
  String get listInspectPlaylist;

  /// Debug dialog title for inspecting album.
  ///
  /// In en, this message translates to:
  /// **'Inspect Album'**
  String get listInspectAlbum;

  /// Menu label to remove a track from a playlist.
  ///
  /// In en, this message translates to:
  /// **'Remove from this playlist'**
  String get listRemoveFromPlaylist;

  /// Track list sort option: Title.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get listSortTitle;

  /// Track list sort option: Artist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get listSortArtist;

  /// Track list sort option: Album.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get listSortAlbum;

  /// Track list sort option: Date added.
  ///
  /// In en, this message translates to:
  /// **'Date added'**
  String get listSortDateAdded;

  /// Track list sort option: Duration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get listSortDuration;

  /// Accessibility label for user profile avatar.
  ///
  /// In en, this message translates to:
  /// **'User avatar'**
  String get userAvatarLabel;

  /// User profile section heading.
  ///
  /// In en, this message translates to:
  /// **'Public Playlists'**
  String get userPublicPlaylists;

  /// User profile section heading.
  ///
  /// In en, this message translates to:
  /// **'Recently Played Artists'**
  String get userRecentArtists;

  /// User profile section heading.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get userFollowers;

  /// User profile section heading.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get userFollowing;

  /// Button/tooltip to skip DJ narration segment.
  ///
  /// In en, this message translates to:
  /// **'Skip speech'**
  String get playerSkipSpeech;

  /// Tooltip to switch DJ vibe.
  ///
  /// In en, this message translates to:
  /// **'Switch vibe'**
  String get playerSwitchVibe;

  /// Tooltip/label for DJ button.
  ///
  /// In en, this message translates to:
  /// **'DJ'**
  String get playerDjLabel;

  /// Tooltip to mute audio.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get playerMute;

  /// Tooltip to unmute audio.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get playerUnmute;

  /// Tooltip for Connect/Handoff button.
  ///
  /// In en, this message translates to:
  /// **'Handoff'**
  String get playerHandoff;

  /// Tooltip for volume control.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get playerVolume;

  /// Tooltip for right sidebar toggle.
  ///
  /// In en, this message translates to:
  /// **'Sidebar'**
  String get playerSidebar;

  /// Tooltip/label for playback queue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get playerQueue;

  /// Tooltip to enter full-screen player.
  ///
  /// In en, this message translates to:
  /// **'Full Screen'**
  String get playerFullScreen;

  /// Tooltip to exit full-screen player.
  ///
  /// In en, this message translates to:
  /// **'Exit fullscreen'**
  String get playerExitFullscreen;

  /// Tooltip to collapse full player.
  ///
  /// In en, this message translates to:
  /// **'Collapse'**
  String get playerCollapse;

  /// Tooltip for overflow options menu.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get playerMoreOptions;

  /// Tooltip/label for previous track.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get playerPrevious;

  /// Tooltip/label for next track.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get playerNext;

  /// Preview label for next track.
  ///
  /// In en, this message translates to:
  /// **'Up next'**
  String get playerUpNext;

  /// Preview label when previous restarts current track.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get playerRestart;

  /// Full player tab label for album disc/artwork.
  ///
  /// In en, this message translates to:
  /// **'Disc'**
  String get playerDisc;

  /// Full player tab/button label for lyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get playerLyrics;

  /// Tooltip when control is disabled during DJ narration.
  ///
  /// In en, this message translates to:
  /// **'Unavailable during DJ speech'**
  String get playerUnavailableDuringDjSpeech;

  /// Full player card heading for lyrics preview.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Preview'**
  String get playerLyricsPreview;

  /// Full player card heading for upcoming track.
  ///
  /// In en, this message translates to:
  /// **'Next in queue'**
  String get playerNextInQueue;

  /// Full player card heading for artist bio.
  ///
  /// In en, this message translates to:
  /// **'About the artist'**
  String get playerAboutArtist;

  /// Tooltip for playback speed control.
  ///
  /// In en, this message translates to:
  /// **'Playback speed ({speed})'**
  String playerSpeedTooltip(String speed);

  /// Barrier label for playback speed popup.
  ///
  /// In en, this message translates to:
  /// **'Dismiss playback speed'**
  String get playerDismissSpeed;

  /// Audio quality popover row label.
  ///
  /// In en, this message translates to:
  /// **'Container / Codec'**
  String get playerQualityCodec;

  /// Audio quality popover row label.
  ///
  /// In en, this message translates to:
  /// **'Bit Depth'**
  String get playerQualityBitDepth;

  /// Audio quality popover row label.
  ///
  /// In en, this message translates to:
  /// **'Sample Rate'**
  String get playerQualitySampleRate;

  /// Audio quality popover row label.
  ///
  /// In en, this message translates to:
  /// **'Nominal Bitrate'**
  String get playerQualityNominalBitrate;

  /// Audio quality popover row label.
  ///
  /// In en, this message translates to:
  /// **'Rendered Bitrate'**
  String get playerQualityRenderedBitrate;

  /// Audio quality popover row label.
  ///
  /// In en, this message translates to:
  /// **'Output Rate'**
  String get playerQualityOutputRate;

  /// File picker title for importing TTML lyrics.
  ///
  /// In en, this message translates to:
  /// **'Select TTML Lyrics File'**
  String get lyricsSelectTtmlTitle;

  /// Tooltip to reset lyric sync offset.
  ///
  /// In en, this message translates to:
  /// **'Reset Delay'**
  String get lyricsResetDelay;

  /// Action to discard local lyrics and use online lyrics.
  ///
  /// In en, this message translates to:
  /// **'Revert to online lyrics'**
  String get lyricsRevertOnline;

  /// Tooltip for lyrics overflow menu.
  ///
  /// In en, this message translates to:
  /// **'Lyrics actions'**
  String get lyricsActionsTooltip;

  /// Tooltip for word-synced lyrics badge.
  ///
  /// In en, this message translates to:
  /// **'Word/Syllable synced'**
  String get lyricsSyncWord;

  /// Tooltip for line-synced lyrics badge.
  ///
  /// In en, this message translates to:
  /// **'Line synced'**
  String get lyricsSyncLine;

  /// Tooltip for unsynced lyrics badge.
  ///
  /// In en, this message translates to:
  /// **'Unsynced'**
  String get lyricsSyncUnsynced;

  /// Tooltip for share lyrics button.
  ///
  /// In en, this message translates to:
  /// **'Share lyrics as image'**
  String get lyricsShareAsImage;

  /// Error alert when no lyrics exist to share.
  ///
  /// In en, this message translates to:
  /// **'No lyrics available to share'**
  String get lyricsNoneToShare;

  /// Error alert when exporting lyrics image fails.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String lyricsExportFailed(String error);

  /// Save dialog title for lyrics share image.
  ///
  /// In en, this message translates to:
  /// **'Save Lyrics Image'**
  String get lyricsSaveImageTitle;

  /// Button label to clear the playback queue.
  ///
  /// In en, this message translates to:
  /// **'Clear queue'**
  String get queueClearQueue;

  /// Queue header prefix showing playback context name.
  ///
  /// In en, this message translates to:
  /// **'Next up from:'**
  String get queueNextUpFrom;

  /// Queue header when there is no named context.
  ///
  /// In en, this message translates to:
  /// **'Next up'**
  String get queueNextUp;

  /// Dialog/banner title for Connect security warning.
  ///
  /// In en, this message translates to:
  /// **'Security warning'**
  String get connectSecurityWarning;

  /// Alert title when a Connect request fails.
  ///
  /// In en, this message translates to:
  /// **'Request Failed'**
  String get connectRequestFailed;

  /// Tooltip to switch back to local system audio output.
  ///
  /// In en, this message translates to:
  /// **'Switch System Output'**
  String get connectSwitchSystemOutput;

  /// Tooltip to refresh available Connect devices.
  ///
  /// In en, this message translates to:
  /// **'Refresh devices'**
  String get connectRefreshDevices;

  /// Button label to unlink a Connect device.
  ///
  /// In en, this message translates to:
  /// **'Unlink'**
  String get connectUnlink;

  /// Handoff mode label: full audio handoff.
  ///
  /// In en, this message translates to:
  /// **'Full handoff'**
  String get connectFullHandoff;

  /// Handoff mode label: remote control only.
  ///
  /// In en, this message translates to:
  /// **'Controls only'**
  String get connectControlsOnly;

  /// Tooltip for DJ provider dropdown.
  ///
  /// In en, this message translates to:
  /// **'Select DJ provider'**
  String get djSelectProviderTooltip;

  /// Label when DJ provider is set to Auto.
  ///
  /// In en, this message translates to:
  /// **'Auto ({name})'**
  String djAutoProviderLabel(String name);

  /// Chip label to auto-skip DJ speech intros.
  ///
  /// In en, this message translates to:
  /// **'Auto-skip voice'**
  String get djAutoSkipVoice;

  /// Title of DJ feature info dialog.
  ///
  /// In en, this message translates to:
  /// **'DJ Feature Info'**
  String get djInfoDialogTitle;

  /// Default input field label in auth input dialog.
  ///
  /// In en, this message translates to:
  /// **'API Key'**
  String get authDefaultApiKeyLabel;

  /// Default link label in auth input dialog.
  ///
  /// In en, this message translates to:
  /// **'Get API Key'**
  String get authGetApiKeyLink;

  /// Default title of auth webview dialog.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get authDefaultLoginTitle;

  /// Default instructions in device code auth dialog.
  ///
  /// In en, this message translates to:
  /// **'Open the verification link in your browser and confirm the code below to link your account.'**
  String get authDeviceCodeInstructions;

  /// Button feedback after copying device code.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get authCopied;

  /// Button label to copy device code.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get authCopy;

  /// Status line while polling device code authorization.
  ///
  /// In en, this message translates to:
  /// **'Waiting for approval... ({countdown})'**
  String authWaitingApproval(String countdown);

  /// Button to open verification link in browser.
  ///
  /// In en, this message translates to:
  /// **'Open Browser'**
  String get authOpenBrowser;

  /// Error when device code expires.
  ///
  /// In en, this message translates to:
  /// **'The authorization code expired. Close and try again.'**
  String get authCodeExpired;

  /// Error when user denies device code authorization.
  ///
  /// In en, this message translates to:
  /// **'Authorization was denied in the browser.'**
  String get authAccessDenied;

  /// Error when token response lacks access_token.
  ///
  /// In en, this message translates to:
  /// **'Authorization response was missing an access token.'**
  String get authMissingAccessToken;

  /// Generic device code authorization failure.
  ///
  /// In en, this message translates to:
  /// **'Authorization failed.'**
  String get authFailed;

  /// Device code authorization failure with HTTP status.
  ///
  /// In en, this message translates to:
  /// **'Authorization failed (HTTP {statusCode}).'**
  String authFailedHttp(int statusCode);

  /// Discord RPC large image tooltip showing album name.
  ///
  /// In en, this message translates to:
  /// **'From {album}'**
  String discordFromAlbum(String album);

  /// Discord RPC small image tooltip when playing.
  ///
  /// In en, this message translates to:
  /// **'Playing'**
  String get discordPlaying;

  /// Discord RPC small image tooltip when paused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get discordPaused;

  /// Discord RPC button label. Max 32 characters (Discord RPC button limit). Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Listen on wisp'**
  String get discordListenOnWispButton;

  /// Discord RPC button label for cartridge share URL. Max 32 characters (Discord RPC button limit).
  ///
  /// In en, this message translates to:
  /// **'Listen on {source}'**
  String discordListenOnSourceButton(String source);

  /// Discord RPC button label for podcast show. Max 32 characters (Discord RPC button limit).
  ///
  /// In en, this message translates to:
  /// **'View Show'**
  String get discordViewShowButton;

  /// Discord RPC button label for album. Max 32 characters (Discord RPC button limit).
  ///
  /// In en, this message translates to:
  /// **'View Album'**
  String get discordViewAlbumButton;

  /// Discord RPC button label for playlist. Max 32 characters (Discord RPC button limit).
  ///
  /// In en, this message translates to:
  /// **'View Playlist'**
  String get discordViewPlaylistButton;

  /// Fallback source display name in Discord RPC.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get discordSourceFallback;

  /// OS media control label for Shuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get mediaShuffleLabel;

  /// OS media control label for Repeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get mediaRepeatLabel;

  /// Main title heading for the Settings view on desktop and mobile.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Fallback subtitle when connected to YouTube Music without a display name.
  ///
  /// In en, this message translates to:
  /// **'Connected to YouTube Music'**
  String get settingsAccountsYtConnectedFallback;

  /// Subtitle prompting the user to sign in to YouTube Music.
  ///
  /// In en, this message translates to:
  /// **'Sync your YouTube Music library and liked tracks'**
  String get settingsAccountsYtSyncSubtitle;

  /// Subtitle shown for a connected auth cartridge.
  ///
  /// In en, this message translates to:
  /// **'Library and lyrics synced'**
  String get settingsAccountsCartridgeSynced;

  /// Subtitle shown for a disconnected auth cartridge.
  ///
  /// In en, this message translates to:
  /// **'Sign in to sync your library and lyrics'**
  String get settingsAccountsCartridgeSignInSub;

  /// Mobile settings home description for Accounts on iOS.
  ///
  /// In en, this message translates to:
  /// **'Cartridges, library writes'**
  String get settingsMobileAccountsSubIos;

  /// Mobile settings home description for Accounts.
  ///
  /// In en, this message translates to:
  /// **'YouTube Music, cartridges, library writes'**
  String get settingsMobileAccountsSub;

  /// Mobile settings home description for Appearance.
  ///
  /// In en, this message translates to:
  /// **'Style, theme, animated canvas'**
  String get settingsMobileAppearanceSub;

  /// Mobile settings home description for Playback.
  ///
  /// In en, this message translates to:
  /// **'Audio quality, gapless, crossfade'**
  String get settingsMobilePlaybackSub;

  /// Mobile settings home description for Connections.
  ///
  /// In en, this message translates to:
  /// **'LAN handoff, Discord'**
  String get settingsMobileConnectionsSub;

  /// Mobile settings home description for Storage & Downloads.
  ///
  /// In en, this message translates to:
  /// **'Cache, downloads, trash'**
  String get settingsMobileStorageSub;

  /// Mobile settings home description for Developer.
  ///
  /// In en, this message translates to:
  /// **'Debug mode, cartridge tools'**
  String get settingsMobileDeveloperSub;

  /// Mobile settings home description for About.
  ///
  /// In en, this message translates to:
  /// **'Version, updates, credits'**
  String get settingsMobileAboutSub;

  /// Mobile settings home description for Marketplace.
  ///
  /// In en, this message translates to:
  /// **'Browse and update cartridges'**
  String get settingsMobileMarketplaceSub;

  /// Badge count for available cartridge updates in mobile settings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 update} other{{count} updates}}'**
  String settingsUpdateCountBadge(int count);

  /// Desktop settings subtitle for streaming quality.
  ///
  /// In en, this message translates to:
  /// **'Preferred stream quality (falls back if unsupported)'**
  String get settingsStreamingQualityDesktopSub;

  /// Desktop developer settings subtitle for auto-registering local cartridges.
  ///
  /// In en, this message translates to:
  /// **'Automatically register cartridges found in the local repository'**
  String get settingsAutoRegisterDesktopSub;

  /// Desktop developer settings subtitle for bypassing minimum version check.
  ///
  /// In en, this message translates to:
  /// **'Allow installing cartridges that require a newer wisp version'**
  String get settingsBypassMinVersionDesktopSub;

  /// Desktop playback settings subtitle for auto-skipping DJ commentary.
  ///
  /// In en, this message translates to:
  /// **'Skip spoken DJ commentary while keeping transcripts in DJ chat'**
  String get settingsAutoSkipDjDesktopSub;

  /// Compact subtitle for allowing library writes on mobile.
  ///
  /// In en, this message translates to:
  /// **'Modify playlists and library'**
  String get settingsAllowWritingShort;

  /// Error alert when account login fails.
  ///
  /// In en, this message translates to:
  /// **'Login failed: {error}'**
  String settingsLoginFailed(String error);

  /// Error alert when account logout fails.
  ///
  /// In en, this message translates to:
  /// **'Logout failed: {error}'**
  String settingsLogoutFailed(String error);

  /// App version label.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String settingsVersionLabel(String version);

  /// App version label with update status suffix.
  ///
  /// In en, this message translates to:
  /// **'Version {version} · {status}'**
  String settingsVersionWithStatus(String version, String status);

  /// Alert shown when debug mode is unlocked.
  ///
  /// In en, this message translates to:
  /// **'Debug mode enabled'**
  String get settingsDebugModeEnabled;

  /// Description of the native Swift YouTube engine.
  ///
  /// In en, this message translates to:
  /// **'Native Swift package bundled on Apple platforms'**
  String get ytEngineSwiftSubtitle;

  /// Description of the built-in Dart YouTube engine.
  ///
  /// In en, this message translates to:
  /// **'Built-in Dart fallback engine (all platforms)'**
  String get ytEngineDartSubtitle;

  /// Pluralized song count label.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String commonSongCount(int count);

  /// Short label referring to the current user.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get commonYou;

  /// Release type label for a single.
  ///
  /// In en, this message translates to:
  /// **'Single'**
  String get commonSingle;

  /// Release type label for a compilation album.
  ///
  /// In en, this message translates to:
  /// **'Compilation'**
  String get commonCompilation;

  /// List sort option for original track order.
  ///
  /// In en, this message translates to:
  /// **'Index'**
  String get listSortIndex;

  /// List sort option for track cartridge source.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get listSortSource;

  /// Heading for recommended tracks section in playlist view.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get listRecommended;

  /// Context title for recommended tracks section.
  ///
  /// In en, this message translates to:
  /// **'Recommended Tracks'**
  String get listRecommendedTracks;

  /// Subtitle under Recommended heading in playlist view.
  ///
  /// In en, this message translates to:
  /// **'Based on what\'\'s in this playlist'**
  String get listRecommendedSubtitle;

  /// Confirmation dialog title for downloading all tracks in a list.
  ///
  /// In en, this message translates to:
  /// **'Download All'**
  String get listDownloadAllTitle;

  /// Info alert when all tracks in a list are already cached.
  ///
  /// In en, this message translates to:
  /// **'All tracks are already cached'**
  String get listAllTracksCached;

  /// Success alert after adding a track to a playlist.
  ///
  /// In en, this message translates to:
  /// **'Added to playlist'**
  String get listAddedToPlaylist;

  /// Error alert when adding a track to a playlist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to add track: {error}'**
  String listFailedAddTrack(String error);

  /// Error alert when removing a track from a playlist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to remove track: {error}'**
  String listFailedRemoveTrack(String error);

  /// Error alert when downloading list metadata fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to download metadata: {error}'**
  String listFailedDownloadMetadata(String error);

  /// Error alert when loading liked songs fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load liked songs: {error}'**
  String listFailedLoadLikedSongs(String error);

  /// Error alert when loading a playlist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load playlist: {error}'**
  String listFailedLoadPlaylist(String error);

  /// Error alert when loading an album fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load album: {error}'**
  String listFailedLoadAlbum(String error);

  /// Warning alert when editing is unsupported for a list item.
  ///
  /// In en, this message translates to:
  /// **'Edit not available for this item'**
  String get listEditNotAvailable;

  /// Section title for an artist's top songs.
  ///
  /// In en, this message translates to:
  /// **'Top Songs'**
  String get artistTopSongs;

  /// Section title for an artist's discography.
  ///
  /// In en, this message translates to:
  /// **'Discography'**
  String get artistDiscography;

  /// Filter/section label for artist singles and EPs.
  ///
  /// In en, this message translates to:
  /// **'Singles & EPs'**
  String get artistSinglesEps;

  /// Filter/section label for artist compilations.
  ///
  /// In en, this message translates to:
  /// **'Compilations'**
  String get artistCompilations;

  /// Sort option for newest releases first.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get artistSortNewest;

  /// Sort option for oldest releases first.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get artistSortOldest;

  /// Fallback text when an artist has no biography yet.
  ///
  /// In en, this message translates to:
  /// **'No description available for this artist yet.'**
  String get artistNoDescriptionYet;

  /// Section heading for artist info on mobile Apple Music layout.
  ///
  /// In en, this message translates to:
  /// **'Information'**
  String get artistInformation;

  /// Error alert when loading an artist page fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load artist: {error}'**
  String artistFailedLoad(String error);

  /// Error alert when following or unfollowing an artist fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to update follow: {error}'**
  String artistFailedUpdateFollow(String error);

  /// Singular follower stat label on user profile.
  ///
  /// In en, this message translates to:
  /// **'Follower'**
  String get userFollowerSingular;

  /// Success alert after copying a JSON key in the inspect dialog.
  ///
  /// In en, this message translates to:
  /// **'\"{key}\" copied to clipboard'**
  String menuInspectKeyCopied(String key);

  /// Placeholder text when no track is loaded or playing.
  ///
  /// In en, this message translates to:
  /// **'No track playing'**
  String get playerNoTrackPlaying;

  /// Placeholder text when a track has no artist.
  ///
  /// In en, this message translates to:
  /// **'No Artist'**
  String get playerNoArtist;

  /// Tab label for the main player view on mobile.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get playerTabPlayer;

  /// Tooltip when playback is unavailable offline because the track is not cached.
  ///
  /// In en, this message translates to:
  /// **'Offline: track not cached'**
  String get playerOfflineNotCached;

  /// Subtitle prefix showing the active playback context.
  ///
  /// In en, this message translates to:
  /// **'Playing from'**
  String get playerPlayingFrom;

  /// Header above upcoming queue items in the mobile Apple Music full player.
  ///
  /// In en, this message translates to:
  /// **'Continue playing from'**
  String get playerContinuePlayingFrom;

  /// Title for mobile artist info card.
  ///
  /// In en, this message translates to:
  /// **'Artist Profile'**
  String get playerArtistProfile;

  /// Fallback when artist biography is empty in mobile full player.
  ///
  /// In en, this message translates to:
  /// **'No description available for this artist.'**
  String get playerNoArtistDescription;

  /// Fallback when artist info is unavailable in desktop full player.
  ///
  /// In en, this message translates to:
  /// **'No artist info available.'**
  String get playerNoArtistInfo;

  /// Tooltip to expand the lyrics view.
  ///
  /// In en, this message translates to:
  /// **'Open lyrics'**
  String get playerOpenLyrics;

  /// Fallback message when a feature is unavailable for the current track.
  ///
  /// In en, this message translates to:
  /// **'Not available for this track'**
  String get playerNotAvailableForTrack;

  /// Title of the playback speed popup.
  ///
  /// In en, this message translates to:
  /// **'Playback Speed'**
  String get playerPlaybackSpeed;

  /// Section header in the audio quality popover.
  ///
  /// In en, this message translates to:
  /// **'AUDIO FIDELITY'**
  String get playerAudioFidelity;

  /// Subheading for engine output details in the audio quality popover.
  ///
  /// In en, this message translates to:
  /// **'Playback Engine Output'**
  String get playerPlaybackEngineOutput;

  /// Placeholder while audio engine telemetry initializes.
  ///
  /// In en, this message translates to:
  /// **'Engine telemetry syncing...'**
  String get playerEngineTelemetrySyncing;

  /// Fallback label for audio source codec in quality badge.
  ///
  /// In en, this message translates to:
  /// **'Audio Source'**
  String get playerAudioSource;

  /// Audio quality tier label for Hi-Res Lossless.
  ///
  /// In en, this message translates to:
  /// **'Hi-Res Lossless'**
  String get playerQualityHiResLossless;

  /// Audio quality tier label for Lossless.
  ///
  /// In en, this message translates to:
  /// **'Lossless'**
  String get playerQualityLossless;

  /// Audio quality tier label for High Quality.
  ///
  /// In en, this message translates to:
  /// **'High Quality'**
  String get playerQualityHigh;

  /// Audio quality tier label for Standard quality.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get playerQualityStandard;

  /// Fallback label for a connected playback device.
  ///
  /// In en, this message translates to:
  /// **'Connected Device'**
  String get playerConnectedDevice;

  /// Fallback name for a linked handoff device.
  ///
  /// In en, this message translates to:
  /// **'Linked device'**
  String get playerLinkedDevice;

  /// Fallback name for a host handoff device.
  ///
  /// In en, this message translates to:
  /// **'Host device'**
  String get playerHostDevice;

  /// Status shown in mobile full player during incoming pairing.
  ///
  /// In en, this message translates to:
  /// **'Incoming pairing request'**
  String get playerIncomingPairing;

  /// Status shown while waiting for a handoff device.
  ///
  /// In en, this message translates to:
  /// **'Waiting for device...'**
  String get playerWaitingForDevice;

  /// Generic fallback label for a device.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get playerDeviceLabel;

  /// Message shown when no lyrics are found for a track.
  ///
  /// In en, this message translates to:
  /// **'No lyrics found'**
  String get lyricsNoneFound;

  /// Message shown when lyrics are unavailable during DJ speech.
  ///
  /// In en, this message translates to:
  /// **'Lyrics are unavailable during DJ commentary'**
  String get lyricsUnavailableDj;

  /// Message directing user to episode view for podcast transcripts.
  ///
  /// In en, this message translates to:
  /// **'Transcripts are available in the episode view.'**
  String get lyricsTranscriptInEpisode;

  /// Message in full player lyrics view for podcast episodes.
  ///
  /// In en, this message translates to:
  /// **'Open the episode view to read its transcript.'**
  String get lyricsOpenEpisodeTranscript;

  /// Short label for lyrics sync toggle.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get lyricsSyncLabel;

  /// Prefix label in inline lyrics delay editor.
  ///
  /// In en, this message translates to:
  /// **'Delay:'**
  String get lyricsDelayPrefix;

  /// Menu action to replace imported TTML lyrics.
  ///
  /// In en, this message translates to:
  /// **'Replace TTML lyrics'**
  String get lyricsReplaceTtml;

  /// Menu action to import TTML lyrics.
  ///
  /// In en, this message translates to:
  /// **'Import TTML lyrics'**
  String get lyricsImportTtml;

  /// Short badge label for word-synced lyrics.
  ///
  /// In en, this message translates to:
  /// **'Word-synced'**
  String get lyricsWordSyncedShort;

  /// Short badge label for line-synced lyrics.
  ///
  /// In en, this message translates to:
  /// **'Line-synced'**
  String get lyricsLineSyncedShort;

  /// Warning when a selected TTML file is empty or unreadable.
  ///
  /// In en, this message translates to:
  /// **'Selected file is empty or could not be read.'**
  String get lyricsFileEmpty;

  /// Warning when a selected lyrics file has an invalid extension.
  ///
  /// In en, this message translates to:
  /// **'Please select a valid .ttml or .xml file.'**
  String get lyricsInvalidFile;

  /// Error alert when TTML import fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to import TTML: {error}'**
  String lyricsImportFailed(String error);

  /// Success alert when reverting to online lyrics.
  ///
  /// In en, this message translates to:
  /// **'Reverted to online lyrics for \"{title}\"'**
  String lyricsRevertedOnline(String title);

  /// Error alert when reverting to online lyrics fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to revert lyrics: {error}'**
  String lyricsRevertFailed(String error);

  /// Title of the lyrics share dialog.
  ///
  /// In en, this message translates to:
  /// **'Share Lyrics'**
  String get lyricsShareTitle;

  /// Tab label for selecting lyric lines to share.
  ///
  /// In en, this message translates to:
  /// **'Lines'**
  String get lyricsShareLinesTab;

  /// Tab label for customizing the lyrics share card.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get lyricsShareCardTab;

  /// Toggle label for showing backing vocals on the share card.
  ///
  /// In en, this message translates to:
  /// **'Backing vocals'**
  String get lyricsShareBackingVocals;

  /// Button label to preview the lyrics share card.
  ///
  /// In en, this message translates to:
  /// **'Preview Card'**
  String get lyricsSharePreviewCard;

  /// Button label to copy the lyrics share image to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copy Image'**
  String get lyricsShareCopyImage;

  /// Button label to save the lyrics share card as PNG.
  ///
  /// In en, this message translates to:
  /// **'Save PNG'**
  String get lyricsShareSavePng;

  /// Success alert after copying the lyrics share image.
  ///
  /// In en, this message translates to:
  /// **'Lyrics image copied to clipboard'**
  String get lyricsShareCopied;

  /// Success alert after saving the lyrics share image.
  ///
  /// In en, this message translates to:
  /// **'Lyrics image saved'**
  String get lyricsShareSaved;

  /// Lyrics share card background style option.
  ///
  /// In en, this message translates to:
  /// **'Blurred Cover'**
  String get lyricsShareStyleBlurred;

  /// Lyrics share card background style option.
  ///
  /// In en, this message translates to:
  /// **'Palette Gradient'**
  String get lyricsShareStyleGradient;

  /// Subtitle shown when the playback queue is empty.
  ///
  /// In en, this message translates to:
  /// **'Play some music to start your queue'**
  String get queueEmptySubtitle;

  /// Empty state title when DJ needs more listening history or vibes.
  ///
  /// In en, this message translates to:
  /// **'DJ needs more vibes'**
  String get djNeedsMoreVibes;

  /// Button/prompt letting DJ choose the next vibe.
  ///
  /// In en, this message translates to:
  /// **'Let DJ pick'**
  String get djLetDjPick;

  /// Status label when DJ commentary is playing.
  ///
  /// In en, this message translates to:
  /// **'DJ is speaking'**
  String get djIsSpeaking;

  /// Status label while DJ is generating a response.
  ///
  /// In en, this message translates to:
  /// **'DJ is thinking...'**
  String get djIsThinking;

  /// Message when the active DJ cartridge does not support prompts.
  ///
  /// In en, this message translates to:
  /// **'Prompts unavailable for this DJ'**
  String get djPromptsUnavailable;

  /// Dialog heading for choosing handoff mode.
  ///
  /// In en, this message translates to:
  /// **'Handoff mode'**
  String get connectHandoffMode;

  /// Checkbox label to remember handoff mode preference.
  ///
  /// In en, this message translates to:
  /// **'Remember for next session'**
  String get connectRememberNextSession;

  /// Title of incoming LAN handoff request banner/dialog.
  ///
  /// In en, this message translates to:
  /// **'Incoming handoff request'**
  String get connectIncomingRequest;

  /// Button to decline an incoming handoff request.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get connectDecline;

  /// Button to accept an incoming handoff request.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get connectAccept;

  /// Confirmation dialog title to trust a handoff device.
  ///
  /// In en, this message translates to:
  /// **'Trust device?'**
  String get connectTrustDeviceTitle;

  /// Secondary button to dismiss trusting a device.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get connectNotNow;

  /// Primary button to trust a handoff device.
  ///
  /// In en, this message translates to:
  /// **'Trust device'**
  String get connectTrustDeviceAction;

  /// Display label for the local device (Title Case).
  ///
  /// In en, this message translates to:
  /// **'This Device'**
  String get connectThisDevice;

  /// Subtitle combining output kind and local device label.
  ///
  /// In en, this message translates to:
  /// **'{kind} - This Device'**
  String connectThisDeviceSubtitle(String kind);

  /// Section header for local audio outputs in connect menu.
  ///
  /// In en, this message translates to:
  /// **'Audio outputs'**
  String get connectAudioOutputs;

  /// Section header for remote handoff devices in connect menu.
  ///
  /// In en, this message translates to:
  /// **'Handoff devices'**
  String get connectHandoffDevices;

  /// Empty state when no LAN handoff devices are found.
  ///
  /// In en, this message translates to:
  /// **'No handoff devices found on this network.'**
  String get connectNoHandoffDevices;

  /// Connect status label when disconnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get connectStatusNotConnected;

  /// Connect status label when connected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connectStatusConnected;

  /// Connect status label on error.
  ///
  /// In en, this message translates to:
  /// **'Connection error'**
  String get connectStatusError;

  /// Button label to connect to a device.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get connectActionConnect;

  /// Generic label for an audio output device.
  ///
  /// In en, this message translates to:
  /// **'Audio device'**
  String get connectAudioDevice;

  /// Subtitle for a mobile handoff device.
  ///
  /// In en, this message translates to:
  /// **'Handoff on mobile'**
  String get connectHandoffOnMobile;

  /// Subtitle for a desktop handoff device.
  ///
  /// In en, this message translates to:
  /// **'Handoff on desktop'**
  String get connectHandoffOnDesktop;

  /// Generic subtitle for a handoff device.
  ///
  /// In en, this message translates to:
  /// **'Handoff device'**
  String get connectHandoffDevice;

  /// Fallback name for a remote handoff device.
  ///
  /// In en, this message translates to:
  /// **'Remote device'**
  String get connectRemoteDevice;

  /// Display label for the local device (sentence case).
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get connectThisDeviceLower;

  /// No description provided for @menuPlayNext.
  ///
  /// In en, this message translates to:
  /// **'Play Next'**
  String get menuPlayNext;

  /// No description provided for @menuSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer'**
  String get menuSleepTimer;

  /// No description provided for @menuSleepTimerWithStatus.
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer ({status})'**
  String menuSleepTimerWithStatus(String status);

  /// No description provided for @menuSleepTimerEndOfTrack.
  ///
  /// In en, this message translates to:
  /// **'End of track'**
  String get menuSleepTimerEndOfTrack;

  /// No description provided for @menuSleepTimerTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off timer'**
  String get menuSleepTimerTurnOff;

  /// No description provided for @menuSleepTimerMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} minutes'**
  String menuSleepTimerMinutes(int minutes);

  /// No description provided for @menuSleepTimerHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} hour'**
  String menuSleepTimerHours(int hours);

  /// No description provided for @menuSleepTimerSetMinutes.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set for {minutes} minutes'**
  String menuSleepTimerSetMinutes(int minutes);

  /// No description provided for @menuSleepTimerSetHours.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set for {hours} hour'**
  String menuSleepTimerSetHours(int hours);

  /// No description provided for @menuSleepTimerSetEndOfTrack.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set for end of track'**
  String get menuSleepTimerSetEndOfTrack;

  /// No description provided for @menuSleepTimerTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer turned off'**
  String get menuSleepTimerTurnedOff;

  /// No description provided for @menuPlayingNextSingle.
  ///
  /// In en, this message translates to:
  /// **'Playing next'**
  String get menuPlayingNextSingle;

  /// No description provided for @menuPlayingNextMultiple.
  ///
  /// In en, this message translates to:
  /// **'Playing {count} tracks next'**
  String menuPlayingNextMultiple(int count);

  /// No description provided for @menuGoToTrackRadio.
  ///
  /// In en, this message translates to:
  /// **'Go to Track Radio'**
  String get menuGoToTrackRadio;

  /// No description provided for @menuGoToAlbumRadio.
  ///
  /// In en, this message translates to:
  /// **'Go to Album Radio'**
  String get menuGoToAlbumRadio;

  /// No description provided for @menuGoToArtistRadio.
  ///
  /// In en, this message translates to:
  /// **'Go to Artist Radio'**
  String get menuGoToArtistRadio;

  /// No description provided for @menuRadioUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Radio is not available for this item'**
  String get menuRadioUnavailable;

  /// No description provided for @menuPlayingTrackRadio.
  ///
  /// In en, this message translates to:
  /// **'Playing Track Radio'**
  String get menuPlayingTrackRadio;

  /// No description provided for @menuRadioFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to open radio: {error}'**
  String menuRadioFailed(String error);

  /// No description provided for @menuViewCredits.
  ///
  /// In en, this message translates to:
  /// **'View Credits'**
  String get menuViewCredits;

  /// No description provided for @menuExcludeFromTaste.
  ///
  /// In en, this message translates to:
  /// **'Exclude from Taste Profile'**
  String get menuExcludeFromTaste;

  /// No description provided for @menuIncludeInTaste.
  ///
  /// In en, this message translates to:
  /// **'Include in Taste Profile'**
  String get menuIncludeInTaste;

  /// No description provided for @menuExcludedFromTaste.
  ///
  /// In en, this message translates to:
  /// **'Excluded from your taste profile'**
  String get menuExcludedFromTaste;

  /// No description provided for @menuIncludedInTaste.
  ///
  /// In en, this message translates to:
  /// **'Included in your taste profile'**
  String get menuIncludedInTaste;

  /// No description provided for @menuSetCustomCover.
  ///
  /// In en, this message translates to:
  /// **'Set custom cover'**
  String get menuSetCustomCover;

  /// No description provided for @menuResetOriginalCover.
  ///
  /// In en, this message translates to:
  /// **'Reset to original cover'**
  String get menuResetOriginalCover;

  /// No description provided for @menuCustomCoverUpdated.
  ///
  /// In en, this message translates to:
  /// **'Custom cover updated'**
  String get menuCustomCoverUpdated;

  /// No description provided for @menuCustomCoverFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save custom cover'**
  String get menuCustomCoverFailed;

  /// No description provided for @menuCustomCoverRemoved.
  ///
  /// In en, this message translates to:
  /// **'Custom cover removed'**
  String get menuCustomCoverRemoved;

  /// No description provided for @menuMakePublic.
  ///
  /// In en, this message translates to:
  /// **'Make Public'**
  String get menuMakePublic;

  /// No description provided for @menuMakePrivate.
  ///
  /// In en, this message translates to:
  /// **'Make Private'**
  String get menuMakePrivate;

  /// No description provided for @menuPlaylistNowPublic.
  ///
  /// In en, this message translates to:
  /// **'Playlist is now public'**
  String get menuPlaylistNowPublic;

  /// No description provided for @menuPlaylistNowPrivate.
  ///
  /// In en, this message translates to:
  /// **'Playlist is now private'**
  String get menuPlaylistNowPrivate;

  /// No description provided for @menuHideFromSidebar.
  ///
  /// In en, this message translates to:
  /// **'Hide from sidebar'**
  String get menuHideFromSidebar;

  /// No description provided for @menuHiddenFromSidebar.
  ///
  /// In en, this message translates to:
  /// **'Hidden from sidebar'**
  String get menuHiddenFromSidebar;

  /// No description provided for @menuShowHiddenItems.
  ///
  /// In en, this message translates to:
  /// **'Show hidden items'**
  String get menuShowHiddenItems;

  /// No description provided for @menuShowAllHidden.
  ///
  /// In en, this message translates to:
  /// **'Show all ({count})'**
  String menuShowAllHidden(int count);

  /// No description provided for @menuTopOfLibrary.
  ///
  /// In en, this message translates to:
  /// **'Top of library'**
  String get menuTopOfLibrary;

  /// No description provided for @menuBottomOfLibrary.
  ///
  /// In en, this message translates to:
  /// **'Bottom of library'**
  String get menuBottomOfLibrary;

  /// No description provided for @menuMoveTrack.
  ///
  /// In en, this message translates to:
  /// **'Move track'**
  String get menuMoveTrack;

  /// No description provided for @menuMoveToTop.
  ///
  /// In en, this message translates to:
  /// **'Move to top'**
  String get menuMoveToTop;

  /// No description provided for @menuMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get menuMoveUp;

  /// No description provided for @menuMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get menuMoveDown;

  /// No description provided for @menuMoveToBottom.
  ///
  /// In en, this message translates to:
  /// **'Move to bottom'**
  String get menuMoveToBottom;

  /// No description provided for @menuOnlyLikedSongs.
  ///
  /// In en, this message translates to:
  /// **'Only liked songs'**
  String get menuOnlyLikedSongs;

  /// No description provided for @menuDontPlayArtist.
  ///
  /// In en, this message translates to:
  /// **'Don\'\'t play this artist'**
  String get menuDontPlayArtist;

  /// No description provided for @menuAllowArtist.
  ///
  /// In en, this message translates to:
  /// **'Allow this artist'**
  String get menuAllowArtist;

  /// No description provided for @menuArtistAllowedAgain.
  ///
  /// In en, this message translates to:
  /// **'{name} allowed again'**
  String menuArtistAllowedAgain(String name);

  /// No description provided for @menuWontPlayArtist.
  ///
  /// In en, this message translates to:
  /// **'Won\'\'t play {name}'**
  String menuWontPlayArtist(String name);

  /// No description provided for @menuEditProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get menuEditProfile;

  /// No description provided for @menuHideListeningActivity.
  ///
  /// In en, this message translates to:
  /// **'Hide listening activity'**
  String get menuHideListeningActivity;

  /// No description provided for @menuShowListeningActivity.
  ///
  /// In en, this message translates to:
  /// **'Show listening activity'**
  String get menuShowListeningActivity;

  /// No description provided for @menuListeningActivityHidden.
  ///
  /// In en, this message translates to:
  /// **'Listening activity hidden'**
  String get menuListeningActivityHidden;

  /// No description provided for @menuListeningActivityShown.
  ///
  /// In en, this message translates to:
  /// **'Listening activity shown'**
  String get menuListeningActivityShown;

  /// No description provided for @menuActivityVisibilityFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to update activity visibility: {error}'**
  String menuActivityVisibilityFailed(String error);

  /// No description provided for @menuBlockUser.
  ///
  /// In en, this message translates to:
  /// **'Block user'**
  String get menuBlockUser;

  /// No description provided for @menuUnblockUser.
  ///
  /// In en, this message translates to:
  /// **'Unblock user'**
  String get menuUnblockUser;

  /// No description provided for @menuUserBlocked.
  ///
  /// In en, this message translates to:
  /// **'User blocked'**
  String get menuUserBlocked;

  /// No description provided for @menuUserUnblocked.
  ///
  /// In en, this message translates to:
  /// **'User unblocked'**
  String get menuUserUnblocked;

  /// No description provided for @menuBlockStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to update block status: {error}'**
  String menuBlockStatusFailed(String error);

  /// No description provided for @menuSaveToYourEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Save to Your Episodes'**
  String get menuSaveToYourEpisodes;

  /// No description provided for @menuRemoveFromYourEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Remove from Your Episodes'**
  String get menuRemoveFromYourEpisodes;

  /// No description provided for @menuMarkAsPlayed.
  ///
  /// In en, this message translates to:
  /// **'Mark as played'**
  String get menuMarkAsPlayed;

  /// No description provided for @menuMarkAsUnplayed.
  ///
  /// In en, this message translates to:
  /// **'Mark as unplayed'**
  String get menuMarkAsUnplayed;

  /// No description provided for @menuMarkedAsPlayed.
  ///
  /// In en, this message translates to:
  /// **'Marked as played'**
  String get menuMarkedAsPlayed;

  /// No description provided for @menuMarkedAsUnplayed.
  ///
  /// In en, this message translates to:
  /// **'Marked as unplayed'**
  String get menuMarkedAsUnplayed;

  /// No description provided for @menuGoToShow.
  ///
  /// In en, this message translates to:
  /// **'Go to Show'**
  String get menuGoToShow;

  /// No description provided for @menuInspectShow.
  ///
  /// In en, this message translates to:
  /// **'Inspect Show'**
  String get menuInspectShow;

  /// No description provided for @menuInspectEpisode.
  ///
  /// In en, this message translates to:
  /// **'Inspect Episode'**
  String get menuInspectEpisode;

  /// No description provided for @menuMoreOptions.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get menuMoreOptions;

  /// No description provided for @menuAddAlbumToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add album to playlist'**
  String get menuAddAlbumToPlaylist;

  /// No description provided for @menuAddToPlaylistTitle.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get menuAddToPlaylistTitle;

  /// No description provided for @menuClearSelection.
  ///
  /// In en, this message translates to:
  /// **'Clear selection'**
  String get menuClearSelection;

  /// No description provided for @menuSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String menuSelectedCount(int count);

  /// No description provided for @menuSelectedHint.
  ///
  /// In en, this message translates to:
  /// **'{count} selected • Right-click for actions'**
  String menuSelectedHint(int count);

  /// No description provided for @menuAddTracksToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add {count} tracks to playlist'**
  String menuAddTracksToPlaylist(int count);

  /// No description provided for @menuPlayNextCount.
  ///
  /// In en, this message translates to:
  /// **'Play Next ({count})'**
  String menuPlayNextCount(int count);

  /// No description provided for @menuAddToQueueCount.
  ///
  /// In en, this message translates to:
  /// **'Add to Queue ({count})'**
  String menuAddToQueueCount(int count);

  /// No description provided for @menuAddToLikesCount.
  ///
  /// In en, this message translates to:
  /// **'Add to Likes ({count})'**
  String menuAddToLikesCount(int count);

  /// No description provided for @menuDownloadAudioCount.
  ///
  /// In en, this message translates to:
  /// **'Download Audio ({count})'**
  String menuDownloadAudioCount(int count);

  /// No description provided for @menuRemoveFromPlaylistCount.
  ///
  /// In en, this message translates to:
  /// **'Remove from this playlist ({count})'**
  String menuRemoveFromPlaylistCount(int count);

  /// No description provided for @menuNoTracksSelected.
  ///
  /// In en, this message translates to:
  /// **'No tracks selected'**
  String get menuNoTracksSelected;

  /// No description provided for @menuReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read-only'**
  String get menuReadOnly;

  /// No description provided for @socialFriendsActivity.
  ///
  /// In en, this message translates to:
  /// **'Friends Activity'**
  String get socialFriendsActivity;

  /// No description provided for @socialWhatsNew.
  ///
  /// In en, this message translates to:
  /// **'What\'\'s New'**
  String get socialWhatsNew;

  /// No description provided for @socialLive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get socialLive;

  /// No description provided for @socialNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get socialNow;

  /// No description provided for @socialFriendFallback.
  ///
  /// In en, this message translates to:
  /// **'Friend'**
  String get socialFriendFallback;

  /// No description provided for @socialFriendsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load friends activity'**
  String get socialFriendsLoadError;

  /// No description provided for @socialNoRecentFriendActivity.
  ///
  /// In en, this message translates to:
  /// **'No recent friend activity'**
  String get socialNoRecentFriendActivity;

  /// No description provided for @socialNoRecentFriendActivityHint.
  ///
  /// In en, this message translates to:
  /// **'Follow friends or check privacy settings to see what they are playing.'**
  String get socialNoRecentFriendActivityHint;

  /// No description provided for @socialWhatsNewLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load What\'\'s New'**
  String get socialWhatsNewLoadError;

  /// No description provided for @socialNoNewReleases.
  ///
  /// In en, this message translates to:
  /// **'No new releases yet'**
  String get socialNoNewReleases;

  /// No description provided for @socialRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get socialRefresh;

  /// No description provided for @socialClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get socialClose;

  /// No description provided for @modalCreditsTitle.
  ///
  /// In en, this message translates to:
  /// **'Credits'**
  String get modalCreditsTitle;

  /// No description provided for @modalCreditsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No credits available for this track.'**
  String get modalCreditsEmpty;

  /// No description provided for @modalPlaybackSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get modalPlaybackSpeed;

  /// No description provided for @settingsKeyboardShortcutsGroup.
  ///
  /// In en, this message translates to:
  /// **'Keyboard Shortcuts'**
  String get settingsKeyboardShortcutsGroup;

  /// No description provided for @settingsCustomShortcutsActive.
  ///
  /// In en, this message translates to:
  /// **'Custom shortcuts active'**
  String get settingsCustomShortcutsActive;

  /// No description provided for @settingsCustomShortcutsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Restore all shortcuts to their default bindings.'**
  String get settingsCustomShortcutsSubtitle;

  /// No description provided for @settingsResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset all'**
  String get settingsResetAll;

  /// No description provided for @settingsReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get settingsReset;

  /// No description provided for @settingsShortcutsReset.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts reset'**
  String get settingsShortcutsReset;

  /// No description provided for @settingsPressKeys.
  ///
  /// In en, this message translates to:
  /// **'Press keys...'**
  String get settingsPressKeys;

  /// No description provided for @settingsPressShortcutFor.
  ///
  /// In en, this message translates to:
  /// **'Press shortcut for {action}'**
  String settingsPressShortcutFor(String action);

  /// No description provided for @settingsPressShortcutHint.
  ///
  /// In en, this message translates to:
  /// **'Press any key combination, or Escape to cancel.'**
  String get settingsPressShortcutHint;

  /// No description provided for @settingsShortcutConflict.
  ///
  /// In en, this message translates to:
  /// **'Updated {action} (cleared conflict with {displaced})'**
  String settingsShortcutConflict(String action, String displaced);

  /// No description provided for @settingsShortcutUpdated.
  ///
  /// In en, this message translates to:
  /// **'{action} set to {binding}'**
  String settingsShortcutUpdated(String action, String binding);

  /// No description provided for @shortcutPlayPause.
  ///
  /// In en, this message translates to:
  /// **'Play or pause'**
  String get shortcutPlayPause;

  /// No description provided for @shortcutPreviousTrack.
  ///
  /// In en, this message translates to:
  /// **'Previous track'**
  String get shortcutPreviousTrack;

  /// No description provided for @shortcutNextTrack.
  ///
  /// In en, this message translates to:
  /// **'Next track'**
  String get shortcutNextTrack;

  /// No description provided for @shortcutSeekBack.
  ///
  /// In en, this message translates to:
  /// **'Seek back 5s'**
  String get shortcutSeekBack;

  /// No description provided for @shortcutSeekAhead.
  ///
  /// In en, this message translates to:
  /// **'Seek ahead 5s'**
  String get shortcutSeekAhead;

  /// No description provided for @shortcutVolumeUp.
  ///
  /// In en, this message translates to:
  /// **'Volume up'**
  String get shortcutVolumeUp;

  /// No description provided for @shortcutVolumeDown.
  ///
  /// In en, this message translates to:
  /// **'Volume down'**
  String get shortcutVolumeDown;

  /// No description provided for @shortcutMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get shortcutMute;

  /// No description provided for @shortcutShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get shortcutShuffle;

  /// No description provided for @shortcutRepeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get shortcutRepeat;

  /// No description provided for @shortcutLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get shortcutLyrics;

  /// No description provided for @shortcutQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get shortcutQueue;

  /// No description provided for @shortcutSearch.
  ///
  /// In en, this message translates to:
  /// **'Search / Command palette'**
  String get shortcutSearch;

  /// No description provided for @shortcutNavBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get shortcutNavBack;

  /// No description provided for @shortcutNavForward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get shortcutNavForward;

  /// No description provided for @shortcutZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get shortcutZoomIn;

  /// No description provided for @shortcutZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get shortcutZoomOut;

  /// No description provided for @shortcutZoomReset.
  ///
  /// In en, this message translates to:
  /// **'Default size'**
  String get shortcutZoomReset;

  /// No description provided for @settingsLicensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Open-source licenses'**
  String get settingsLicensesTitle;

  /// No description provided for @settingsLicensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'GPL-3.0-or-later & third-party notices'**
  String get settingsLicensesSubtitle;

  /// No description provided for @settingsLicensesSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search packages...'**
  String get settingsLicensesSearchHint;

  /// No description provided for @settingsLicensesNoResults.
  ///
  /// In en, this message translates to:
  /// **'No matching packages'**
  String get settingsLicensesNoResults;

  /// No description provided for @settingsLicensesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 license} other{{count} licenses}}'**
  String settingsLicensesCount(int count);

  /// No description provided for @settingsLicensesGplNoticeTitle.
  ///
  /// In en, this message translates to:
  /// **'wisp — GNU GPL v3.0 or later'**
  String get settingsLicensesGplNoticeTitle;

  /// No description provided for @settingsLicensesGplNoticeBody.
  ///
  /// In en, this message translates to:
  /// **'Copyright © 2026 wizeshi. This program comes with ABSOLUTELY NO WARRANTY. This is free software, and you are welcome to redistribute and modify it under the terms of the GNU General Public License v3.0 or later.'**
  String get settingsLicensesGplNoticeBody;

  /// No description provided for @settingsLicensesViewFullGpl.
  ///
  /// In en, this message translates to:
  /// **'View full license on GitHub'**
  String get settingsLicensesViewFullGpl;

  /// No description provided for @titleBarSearchSource.
  ///
  /// In en, this message translates to:
  /// **'Search source'**
  String get titleBarSearchSource;

  /// No description provided for @lyricsShareSelectionHint.
  ///
  /// In en, this message translates to:
  /// **'Select up to {max} contiguous lines ({selected} selected)'**
  String lyricsShareSelectionHint(int max, int selected);

  /// No description provided for @lyricsNoCartridgesAvailable.
  ///
  /// In en, this message translates to:
  /// **'No lyrics cartridges available.\nAdd some in the settings!'**
  String get lyricsNoCartridgesAvailable;

  /// No description provided for @lyricsImportedCount.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} lines ({syncLabel}) for \"{title}\"'**
  String lyricsImportedCount(int count, String syncLabel, String title);

  /// No description provided for @playerSourceStream.
  ///
  /// In en, this message translates to:
  /// **'Source Stream ({source})'**
  String playerSourceStream(String source);

  /// No description provided for @ytEngineSummaryNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get ytEngineSummaryNone;

  /// No description provided for @ytEngineSummaryUpdates.
  ///
  /// In en, this message translates to:
  /// **'Primary: {primary} • {count, plural, =1{1 update} other{{count} updates}} available'**
  String ytEngineSummaryUpdates(String primary, int count);

  /// No description provided for @ytEngineSummaryMissing.
  ///
  /// In en, this message translates to:
  /// **'Primary: {primary} • {count} missing'**
  String ytEngineSummaryMissing(String primary, int count);

  /// No description provided for @ytEngineSummaryActive.
  ///
  /// In en, this message translates to:
  /// **'Primary: {primary} • {count} active'**
  String ytEngineSummaryActive(String primary, int count);

  /// No description provided for @ytEngineInnerTubeXDesktopSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Companion Java daemon for high-quality streams & YT Music'**
  String get ytEngineInnerTubeXDesktopSubtitle;

  /// No description provided for @ytEngineInnerTubeXMobileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Bundled native Metrolist InnerTubeX engine'**
  String get ytEngineInnerTubeXMobileSubtitle;

  /// No description provided for @ytEngineNewPipeDesktopSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Companion Java daemon powered by NewPipeExtractor'**
  String get ytEngineNewPipeDesktopSubtitle;

  /// No description provided for @ytEngineNewPipeMobileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Bundled native NewPipeExtractor library'**
  String get ytEngineNewPipeMobileSubtitle;

  /// No description provided for @ytEngineYtDlpDesktopSubtitle.
  ///
  /// In en, this message translates to:
  /// **'External yt-dlp executable with Node.js runtime'**
  String get ytEngineYtDlpDesktopSubtitle;

  /// No description provided for @ytEngineYtDlpMobileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Managed yt-dlp binary via youtubedl-android'**
  String get ytEngineYtDlpMobileSubtitle;

  /// No description provided for @ytEngineNotSupportedIos.
  ///
  /// In en, this message translates to:
  /// **'Not supported on iOS.'**
  String get ytEngineNotSupportedIos;

  /// No description provided for @ytEngineAppleOnly.
  ///
  /// In en, this message translates to:
  /// **'Available on macOS and iOS only.'**
  String get ytEngineAppleOnly;

  /// No description provided for @ytRuntimeJavaTitle.
  ///
  /// In en, this message translates to:
  /// **'Java 21 Runtime (Temurin JRE)'**
  String get ytRuntimeJavaTitle;

  /// No description provided for @ytRuntimeJavaUsedBy.
  ///
  /// In en, this message translates to:
  /// **'Used by InnerTubeX & NewPipeExtractor'**
  String get ytRuntimeJavaUsedBy;

  /// No description provided for @ytRuntimeNodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Node.js Runtime'**
  String get ytRuntimeNodeTitle;

  /// No description provided for @ytRuntimeNodeUsedBy.
  ///
  /// In en, this message translates to:
  /// **'Used by YT-DLP'**
  String get ytRuntimeNodeUsedBy;

  /// No description provided for @ytRuntimeJavaMissing.
  ///
  /// In en, this message translates to:
  /// **'Java 21 missing'**
  String get ytRuntimeJavaMissing;

  /// No description provided for @ytRuntimeNodeReady.
  ///
  /// In en, this message translates to:
  /// **'Node ready'**
  String get ytRuntimeNodeReady;

  /// No description provided for @ytRuntimeNodeMissing.
  ///
  /// In en, this message translates to:
  /// **'Node.js missing'**
  String get ytRuntimeNodeMissing;

  /// No description provided for @ytEngineSwiftBundled.
  ///
  /// In en, this message translates to:
  /// **'Swift package (bundled)'**
  String get ytEngineSwiftBundled;

  /// No description provided for @ytEngineDartBundled.
  ///
  /// In en, this message translates to:
  /// **'Dart package (bundled)'**
  String get ytEngineDartBundled;

  /// No description provided for @ytEngineProgressPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing...'**
  String get ytEngineProgressPreparing;

  /// No description provided for @ytEngineProgressUpdatingYtDlp.
  ///
  /// In en, this message translates to:
  /// **'Updating yt-dlp...'**
  String get ytEngineProgressUpdatingYtDlp;

  /// No description provided for @ytEngineProgressValidating.
  ///
  /// In en, this message translates to:
  /// **'Validating and installing...'**
  String get ytEngineProgressValidating;

  /// No description provided for @ytEngineProgressStoppingJvm.
  ///
  /// In en, this message translates to:
  /// **'Stopping JVM daemons...'**
  String get ytEngineProgressStoppingJvm;

  /// No description provided for @ytEngineProgressDownloadingNode.
  ///
  /// In en, this message translates to:
  /// **'Downloading Node.js...'**
  String get ytEngineProgressDownloadingNode;

  /// No description provided for @ytEngineTestOk.
  ///
  /// In en, this message translates to:
  /// **'OK ({latencyMs}ms)'**
  String ytEngineTestOk(int latencyMs);

  /// No description provided for @ytEngineTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed: {error}'**
  String ytEngineTestFailed(String error);

  /// No description provided for @handoffTitle.
  ///
  /// In en, this message translates to:
  /// **'Handoff'**
  String get handoffTitle;

  /// No description provided for @handoffTitleWithDevice.
  ///
  /// In en, this message translates to:
  /// **'Handoff - {device}'**
  String handoffTitleWithDevice(String device);

  /// No description provided for @handoffStatusConnectedNoDevices.
  ///
  /// In en, this message translates to:
  /// **'Connected — no other devices online'**
  String get handoffStatusConnectedNoDevices;

  /// No description provided for @handoffStatusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get handoffStatusConnecting;

  /// No description provided for @handoffStatusReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting...'**
  String get handoffStatusReconnecting;

  /// No description provided for @handoffStatusDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get handoffStatusDisconnected;

  /// No description provided for @handoffStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get handoffStatusActive;

  /// No description provided for @handoffStateDisconnected.
  ///
  /// In en, this message translates to:
  /// **'disconnected'**
  String get handoffStateDisconnected;

  /// No description provided for @handoffStateConnecting.
  ///
  /// In en, this message translates to:
  /// **'connecting'**
  String get handoffStateConnecting;

  /// No description provided for @handoffStateConnected.
  ///
  /// In en, this message translates to:
  /// **'connected'**
  String get handoffStateConnected;

  /// No description provided for @handoffStateReconnecting.
  ///
  /// In en, this message translates to:
  /// **'reconnecting'**
  String get handoffStateReconnecting;

  /// No description provided for @handoffStateError.
  ///
  /// In en, this message translates to:
  /// **'error'**
  String get handoffStateError;

  /// No description provided for @handoffSecurityRetryBody.
  ///
  /// In en, this message translates to:
  /// **'Target device\'\'s connection security level is too low. Retry with lower, but equal, level security?'**
  String get handoffSecurityRetryBody;

  /// No description provided for @handoffFromDevice.
  ///
  /// In en, this message translates to:
  /// **'from {deviceName}'**
  String handoffFromDevice(String deviceName);

  /// No description provided for @handoffAllowAutoConnect.
  ///
  /// In en, this message translates to:
  /// **'Allow {deviceName} to connect automatically next time.'**
  String handoffAllowAutoConnect(String deviceName);

  /// No description provided for @handoffBannerWaiting.
  ///
  /// In en, this message translates to:
  /// **'Handoff | Waiting for approval...'**
  String get handoffBannerWaiting;

  /// No description provided for @handoffBannerControllingFrom.
  ///
  /// In en, this message translates to:
  /// **'Handoff | Controlling from {label}'**
  String handoffBannerControllingFrom(String label);

  /// No description provided for @handoffBannerListeningOn.
  ///
  /// In en, this message translates to:
  /// **'{source} | Listening on: {label}'**
  String handoffBannerListeningOn(String source, String label);

  /// No description provided for @handoffDeviceKindComputer.
  ///
  /// In en, this message translates to:
  /// **'Computer'**
  String get handoffDeviceKindComputer;

  /// No description provided for @handoffDeviceKindTablet.
  ///
  /// In en, this message translates to:
  /// **'Tablet'**
  String get handoffDeviceKindTablet;

  /// No description provided for @handoffDeviceKindSmartphone.
  ///
  /// In en, this message translates to:
  /// **'Smartphone'**
  String get handoffDeviceKindSmartphone;

  /// No description provided for @handoffDeviceKindSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get handoffDeviceKindSpeaker;

  /// No description provided for @handoffDeviceKindTv.
  ///
  /// In en, this message translates to:
  /// **'TV'**
  String get handoffDeviceKindTv;

  /// No description provided for @handoffDeviceKindAvr.
  ///
  /// In en, this message translates to:
  /// **'Receiver'**
  String get handoffDeviceKindAvr;

  /// No description provided for @handoffDeviceKindStb.
  ///
  /// In en, this message translates to:
  /// **'Set-top box'**
  String get handoffDeviceKindStb;

  /// No description provided for @handoffDeviceKindAudioDongle.
  ///
  /// In en, this message translates to:
  /// **'Audio dongle'**
  String get handoffDeviceKindAudioDongle;

  /// No description provided for @handoffDeviceKindGameConsole.
  ///
  /// In en, this message translates to:
  /// **'Game console'**
  String get handoffDeviceKindGameConsole;

  /// No description provided for @handoffDeviceKindCastVideo.
  ///
  /// In en, this message translates to:
  /// **'Cast video'**
  String get handoffDeviceKindCastVideo;

  /// No description provided for @handoffDeviceKindCastAudio.
  ///
  /// In en, this message translates to:
  /// **'Cast audio'**
  String get handoffDeviceKindCastAudio;

  /// No description provided for @handoffDeviceKindAutomobile.
  ///
  /// In en, this message translates to:
  /// **'Automobile'**
  String get handoffDeviceKindAutomobile;

  /// No description provided for @handoffDeviceKindSmartwatch.
  ///
  /// In en, this message translates to:
  /// **'Smartwatch'**
  String get handoffDeviceKindSmartwatch;

  /// No description provided for @handoffDeviceKindChromebook.
  ///
  /// In en, this message translates to:
  /// **'Chromebook'**
  String get handoffDeviceKindChromebook;

  /// No description provided for @audioOutputKindSpeakers.
  ///
  /// In en, this message translates to:
  /// **'Speakers'**
  String get audioOutputKindSpeakers;

  /// No description provided for @audioOutputKindHeadphones.
  ///
  /// In en, this message translates to:
  /// **'Headphones'**
  String get audioOutputKindHeadphones;

  /// No description provided for @audioOutputKindHeadset.
  ///
  /// In en, this message translates to:
  /// **'Headset'**
  String get audioOutputKindHeadset;

  /// No description provided for @audioOutputKindEarbuds.
  ///
  /// In en, this message translates to:
  /// **'Earbuds'**
  String get audioOutputKindEarbuds;

  /// No description provided for @audioOutputKindHearingAid.
  ///
  /// In en, this message translates to:
  /// **'Hearing Aid'**
  String get audioOutputKindHearingAid;

  /// No description provided for @audioOutputKindReceiver.
  ///
  /// In en, this message translates to:
  /// **'Receiver'**
  String get audioOutputKindReceiver;

  /// No description provided for @audioOutputKindAmplifier.
  ///
  /// In en, this message translates to:
  /// **'Amplifier'**
  String get audioOutputKindAmplifier;

  /// No description provided for @audioOutputKindSoundbar.
  ///
  /// In en, this message translates to:
  /// **'Soundbar'**
  String get audioOutputKindSoundbar;

  /// No description provided for @audioOutputKindTelevision.
  ///
  /// In en, this message translates to:
  /// **'TV'**
  String get audioOutputKindTelevision;

  /// No description provided for @audioOutputKindLineOut.
  ///
  /// In en, this message translates to:
  /// **'Line Out'**
  String get audioOutputKindLineOut;

  /// No description provided for @audioOutputKindDigitalOut.
  ///
  /// In en, this message translates to:
  /// **'Digital Out'**
  String get audioOutputKindDigitalOut;

  /// No description provided for @audioOutputKindHdmi.
  ///
  /// In en, this message translates to:
  /// **'HDMI'**
  String get audioOutputKindHdmi;

  /// No description provided for @audioOutputKindDisplayPort.
  ///
  /// In en, this message translates to:
  /// **'DisplayPort'**
  String get audioOutputKindDisplayPort;

  /// No description provided for @audioOutputKindVirtual.
  ///
  /// In en, this message translates to:
  /// **'Virtual'**
  String get audioOutputKindVirtual;

  /// No description provided for @audioOutputKindRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get audioOutputKindRemote;

  /// No description provided for @settingsScrobblingActive.
  ///
  /// In en, this message translates to:
  /// **'Active: {services}'**
  String settingsScrobblingActive(String services);

  /// No description provided for @settingsScrobblingActiveQueued.
  ///
  /// In en, this message translates to:
  /// **'Active: {services} · {count} queued'**
  String settingsScrobblingActiveQueued(String services, int count);

  /// No description provided for @marketplaceNewerVersion.
  ///
  /// In en, this message translates to:
  /// **'newer'**
  String get marketplaceNewerVersion;

  /// No description provided for @marketplaceDepFromRepo.
  ///
  /// In en, this message translates to:
  /// **'• {name} ({packageKey} v{version}) — from {repoName}'**
  String marketplaceDepFromRepo(
    String name,
    String packageKey,
    String version,
    String repoName,
  );

  /// No description provided for @storageStatusFull.
  ///
  /// In en, this message translates to:
  /// **'Cache full'**
  String get storageStatusFull;

  /// No description provided for @storageStatusWarning.
  ///
  /// In en, this message translates to:
  /// **'Near limit'**
  String get storageStatusWarning;

  /// No description provided for @storageStatusOperational.
  ///
  /// In en, this message translates to:
  /// **'Operational'**
  String get storageStatusOperational;

  /// No description provided for @storageTracksCachedTotal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 track cached total} other{{count} tracks cached total}}'**
  String storageTracksCachedTotal(int count);

  /// No description provided for @storageLegendDownloadedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} downloaded ({sizeMB} MB)'**
  String storageLegendDownloadedCount(int count, int sizeMB);

  /// No description provided for @storageLegendCachedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} cached ({sizeMB} MB)'**
  String storageLegendCachedCount(int count, int sizeMB);

  /// No description provided for @storageLegendFreeMb.
  ///
  /// In en, this message translates to:
  /// **'{sizeMB} MB free'**
  String storageLegendFreeMb(int sizeMB);

  /// No description provided for @storageDesktopFullBanner.
  ///
  /// In en, this message translates to:
  /// **'Storage limit reached. Playback auto-caching is paused to protect your downloaded music. Clear cache or raise limit to resume.'**
  String get storageDesktopFullBanner;

  /// No description provided for @storageDesktopWarningBanner.
  ///
  /// In en, this message translates to:
  /// **'Storage is nearly full. Oldest auto-cached tracks will be pruned when new music is streamed.'**
  String get storageDesktopWarningBanner;

  /// No description provided for @storageDownloadsCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Downloads ({count})'**
  String storageDownloadsCountLabel(int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'pt':
      {
        switch (locale.countryCode) {
          case 'PT':
            return AppLocalizationsPtPt();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'pt':
      return AppLocalizationsPt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
