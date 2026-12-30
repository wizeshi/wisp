// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/social/widgets/friends_activity_panel.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/menus/playlist_folder_modals.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/cache/metadata_diff.dart';
import 'package:wisp/data/cache/metadata_revalidator.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/cartridge_disabled_state.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';

import 'mobile/spotify.dart';
import 'mobile/apple_music.dart';
import 'mobile/original.dart';
import 'desktop/spotify.dart';
import 'desktop/apple_music.dart';
import 'desktop/original.dart';

class UserView extends StatelessWidget {
  final String id;
  final String? source;

  const UserView({
    super.key,
    required this.id,
    this.source,
  });

  @override
  Widget build(BuildContext context) {
    return UserDetailView(userId: id, source: source);
  }
}

class UserDetailView extends StatefulWidget {
  final String userId;
  final String? source;
  final GenericUser? initialUser;
  final AppStyle? style;

  const UserDetailView({
    super.key,
    required this.userId,
    this.source,
    this.initialUser,
    this.style,
  });

  @override
  State<UserDetailView> createState() => UserDetailViewState();
}

class UserDetailViewState extends State<UserDetailView> {
  bool _isLoading = true;
  bool _isRefreshing = false;
  MetadataRevalidatorToken _revalidationToken = MetadataRevalidatorToken();
  String? _currentUserId;
  GenericUser? _user;
  UserPermissions? _userPermissions;
  bool? _isFollowingOverride;
  bool _isUpdatingFollow = false;
  String? _errorMessage;
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<List<Color>?> _actionsColorsNotifier =
      ValueNotifier<List<Color>?>(null);
  String? _lastPaletteAvatarUrl;
  Brightness? _lastPaletteBrightness;
  int _paletteRequestId = 0;

  ScrollController get scrollController => _scrollController;
  AppStyle get effectiveStyle => widget.style ?? context.appStyle;

  @override
  void initState() {
    super.initState();
    _user = widget.initialUser;
    _loadUser();
  }

  @override
  void didUpdateWidget(covariant UserDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userId != oldWidget.userId ||
        widget.source != oldWidget.source) {
      _revalidationToken.cancel();
      _revalidationToken = MetadataRevalidatorToken();
      _user = widget.initialUser;
      _isFollowingOverride = null;
      _isUpdatingFollow = false;
      _isLoading = true;
      _isRefreshing = false;
      _errorMessage = null;
      _lastPaletteAvatarUrl = null;
      _paletteRequestId++;
      _loadUser();
    }
  }

  @override
  void dispose() {
    _revalidationToken.cancel();
    _actionsColorsNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUser() async {
    final metadataManager = context.read<MetadataManager>();
    if (!metadataManager.hasEnabledCartridges) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
      return;
    }
    if (metadataManager.userId == null || metadataManager.userId!.isEmpty) {
      try {
        await metadataManager.fetchUserProfile(source: widget.source);
      } catch (_) {}
    }

    await MetadataRevalidator.revalidate<GenericUser>(
      token: _revalidationToken,
      loadCache: () => metadataManager.getCachedUserProfile(
        widget.userId,
        source: widget.source,
      ),
      fetchRemote: () async {
        final profile = await metadataManager.getUserProfile(
          widget.userId,
          source: widget.source,
          policy: MetadataFetchPolicy.refreshAlways,
        );

        if (profile == null) throw Exception('User profile not found');

        List<GenericSimpleUser> followers = const [];
        List<GenericSimpleUser> following = const [];
        try {
          followers = await metadataManager.getUserFollowers(
            widget.userId,
            source: widget.source,
            policy: MetadataFetchPolicy.refreshAlways,
          );
        } catch (_) {}
        try {
          following = await metadataManager.getUserFollowing(
            widget.userId,
            source: widget.source,
            policy: MetadataFetchPolicy.refreshAlways,
          );
        } catch (_) {}

        final fullUser = GenericUser(
          id: profile.id,
          source: profile.source,
          displayName: profile.displayName,
          avatarUrl: profile.avatarUrl,
          followerCount: profile.followerCount,
          followingCount: profile.followingCount,
          recentArtists: profile.recentArtists,
          publicPlaylists: profile.publicPlaylists,
          followers: followers,
          following: following,
        );
        await metadataManager.cacheUserProfile(fullUser);
        return fullUser;
      },
      hasChanged: (curr, fresh) => MetadataDiff.hasUserChanged(curr, fresh),
      onData: (user, {required fromCache}) {
        if (!mounted) return;
        setState(() {
          _currentUserId = metadataManager.userId;
          _user = user;
          _isLoading = false;
        });
        unawaited(_refreshUserPermissions(user));
      },
      onRefreshing: (refreshing) {
        if (mounted && _isRefreshing != refreshing) {
          setState(() => _isRefreshing = refreshing);
        }
      },
      onError: (e) {
        if (mounted && _user == null) {
          setState(() {
            _errorMessage = 'Failed to load user: $e';
          });
        }
      },
    );
  }

  bool get _isDesktop => isDesktopPlatform;

  Future<void> _refreshUserPermissions(GenericUser user) async {
    try {
      final metadataManager = context.read<MetadataManager>();
      final perms = await metadataManager.userPermissions(
        user.id,
        source: user.source.isNotEmpty ? user.source : widget.source,
        context: user,
        isFollowing: user.followers.any((f) => f.id == _currentUserId),
        forceRefresh: true,
      );
      if (!mounted) return;
      setState(() {
        _userPermissions = perms;
        _isFollowingOverride = perms.isFollowing;
      });
    } catch (_) {}
  }

  bool get _isFollowedByCurrentUser {
    if (_isFollowingOverride != null) {
      return _isFollowingOverride!;
    }
    if (_userPermissions != null) {
      return _userPermissions!.isFollowing;
    }
    final currentUserId = _currentUserId;
    final user = _user;
    if (currentUserId == null || currentUserId.isEmpty || user == null) {
      return false;
    }
    return user.followers.any((follower) => follower.id == currentUserId);
  }

  bool get _isOwnProfile {
    if (_userPermissions?.isSelf == true) return true;
    final currentUserId = _currentUserId;
    final user = _user;
    return currentUserId != null &&
        currentUserId.isNotEmpty &&
        user != null &&
        user.id == currentUserId;
  }

  Future<void> _toggleFollowUser() async {
    final user = _user;
    if (user == null || _isUpdatingFollow) return;
    final source = user.source.isNotEmpty
        ? user.source
        : (widget.source ?? context.read<MetadataManager>().activeCartridgeId);
    final wasFollowing = _isFollowedByCurrentUser;
    final targetFollowing = !wasFollowing;
    setState(() {
      _isUpdatingFollow = true;
      _isFollowingOverride = targetFollowing;
    });

    try {
      final result = await context.read<LibraryWriteCoordinator>().execute(
        FollowUserMutation(
          userId: user.id,
          source: source,
          following: targetFollowing,
          displayName: user.displayName,
        ),
      );
      if (!mounted) return;
      if (result.success) {
        setState(() {
          _userPermissions = _userPermissions?.copyWith(
            isFollowing: targetFollowing,
            canFollow: !targetFollowing,
            canUnfollow: targetFollowing,
          );
        });
        context.showSuccessAlert(result.message);
      } else {
        setState(() => _isFollowingOverride = wasFollowing);
        if (result.blocked) {
          context.showWarningAlert(result.message);
        } else {
          context.showErrorAlert(result.message);
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isUpdatingFollow = false);
      }
    }
  }

  String _formatNumber(int? value) {
    final number = value ?? 0;
    if (number >= 1000000) {
      return '${(number / 1000000).toStringAsFixed(1)}M';
    }
    if (number >= 1000) {
      return '${(number / 1000).toStringAsFixed(1)}K';
    }
    return number.toString();
  }

  void _refreshActionsColors(
    String imageUrl,
    Brightness brightness,
    WispColors colors,
  ) {
    if (_lastPaletteAvatarUrl == imageUrl &&
        _lastPaletteBrightness == brightness) {
      return;
    }
    _lastPaletteAvatarUrl = imageUrl;
    _lastPaletteBrightness = brightness;
    final paletteProvider = context.read<CoverArtPaletteProvider>();
    final cached = paletteProvider.cachedPaletteForImageUrl(
      imageUrl,
      brightness: brightness,
    );
    if (cached != null || imageUrl.isEmpty) {
      _paletteRequestId++;
      _actionsColorsNotifier.value = _computeActionsColorsFromPalette(
        cached,
        colors,
      );
      return;
    }
    final reqId = ++_paletteRequestId;
    paletteProvider
        .paletteForImageUrl(imageUrl, brightness: brightness)
        .then((palette) {
      if (!mounted || reqId != _paletteRequestId) return;
      _actionsColorsNotifier.value = _computeActionsColorsFromPalette(
        palette,
        context.colors,
      );
    });
  }

  List<Color> _computeActionsColorsFromPalette(
    ColorScheme? palette,
    WispColors colors,
  ) {
    final rawPrimary = palette?.primary;
    if (rawPrimary == null) {
      final fallback = colors.isDark
          ? const Color(0xFF1E1E1E)
          : colors.surfaceElevated;
      return [fallback, colors.isDark ? fallback : colors.surface];
    }
    if (!colors.isDark) {
      return [
        colors.tintedHeader(rawPrimary),
        colors.tintedSubtle(rawPrimary),
      ];
    }
    final fakeColor = HSLColor.fromColor(rawPrimary);
    final color = fakeColor
        .withLightness(log(fakeColor.lightness + 1) / log(3))
        .toColor();
    final colorHSL = HSLColor.fromColor(color);
    final trueColor = colorHSL
        .withLightness(colorHSL.lightness * 0.5)
        .toColor();

    return [color, trueColor];
  }

  @override
  Widget build(BuildContext context) {
    final hasEnabledCartridges = context.select<MetadataManager, bool>(
      (m) => m.hasEnabledCartridges,
    );
    if (!hasEnabledCartridges) {
      return CartridgeDisabledState(
        message: context.l10n.homeNoMetadataCartridge,
      );
    }

    final user = _user;
    final title = user?.displayName ?? context.l10n.commonUser;

    Widget body = () {
      Widget content = _isLoading && user == null
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(user);

      final wrappedContent = Stack(
        children: [
          content,
          if (_isRefreshing && user != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: SizedBox(
                    height: 2,
                    child: LinearProgressIndicator(
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );

      if (_isDesktop) {
        return wrappedContent;
      }

      final colors = context.colors;
      final backIcon = switch (effectiveStyle) {
        AppStyle.AppleMusic => CupertinoIcons.back,
        AppStyle.Original => Icons.arrow_back_rounded,
        AppStyle.Spotify => Icons.arrow_back,
      };
      return Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          backgroundColor: colors.canvas,
          elevation: 0,
          leading: GenericIconButton(
            icon: Icon(backIcon, color: colors.textPrimary),
            onPressed: () => NavigationHistory.instance.goBack(),
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        extendBodyBehindAppBar: false,
        body: wrappedContent,
      );
    }();

    if (_errorMessage != null && user == null) {
      final colors = context.colors;
      final errorCenter = Center(child: Text(_errorMessage!));
      if (_isDesktop) {
        return errorCenter;
      }
      return Scaffold(
        backgroundColor: colors.canvas,
        appBar: AppBar(
          backgroundColor: colors.canvas,
          leading: GenericIconButton(
            icon: Icon(Icons.arrow_back, color: colors.textPrimary),
            onPressed: () => NavigationHistory.instance.goBack(),
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.textPrimary),
          ),
        ),
        body: errorCenter,
      );
    }

    return body;
  }

  Widget _buildContent(GenericUser? user) {
    final effectiveUser = user;
    if (effectiveUser == null) {
      return const SizedBox.shrink();
    }

    switch (effectiveStyle) {
      case AppStyle.AppleMusic:
        return _isDesktop
            ? buildDesktopAppleMusicUserContent(this, effectiveUser)
            : buildMobileAppleMusicUserContent(this, effectiveUser);
      case AppStyle.Original:
        return _isDesktop
            ? buildDesktopOriginalUserContent(this, effectiveUser)
            : buildMobileOriginalUserContent(this, effectiveUser);
      case AppStyle.Spotify:
        return _isDesktop
            ? buildDesktopSpotifyUserContent(this, effectiveUser)
            : buildMobileSpotifyUserContent(this, effectiveUser);
    }
  }



  Widget buildHeroCard(GenericUser user, {required bool useAppleChrome}) {
    final followerLabel = '${_formatNumber(user.followerCount)} followers';
    final followingLabel = '${_formatNumber(user.followingCount)} following';

    final colors = context.colors;
    final canFollow = !_isOwnProfile &&
        context.read<MetadataManager>().supportsUserFollow(
          source: user.source.isNotEmpty ? user.source : widget.source,
        );

    if (!_isDesktop) {
      final horizontalPad = useAppleChrome ? 16.0 : 12.0;
      final avatarWidth =
          (MediaQuery.sizeOf(context).width * 0.65).clamp(140.0, 240.0);
      return Padding(
        padding: EdgeInsets.fromLTRB(horizontalPad, 12, horizontalPad, 12),
        child: Column(
          children: [
            Center(
              child: SizedBox(
                width: avatarWidth,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(useAppleChrome ? 12 : 8),
                    child: _buildHeaderImage(user.avatarUrl),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: useAppleChrome ? 0 : 16,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.displayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 28,
                              height: 1.05,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '$followerLabel • $followingLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (canFollow) ...[
                      const SizedBox(width: 8),
                      _buildFollowButton(
                        foregroundColor: colors.textPrimary,
                        borderColor: colors.border,
                      ),
                    ] else if (_isOwnProfile &&
                        (_userPermissions?.canEditProfile ?? false)) ...[
                      const SizedBox(width: 8),
                      _buildEditProfileButton(
                        user: user,
                        foregroundColor: colors.textPrimary,
                        borderColor: colors.border,
                      ),
                    ],
                    if (_isOwnProfile &&
                        context.read<MetadataManager>().hasCapability(
                          MetadataCapability.userSocial,
                          source: user.source.isNotEmpty
                              ? user.source
                              : widget.source,
                        ))
                      GenericIconButton(
                        tooltip: context.l10n.socialFriendsActivity,
                        onPressed: () => FriendsActivityPanel.showSheet(context),
                        icon: Icon(
                          Icons.group_outlined,
                          color: colors.textSecondary,
                        ),
                      ),
                    Builder(
                      builder: (btnCtx) => GenericIconButton(
                        tooltip: context.l10n.menuMoreOptions,
                        onPressed: () => EntityContextMenus.showUserMenu(
                          btnCtx,
                          user: user,
                          permissions: _userPermissions,
                          onStateChanged: () => unawaited(_loadUser()),
                        ),
                        icon: Icon(
                          Icons.more_horiz,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final brightness = Theme.of(context).brightness;
    _refreshActionsColors(user.avatarUrl ?? '', brightness, colors);
    return ValueListenableBuilder<List<Color>?>(
      valueListenable: _actionsColorsNotifier,
      builder: (context, actionsColors, _) {
        final fallbackHeader = colors.isDark
            ? const Color(0xFF1E1E1E)
            : colors.surfaceElevated;
        final headerColor = actionsColors?[0] ?? fallbackHeader;
        final actionsRowColor =
            actionsColors?[1] ??
            (colors.isDark ? fallbackHeader : colors.surface);
        final headerInk = colors.onColor(headerColor);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: headerColor,
                boxShadow: [
                  BoxShadow(
                    color: colors.shadow.withValues(
                      alpha: colors.isDark ? 0.6 : 0.14,
                    ),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _buildAvatar(user.avatarUrl, size: 180),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.displayName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: headerInk,
                                fontSize: useAppleChrome ? 36 : 38,
                                height: 1.05,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '$followerLabel • $followingLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: headerInk.withValues(alpha: 0.82),
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 1],
                  colors: [actionsRowColor, Colors.transparent],
                ),
              ),
              child: Row(
                children: [
                  if (!_isOwnProfile &&
                      context.read<MetadataManager>().supportsUserFollow(
                        source: user.source.isNotEmpty
                            ? user.source
                            : widget.source,
                      ))
                    _buildFollowButton(
                      foregroundColor: colors.textPrimary,
                      borderColor: colors.border,
                    )
                  else if (_isOwnProfile &&
                      (_userPermissions?.canEditProfile ?? false))
                    _buildEditProfileButton(
                      user: user,
                      foregroundColor: colors.textPrimary,
                      borderColor: colors.border,
                    ),
                  const SizedBox(width: 8),
                  Builder(
                    builder: (btnCtx) => GenericIconButton(
                      tooltip: context.l10n.menuMoreOptions,
                      onPressed: () => EntityContextMenus.showUserMenu(
                        btnCtx,
                        user: user,
                        permissions: _userPermissions,
                        onStateChanged: () => unawaited(_loadUser()),
                      ),
                      icon: Icon(
                        Icons.more_horiz,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEditProfileButton({
    required GenericUser user,
    required Color foregroundColor,
    required Color borderColor,
  }) {
    return GenericOutlinedButton.icon(
      onPressed: () async {
        await PlaylistFolderModals.showEditUserProfileDialog(
          context,
          currentName: user.displayName,
          source: user.source.isNotEmpty
              ? user.source
              : (widget.source ??
                    context.read<MetadataManager>().activeCartridgeId),
        );
        if (mounted) unawaited(_loadUser());
      },
      icon: const Icon(Icons.edit_outlined, size: 18),
      label: Text(context.l10n.menuEditProfile),
      foregroundColor: foregroundColor,
      side: BorderSide(color: borderColor),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    );
  }

  Widget _buildFollowButton({
    required Color foregroundColor,
    required Color borderColor,
  }) {
    final tokens = WispStyleTokens.fromStyle(effectiveStyle);
    final isFollowing = _isFollowedByCurrentUser;
    final label = isFollowing
        ? context.l10n.userFollowing
        : context.l10n.commonFollow;
    final icon = isFollowing ? tokens.personIcon : tokens.personAddIcon;

    return GenericOutlinedButton.icon(
      onPressed: _isUpdatingFollow ? null : () => unawaited(_toggleFollowUser()),
      icon: Icon(icon, size: 18),
      label: Text(label),
      foregroundColor: foregroundColor,
      side: BorderSide(color: borderColor),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    );
  }

  String playlistSubtitle(GenericSimplePlaylist playlist) {
    final followerCount = playlist.followerCount ?? 0;
    if (followerCount > 0) {
      return '$followerCount ${followerCount == 1 ? context.l10n.userFollowerSingular : context.l10n.userFollowers}';
    }
    final ownerName = playlist.owner?.displayName.trim();
    if (ownerName != null && ownerName.isNotEmpty) {
      return 'By $ownerName';
    }
    final cartridgeName = context
        .read<MetadataManager>()
        .getCartridgeForSource(playlist.source)
        ?.displayName
        .trim();
    if (cartridgeName != null && cartridgeName.isNotEmpty) {
      return 'By $cartridgeName';
    }
    return context.l10n.commonPlaylist;
  }

  Widget _buildAvatar(String? imageUrl, {required double size}) {
    return ArtworkThumbnail(
      source: ArtworkSource.fromUrl(imageUrl),
      size: ArtworkSize.large,
      sizeOverride: size,
      shape: ArtworkShape.circle,
      fallbackIcon: CupertinoIcons.person_crop_circle,
      semanticLabel: context.l10n.userAvatarLabel,
    );
  }

  Widget _buildHeaderImage(String? imageUrl) {
    final colors = context.colors;
    final placeholder = Container(
      color: colors.artworkPlaceholder,
      child: Icon(
        CupertinoIcons.person_crop_circle,
        color: colors.textMuted,
        size: 64,
      ),
    );

    if (imageUrl == null || imageUrl.isEmpty) {
      return placeholder;
    }

    return ArtworkThumbnail(
      source: ArtworkSource.fromUrl(imageUrl),
      size: ArtworkSize.large,
      width: double.infinity,
      height: double.infinity,
      borderRadius: BorderRadius.zero,
      placeholder: Container(
        color: colors.artworkPlaceholder,
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      errorWidget: placeholder,
    );
  }
}

