// Copyright © 2026 wizeshi

library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/utils/platform_utils.dart';

enum WispShortcutAction {
  playPause('Play or pause', 'Space'),
  previousTrack('Previous track', 'Ctrl+Left'),
  nextTrack('Next track', 'Ctrl+Right'),
  seekBack('Seek back 5s', 'Shift+Left'),
  seekAhead('Seek ahead 5s', 'Shift+Right'),
  volumeUp('Volume up', 'Ctrl+Up'),
  volumeDown('Volume down', 'Ctrl+Down'),
  mute('Mute', 'M'),
  toggleShuffle('Shuffle', 'Ctrl+S'),
  cycleRepeat('Repeat', 'Ctrl+R'),
  toggleLyrics('Lyrics', 'L'),
  toggleQueue('Queue', 'Q'),
  search('Search / Command palette', 'Ctrl+K'),
  navBack('Back', 'Alt+Left'),
  navForward('Forward', 'Alt+Right'),
  zoomIn('Zoom in', 'Ctrl++'),
  zoomOut('Zoom out', 'Ctrl+-'),
  zoomReset('Default size', 'Ctrl+0');

  final String label;
  final String defaultBinding;
  const WispShortcutAction(this.label, this.defaultBinding);

  String localizedLabel(AppLocalizations l10n) => switch (this) {
    WispShortcutAction.playPause => l10n.shortcutPlayPause,
    WispShortcutAction.previousTrack => l10n.shortcutPreviousTrack,
    WispShortcutAction.nextTrack => l10n.shortcutNextTrack,
    WispShortcutAction.seekBack => l10n.shortcutSeekBack,
    WispShortcutAction.seekAhead => l10n.shortcutSeekAhead,
    WispShortcutAction.volumeUp => l10n.shortcutVolumeUp,
    WispShortcutAction.volumeDown => l10n.shortcutVolumeDown,
    WispShortcutAction.mute => l10n.shortcutMute,
    WispShortcutAction.toggleShuffle => l10n.shortcutShuffle,
    WispShortcutAction.cycleRepeat => l10n.shortcutRepeat,
    WispShortcutAction.toggleLyrics => l10n.shortcutLyrics,
    WispShortcutAction.toggleQueue => l10n.shortcutQueue,
    WispShortcutAction.search => l10n.shortcutSearch,
    WispShortcutAction.navBack => l10n.shortcutNavBack,
    WispShortcutAction.navForward => l10n.shortcutNavForward,
    WispShortcutAction.zoomIn => l10n.shortcutZoomIn,
    WispShortcutAction.zoomOut => l10n.shortcutZoomOut,
    WispShortcutAction.zoomReset => l10n.shortcutZoomReset,
  };

  bool get worksWhileTyping => switch (this) {
    WispShortcutAction.search ||
    WispShortcutAction.zoomIn ||
    WispShortcutAction.zoomOut ||
    WispShortcutAction.zoomReset =>
      true,
    _ => false,
  };
}

class KeyShortcutBinding {
  final LogicalKeyboardKey key;
  final bool ctrl;
  final bool alt;
  final bool shift;

  const KeyShortcutBinding({
    required this.key,
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
  });

  String serialize() {
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      _keyToken(key),
    ];
    return parts.join('+');
  }

  String displayLabel() {
    final cmdLabel = isApplePlatform ? 'Cmd' : 'Ctrl';
    final altLabel = isApplePlatform ? 'Option' : 'Alt';
    final parts = <String>[
      if (ctrl) cmdLabel,
      if (alt) altLabel,
      if (shift) 'Shift',
      _displayKey(key),
    ];
    return parts.join('+');
  }

  bool matchesEvent(KeyDownEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final hasPrimary = isApplePlatform
        ? keyboard.isMetaPressed
        : keyboard.isControlPressed;
    if (hasPrimary != ctrl) return false;
    if (keyboard.isAltPressed != alt) return false;
    if (keyboard.isShiftPressed != shift) return false;
    final eventKey = _normalizeKey(event.logicalKey);
    return eventKey == _normalizeKey(key);
  }

  static LogicalKeyboardKey _normalizeKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.numpadAdd) {
      return LogicalKeyboardKey.add;
    }
    if (key == LogicalKeyboardKey.underscore ||
        key == LogicalKeyboardKey.numpadSubtract) {
      return LogicalKeyboardKey.minus;
    }
    if (key == LogicalKeyboardKey.numpad0) {
      return LogicalKeyboardKey.digit0;
    }
    return key;
  }

  static String _keyToken(LogicalKeyboardKey key) {
    final norm = _normalizeKey(key);
    if (norm == LogicalKeyboardKey.space) return 'Space';
    if (norm == LogicalKeyboardKey.arrowLeft) return 'Left';
    if (norm == LogicalKeyboardKey.arrowRight) return 'Right';
    if (norm == LogicalKeyboardKey.arrowUp) return 'Up';
    if (norm == LogicalKeyboardKey.arrowDown) return 'Down';
    if (norm == LogicalKeyboardKey.add) return '+';
    if (norm == LogicalKeyboardKey.minus) return '-';
    if (norm == LogicalKeyboardKey.digit0) return '0';
    final label = norm.keyLabel;
    if (label.length == 1) return label.toUpperCase();
    return label;
  }

  static String _displayKey(LogicalKeyboardKey key) {
    final norm = _normalizeKey(key);
    if (norm == LogicalKeyboardKey.arrowLeft) return '←';
    if (norm == LogicalKeyboardKey.arrowRight) return '→';
    if (norm == LogicalKeyboardKey.arrowUp) return '↑';
    if (norm == LogicalKeyboardKey.arrowDown) return '↓';
    return _keyToken(norm);
  }

  static KeyShortcutBinding? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    var ctrl = false;
    var alt = false;
    var shift = false;
    var rest = trimmed;

    while (true) {
      if (rest.startsWith('Ctrl+') || rest.startsWith('Cmd+')) {
        ctrl = true;
        rest = rest.substring(rest.indexOf('+') + 1);
      } else if (rest.startsWith('Alt+') || rest.startsWith('Option+')) {
        alt = true;
        rest = rest.substring(rest.indexOf('+') + 1);
      } else if (rest.startsWith('Shift+')) {
        shift = true;
        rest = rest.substring(6);
      } else {
        break;
      }
    }

    final key = _parseKey(rest);
    if (key == null) return null;
    return KeyShortcutBinding(key: key, ctrl: ctrl, alt: alt, shift: shift);
  }

  static LogicalKeyboardKey? _parseKey(String token) {
    switch (token) {
      case 'Space':
        return LogicalKeyboardKey.space;
      case 'Left':
        return LogicalKeyboardKey.arrowLeft;
      case 'Right':
        return LogicalKeyboardKey.arrowRight;
      case 'Up':
        return LogicalKeyboardKey.arrowUp;
      case 'Down':
        return LogicalKeyboardKey.arrowDown;
      case '+':
        return LogicalKeyboardKey.add;
      case '-':
        return LogicalKeyboardKey.minus;
      case '0':
        return LogicalKeyboardKey.digit0;
    }
    if (token.length == 1) {
      final code = token.toLowerCase().codeUnitAt(0);
      if (code >= 0x61 && code <= 0x7a) {
        return LogicalKeyboardKey(0x61 + (code - 0x61));
      }
      if (code >= 0x30 && code <= 0x39) {
        return LogicalKeyboardKey(0x30 + (code - 0x30));
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeyShortcutBinding &&
          _normalizeKey(key) == _normalizeKey(other.key) &&
          ctrl == other.ctrl &&
          alt == other.alt &&
          shift == other.shift;

  @override
  int get hashCode =>
      Object.hash(_normalizeKey(key), ctrl, alt, shift);
}

/// Customizable keyboard shortcut registry persisted in [SharedPreferences].
class WispShortcutRegistry extends ChangeNotifier {
  WispShortcutRegistry._();
  static final WispShortcutRegistry instance = WispShortcutRegistry._();

  static const String _prefsKey = 'custom_keyboard_shortcuts_v1';

  final Map<WispShortcutAction, String> _overrides = {};
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _overrides.clear();
        for (final entry in decoded.entries) {
          for (final action in WispShortcutAction.values) {
            if (action.name == entry.key) {
              _overrides[action] = entry.value?.toString() ?? '';
              break;
            }
          }
        }
      }
    } catch (_) {}
    _initialized = true;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = {
        for (final entry in _overrides.entries) entry.key.name: entry.value,
      };
      await prefs.setString(_prefsKey, jsonEncode(map));
    } catch (_) {}
  }

  KeyShortcutBinding? bindingFor(WispShortcutAction action) {
    final raw = _overrides.containsKey(action)
        ? _overrides[action]
        : action.defaultBinding;
    if (raw == null || raw.isEmpty) return null;
    return KeyShortcutBinding.parse(raw);
  }

  String labelFor(WispShortcutAction action) =>
      bindingFor(action)?.displayLabel() ?? 'Unassigned';

  bool hasCustomOverride(WispShortcutAction action) =>
      _overrides.containsKey(action);

  bool get hasAnyOverrides => _overrides.isNotEmpty;

  /// Assigns [binding] to [action] and clears any conflicting action's binding.
  /// Returns the displaced action if a conflict occurred.
  Future<WispShortcutAction?> setBinding(
    WispShortcutAction action,
    KeyShortcutBinding? binding,
  ) async {
    WispShortcutAction? displaced;
    if (binding != null) {
      for (final other in WispShortcutAction.values) {
        if (other == action) continue;
        if (bindingFor(other) == binding) {
          _overrides[other] = '';
          displaced ??= other;
        }
      }
    }
    if (binding == null) {
      _overrides[action] = '';
    } else if (binding == KeyShortcutBinding.parse(action.defaultBinding)) {
      _overrides.remove(action);
    } else {
      _overrides[action] = binding.serialize();
    }
    await _save();
    notifyListeners();
    return displaced;
  }

  Future<void> resetAll() async {
    if (_overrides.isEmpty) return;
    _overrides.clear();
    await _save();
    notifyListeners();
  }

  WispShortcutAction? match(KeyDownEvent event, {required bool isEditingText}) {
    for (final action in WispShortcutAction.values) {
      if (isEditingText && !action.worksWhileTyping) continue;
      final binding = bindingFor(action);
      if (binding != null && binding.matchesEvent(event)) {
        return action;
      }
    }
    return null;
  }
}
