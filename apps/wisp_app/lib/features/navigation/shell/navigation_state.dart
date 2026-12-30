// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LibraryView { all, playlists, albums, artists, podcasts }

enum RightSidebarContent { library, connect, friendsActivity }

class NavigationState extends ChangeNotifier {
  int _selectedNavIndex = 0;
  LibraryView _selectedLibraryView = LibraryView.all;
  bool _rightSidebarVisible = true;
  RightSidebarContent _rightSidebarContent = RightSidebarContent.library;
  bool _desktopImmersiveMode = false;
  bool? _rightSidebarVisibleBeforeImmersive;
  bool _leftSidebarExpanded = false;
  double _rightSidebarWidth = 320;
  double _leftSidebarWidth = 300;
  Timer? _saveDebounceTimer;

  NavigationState() {
    _loadPrefs();
  }

  int get selectedNavIndex => _selectedNavIndex;
  LibraryView get selectedLibraryView => _selectedLibraryView;
  bool get rightSidebarVisible => _rightSidebarVisible;
  RightSidebarContent get rightSidebarContent => _rightSidebarContent;
  bool get desktopImmersiveMode => _desktopImmersiveMode;
  bool get leftSidebarExpanded => _leftSidebarExpanded;
  double get rightSidebarWidth => _rightSidebarWidth;
  double get leftSidebarWidth => _leftSidebarWidth;

  static int? tabIndexForLocation(String location, {required bool isDesktop}) {
    final path = Uri.tryParse(location)?.path ?? location;
    if (path == '/home') return 0;
    if (path == '/search') return 1;
    if (path == '/library') return 2;
    if (path == '/settings' || path.startsWith('/settings/')) {
      return isDesktop ? 3 : null;
    }
    return null;
  }

  void syncNavIndexFromLocation(String location, {required bool isDesktop}) {
    final resolved = tabIndexForLocation(location, isDesktop: isDesktop);
    if (resolved == null || resolved == _selectedNavIndex) return;
    _selectedNavIndex = resolved;
    notifyListeners();
  }

  void setNavIndex(int index) {
    final collapsedSidebar = _leftSidebarExpanded;
    if (collapsedSidebar) {
      _leftSidebarExpanded = false;
    }
    if (index == _selectedNavIndex) {
      if (collapsedSidebar) {
        notifyListeners();
      }
      return;
    }
    _selectedNavIndex = index;
    notifyListeners();
  }

  void setLeftSidebarExpanded(bool expanded) {
    if (_leftSidebarExpanded == expanded) return;
    _leftSidebarExpanded = expanded;
    notifyListeners();
  }

  void toggleLeftSidebarExpanded() {
    _leftSidebarExpanded = !_leftSidebarExpanded;
    notifyListeners();
  }

  void setLibraryView(LibraryView view) {
    if (view == _selectedLibraryView) return;
    _selectedLibraryView = view;
    notifyListeners();
  }

  void toggleRightSidebar() {
    if (_desktopImmersiveMode) return;
    _rightSidebarVisible = !_rightSidebarVisible;
    notifyListeners();
  }

  void setRightSidebarVisible(bool visible) {
    if (_rightSidebarVisible == visible) return;
    _rightSidebarVisible = visible;
    notifyListeners();
  }

  void showConnectSidebar() {
    _rightSidebarContent = RightSidebarContent.connect;
    _rightSidebarVisible = true;
    notifyListeners();
  }

  void showFriendsActivitySidebar() {
    _rightSidebarContent = RightSidebarContent.friendsActivity;
    _rightSidebarVisible = true;
    notifyListeners();
  }

  void toggleFriendsActivitySidebar() {
    if (_rightSidebarVisible &&
        _rightSidebarContent == RightSidebarContent.friendsActivity) {
      _rightSidebarContent = RightSidebarContent.library;
    } else {
      _rightSidebarContent = RightSidebarContent.friendsActivity;
      _rightSidebarVisible = true;
    }
    notifyListeners();
  }

  void showLibrarySidebar() {
    if (_rightSidebarContent == RightSidebarContent.library) return;
    _rightSidebarContent = RightSidebarContent.library;
    notifyListeners();
  }

  void enterDesktopImmersiveMode() {
    if (_desktopImmersiveMode) return;
    _rightSidebarVisibleBeforeImmersive = _rightSidebarVisible;
    _desktopImmersiveMode = true;
    _rightSidebarVisible = false;
    _leftSidebarExpanded = false;
    notifyListeners();
  }

  void exitDesktopImmersiveMode() {
    if (!_desktopImmersiveMode) return;
    _desktopImmersiveMode = false;
    if (_rightSidebarVisibleBeforeImmersive != null) {
      _rightSidebarVisible = _rightSidebarVisibleBeforeImmersive!;
      _rightSidebarVisibleBeforeImmersive = null;
    }
    notifyListeners();
  }

  void setRightSidebarWidth(double width) {
    final next = width.clamp(240.0, 420.0);
    if (next == _rightSidebarWidth) return;
    _rightSidebarWidth = next;
    _scheduleSavePrefs();
    notifyListeners();
  }

  void adjustRightSidebarWidth(double delta) {
    setRightSidebarWidth(_rightSidebarWidth - delta);
  }

  void setLeftSidebarWidth(double width) {
    final next = width.clamp(300.0, 420.0);
    if (next == _leftSidebarWidth) return;
    _leftSidebarWidth = next;
    _scheduleSavePrefs();
    notifyListeners();
  }

  void _scheduleSavePrefs() {
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = Timer(const Duration(milliseconds: 250), () {
      _savePrefs();
    });
  }

  @override
  void dispose() {
    _saveDebounceTimer?.cancel();
    super.dispose();
  }

  void adjustLeftSidebarWidth(double delta) {
    setLeftSidebarWidth(_leftSidebarWidth + delta);
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _rightSidebarWidth =
          prefs.getDouble('wisp.shell.right_sidebar_width') ?? 320.0;
      _leftSidebarWidth =
          prefs.getDouble('wisp.shell.left_sidebar_width') ?? 300.0;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(
        'wisp.shell.right_sidebar_width',
        _rightSidebarWidth,
      );
      await prefs.setDouble(
        'wisp.shell.left_sidebar_width',
        _leftSidebarWidth,
      );
    } catch (_) {}
  }
}

