// Copyright © 2026 wizeshi

import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/material_symbols_icons.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/dj/data/dj_constants.dart';
import 'package:wisp/features/dj/services/dj_session_controller.dart';
import 'package:wisp/features/dj/widgets/dj_chat_bubble.dart';
import 'package:wisp/features/dj/widgets/dj_now_playing_banner.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class DJView extends StatefulWidget {
  const DJView({super.key});

  @override
  State<DJView> createState() => _DJViewState();
}

class _DJViewState extends State<DJView> {
  late final TextEditingController _textSubmissionController;
  final ScrollController _scrollController = ScrollController();

  late final String _randomTitle;
  late final String _randomHint;
  int _lastMessageCount = 0;

  @override
  void initState() {
    super.initState();
    _textSubmissionController = TextEditingController();
    _randomTitle = (List<String>.from(djTextInputTitles)..shuffle()).first;
    _randomHint = (List<String>.from(djTextInputHints)..shuffle()).first;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = context.read<DJSessionController>();
      controller.probeCapabilities();
      if (controller.messages.isNotEmpty) {
        _scrollToBottom();
      }
    });
  }

  @override
  void dispose() {
    _textSubmissionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _handleSubmitted(String text) async {
    final controller = context.read<DJSessionController>();
    final query = text.trim();
    if (query.isEmpty || controller.isBusy) return;
    _textSubmissionController.clear();
    await controller.startSession(prompt: query);
  }

  Widget _buildHeaderControls(
    BuildContext context,
    DJSessionController controller, {
    required bool isDesktop,
  }) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final options = controller.availableProviders;
    final preferred = controller.preferredProviderId;
    final activeCaps = controller.activeCapabilities;

    final selectedOption = options.firstWhere(
      (o) => o.id == preferred,
      orElse: () => options.first,
    );

    final providerLabel = selectedOption.id == DJSessionController.autoProviderId
        ? context.l10n.djAutoProviderLabel(activeCaps.displayName)
        : selectedOption.displayName;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        PopupMenuButton<String>(
          tooltip: context.l10n.djSelectProviderTooltip,
          initialValue: selectedOption.id,
          onSelected: (value) async {
            await controller.setPreferredProvider(value);
          },
          itemBuilder: (context) => [
            for (final opt in options)
              PopupMenuItem<String>(
                value: opt.id,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      opt.id == selectedOption.id
                          ? Icons.check_rounded
                          : (opt.isBuiltIn
                                ? Symbols.graphic_eq
                                : Symbols.headphones),
                      size: 18,
                      color: opt.id == selectedOption.id
                          ? theme.colorScheme.primary
                          : colors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(opt.displayName),
                          if (opt.available == false)
                            Text(
                              opt.unavailableReason ??
                                  context.l10n.ytEnginesStatusUnavailable,
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.textMuted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.7,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  controller.isUsingCartridgeDJ
                      ? Symbols.headphones
                      : Symbols.graphic_eq,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  providerLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
        if (activeCaps.supportsCommentary)
          FilterChip(
            label: Text(
              context.l10n.djAutoSkipVoice,
              style: const TextStyle(fontSize: 12),
            ),
            avatar: Icon(
              controller.autoSkipVoice
                  ? Symbols.voice_over_off
                  : Symbols.record_voice_over,
              size: 16,
            ),
            selected: controller.autoSkipVoice,
            visualDensity: VisualDensity.compact,
            onSelected: (value) => controller.setAutoSkipVoice(value),
          ),
      ],
    );
  }

  Widget _buildFallbackNoticeBanner(
    BuildContext context,
    String notice, {
    bool centered = false,
  }) {
    final colors = context.colors;
    return Align(
      alignment: centered ? Alignment.center : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520.0),
        child: Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Symbols.info, size: 16, color: colors.textSecondary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  notice,
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showInfoDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(context.l10n.djInfoDialogTitle),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420.0),
            child: const WispSingleChildScrollView(
              child: Text(
                'wisp supports cartridge-backed DJ overrides (such as Spotify DJ X) '
                'as well as its built-in local wisp DJ.\n\n'
                'Use the provider chip at the top to switch between Auto, an enabled '
                'cartridge DJ, or wisp DJ. When using a cartridge DJ with spoken '
                'commentary, you can skip speech anytime or turn on Auto-skip voice '
                'while keeping transcripts in chat.\n\n'
                'wisp DJ runs locally using your listening history tags and similar-track '
                'recommendations (unlocks after 15 finished tracks). Cartridge DJs bypass '
                'that local gate and gracefully fall back to wisp DJ if unavailable.',
              ),
            ),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.l10n.commonClose),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<DJSessionController>();
    final (hasEnoughData, finishedCount) = context
        .select<ListeningHabitsService, (bool, int)>(
          (h) => (h.hasEnoughData, h.hasEnoughData ? 15 : h.history.length),
        );
    final isDJModeActive = context.select<WispAudioHandler, bool>(
      (h) => h.isDJMode,
    );

    final isDesktop = isDesktopPlatform;
    final messages = controller.messages;
    if (messages.length != _lastMessageCount) {
      _lastMessageCount = messages.length;
      _scrollToBottom();
    }

    final showUnlockGate =
        controller.requiresListeningHistoryGate && !hasEnoughData;
    final activeCaps = controller.activeCapabilities;
    final isBusy = controller.isBusy;

    if (showUnlockGate) {
      const targetCount = ListeningHabitsService.minRequiredTracksForDJ;
      final theme = Theme.of(context);

      final emptyContent = Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            32.0,
            16.0,
            32.0,
            isDesktop ? 32.0 : mobileBottomBarPadding(context, extra: 24.0),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeaderControls(
                  context,
                  controller,
                  isDesktop: isDesktop,
                ),
                if (controller.fallbackNotice != null)
                  _buildFallbackNoticeBanner(
                    context,
                    controller.fallbackNotice!,
                    centered: true,
                  ),
                const SizedBox(height: 24),
                Icon(
                  Symbols.graphic_eq,
                  size: 64,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  context.l10n.djNeedsMoreVibes,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Finish a few more tracks so wisp DJ can learn your taste and curate sets for you.\n($finishedCount / $targetCount tracks finished)',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: 220,
                  child: LinearProgressIndicator(
                    value: (finishedCount / targetCount).clamp(0.0, 1.0),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      if (isDesktop) {
        return emptyContent;
      }

      return SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: Row(
                children: [
                  GenericIconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => NavigationHistory.instance.goBack(),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'DJ',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: emptyContent),
          ],
        ),
      );
    }

    final suggestions = activeCaps.suggestions.isNotEmpty
        ? activeCaps.suggestions
        : controller.builtinSuggestions.values.toList(growable: false);
    final primaryActionLabel = isDJModeActive &&
            activeCaps.supportsVibeSwitch
        ? context.l10n.playerSwitchVibe
        : context.l10n.djLetDjPick;

    return SafeArea(
      bottom: false,
      child: _DJKeyboardInsetPadding(
        isDesktop: isDesktop,
        onKeyboardExpanded: _scrollToBottom,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isDesktop) ...[
              Row(
                children: [
                  GenericIconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => NavigationHistory.instance.goBack(),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'DJ',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8.0),
            ],
            _buildHeaderControls(context, controller, isDesktop: isDesktop),
            if (controller.fallbackNotice != null)
              _buildFallbackNoticeBanner(context, controller.fallbackNotice!),
            const SizedBox(height: 12.0),
            Selector<WispAudioHandler, (GenericSong?, bool)>(
              selector: (context, h) => (h.currentTrack, h.isPlaying),
              builder: (context, state, _) {
                final (currentTrack, isPlaying) = state;
                return DJNowPlayingBanner(
                  track: currentTrack,
                  isPlaying: isPlaying,
                  badgeLabel: currentTrack?.isNarration == true
                      ? context.l10n.djIsSpeaking
                      : activeCaps.displayName,
                  onSkipSpeech: currentTrack?.isNarration == true
                      ? () => context.read<PlaybackCoordinator>().skipDJSpeech()
                      : null,
                );
              },
            ),
            const SizedBox(height: 12.0),
            Expanded(
              child: messages.isEmpty
                  ? const SizedBox.shrink()
                  : WispListView.builder(
                      controller: _scrollController,
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final item = messages[index];
                        return DJChatBubble(
                          message: item.text,
                          isUserMessage: item.isUser,
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12.0),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  _randomTitle,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8.0),
                if (suggestions.isNotEmpty) ...[
                  SizedBox(
                    height: 40.0,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: const {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.mouse,
                          PointerDeviceKind.trackpad,
                        },
                      ),
                      child: WispListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: isDesktop
                            ? null
                            : const BouncingScrollPhysics(),
                        itemCount: suggestions.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                        itemBuilder: (context, index) {
                          final label = suggestions[index];
                          return GenericElevatedButton(
                            onPressed: isBusy || !activeCaps.supportsPrompts
                                ? null
                                : () => _handleSubmitted(label),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14.0,
                            ),
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8.0),
                ],
                Builder(
                  builder: (context) {
                    const controlHeight = 48.0;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        isDesktop
                            ? SizedBox(
                                height: controlHeight,
                                child: GenericFilledButton.icon(
                                  minimumSize: const Size(0, controlHeight),
                                  label: Text(primaryActionLabel),
                                  icon: Icon(
                                    isDJModeActive &&
                                            activeCaps.supportsVibeSwitch
                                        ? Symbols.shuffle
                                        : Symbols.headphones,
                                  ),
                                  onPressed: isBusy
                                      ? null
                                      : () => isDJModeActive &&
                                                activeCaps.supportsVibeSwitch
                                            ? controller.switchVibe()
                                            : controller.startSession(),
                                ),
                              )
                            : SizedBox(
                                width: controlHeight,
                                height: controlHeight,
                                child: GenericIconButton.filled(
                                  constraints: const BoxConstraints.tightFor(
                                    width: controlHeight,
                                    height: controlHeight,
                                  ),
                                  minimumSize: const Size.square(controlHeight),
                                  icon: Icon(
                                    isDJModeActive &&
                                            activeCaps.supportsVibeSwitch
                                        ? Symbols.shuffle
                                        : Symbols.headphones,
                                  ),
                                  tooltip: primaryActionLabel,
                                  onPressed: isBusy
                                      ? null
                                      : () => isDJModeActive &&
                                                activeCaps.supportsVibeSwitch
                                            ? controller.switchVibe()
                                            : controller.startSession(),
                                ),
                              ),
                        const SizedBox(width: 8.0),
                        Expanded(
                          child: SizedBox(
                            height: controlHeight,
                            child: TextField(
                              controller: _textSubmissionController,
                              enabled: !isBusy && activeCaps.supportsPrompts,
                              maxLength: 500,
                              maxLines: 1,
                              textAlignVertical: TextAlignVertical.center,
                              decoration: InputDecoration(
                                constraints: const BoxConstraints.tightFor(
                                  height: controlHeight,
                                ),
                                counterText: '',
                                hintText: isBusy
                                    ? context.l10n.djIsThinking
                                    : (!activeCaps.supportsPrompts
                                          ? context.l10n.djPromptsUnavailable
                                          : _randomHint),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14.0,
                                  vertical: 0.0,
                                ),
                                border: const OutlineInputBorder(),
                                suffixIconConstraints:
                                    const BoxConstraints.tightFor(
                                      width: controlHeight,
                                      height: controlHeight,
                                    ),
                                suffixIcon: isBusy
                                    ? const Center(
                                        child: WispSpinner(
                                          size: 20,
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : GenericIconButton(
                                        constraints:
                                            const BoxConstraints.tightFor(
                                              width: controlHeight,
                                              height: controlHeight,
                                            ),
                                        icon: const Icon(Symbols.send),
                                        onPressed: activeCaps.supportsPrompts
                                            ? () => _handleSubmitted(
                                                _textSubmissionController.text,
                                              )
                                            : null,
                                      ),
                              ),
                              onSubmitted: _handleSubmitted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8.0),
                        SizedBox(
                          width: controlHeight,
                          height: controlHeight,
                          child: GenericIconButton.filled(
                            constraints: const BoxConstraints.tightFor(
                              width: controlHeight,
                              height: controlHeight,
                            ),
                            minimumSize: const Size.square(controlHeight),
                            icon: const Icon(Symbols.info),
                            onPressed: () => _showInfoDialog(context),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DJKeyboardInsetPadding extends StatefulWidget {
  final bool isDesktop;
  final VoidCallback onKeyboardExpanded;
  final Widget child;

  const _DJKeyboardInsetPadding({
    required this.isDesktop,
    required this.onKeyboardExpanded,
    required this.child,
  });

  @override
  State<_DJKeyboardInsetPadding> createState() =>
      _DJKeyboardInsetPaddingState();
}

class _DJKeyboardInsetPaddingState extends State<_DJKeyboardInsetPadding> {
  double _lastViewInsetsBottom = 0;

  @override
  Widget build(BuildContext context) {
    final viewInsetsBottom = widget.isDesktop
        ? 0.0
        : MediaQuery.viewInsetsOf(context).bottom;
    final bottomPadding = widget.isDesktop
        ? 16.0
        : (viewInsetsBottom > 0
              ? viewInsetsBottom + 12.0
              : mobileBottomBarPadding(context, extra: 16.0));

    if (!widget.isDesktop && viewInsetsBottom > _lastViewInsetsBottom) {
      widget.onKeyboardExpanded();
    }
    _lastViewInsetsBottom = viewInsetsBottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16.0,
        widget.isDesktop ? 16.0 : 8.0,
        16.0,
        bottomPadding,
      ),
      child: widget.child,
    );
  }
}
