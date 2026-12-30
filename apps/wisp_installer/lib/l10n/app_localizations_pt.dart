// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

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

/// The translations for Portuguese, as used in Portugal (`pt_PT`).
class AppLocalizationsPtPt extends AppLocalizationsPt {
  AppLocalizationsPtPt() : super('pt_PT');

  @override
  String get appTitle => 'Setup do wisp';

  @override
  String get commonBack => 'Voltar';

  @override
  String get commonClose => 'Fechar';

  @override
  String get commonMinimize => 'Minimizar';

  @override
  String get commonRetry => 'Tentar novamente';

  @override
  String get commonRecommended => 'Recomendado';

  @override
  String get commonInstalled => 'Instalado';

  @override
  String get commonAlreadyInstalled => 'Já instalado';

  @override
  String get commonRequired => 'Requerido';

  @override
  String get commonSelectAll => 'Selecionar Tudo';

  @override
  String get commonDeselectAll => 'Desselecionar Tudo';

  @override
  String get commonLanguage => 'Língua';

  @override
  String get commonSystemDefault => 'Sistema';

  @override
  String get sidebarAdmin => 'Admin';

  @override
  String get sidebarSetupSteps => 'PASSOS DA INSTALAÇÃO';

  @override
  String get sidebarGplLicense => 'Licença GPLv3';

  @override
  String get shellStepWelcome => 'Bem-vindo';

  @override
  String get shellStepChooseAction => 'Escolhe uma ação';

  @override
  String get shellStepSetupMode => 'Modo de instalação';

  @override
  String get shellStepUninstall => 'Desinstalar';

  @override
  String get shellStepReviewOptions => 'Rever e opções';

  @override
  String get shellStepRemoving => 'A remover';

  @override
  String get shellStepCleaningUp => 'A limpar ficheiros';

  @override
  String get shellStepComplete => 'Concluído';

  @override
  String get shellStepSummary => 'Resumo';

  @override
  String get shellStepUpdating => 'A atualizar';

  @override
  String get shellStepInstalling => 'A instalar';

  @override
  String get shellStepCoreEngines => 'Núcleo, motores e cartuchos';

  @override
  String get shellStepReady => 'Pronto';

  @override
  String get shellStepLaunchWisp => 'Abrir o wisp';

  @override
  String get shellStepComponents => 'Componentes';

  @override
  String get shellStepOptionsEngines => 'Opções e motores';

  @override
  String get shellStepCartridges => 'Cartuchos';

  @override
  String get shellStepExtensions => 'Extensões';

  @override
  String get shellStepApplyingChanges => 'A aplicar alterações';

  @override
  String get shellCancelSetupTitle => 'Cancelar instalação?';

  @override
  String get shellKeepRunning => 'Continuar em execução';

  @override
  String get shellStopAndExit => 'Parar e Sair';

  @override
  String get shellNextCartridges => 'Seguinte: Cartuchos';

  @override
  String get shellUninstallWisp => 'Desinstalar o wisp';

  @override
  String get shellCancelSetupBody =>
      'A instalação está em curso. Fechar agora pode deixar a instalação incompleta.';

  @override
  String shellInstallWithCartridges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cartuchos',
      one: '1 cartucho',
    );
    return 'Instalar ($_temp0)';
  }

  @override
  String get shellInstallWithoutCartridges => 'Instalar sem cartuchos';

  @override
  String get welcomeManageTitle => 'Gere a tua instalação do wisp';

  @override
  String get welcomeTitle => 'Bem-vindo à Instalação do wisp';

  @override
  String welcomeDetectedSub(String version, String path) {
    return 'Detetado wisp $version em $path';
  }

  @override
  String get welcomeTagline =>
      'O leitor de música aberto, rápido e unificado. Escolhe como o queres configurar.';

  @override
  String get welcomeRunningBanner =>
      'O wisp está em execução. A instalação irá fechá-lo automaticamente antes de fazer alterações.';

  @override
  String get welcomeCheckingEnv => 'A verificar o ambiente do sistema...';

  @override
  String get welcomeExpressTitle => 'Instalação Expressa';

  @override
  String get welcomeExpressDesc =>
      'Instala o wisp para a tua conta de utilizador com todos os motores de streaming do YouTube (JVM, NewPipe, InnerTubeX, YT-DLP) e cartuchos oficiais.';

  @override
  String get welcomeCustomTitle => 'Instalação Personalizada';

  @override
  String get welcomeCustomDescMac =>
      'Escolhe o âmbito da pasta Aplicações, os motores de streaming e os cartuchos modulares.';

  @override
  String get welcomeCustomDescOther =>
      'Escolhe a localização da instalação, o âmbito (utilizador atual ou sistema), atalhos, motores de streaming e cartuchos modulares.';

  @override
  String get welcomeUpdateTitle => 'Atualizar / Reinstalar o wisp';

  @override
  String welcomeUpdateDesc(String version) {
    return 'Atualiza o wisp para $version mantendo as tuas definições, contas e dados existentes intactos.';
  }

  @override
  String get welcomeModifyTitle => 'Modificar ou Reparar Componentes';

  @override
  String get welcomeModifyDesc =>
      'Altera opções de instalação, adiciona ou repara motores do YouTube, ou escolhe quais cartuchos modulares instalar.';

  @override
  String get welcomeUninstallDescMac =>
      'Remove o wisp das Aplicações, com opção de manter ou limpar os dados do utilizador e runtimes.';

  @override
  String get welcomeUninstallDescOther =>
      'Remove o wisp e os atalhos do sistema, com opção de manter ou limpar os dados do utilizador e runtimes.';

  @override
  String get welcomeLicensedGpl => 'Licenciado sob GNU GPLv3';

  @override
  String get welcomeViewLicense => 'Ver Licença';

  @override
  String get componentsTitle => 'Componentes & Opções de Instalação';

  @override
  String get componentsSubtitle =>
      'Configura onde o wisp é instalado e escolhe quais motores de áudio do YouTube incluir.';

  @override
  String get componentsSectionOptions => 'OPÇÕES DE INSTALAÇÃO';

  @override
  String get componentsScopeLabel => 'Âmbito de instalação';

  @override
  String get componentsScopeCurrentUser => 'Utilizador Atual';

  @override
  String get componentsScopeCurrentUserSubMac =>
      '~/Applications (sem palavra-passe)';

  @override
  String get componentsScopeCurrentUserSubWin =>
      'Não requer permissões de administrador';

  @override
  String get componentsScopeAllUsersMac =>
      'Todos os Utilizadores (/Applications)';

  @override
  String get componentsScopeAllUsersWin =>
      'Todos os Utilizadores (Program Files)';

  @override
  String get componentsScopeAllUsersSubMac =>
      'Pode pedir palavra-passe de administrador';

  @override
  String get componentsScopeAllUsersSubWin => 'Pede UAC durante a instalação';

  @override
  String get componentsLocationLabel => 'Localização da instalação';

  @override
  String get componentsBrowse => 'Procurar...';

  @override
  String get componentsPickFolderTitle =>
      'Seleciona a pasta de instalação do wisp';

  @override
  String componentsMacLocationLine(String path) {
    return 'Localização da instalação: $path/wisp.app';
  }

  @override
  String get componentsDesktopShortcut =>
      'Criar atalho no Ambiente de Trabalho';

  @override
  String get componentsStartMenuShortcut => 'Adicionar entrada no Menu Iniciar';

  @override
  String get componentsSectionEngines => 'NÚCLEO & MOTORES DE ÁUDIO DO YOUTUBE';

  @override
  String get componentsSectionEnginesSub =>
      'Instala pelo menos um motor para fazer stream de áudio do YouTube sem problemas. Também podes gerir isto mais tarde nas Definições.';

  @override
  String componentsCoreTitle(String platform) {
    return 'Núcleo ($platform)';
  }

  @override
  String get componentsCoreDesc =>
      'A aplicação de computador do wisp e os recursos de runtime embutidos.';

  @override
  String get componentsWebViewDesc =>
      'Necessário no Windows para autenticação embutida e fluxos web. Ignorado se já estiver presente.';

  @override
  String get componentsJvmTitle => 'Java 21 Runtime (JVM)';

  @override
  String get componentsJvmDesc =>
      'Eclipse Adoptium OpenJDK 21 JRE (~45 MB). Selecionado automaticamente quando qualquer motor JVM está ativado.';

  @override
  String get componentsRequiredByEngine => 'Exigido pelo motor';

  @override
  String get componentsInnerTubeXDesc =>
      'Motor rápido de streaming SABR/UMP com metadados completos e suporte a autenticação do YouTube (~8 MB).';

  @override
  String get componentsNeedsJvm => 'Requer JVM';

  @override
  String get componentsNewPipeDesc =>
      'Daemon leve em segundo plano para extração de streams do YouTube (~12 MB).';

  @override
  String get componentsYtDlpDesc =>
      'Extrator CLI alternativo com atualização automática e runtime Node.js incluído (~35 MB).';

  @override
  String get componentsSelfUpdating => 'Atualização automática';

  @override
  String get cartridgesTitle => 'Cartuchos Modulares';

  @override
  String get cartridgesSubtitle =>
      'Seleciona cartuchos oficiais para metadados, streaming de áudio, letras sincronizadas e contas. As dependências são selecionadas automaticamente.';

  @override
  String get cartridgesTrustBanner =>
      'Cartuchos correm código JavaScript dentro do wisp. Apenas instala cartuchos de autores que confias.';

  @override
  String get cartridgesFetching => 'A obter catálogo de cartuchos...';

  @override
  String get cartridgesLoadFailed => 'Não foi possível carregar os cartuchos';

  @override
  String get cartridgesEmptyFallback =>
      'Nenhum cartucho foi encontrado. Podes tentar novamente ou continuar e instalar cartuchos mais tarde no Mercado.';

  @override
  String cartridgesSelectedCount(int selected, int total) {
    return '$selected/$total selecionados';
  }

  @override
  String get cartridgesFilterAll => 'Todos';

  @override
  String get cartridgesFilterMetadata => 'Metadados';

  @override
  String get cartridgesFilterAudio => 'Áudio';

  @override
  String get cartridgesFilterLyrics => 'Letras';

  @override
  String get cartridgesFilterAuth => 'Autenticação';

  @override
  String get cartridgesFilterScrobbling => 'Registo';

  @override
  String get cartridgesFilterHandoff => 'Handoff';

  @override
  String get progressUninstallError =>
      'Ocorreu um erro durante a desinstalação';

  @override
  String get progressInstallError => 'Ocorreu um erro durante a instalação';

  @override
  String progressStepOf(int current, int total) {
    return 'Passo $current de $total';
  }

  @override
  String get progressPreparing => 'A preparar...';

  @override
  String get progressUnknownError => 'Ocorreu um erro desconhecido.';

  @override
  String get progressHideLogs => 'Esconder Registos Detalhados';

  @override
  String get progressShowLogs => 'Mostrar Registos Detalhados';

  @override
  String get progressCopied => 'Copiado!';

  @override
  String get progressCopyLogs => 'Copiar registos';

  @override
  String get progressRetryStep => 'Tentar passo novamente';

  @override
  String get progressSkipAndContinue => 'Ignorar e continuar';

  @override
  String get progressBackToSetup => 'Voltar à instalação';

  @override
  String get completeUninstallTitle => 'Desinstalação concluída';

  @override
  String get completeInstallTitle => 'Instalação concluída';

  @override
  String get completeUninstallBody => 'O wisp foi removido do teu sistema.';

  @override
  String get completeReadyWin =>
      'O wisp está pronto a usar. Abre-o agora ou a qualquer momento através do Menu Iniciar ou do Ambiente de Trabalho.';

  @override
  String get completeReadyMac =>
      'O wisp está pronto a usar. Abre-o agora ou a qualquer momento através da pasta Aplicações.';

  @override
  String get completeReadyLinux =>
      'O wisp está pronto a usar. Abre-o agora ou a qualquer momento através do lançador de aplicações.';

  @override
  String get completeInstalledComponents => 'COMPONENTES INSTALADOS';

  @override
  String completeSkippedBanner(String items) {
    return 'Passos opcionais ignorados: $items. Podes instalá-los mais tarde nas Definições do wisp.';
  }

  @override
  String get uninstallSubtitle =>
      'Revê o que será removido do teu sistema antes de desinstalar.';

  @override
  String get uninstallLocationLabel => 'Localização';

  @override
  String get uninstallVersionLabel => 'Versão';

  @override
  String get uninstallRunningWarning =>
      'O wisp está em execução e será fechado antes de desinstalar.';

  @override
  String get uninstallRemoveDataTitle =>
      'Remover também dados do utilizador, runtimes e cartuchos';

  @override
  String get uninstallRemoveDataDesc =>
      'Apaga músicas no cache, preferências, cartuchos instalados, Java 21 runtime, NewPipe, InnerTubeX e YT-DLP. Deixa desmarcado se planeias reinstalar mais tarde.';

  @override
  String get uninstallScopeAllUsersAdmin =>
      'Todos os Utilizadores (requer admin)';

  @override
  String get licenseDialogTitle => 'GNU General Public License v3';

  @override
  String get licenseDialogLead =>
      'O wisp é Software Livre licenciado sob a GNU GPLv3. Não é necessário aceitar para instalar ou executar o programa.';
}
