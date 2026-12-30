// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'wisp Setup';

  @override
  String get commonBack => 'Back';

  @override
  String get commonClose => 'Close';

  @override
  String get commonMinimize => 'Minimize';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonRecommended => 'Recommended';

  @override
  String get commonInstalled => 'Installed';

  @override
  String get commonAlreadyInstalled => 'Already installed';

  @override
  String get commonRequired => 'Required';

  @override
  String get commonSelectAll => 'Select All';

  @override
  String get commonDeselectAll => 'Deselect All';

  @override
  String get commonLanguage => 'Language';

  @override
  String get commonSystemDefault => 'System';

  @override
  String get sidebarAdmin => 'Admin';

  @override
  String get sidebarSetupSteps => 'SETUP STEPS';

  @override
  String get sidebarGplLicense => 'GPLv3 License';

  @override
  String get shellStepWelcome => 'Welcome';

  @override
  String get shellStepChooseAction => 'Choose action';

  @override
  String get shellStepSetupMode => 'Setup mode';

  @override
  String get shellStepUninstall => 'Uninstall';

  @override
  String get shellStepReviewOptions => 'Review & options';

  @override
  String get shellStepRemoving => 'Removing';

  @override
  String get shellStepCleaningUp => 'Cleaning up files';

  @override
  String get shellStepComplete => 'Complete';

  @override
  String get shellStepSummary => 'Summary';

  @override
  String get shellStepUpdating => 'Updating';

  @override
  String get shellStepInstalling => 'Installing';

  @override
  String get shellStepCoreEngines => 'Core, engines & cartridges';

  @override
  String get shellStepReady => 'Ready';

  @override
  String get shellStepLaunchWisp => 'Launch wisp';

  @override
  String get shellStepComponents => 'Components';

  @override
  String get shellStepOptionsEngines => 'Options & engines';

  @override
  String get shellStepCartridges => 'Cartridges';

  @override
  String get shellStepExtensions => 'Extensions';

  @override
  String get shellStepApplyingChanges => 'Applying changes';

  @override
  String get shellCancelSetupTitle => 'Cancel setup?';

  @override
  String get shellKeepRunning => 'Keep running';

  @override
  String get shellStopAndExit => 'Stop & Exit';

  @override
  String get shellNextCartridges => 'Next: Cartridges';

  @override
  String get shellUninstallWisp => 'Uninstall wisp';

  @override
  String get shellCancelSetupBody =>
      'Setup is currently in progress. Closing now may leave the installation incomplete.';

  @override
  String shellInstallWithCartridges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cartridges',
      one: '1 cartridge',
    );
    return 'Install ($_temp0)';
  }

  @override
  String get shellInstallWithoutCartridges => 'Install without cartridges';

  @override
  String get welcomeManageTitle => 'Manage your wisp installation';

  @override
  String get welcomeTitle => 'Welcome to wisp Setup';

  @override
  String welcomeDetectedSub(String version, String path) {
    return 'Detected wisp $version at $path';
  }

  @override
  String get welcomeTagline =>
      'The open, fast & unified music player. Choose how you want to set it up.';

  @override
  String get welcomeRunningBanner =>
      'wisp is currently running. Setup will close it automatically before making changes.';

  @override
  String get welcomeCheckingEnv => 'Checking system environment...';

  @override
  String get welcomeExpressTitle => 'Express Install';

  @override
  String get welcomeExpressDesc =>
      'Installs wisp for your user account with all YouTube streaming engines (JVM, NewPipe, InnerTubeX, YT-DLP) and official cartridges.';

  @override
  String get welcomeCustomTitle => 'Custom Setup';

  @override
  String get welcomeCustomDescMac =>
      'Choose Applications folder scope, streaming engines, and modular cartridges.';

  @override
  String get welcomeCustomDescOther =>
      'Choose install location, per-user or system-wide scope, shortcuts, streaming engines, and modular cartridges.';

  @override
  String get welcomeUpdateTitle => 'Update / Reinstall wisp';

  @override
  String welcomeUpdateDesc(String version) {
    return 'Updates wisp to $version in place while keeping your existing settings, accounts, and data intact.';
  }

  @override
  String get welcomeModifyTitle => 'Modify or Repair Components';

  @override
  String get welcomeModifyDesc =>
      'Change install options, add or repair YouTube engines, or choose which modular cartridges to install.';

  @override
  String get welcomeUninstallDescMac =>
      'Removes wisp from Applications, with an option to either keep or clean up user data and runtimes.';

  @override
  String get welcomeUninstallDescOther =>
      'Removes wisp and OS shortcuts, with an option to either keep or clean up user data and runtimes.';

  @override
  String get welcomeLicensedGpl => 'Licensed under GNU GPLv3';

  @override
  String get welcomeViewLicense => 'View License';

  @override
  String get componentsTitle => 'Components & Install Options';

  @override
  String get componentsSubtitle =>
      'Configure where wisp is installed and choose which YouTube audio engines to include.';

  @override
  String get componentsSectionOptions => 'INSTALLATION OPTIONS';

  @override
  String get componentsScopeLabel => 'Install scope';

  @override
  String get componentsScopeCurrentUser => 'Current User';

  @override
  String get componentsScopeCurrentUserSubMac => '~/Applications (no password)';

  @override
  String get componentsScopeCurrentUserSubWin => 'No admin prompt required';

  @override
  String get componentsScopeAllUsersMac => 'All Users (/Applications)';

  @override
  String get componentsScopeAllUsersWin => 'All Users (Program Files)';

  @override
  String get componentsScopeAllUsersSubMac => 'May prompt for admin password';

  @override
  String get componentsScopeAllUsersSubWin => 'Prompts for UAC on install';

  @override
  String get componentsLocationLabel => 'Install location';

  @override
  String get componentsBrowse => 'Browse...';

  @override
  String get componentsPickFolderTitle => 'Select wisp installation folder';

  @override
  String componentsMacLocationLine(String path) {
    return 'Install location: $path/wisp.app';
  }

  @override
  String get componentsDesktopShortcut => 'Create Desktop shortcut';

  @override
  String get componentsStartMenuShortcut => 'Add Start Menu entry';

  @override
  String get componentsSectionEngines => 'CORE & YOUTUBE AUDIO ENGINES';

  @override
  String get componentsSectionEnginesSub =>
      'Install at least one engine to stream YouTube audio smoothly. You can also manage these later in Settings.';

  @override
  String componentsCoreTitle(String platform) {
    return 'Core ($platform)';
  }

  @override
  String get componentsCoreDesc =>
      'The wisp desktop application and embedded runtime assets.';

  @override
  String get componentsWebViewDesc =>
      'Required on Windows for embedded authentication & web flows. Skipped if already present.';

  @override
  String get componentsJvmTitle => 'Java 21 Runtime (JVM)';

  @override
  String get componentsJvmDesc =>
      'Eclipse Adoptium OpenJDK 21 JRE (~45 MB). Automatically selected when any JVM engine is enabled.';

  @override
  String get componentsRequiredByEngine => 'Required by engine';

  @override
  String get componentsInnerTubeXDesc =>
      'Fast SABR/UMP streaming engine with rich metadata and YouTube auth support (~8 MB).';

  @override
  String get componentsNeedsJvm => 'Needs JVM';

  @override
  String get componentsNewPipeDesc =>
      'Lightweight background YouTube stream extractor daemon (~12 MB).';

  @override
  String get componentsYtDlpDesc =>
      'Self-updating CLI fallback extractor with bundled Node.js runtime (~35 MB).';

  @override
  String get componentsSelfUpdating => 'Self-updating';

  @override
  String get cartridgesTitle => 'Modular Cartridges';

  @override
  String get cartridgesSubtitle =>
      'Select official cartridges for metadata, audio streaming, synchronized lyrics, and accounts. Dependencies are selected automatically.';

  @override
  String get cartridgesTrustBanner =>
      'Cartridges execute JavaScript code inside wisp. Only install cartridges from trusted authors.';

  @override
  String get cartridgesFetching => 'Fetching cartridge catalog...';

  @override
  String get cartridgesLoadFailed => 'Could not load cartridges';

  @override
  String get cartridgesEmptyFallback =>
      'No cartridges were found. You can retry or continue and install cartridges later in the Marketplace.';

  @override
  String cartridgesSelectedCount(int selected, int total) {
    return '$selected/$total selected';
  }

  @override
  String get cartridgesFilterAll => 'All';

  @override
  String get cartridgesFilterMetadata => 'Metadata';

  @override
  String get cartridgesFilterAudio => 'Audio';

  @override
  String get cartridgesFilterLyrics => 'Lyrics';

  @override
  String get cartridgesFilterAuth => 'Auth';

  @override
  String get cartridgesFilterScrobbling => 'Scrobbling';

  @override
  String get cartridgesFilterHandoff => 'Handoff';

  @override
  String get progressUninstallError => 'Uninstallation encountered an error';

  @override
  String get progressInstallError => 'Installation encountered an error';

  @override
  String progressStepOf(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get progressPreparing => 'Preparing...';

  @override
  String get progressUnknownError => 'Unknown error occurred.';

  @override
  String get progressHideLogs => 'Hide Detailed Logs';

  @override
  String get progressShowLogs => 'Show Detailed Logs';

  @override
  String get progressCopied => 'Copied!';

  @override
  String get progressCopyLogs => 'Copy logs';

  @override
  String get progressRetryStep => 'Retry step';

  @override
  String get progressSkipAndContinue => 'Skip & continue';

  @override
  String get progressBackToSetup => 'Back to setup';

  @override
  String get completeUninstallTitle => 'Uninstallation complete';

  @override
  String get completeInstallTitle => 'Installation complete';

  @override
  String get completeUninstallBody => 'wisp has been removed from your system.';

  @override
  String get completeReadyWin =>
      'wisp is ready to use. Launch it now or anytime from the Start Menu or Desktop.';

  @override
  String get completeReadyMac =>
      'wisp is ready to use. Launch it now or anytime from your Applications folder.';

  @override
  String get completeReadyLinux =>
      'wisp is ready to use. Launch it now or anytime from your application launcher.';

  @override
  String get completeInstalledComponents => 'INSTALLED COMPONENTS';

  @override
  String completeSkippedBanner(String items) {
    return 'Skipped optional steps: $items. You can install them later in wisp Settings.';
  }

  @override
  String get uninstallSubtitle =>
      'Review what will be removed from your system before uninstalling.';

  @override
  String get uninstallLocationLabel => 'Location';

  @override
  String get uninstallVersionLabel => 'Version';

  @override
  String get uninstallRunningWarning =>
      'wisp is currently running and will be closed before uninstalling.';

  @override
  String get uninstallRemoveDataTitle =>
      'Also remove user data, runtimes, and cartridges';

  @override
  String get uninstallRemoveDataDesc =>
      'Deletes cached songs, preferences, installed cartridges, Java 21 runtime, NewPipe, InnerTubeX, and YT-DLP. Leave unchecked if you plan to reinstall later.';

  @override
  String get uninstallScopeAllUsersAdmin => 'All Users (requires admin)';

  @override
  String get licenseDialogTitle => 'GNU General Public License v3';

  @override
  String get licenseDialogLead =>
      'wisp is Free Software licensed under the GNU GPLv3. Acceptance is not required to install or run the program.';
}
