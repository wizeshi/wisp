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

  /// Window and app title for wisp installer. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp Setup'**
  String get appTitle;

  /// Generic back button label.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// Generic close button label.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// Window minimize button tooltip.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get commonMinimize;

  /// Generic retry button label.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// Badge label for recommended options.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get commonRecommended;

  /// Badge label for already-installed items.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get commonInstalled;

  /// Badge label for components already installed.
  ///
  /// In en, this message translates to:
  /// **'Already installed'**
  String get commonAlreadyInstalled;

  /// Badge label for required components.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get commonRequired;

  /// Button label to select all items.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get commonSelectAll;

  /// Button label to deselect all items.
  ///
  /// In en, this message translates to:
  /// **'Deselect All'**
  String get commonDeselectAll;

  /// Tooltip/label for installer language switcher.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get commonLanguage;

  /// Option to follow OS language.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get commonSystemDefault;

  /// Badge shown when installer is running elevated.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get sidebarAdmin;

  /// Uppercase heading above wizard step list.
  ///
  /// In en, this message translates to:
  /// **'SETUP STEPS'**
  String get sidebarSetupSteps;

  /// Link label to open license dialog.
  ///
  /// In en, this message translates to:
  /// **'GPLv3 License'**
  String get sidebarGplLicense;

  /// Wizard step title: Welcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome'**
  String get shellStepWelcome;

  /// Wizard step subtitle: Choose action.
  ///
  /// In en, this message translates to:
  /// **'Choose action'**
  String get shellStepChooseAction;

  /// Wizard step subtitle: Setup mode.
  ///
  /// In en, this message translates to:
  /// **'Setup mode'**
  String get shellStepSetupMode;

  /// Wizard step title: Uninstall.
  ///
  /// In en, this message translates to:
  /// **'Uninstall'**
  String get shellStepUninstall;

  /// Wizard step subtitle: Review & options.
  ///
  /// In en, this message translates to:
  /// **'Review & options'**
  String get shellStepReviewOptions;

  /// Wizard step title: Removing.
  ///
  /// In en, this message translates to:
  /// **'Removing'**
  String get shellStepRemoving;

  /// Wizard step subtitle: Cleaning up files.
  ///
  /// In en, this message translates to:
  /// **'Cleaning up files'**
  String get shellStepCleaningUp;

  /// Wizard step title: Complete.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get shellStepComplete;

  /// Wizard step subtitle: Summary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get shellStepSummary;

  /// Wizard step title: Updating.
  ///
  /// In en, this message translates to:
  /// **'Updating'**
  String get shellStepUpdating;

  /// Wizard step title: Installing.
  ///
  /// In en, this message translates to:
  /// **'Installing'**
  String get shellStepInstalling;

  /// Wizard step subtitle for express/update install.
  ///
  /// In en, this message translates to:
  /// **'Core, engines & cartridges'**
  String get shellStepCoreEngines;

  /// Wizard step title: Ready.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get shellStepReady;

  /// Wizard step subtitle / button label. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Launch wisp'**
  String get shellStepLaunchWisp;

  /// Wizard step title: Components.
  ///
  /// In en, this message translates to:
  /// **'Components'**
  String get shellStepComponents;

  /// Wizard step subtitle: Options & engines.
  ///
  /// In en, this message translates to:
  /// **'Options & engines'**
  String get shellStepOptionsEngines;

  /// Wizard step title: Cartridges.
  ///
  /// In en, this message translates to:
  /// **'Cartridges'**
  String get shellStepCartridges;

  /// Wizard step subtitle: Extensions.
  ///
  /// In en, this message translates to:
  /// **'Extensions'**
  String get shellStepExtensions;

  /// Wizard step subtitle: Applying changes.
  ///
  /// In en, this message translates to:
  /// **'Applying changes'**
  String get shellStepApplyingChanges;

  /// Confirm dialog title when closing installer mid-run.
  ///
  /// In en, this message translates to:
  /// **'Cancel setup?'**
  String get shellCancelSetupTitle;

  /// Button to keep installer running.
  ///
  /// In en, this message translates to:
  /// **'Keep running'**
  String get shellKeepRunning;

  /// Button to cancel installer and exit.
  ///
  /// In en, this message translates to:
  /// **'Stop & Exit'**
  String get shellStopAndExit;

  /// Button to advance to cartridge selection.
  ///
  /// In en, this message translates to:
  /// **'Next: Cartridges'**
  String get shellNextCartridges;

  /// Button/heading to uninstall wisp. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Uninstall wisp'**
  String get shellUninstallWisp;

  /// Confirmation body when closing installer during progress.
  ///
  /// In en, this message translates to:
  /// **'Setup is currently in progress. Closing now may leave the installation incomplete.'**
  String get shellCancelSetupBody;

  /// Install button label showing selected cartridge count.
  ///
  /// In en, this message translates to:
  /// **'Install ({count, plural, =1{1 cartridge} other{{count} cartridges}})'**
  String shellInstallWithCartridges(int count);

  /// Install button label when zero cartridges are selected.
  ///
  /// In en, this message translates to:
  /// **'Install without cartridges'**
  String get shellInstallWithoutCartridges;

  /// Welcome headline when wisp is already installed. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Manage your wisp installation'**
  String get welcomeManageTitle;

  /// Welcome headline on fresh install. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Welcome to wisp Setup'**
  String get welcomeTitle;

  /// Subtitle showing existing wisp installation.
  ///
  /// In en, this message translates to:
  /// **'Detected wisp {version} at {path}'**
  String welcomeDetectedSub(String version, String path);

  /// Subtitle tagline on welcome screen.
  ///
  /// In en, this message translates to:
  /// **'The open, fast & unified music player. Choose how you want to set it up.'**
  String get welcomeTagline;

  /// Warning banner when wisp is running. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp is currently running. Setup will close it automatically before making changes.'**
  String get welcomeRunningBanner;

  /// Loading text during preflight checks.
  ///
  /// In en, this message translates to:
  /// **'Checking system environment...'**
  String get welcomeCheckingEnv;

  /// Express install card title.
  ///
  /// In en, this message translates to:
  /// **'Express Install'**
  String get welcomeExpressTitle;

  /// Express install card description. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Installs wisp for your user account with all YouTube streaming engines (JVM, NewPipe, InnerTubeX, YT-DLP) and official cartridges.'**
  String get welcomeExpressDesc;

  /// Custom setup card title.
  ///
  /// In en, this message translates to:
  /// **'Custom Setup'**
  String get welcomeCustomTitle;

  /// Custom setup card description on macOS.
  ///
  /// In en, this message translates to:
  /// **'Choose Applications folder scope, streaming engines, and modular cartridges.'**
  String get welcomeCustomDescMac;

  /// Custom setup card description on Windows/Linux.
  ///
  /// In en, this message translates to:
  /// **'Choose install location, per-user or system-wide scope, shortcuts, streaming engines, and modular cartridges.'**
  String get welcomeCustomDescOther;

  /// Update card title. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Update / Reinstall wisp'**
  String get welcomeUpdateTitle;

  /// Update card description. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Updates wisp to {version} in place while keeping your existing settings, accounts, and data intact.'**
  String welcomeUpdateDesc(String version);

  /// Modify/repair card title.
  ///
  /// In en, this message translates to:
  /// **'Modify or Repair Components'**
  String get welcomeModifyTitle;

  /// Modify/repair card description.
  ///
  /// In en, this message translates to:
  /// **'Change install options, add or repair YouTube engines, or choose which modular cartridges to install.'**
  String get welcomeModifyDesc;

  /// Uninstall card description on macOS. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Removes wisp from Applications, with an option to either keep or clean up user data and runtimes.'**
  String get welcomeUninstallDescMac;

  /// Uninstall card description on Windows/Linux. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Removes wisp and OS shortcuts, with an option to either keep or clean up user data and runtimes.'**
  String get welcomeUninstallDescOther;

  /// Footer license text.
  ///
  /// In en, this message translates to:
  /// **'Licensed under GNU GPLv3'**
  String get welcomeLicensedGpl;

  /// Footer button to view license dialog.
  ///
  /// In en, this message translates to:
  /// **'View License'**
  String get welcomeViewLicense;

  /// Components step heading.
  ///
  /// In en, this message translates to:
  /// **'Components & Install Options'**
  String get componentsTitle;

  /// Components step subtitle. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Configure where wisp is installed and choose which YouTube audio engines to include.'**
  String get componentsSubtitle;

  /// Uppercase section header.
  ///
  /// In en, this message translates to:
  /// **'INSTALLATION OPTIONS'**
  String get componentsSectionOptions;

  /// Install scope label.
  ///
  /// In en, this message translates to:
  /// **'Install scope'**
  String get componentsScopeLabel;

  /// Scope tile title for current user.
  ///
  /// In en, this message translates to:
  /// **'Current User'**
  String get componentsScopeCurrentUser;

  /// Scope tile subtitle on macOS.
  ///
  /// In en, this message translates to:
  /// **'~/Applications (no password)'**
  String get componentsScopeCurrentUserSubMac;

  /// Scope tile subtitle on Windows.
  ///
  /// In en, this message translates to:
  /// **'No admin prompt required'**
  String get componentsScopeCurrentUserSubWin;

  /// Scope tile title for all users on macOS.
  ///
  /// In en, this message translates to:
  /// **'All Users (/Applications)'**
  String get componentsScopeAllUsersMac;

  /// Scope tile title for all users on Windows.
  ///
  /// In en, this message translates to:
  /// **'All Users (Program Files)'**
  String get componentsScopeAllUsersWin;

  /// All users scope subtitle on macOS.
  ///
  /// In en, this message translates to:
  /// **'May prompt for admin password'**
  String get componentsScopeAllUsersSubMac;

  /// All users scope subtitle on Windows.
  ///
  /// In en, this message translates to:
  /// **'Prompts for UAC on install'**
  String get componentsScopeAllUsersSubWin;

  /// Install directory label.
  ///
  /// In en, this message translates to:
  /// **'Install location'**
  String get componentsLocationLabel;

  /// Browse folder button label.
  ///
  /// In en, this message translates to:
  /// **'Browse...'**
  String get componentsBrowse;

  /// Folder picker dialog title. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Select wisp installation folder'**
  String get componentsPickFolderTitle;

  /// macOS install location summary line. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Install location: {path}/wisp.app'**
  String componentsMacLocationLine(String path);

  /// Checkbox label for desktop shortcut.
  ///
  /// In en, this message translates to:
  /// **'Create Desktop shortcut'**
  String get componentsDesktopShortcut;

  /// Checkbox label for Start Menu entry.
  ///
  /// In en, this message translates to:
  /// **'Add Start Menu entry'**
  String get componentsStartMenuShortcut;

  /// Uppercase section header.
  ///
  /// In en, this message translates to:
  /// **'CORE & YOUTUBE AUDIO ENGINES'**
  String get componentsSectionEngines;

  /// Subtitle explaining YouTube audio engines.
  ///
  /// In en, this message translates to:
  /// **'Install at least one engine to stream YouTube audio smoothly. You can also manage these later in Settings.'**
  String get componentsSectionEnginesSub;

  /// Core component title.
  ///
  /// In en, this message translates to:
  /// **'Core ({platform})'**
  String componentsCoreTitle(String platform);

  /// Core component description. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'The wisp desktop application and embedded runtime assets.'**
  String get componentsCoreDesc;

  /// WebView2 component description.
  ///
  /// In en, this message translates to:
  /// **'Required on Windows for embedded authentication & web flows. Skipped if already present.'**
  String get componentsWebViewDesc;

  /// JVM component title.
  ///
  /// In en, this message translates to:
  /// **'Java 21 Runtime (JVM)'**
  String get componentsJvmTitle;

  /// JVM component description.
  ///
  /// In en, this message translates to:
  /// **'Eclipse Adoptium OpenJDK 21 JRE (~45 MB). Automatically selected when any JVM engine is enabled.'**
  String get componentsJvmDesc;

  /// Badge when JVM is required by selected engine.
  ///
  /// In en, this message translates to:
  /// **'Required by engine'**
  String get componentsRequiredByEngine;

  /// InnerTubeX description.
  ///
  /// In en, this message translates to:
  /// **'Fast SABR/UMP streaming engine with rich metadata and YouTube auth support (~8 MB).'**
  String get componentsInnerTubeXDesc;

  /// Badge for engines requiring JVM.
  ///
  /// In en, this message translates to:
  /// **'Needs JVM'**
  String get componentsNeedsJvm;

  /// NewPipeExtractor description.
  ///
  /// In en, this message translates to:
  /// **'Lightweight background YouTube stream extractor daemon (~12 MB).'**
  String get componentsNewPipeDesc;

  /// YT-DLP component description.
  ///
  /// In en, this message translates to:
  /// **'Self-updating CLI fallback extractor with bundled Node.js runtime (~35 MB).'**
  String get componentsYtDlpDesc;

  /// Badge for self-updating component.
  ///
  /// In en, this message translates to:
  /// **'Self-updating'**
  String get componentsSelfUpdating;

  /// Cartridges step heading.
  ///
  /// In en, this message translates to:
  /// **'Modular Cartridges'**
  String get cartridgesTitle;

  /// Cartridges step subtitle.
  ///
  /// In en, this message translates to:
  /// **'Select official cartridges for metadata, audio streaming, synchronized lyrics, and accounts. Dependencies are selected automatically.'**
  String get cartridgesSubtitle;

  /// Security warning banner. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Cartridges execute JavaScript code inside wisp. Only install cartridges from trusted authors.'**
  String get cartridgesTrustBanner;

  /// Loading message while fetching catalog.
  ///
  /// In en, this message translates to:
  /// **'Fetching cartridge catalog...'**
  String get cartridgesFetching;

  /// Error heading when catalog fails to load.
  ///
  /// In en, this message translates to:
  /// **'Could not load cartridges'**
  String get cartridgesLoadFailed;

  /// Fallback message when no cartridges are returned.
  ///
  /// In en, this message translates to:
  /// **'No cartridges were found. You can retry or continue and install cartridges later in the Marketplace.'**
  String get cartridgesEmptyFallback;

  /// Count of selected cartridges.
  ///
  /// In en, this message translates to:
  /// **'{selected}/{total} selected'**
  String cartridgesSelectedCount(int selected, int total);

  /// Cartridge filter chip: All.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get cartridgesFilterAll;

  /// Cartridge filter chip: Metadata.
  ///
  /// In en, this message translates to:
  /// **'Metadata'**
  String get cartridgesFilterMetadata;

  /// Cartridge filter chip: Audio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get cartridgesFilterAudio;

  /// Cartridge filter chip: Lyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get cartridgesFilterLyrics;

  /// Cartridge filter chip: Auth.
  ///
  /// In en, this message translates to:
  /// **'Auth'**
  String get cartridgesFilterAuth;

  /// Cartridge filter chip: Scrobbling.
  ///
  /// In en, this message translates to:
  /// **'Scrobbling'**
  String get cartridgesFilterScrobbling;

  /// Cartridge filter chip: Handoff.
  ///
  /// In en, this message translates to:
  /// **'Handoff'**
  String get cartridgesFilterHandoff;

  /// Heading when uninstall fails.
  ///
  /// In en, this message translates to:
  /// **'Uninstallation encountered an error'**
  String get progressUninstallError;

  /// Heading when install fails.
  ///
  /// In en, this message translates to:
  /// **'Installation encountered an error'**
  String get progressInstallError;

  /// Step progress text.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String progressStepOf(int current, int total);

  /// Status before steps start.
  ///
  /// In en, this message translates to:
  /// **'Preparing...'**
  String get progressPreparing;

  /// Fallback error text.
  ///
  /// In en, this message translates to:
  /// **'Unknown error occurred.'**
  String get progressUnknownError;

  /// Toggle button to hide console logs.
  ///
  /// In en, this message translates to:
  /// **'Hide Detailed Logs'**
  String get progressHideLogs;

  /// Toggle button to show console logs.
  ///
  /// In en, this message translates to:
  /// **'Show Detailed Logs'**
  String get progressShowLogs;

  /// Feedback after copying logs.
  ///
  /// In en, this message translates to:
  /// **'Copied!'**
  String get progressCopied;

  /// Button to copy installer logs.
  ///
  /// In en, this message translates to:
  /// **'Copy logs'**
  String get progressCopyLogs;

  /// Button to retry failed task.
  ///
  /// In en, this message translates to:
  /// **'Retry step'**
  String get progressRetryStep;

  /// Button to skip optional failed task.
  ///
  /// In en, this message translates to:
  /// **'Skip & continue'**
  String get progressSkipAndContinue;

  /// Button to return to setup options.
  ///
  /// In en, this message translates to:
  /// **'Back to setup'**
  String get progressBackToSetup;

  /// Heading after uninstall completes.
  ///
  /// In en, this message translates to:
  /// **'Uninstallation complete'**
  String get completeUninstallTitle;

  /// Heading after install completes.
  ///
  /// In en, this message translates to:
  /// **'Installation complete'**
  String get completeInstallTitle;

  /// Body copy after uninstall. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp has been removed from your system.'**
  String get completeUninstallBody;

  /// Body copy after Windows install. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp is ready to use. Launch it now or anytime from the Start Menu or Desktop.'**
  String get completeReadyWin;

  /// Body copy after macOS install. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp is ready to use. Launch it now or anytime from your Applications folder.'**
  String get completeReadyMac;

  /// Body copy after Linux install. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp is ready to use. Launch it now or anytime from your application launcher.'**
  String get completeReadyLinux;

  /// Uppercase section header.
  ///
  /// In en, this message translates to:
  /// **'INSTALLED COMPONENTS'**
  String get completeInstalledComponents;

  /// Banner listing skipped optional steps. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'Skipped optional steps: {items}. You can install them later in wisp Settings.'**
  String completeSkippedBanner(String items);

  /// Subtitle on uninstall options screen.
  ///
  /// In en, this message translates to:
  /// **'Review what will be removed from your system before uninstalling.'**
  String get uninstallSubtitle;

  /// Info row label: Location.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get uninstallLocationLabel;

  /// Info row label: Version.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get uninstallVersionLabel;

  /// Warning when wisp is running before uninstall. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp is currently running and will be closed before uninstalling.'**
  String get uninstallRunningWarning;

  /// Checkbox title to remove user data on uninstall.
  ///
  /// In en, this message translates to:
  /// **'Also remove user data, runtimes, and cartridges'**
  String get uninstallRemoveDataTitle;

  /// Checkbox description for removing user data.
  ///
  /// In en, this message translates to:
  /// **'Deletes cached songs, preferences, installed cartridges, Java 21 runtime, NewPipe, InnerTubeX, and YT-DLP. Leave unchecked if you plan to reinstall later.'**
  String get uninstallRemoveDataDesc;

  /// All users scope label on Windows/Linux uninstall screen.
  ///
  /// In en, this message translates to:
  /// **'All Users (requires admin)'**
  String get uninstallScopeAllUsersAdmin;

  /// License dialog title.
  ///
  /// In en, this message translates to:
  /// **'GNU General Public License v3'**
  String get licenseDialogTitle;

  /// License dialog intro text. Keep app name lowercase: wisp.
  ///
  /// In en, this message translates to:
  /// **'wisp is Free Software licensed under the GNU GPLv3. Acceptance is not required to install or run the program.'**
  String get licenseDialogLead;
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
