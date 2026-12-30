// Copyright © 2026 wizeshi

library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/dj/models/dj_chat_message.dart';
import 'package:wisp/features/dj/services/builtin_dj_engine.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/listening_habits_service.dart';

/// Describes a selectable DJ provider (built-in wisp DJ or a DJ-capable cartridge).
class DJProviderOption {
  final String id;
  final String displayName;
  final bool isBuiltIn;
  final bool? available;
  final String? unavailableReason;

  const DJProviderOption({
    required this.id,
    required this.displayName,
    required this.isBuiltIn,
    this.available,
    this.unavailableReason,
  });
}

/// Central controller managing DJ provider override selection, availability
/// probing, fallback to wisp's built-in DJ, session cursor pagination, live
/// spoken narration transcripts, and chat history.
class DJSessionController extends ChangeNotifier {
  static const String builtinProviderId = BuiltinDJEngine.providerId;
  static const String autoProviderId = 'auto';

  MetadataManager? _metadataManager;
  PreferencesProvider? _preferences;
  WispAudioHandler? _audioHandler;
  PlaybackCoordinator? _coordinator;
  ListeningHabitsService _habits;

  final Map<String, DJCapabilities> _capabilitiesCache = {};
  final Set<String> _probingCartridges = {};
  final Set<String> _spokenTrackIds = {};
  final List<DJChatMessage> _messages = [];

  String _lastPrefsSignature = '';
  String _lastMetadataSignature = '';

  String? _sessionId;
  String? _sessionProviderId;
  Map<String, dynamic>? _nextCursor;
  int? _nextSegmentStartIndex;
  String? _fallbackNotice;
  String? _lastError;
  bool _isBusy = false;
  bool _isRefilling = false;
  bool _disposed = false;
  bool _lastMessageWasNarration = false;
  Future<bool>? _activeRefillFuture;
  bool _probeScheduled = false;

  Map<String, String> _builtinSuggestions =
      BuiltinDJEngine.buildDynamicSuggestions();

  DJSessionController({ListeningHabitsService? habits})
    : _habits = habits ?? ListeningHabitsService.instance;

  List<DJChatMessage> get messages => List.unmodifiable(_messages);
  String? get sessionId => _sessionId;
  String? get sessionProviderId => _sessionProviderId;
  Map<String, dynamic>? get nextCursor => _nextCursor;
  String? get fallbackNotice => _fallbackNotice;
  String? get lastError => _lastError;
  bool get isBusy => _isBusy;
  bool get isRefilling => _isRefilling;
  Map<String, String> get builtinSuggestions => _builtinSuggestions;

  String get preferredProviderId =>
      _preferences?.preferredDJProvider ?? autoProviderId;

  bool get autoSkipVoice => _preferences?.autoSkipDJVoice ?? false;

  /// All DJ-capable metadata cartridges currently enabled.
  List<MetadataCartridge> get djCartridges =>
      _metadataManager?.djCapableCartridges ?? const <MetadataCartridge>[];

  /// All selectable provider options for UI pickers.
  List<DJProviderOption> get availableProviders {
    final options = <DJProviderOption>[
      const DJProviderOption(
        id: autoProviderId,
        displayName: 'Auto',
        isBuiltIn: false,
        available: true,
      ),
    ];
    for (final c in djCartridges) {
      final id = c.cartridgeId.toLowerCase();
      final caps = _capabilitiesCache[id];
      options.add(
        DJProviderOption(
          id: id,
          displayName: caps?.displayName ?? '${c.displayName} DJ',
          isBuiltIn: false,
          available: caps?.available,
          unavailableReason: caps?.unavailableReason,
        ),
      );
    }
    options.add(
      const DJProviderOption(
        id: builtinProviderId,
        displayName: BuiltinDJEngine.displayName,
        isBuiltIn: true,
        available: true,
      ),
    );
    return options;
  }

  /// Resolves the active DJ provider ID (`'builtin'` or a cartridge ID).
  String get effectiveProviderId {
    final pref = preferredProviderId.trim().toLowerCase();
    if (pref == builtinProviderId) return builtinProviderId;

    final cartridges = djCartridges;
    if (cartridges.isEmpty) return builtinProviderId;

    if (pref != autoProviderId && pref.isNotEmpty) {
      for (final c in cartridges) {
        final id = c.cartridgeId.toLowerCase();
        if (id == pref) {
          final caps = _capabilitiesCache[id];
          if (caps != null && !caps.available && !caps.transientError) {
            return builtinProviderId;
          }
          return id;
        }
      }
      return builtinProviderId;
    }

    // Auto mode: pick highest-priority enabled DJ-capable cartridge that is not
    // definitely unavailable.
    for (final c in cartridges) {
      final id = c.cartridgeId.toLowerCase();
      final caps = _capabilitiesCache[id];
      if (caps == null || caps.available || caps.transientError) {
        return id;
      }
    }
    return builtinProviderId;
  }

  bool get isUsingCartridgeDJ => effectiveProviderId != builtinProviderId;

  /// Cartridge DJs know the user's taste server-side and bypass wisp's 15-track
  /// local Listening Habits unlock gate.
  bool get requiresListeningHistoryGate => !isUsingCartridgeDJ;

  DJCapabilities get activeCapabilities {
    final id = effectiveProviderId;
    if (id == builtinProviderId) {
      return DJCapabilities(
        available: true,
        providerId: builtinProviderId,
        displayName: BuiltinDJEngine.displayName,
        supportsPrompts: true,
        supportsVibeSwitch: true,
        supportsCommentary: false,
        suggestions: _builtinSuggestions.values.toList(growable: false),
      );
    }
    final cached = _capabilitiesCache[id];
    if (cached != null) return cached;
    final cartridge = _metadataManager?.getDJCartridge(id);
    return DJCapabilities(
      available: true,
      providerId: id,
      displayName: cartridge != null ? '${cartridge.displayName} DJ' : id,
      supportsPrompts: true,
      supportsVibeSwitch: true,
      supportsCommentary: true,
    );
  }

  DJCapabilities? cachedCapabilitiesFor(String providerId) =>
      _capabilitiesCache[providerId.toLowerCase()];

  /// Binds dependencies without firing synchronous `notifyListeners()` during
  /// `ProxyProvider.update`.
  void bind({
    required MetadataManager metadataManager,
    required PreferencesProvider preferences,
    required WispAudioHandler audioHandler,
    required PlaybackCoordinator coordinator,
    ListeningHabitsService? habits,
  }) {
    if (habits != null) {
      _habits = habits;
    }
    if (!identical(_metadataManager, metadataManager)) {
      _metadataManager?.removeListener(_onMetadataChanged);
      _metadataManager = metadataManager;
      _metadataManager?.addListener(_onMetadataChanged);
      _lastMetadataSignature = _computeMetadataSignature();
      _scheduleAvailabilityProbe();
    }
    if (!identical(_preferences, preferences)) {
      _preferences?.removeListener(_onPreferencesChanged);
      _preferences = preferences;
      _preferences?.addListener(_onPreferencesChanged);
      _lastPrefsSignature = _computePrefsSignature();
    }
    if (!identical(_audioHandler, audioHandler)) {
      _audioHandler = audioHandler;
    }
    _audioHandler?.bindDJHandlers(
      refillHandler: loadNextPage,
      onNarrationObserved: recordSpokenNarration,
    );
    _audioHandler?.setAutoSkipDJVoice(autoSkipVoice);
    _coordinator = coordinator;
    _habits.bindMetadataManager(metadataManager);
  }

  String _computePrefsSignature() {
    final p = _preferences;
    if (p == null) return '';
    return '${p.preferredDJProvider}|${p.autoSkipDJVoice}';
  }

  String _computeMetadataSignature() {
    final m = _metadataManager;
    if (m == null) return '';
    final ids = m.djCapableCartridges.map((c) => c.cartridgeId).join(',');
    return '$ids|${m.isAuthenticated}';
  }

  void _onPreferencesChanged() {
    final nextSig = _computePrefsSignature();
    if (nextSig == _lastPrefsSignature) return;
    _lastPrefsSignature = nextSig;
    _audioHandler?.setAutoSkipDJVoice(autoSkipVoice);
    _recomputeFallbackNotice();
    _safeNotify();
  }

  void _onMetadataChanged() {
    final nextSig = _computeMetadataSignature();
    if (nextSig == _lastMetadataSignature) return;
    _lastMetadataSignature = nextSig;
    _capabilitiesCache.clear();
    _recomputeFallbackNotice();
    _scheduleAvailabilityProbe();
    _safeNotify();
  }

  void _scheduleAvailabilityProbe() {
    if (_probeScheduled || _disposed) return;
    _probeScheduled = true;
    scheduleMicrotask(() {
      _probeScheduled = false;
      if (_disposed) return;
      unawaited(probeCapabilities());
    });
  }

  void _recomputeFallbackNotice() {
    final pref = preferredProviderId.trim().toLowerCase();
    if (pref == builtinProviderId) {
      _fallbackNotice = null;
      return;
    }
    if (pref != autoProviderId && pref.isNotEmpty) {
      final caps = _capabilitiesCache[pref];
      if (caps != null && !caps.available && !caps.transientError) {
        _fallbackNotice =
            '${caps.displayName} is unavailable — using wisp DJ instead.';
        return;
      }
      _fallbackNotice = null;
      return;
    }
    // Auto mode
    final cartridges = djCartridges;
    if (cartridges.isEmpty) {
      _fallbackNotice = null;
      return;
    }
    final topId = cartridges.first.cartridgeId.toLowerCase();
    final topCaps = _capabilitiesCache[topId];
    if (topCaps != null && !topCaps.available && !topCaps.transientError) {
      _fallbackNotice =
          '${topCaps.displayName} is unavailable — falling back to wisp DJ.';
      return;
    }
    _fallbackNotice = null;
  }

  Future<void> probeCapabilities({bool force = false}) async {
    final metadata = _metadataManager;
    if (metadata == null || _disposed) return;

    final cartridges = djCartridges;
    if (cartridges.isEmpty) {
      _recomputeFallbackNotice();
      return;
    }

    var changed = false;
    for (final c in cartridges) {
      final id = c.cartridgeId.toLowerCase();
      final cached = _capabilitiesCache[id];
      if (!force && cached != null && cached.available) continue;
      if (_probingCartridges.contains(id)) continue;
      _probingCartridges.add(id);
      try {
        final caps = await c.getDJCapabilities();
        if (_disposed) return;
        if (caps != null) {
          final prev = _capabilitiesCache[id];
          if (prev == null ||
              prev.available != caps.available ||
              prev.transientError != caps.transientError ||
              prev.displayName != caps.displayName) {
            changed = true;
          }
          _capabilitiesCache[id] = caps;
        }
      } catch (e) {
        logger.w('[DJSession] Capability probe failed for $id: $e');
      } finally {
        _probingCartridges.remove(id);
      }
    }
    _recomputeFallbackNotice();
    if (changed) {
      _safeNotify();
    }
  }

  void refreshBuiltinSuggestions() {
    _builtinSuggestions = BuiltinDJEngine.buildDynamicSuggestions(
      habits: _habits,
    );
    _safeNotify();
  }

  Future<void> setPreferredProvider(String providerId) async {
    await _preferences?.setPreferredDJProvider(providerId);
    _recomputeFallbackNotice();
    _safeNotify();
  }

  Future<void> setAutoSkipVoice(bool enabled) async {
    await _preferences?.setAutoSkipDJVoice(enabled);
    _audioHandler?.setAutoSkipDJVoice(enabled);
    _safeNotify();
  }

  void _appendMessage(String text, {required bool isUser}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _lastMessageWasNarration = false;
    _messages.add(DJChatMessage(text: trimmed, isUser: isUser));
    if (_messages.length > 100) {
      _messages.removeRange(0, _messages.length - 100);
    }
    _safeNotify();
  }

  /// Appends a narration clip's transcript to the chat history at most once
  /// per unique clip ID (called both on playback and on auto-skip). Consecutive
  /// narration clips in the queue are merged into a single bubble.
  void recordSpokenNarration(GenericSong track) {
    if (!track.isNarration) return;
    final text = track.narrationText?.trim() ?? '';
    if (text.isEmpty) return;
    if (!_spokenTrackIds.add(track.id)) return;
    final queue = _audioHandler?.queueTracks;
    var isConsecutive = false;
    if (queue != null &&
        _lastMessageWasNarration &&
        _messages.isNotEmpty &&
        !_messages.last.isUser) {
      final idx = queue.indexWhere((t) => t.id == track.id);
      if (idx > 0 && queue[idx - 1].isNarration) {
        isConsecutive = true;
      }
    }
    if (isConsecutive) {
      final prev = _messages.removeLast();
      _messages.add(DJChatMessage(text: '${prev.text}\n$text', isUser: false));
      _safeNotify();
      return;
    }
    _appendMessage(text, isUser: false);
    _lastMessageWasNarration = true;
  }

  /// Marks an inbound transferred DJ context (e.g. from Spotify Connect) so
  /// continuation refills trigger automatically when the queue runs low.
  void attachTransferredDJContext(PlaybackContext context) {
    if (context.type != PlaybackContextType.dj) return;
    _sessionId = null;
    _nextCursor = null;
    _nextSegmentStartIndex = null;
    _sessionProviderId = context.source.trim().toLowerCase();
    _lastError = null;
    _lastMessageWasNarration = false;
    _safeNotify();
  }

  void reset() {
    _sessionId = null;
    _sessionProviderId = null;
    _nextCursor = null;
    _nextSegmentStartIndex = null;
    _lastError = null;
    _lastMessageWasNarration = false;
    _messages.clear();
    _spokenTrackIds.clear();
    _safeNotify();
  }

  PlaybackContext _buildContextForProvider(
    String providerId, {
    required String contextId,
    required String fallbackSource,
    String? contextName,
  }) {
    if (providerId == builtinProviderId) {
      return PlaybackContext(
        type: PlaybackContextType.dj,
        id: contextId,
        name: (contextName != null && contextName.isNotEmpty)
            ? contextName
            : 'DJ',
        source: fallbackSource,
      );
    }
    final cartridge = _metadataManager?.getDJCartridge(providerId);
    final resolvedName = (contextName != null && contextName.isNotEmpty)
        ? contextName
        : (cartridge != null ? '${cartridge.displayName} DJ' : 'DJ');
    return PlaybackContext(
      type: PlaybackContextType.dj,
      id: contextId,
      name: resolvedName,
      source: providerId,
    );
  }

  /// Starts a new DJ session (either a fresh radio set or a typed prompt).
  Future<void> startSession({String? prompt}) async {
    if (_isBusy) return;
    final cleanPrompt = prompt?.trim();
    if (cleanPrompt != null &&
        (cleanPrompt.length > 500 ||
            RegExp(r'[\x00-\x1f\x7f]').hasMatch(cleanPrompt))) {
      _appendMessage(
        'Enter a request of 1–500 characters.',
        isUser: false,
      );
      return;
    }

    _isBusy = true;
    _lastError = null;
    _safeNotify();

    try {
      final shownPrompt = (cleanPrompt != null && cleanPrompt.isNotEmpty)
          ? cleanPrompt
          : 'Let DJ pick';
      _appendMessage(shownPrompt, isUser: true);

      final providerId = effectiveProviderId;
      if (providerId != builtinProviderId) {
        final started = await _startCartridgeSession(
          providerId: providerId,
          prompt: cleanPrompt,
        );
        if (started) return;
      }

      // Fall back to wisp's built-in DJ (if listening history gate allows)
      if (!_habits.hasEnoughData) {
        _appendMessage(
          'Finish a few more tracks so wisp DJ can learn your taste.',
          isUser: false,
        );
        return;
      }
      await _startBuiltinSession(cleanPrompt ?? '');
    } finally {
      _isBusy = false;
      _safeNotify();
    }
  }

  /// Switches to the next preloaded DJ segment if available, or requests a new
  /// vibe / radio set from the active provider.
  Future<void> switchVibe() async {
    if (_isBusy) return;
    final audio = _audioHandler;
    final segIdx = _nextSegmentStartIndex;
    if (audio != null &&
        audio.isDJMode &&
        segIdx != null &&
        segIdx > audio.currentIndex &&
        segIdx < audio.queueTracks.length) {
      _nextSegmentStartIndex = null;
      _appendMessage('Switch vibe', isUser: true);
      final target = audio.queueTracks[segIdx];
      if (target.isNarration) {
        recordSpokenNarration(target);
      } else {
        _appendMessage('Your next set is ready.', isUser: false);
      }
      await (_coordinator?.playQueueIndex(segIdx) ??
          audio.skipToQueueItem(segIdx));
      _safeNotify();
      return;
    }

    final providerId = effectiveProviderId;
    if (providerId != builtinProviderId &&
        _sessionId != null &&
        _nextCursor != null &&
        _sessionProviderId == providerId) {
      _isBusy = true;
      _lastError = null;
      _safeNotify();
      try {
        _appendMessage('Switch vibe', isUser: true);
        final cartridge = _metadataManager?.getDJCartridge(providerId);
        if (cartridge != null) {
          final locale = AppLocaleService.instance.current;
          final page = await cartridge.nextDJSegment(
            sessionId: _sessionId!,
            cursor: _nextCursor!,
            reason: DJSegmentReason.switchVibe,
            language: locale.tag,
            market: locale.market.isNotEmpty ? locale.market : null,
          );
          await _applyCartridgePage(providerId, page, append: false);
          return;
        }
      } catch (e) {
        logger.w('[DJSession] switchVibe failed for $providerId: $e');
        _lastError = e.toString();
      } finally {
        _isBusy = false;
        _safeNotify();
      }
    }

    await startSession();
  }

  Future<bool> _startCartridgeSession({
    required String providerId,
    String? prompt,
  }) async {
    final cartridge = _metadataManager?.getDJCartridge(providerId);
    if (cartridge == null) return false;

    try {
      final locale = AppLocaleService.instance.current;
      final page = await cartridge.startDJSession(
        prompt: prompt,
        language: locale.tag,
        market: locale.market.isNotEmpty ? locale.market : null,
      );
      return await _applyCartridgePage(providerId, page, append: false);
    } catch (e) {
      final msg = e.toString();
      logger.w('[DJSession] Cartridge $providerId start failed: $msg');
      final isUnavailable = msg.toLowerCase().contains('unavailable');
      if (isUnavailable) {
        final existing = _capabilitiesCache[providerId];
        _capabilitiesCache[providerId] = (existing ??
                DJCapabilities(
                  available: false,
                  providerId: providerId,
                  displayName: '${cartridge.displayName} DJ',
                ))
            .copyWith(
              available: false,
              transientError: false,
              unavailableReason: msg,
            );
        _recomputeFallbackNotice();
        _appendMessage(
          '${cartridge.displayName} DJ is unavailable for this account or region. Switching to wisp DJ.',
          isUser: false,
        );
        return false;
      }
      _lastError = msg;
      _appendMessage(
        'Couldn’t reach ${cartridge.displayName} DJ. Try again.',
        isUser: false,
      );
      return true;
    }
  }

  Future<bool> _applyCartridgePage(
    String providerId,
    DJSessionPage page, {
    required bool append,
  }) async {
    if (page.tracks.isEmpty) {
      _appendMessage(
        'DJ returned no songs. Try another request.',
        isUser: false,
      );
      return true;
    }

    _sessionId = page.sessionId;
    _sessionProviderId = providerId;
    _nextCursor = page.nextCursor;

    final coordinator = _coordinator;
    final audio = _audioHandler;

    if (append) {
      if (audio == null) return false;
      final previousLen = audio.queueTracks.length;
      _nextSegmentStartIndex = previousLen;
      if (coordinator != null) {
        await coordinator.addTracksToQueue(page.tracks);
      } else {
        audio.addTracksToQueue(page.tracks);
      }
      if (page.missedVoice && !autoSkipVoice) {
        _appendMessage(
          'Some DJ speech was unavailable. Music will continue.',
          isUser: false,
        );
      }
      return true;
    }

    _nextSegmentStartIndex = null;
    if (page.message != null && page.message!.isNotEmpty) {
      _appendMessage(page.message!, isUser: false);
    } else if (page.tracks.first.isNarration) {
      recordSpokenNarration(page.tracks.first);
    } else {
      _appendMessage('Your set is ready.', isUser: false);
    }

    if (page.missedVoice && !autoSkipVoice) {
      _appendMessage(
        'Some DJ speech was unavailable. Music will continue.',
        isUser: false,
      );
    }

    final context = _buildContextForProvider(
      providerId,
      contextId: (page.contextId != null && page.contextId!.isNotEmpty)
          ? page.contextId!
          : 'dj_${providerId}_${page.sessionId}',
      fallbackSource: providerId,
      contextName: page.contextName,
    );

    if (coordinator != null) {
      await coordinator.setQueue(
        page.tracks,
        startIndex: 0,
        play: true,
        playbackContext: context,
      );
    } else if (audio != null) {
      await audio.setQueue(
        page.tracks,
        startIndex: 0,
        play: true,
        playbackContext: context,
      );
    }
    return true;
  }

  Future<void> _startBuiltinSession(String query) async {
    final metadata = _metadataManager;
    if (metadata == null) return;

    final intent = BuiltinDJEngine.detectIntent(
      query,
      dynamicSuggestions: _builtinSuggestions,
      habits: _habits,
    );
    final responseText = BuiltinDJEngine.generateResponse(
      detectedArtist: intent.artist,
      detectedTag: intent.tag,
    );
    _appendMessage(responseText, isUser: false);

    final tracks = await BuiltinDJEngine.buildQueue(
      detectedTag: intent.tag,
      detectedArtist: intent.artist,
      metadata: metadata,
      habits: _habits,
    );

    if (tracks == null || tracks.isEmpty) {
      _appendMessage(
        "Couldn't find enough tracks for that one. Try listening to more music first!",
        isUser: false,
      );
      return;
    }

    _sessionId = null;
    _sessionProviderId = builtinProviderId;
    _nextCursor = null;
    _nextSegmentStartIndex = null;

    _appendMessage(
      'Loaded ${tracks.length} tracks — enjoy the session!',
      isUser: false,
    );

    final contextId = intent.artist != null
        ? 'dj_artist_${intent.artist!.toLowerCase().replaceAll(RegExp(r'\s+'), '_')}'
        : 'dj_${intent.tag ?? 'session'}';

    final context = _buildContextForProvider(
      builtinProviderId,
      contextId: contextId,
      fallbackSource: tracks.first.source,
    );

    if (_coordinator != null) {
      await _coordinator!.setQueue(
        tracks,
        startIndex: 0,
        play: true,
        playbackContext: context,
      );
    } else if (_audioHandler != null) {
      await _audioHandler!.setQueue(
        tracks,
        startIndex: 0,
        play: true,
        playbackContext: context,
      );
    }
  }

  /// Loads and appends the next page for an active cartridge DJ session
  /// (including continuation after an inbound Spotify Connect DJ transfer).
  /// Returns `false` if no cartridge DJ refill applies so the audio handler
  /// falls back to `_tryAppendDJSimilarTracks()` for built-in wisp DJ.
  Future<bool> loadNextPage() {
    final existing = _activeRefillFuture;
    if (existing != null) return existing;

    final audio = _audioHandler;
    if (audio == null || !audio.isDJMode) return Future<bool>.value(false);

    final ctx = audio.playbackContext;
    final ctxSource = ctx?.source.trim().toLowerCase() ?? '';
    final targetProvider =
        (_sessionProviderId != null && _sessionProviderId != builtinProviderId)
            ? _sessionProviderId!
            : (ctxSource.isNotEmpty &&
                      _metadataManager?.getDJCartridge(ctxSource) != null
                  ? ctxSource
                  : '');

    if (targetProvider.isEmpty || targetProvider == builtinProviderId) {
      return Future<bool>.value(false);
    }

    final cartridge = _metadataManager?.getDJCartridge(targetProvider);
    if (cartridge == null) return Future<bool>.value(false);

    late final Future<bool> run;
    run = () async {
      _isRefilling = true;
      _safeNotify();
      try {
        final cursor = _nextCursor;
        final sessionId = _sessionId;
        final locale = AppLocaleService.instance.current;
        final market = locale.market.isNotEmpty ? locale.market : null;
        final DJSessionPage page;
        if (cursor != null && sessionId != null) {
          page = await cartridge.nextDJSegment(
            sessionId: sessionId,
            cursor: cursor,
            reason: DJSegmentReason.continueSession,
            language: locale.tag,
            market: market,
          );
        } else {
          // Fresh continuation page (e.g. after inbound Spotify Connect DJ transfer).
          page = await cartridge.startDJSession(
            language: locale.tag,
            market: market,
          );
        }
        return await _applyCartridgePage(targetProvider, page, append: true);
      } catch (e) {
        logger.w('[DJSession] Refill failed for $targetProvider: $e');
        _nextCursor = null;
        return false;
      } finally {
        _isRefilling = false;
        if (identical(_activeRefillFuture, run)) {
          _activeRefillFuture = null;
        }
        _safeNotify();
      }
    }();
    _activeRefillFuture = run;
    return run;
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _metadataManager?.removeListener(_onMetadataChanged);
    _preferences?.removeListener(_onPreferencesChanged);
    super.dispose();
  }
}
