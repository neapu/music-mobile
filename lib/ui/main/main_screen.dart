import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/cache/track_download_manager.dart';
import '../../data/config/app_config_store.dart';
import '../../data/config/local_network_permission.dart';
import '../../data/models/music_models.dart';
import '../../player/player_controller.dart';
import '../components/format_utils.dart';
import '../components/music_dialogs.dart';
import '../components/track_cover.dart';
import '../player/mini_player_bar.dart';
import '../player/play_queue_sheet.dart';
import '../playlist/playlist_detail_screen.dart';
import '../theme/app_theme.dart';
import '../theme/responsive_layout.dart';
import 'main_screen_notifier.dart';

const Duration _foregroundPollInterval = Duration(seconds: 15);

enum _MainTab {
  library('曲库', Icons.library_music_rounded),
  playlists('歌单', Icons.queue_music_rounded),
  settings('设置', Icons.settings_rounded);

  const _MainTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({
    super.key,
    required this.onOpenPlaylist,
    required this.onOpenNowPlaying,
    this.enableForegroundPolling = true,
  });

  final ValueChanged<int> onOpenPlaylist;
  final VoidCallback onOpenNowPlaying;
  final bool enableForegroundPolling;

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen>
    with WidgetsBindingObserver {
  late final MainScreenController _controller;
  late final TextEditingController _serverUrlController;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ImagePicker _imagePicker = ImagePicker();

  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _pollTimer;

  int _selectedTabIndex = 0;
  int? _selectedPlaylistId;
  bool _isSearchActive = false;
  Set<String> _selectedHashes = <String>{};

  bool _localNetworkRequired = false;
  bool _hasLocalNetworkPermission = true;
  bool _pendingRemovalDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final repo = ref.read(musicRepositoryProvider);
    final playerController = ref.read(playerControllerProvider);
    final downloadManager = ref.read(trackDownloadManagerProvider);

    _controller = MainScreenController(
      repository: repo,
      autoRefresh: false,
      onTrackUpdated: playerController.syncUpdatedTrack,
      onTracksRemoved: playerController.removeTracksByHashes,
    );
    _serverUrlController = TextEditingController(text: repo.getServerUrl());

    _subs.add(_controller.messages.listen(_showSnack));
    _subs.add(playerController.messages.listen(_showSnack));
    _subs.add(
      downloadManager.errors.listen((DownloadErrorEvent event) {
        _showSnack('下载「${event.title}」失败：${event.message}');
      }),
    );

    _controller.addListener(_onControllerUpdated);

    unawaited(_bootstrapPermissionsAndSync());
    if (widget.enableForegroundPolling) {
      _startForegroundPolling();
    }
  }

  Future<void> _bootstrapPermissionsAndSync() async {
    final perms = ref.read(platformPermissionsProvider);
    final required = await perms.isLocalNetworkPermissionRequired();
    final granted = await perms.isLocalNetworkPermissionGranted();
    if (!mounted) return;
    setState(() {
      _localNetworkRequired = required;
      _hasLocalNetworkPermission = granted;
    });

    final initialUrl = _controller.state.serverUrl;
    if (required &&
        !granted &&
        LocalNetworkPermission.isLocalNetworkUrl(initialUrl)) {
      await _requestLocalNetworkPermission(refreshOnGrant: true);
    } else {
      unawaited(_controller.refreshAll());
    }
  }

  void _startForegroundPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_foregroundPollInterval, (_) async {
      if (!mounted) return;
      final perms = ref.read(platformPermissionsProvider);
      final targetUrl = ref.read(musicRepositoryProvider).getServerUrl();
      final granted = await perms.isLocalNetworkPermissionGranted();
      if (!mounted) return;
      if (granted != _hasLocalNetworkPermission) {
        setState(() => _hasLocalNetworkPermission = granted);
      }
      final blocked = _localNetworkRequired &&
          !granted &&
          LocalNetworkPermission.isLocalNetworkUrl(targetUrl);
      if (!blocked) {
        unawaited(_controller.refreshAll(silent: true));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_onAppResumed());
      if (widget.enableForegroundPolling) {
        _startForegroundPolling();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _pollTimer?.cancel();
    }
  }

  Future<void> _onAppResumed() async {
    final perms = ref.read(platformPermissionsProvider);
    final grantedNow = await perms.isLocalNetworkPermissionGranted();
    if (!mounted) return;
    final newlyGranted = !_hasLocalNetworkPermission && grantedNow;
    setState(() => _hasLocalNetworkPermission = grantedNow);
    unawaited(_controller.refreshCacheSummary());
    if (newlyGranted) {
      unawaited(_controller.refreshAll(silent: false));
    }
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    final pending = _controller.state.pendingRemovalTracks;
    if (pending.isNotEmpty && !_pendingRemovalDialogOpen) {
      _pendingRemovalDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final tracks = _controller.state.pendingRemovalTracks;
        if (tracks.isEmpty) {
          _pendingRemovalDialogOpen = false;
          return;
        }
        final decision = await showRemovedCachedTracksDialog(
          context: context,
          tracks: tracks,
        );
        _pendingRemovalDialogOpen = false;
        if (decision != null && mounted) {
          await _controller.resolveRemovedTracks(
            deleteHashes: decision.deleteHashes,
            archiveHashes: decision.archiveHashes,
          );
        }
      });
    }
  }

  Future<void> _requestLocalNetworkPermission({
    required bool refreshOnGrant,
  }) async {
    final perms = ref.read(platformPermissionsProvider);
    final granted = await perms.requestLocalNetworkPermission();
    final isNowGranted =
        granted || await perms.isLocalNetworkPermissionGranted();
    if (!mounted) return;
    setState(() => _hasLocalNetworkPermission = isNowGranted);
    if (isNowGranted) {
      if (refreshOnGrant) {
        unawaited(_controller.refreshAll(silent: false));
      }
    } else {
      _controller.onPermissionDenied(
        '未授予本地网络权限，已切换至离线模式，请在系统设置中开启「附近设备」权限。',
      );
    }
  }

  Future<void> _connectWithPermissionCheck({required bool saveFirst}) async {
    final targetUrl = saveFirst
        ? await _controller.saveServerUrl()
        : _controller.state.serverUrl;
    if (saveFirst && _serverUrlController.text != targetUrl) {
      _serverUrlController.text = targetUrl;
    }
    final perms = ref.read(platformPermissionsProvider);
    final grantedNow = await perms.isLocalNetworkPermissionGranted();
    if (!mounted) return;
    setState(() => _hasLocalNetworkPermission = grantedNow);
    if (_localNetworkRequired &&
        !grantedNow &&
        LocalNetworkPermission.isLocalNetworkUrl(targetUrl)) {
      await _requestLocalNetworkPermission(refreshOnGrant: true);
    } else {
      await _controller.refreshAll(silent: false);
    }
  }

  Future<void> _playTracks(List<LocalTrack> tracks, int index) async {
    final perms = ref.read(platformPermissionsProvider);
    await perms.ensureNotificationPermission();
    await ref.read(playerControllerProvider).playFromList(tracks, index);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openCreatePlaylistDialog() async {
    final name = await showCreateOrRenamePlaylistDialog(
      context: context,
      title: '新建歌单',
      confirmLabel: '创建',
    );
    if (name != null && mounted) {
      await _controller.createPlaylist(name);
    }
  }

  Future<void> _openAddToPlaylist(List<String> hashes) async {
    final repo = ref.read(musicRepositoryProvider);
    final playlist = await showAddToPlaylistSheet(
      context: context,
      playlists: _controller.state.playlists,
      resolveCover: repo.resolveCoverSource,
    );
    if (playlist != null && mounted) {
      await _controller.addTracksToPlaylist(playlist, hashes);
    }
  }

  Future<void> _confirmDeleteFromServer(List<String> hashes) async {
    final confirmed = await showConfirmActionDialog(
      context: context,
      title: '从服务端删除曲目',
      message: hashes.length == 1
          ? '确定要从服务端音乐库永久删除这首曲目吗？音频文件也将被删除并从所有歌单移除。'
          : '确定要从服务端音乐库永久删除选中的 ${hashes.length} 首曲目吗？音频文件也将被删除并从所有歌单移除。',
      confirmLabel: '永久删除',
      isDestructive: true,
    );
    if (confirmed && mounted) {
      await _controller.deleteTracksFromServer(hashes);
    }
  }

  Future<void> _showTrackSheet(LocalTrack track, MainUiState uiState) async {
    final repo = ref.read(musicRepositoryProvider);
    final cs = Theme.of(context).colorScheme;
    final palette = context.palette;
    final isOnline = uiState.isOnline;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      constraints: ResponsiveLayout.sheetConstraintsFor(context),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(ctx)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.play_arrow_rounded),
                  title: const Text('立即播放'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    final list = uiState.visibleTracks;
                    final idx = list.indexWhere((t) => t.hash == track.hash);
                    if (list.isNotEmpty) {
                      _playTracks(list, idx < 0 ? 0 : idx);
                    } else {
                      _playTracks([track], 0);
                    }
                  },
                ),
                if (track.isArchived) ...[
                  ListTile(
                    enabled: isOnline,
                    leading: const Icon(Icons.cloud_upload_outlined),
                    title: Text(
                      isOnline ? '重新添加到服务端音乐库' : '重新添加到服务端（离线不可用）',
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _controller.restoreArchivedTrackToServer(track.hash);
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: cs.error),
                    title: const Text('删除本地缓存'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _controller.deleteTrackCache(track.hash);
                    },
                  ),
                ] else ...[
                  if (track.isDownloaded)
                    ListTile(
                      leading: const Icon(Icons.delete_outline_rounded),
                      title: const Text('删除本地音频缓存'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _controller.deleteTrackCache(track.hash);
                      },
                    )
                  else if (track.downloadStatus == DownloadStatus.downloading ||
                      track.downloadStatus == DownloadStatus.queued)
                    ListTile(
                      leading: const Icon(Icons.close_rounded),
                      title: const Text('取消下载'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _controller.cancelDownload(track.hash);
                      },
                    )
                  else
                    ListTile(
                      enabled: isOnline,
                      leading: const Icon(Icons.download_rounded),
                      title: Text(isOnline ? '下载到本地' : '下载到本地（离线不可用）'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _controller.downloadTrack(track.hash);
                      },
                    ),
                  ListTile(
                    enabled: isOnline,
                    leading: const Icon(Icons.playlist_add_rounded),
                    title: Text(isOnline ? '添加到歌单' : '添加到歌单（离线不可用）'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _openAddToPlaylist([track.hash]);
                    },
                  ),
                  ListTile(
                    enabled: isOnline,
                    leading: const Icon(Icons.edit_outlined),
                    title: Text(isOnline ? '编辑曲目信息' : '编辑曲目信息（离线不可用）'),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final res = await showEditTrackDialog(
                        context: context,
                        track: track,
                        initialCover: repo.resolveCoverSource(track.coverHash),
                      );
                      if (res != null && mounted) {
                        await _controller.updateTrack(
                          hash: track.hash,
                          title: res.title,
                          artist: res.artist,
                          album: res.album,
                          coverAction: res.coverAction,
                        );
                      }
                    },
                  ),
                  ListTile(
                    enabled: isOnline,
                    leading: Icon(
                      Icons.delete_outline_rounded,
                      color: isOnline ? cs.error : palette.inkSecondary,
                    ),
                    title: Text(
                      isOnline ? '从服务端音乐库永久删除' : '删除曲目（离线不可用）',
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _confirmDeleteFromServer([track.hash]);
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showPlaylistMenu(LocalPlaylist playlist, bool isOnline) async {
    final cs = Theme.of(context).colorScheme;
    final palette = context.palette;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      constraints: ResponsiveLayout.sheetConstraintsFor(context),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    playlist.name,
                    style: Theme.of(ctx)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                const Divider(),
                ListTile(
                  enabled: isOnline,
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(isOnline ? '重命名歌单' : '重命名歌单（离线不可用）'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    final newName = await showCreateOrRenamePlaylistDialog(
                      context: context,
                      title: '重命名歌单',
                      initialName: playlist.name,
                      confirmLabel: '保存',
                    );
                    if (newName != null && mounted) {
                      await _controller.renamePlaylist(playlist.id, newName);
                    }
                  },
                ),
                ListTile(
                  enabled: isOnline,
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: isOnline ? cs.error : palette.inkSecondary,
                  ),
                  title: Text(isOnline ? '删除歌单' : '删除歌单（离线不可用）'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    final confirmed = await showConfirmActionDialog(
                      context: context,
                      title: '删除歌单',
                      message:
                          '确定要删除歌单「${playlist.name}」吗？曲目本身不会从音乐库删除。',
                      confirmLabel: '删除',
                      isDestructive: true,
                    );
                    if (confirmed && mounted) {
                      await _controller.deletePlaylist(playlist.id);
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmClearAudioCache() async {
    final confirmed = await showConfirmActionDialog(
      context: context,
      title: '清理已下载音频缓存',
      message: '将清理所有已同步曲目的本地音频缓存以释放空间（不会删除「本地归档」中的曲目）。确定继续吗？',
      confirmLabel: '清理缓存',
      isDestructive: true,
    );
    if (confirmed && mounted) {
      await _controller.deleteAllAudioCache(includeArchived: false);
    }
  }

  Future<void> _pickBackgroundImage() async {
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 20 * 1024 * 1024) {
        _showSnack('背景图片不能超过 20 MB');
        return;
      }
      await ref
          .read(backgroundSettingsProvider.notifier)
          .setBackgroundBytes(bytes);
      if (mounted) {
        _showSnack('已更新背景图');
      }
    } catch (e) {
      _showSnack('选择背景图失败：$e');
    }
  }

  Future<void> _clearBackgroundImage() async {
    await ref.read(backgroundSettingsProvider.notifier).clearBackground();
    if (mounted) {
      _showSnack('已清除背景图');
    }
  }

  void _selectTab(int index) {
    setState(() {
      _selectedTabIndex = index;
      _selectedHashes = <String>{};
      if (_MainTab.values[index] != _MainTab.library && _isSearchActive) {
        _isSearchActive = false;
        _searchController.clear();
        _controller.onSearchQueryChange('');
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _controller.removeListener(_onControllerUpdated);
    _controller.dispose();
    _serverUrlController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(musicRepositoryProvider);
    final playerController = ref.watch(playerControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final palette = context.palette;
    final layoutSize = context.layoutSize;

    return ListenableBuilder(
      listenable: Listenable.merge([_controller, playerController]),
      builder: (context, _) {
        final uiState = _controller.state;
        final playerState = playerController.state;
        final currentTab = _MainTab.values[_selectedTabIndex];
        final isSelectionMode =
            currentTab == _MainTab.library && _selectedHashes.isNotEmpty;

        Widget buildActiveTab() => switch (currentTab) {
              _MainTab.library => _buildLibraryTab(
                  uiState: uiState,
                  playerState: playerState,
                  resolveCover: repo.resolveCoverSource,
                  layoutSize: layoutSize,
                ),
              _MainTab.playlists => _buildPlaylistsTab(
                  uiState: uiState,
                  resolveCover: repo.resolveCoverSource,
                  layoutSize: layoutSize,
                ),
              _MainTab.settings => _buildSettingsTab(
                  uiState: uiState,
                  themeMode: themeMode,
                  layoutSize: layoutSize,
                ),
            };

        if (layoutSize == WindowLayoutSize.compact) {
          return Scaffold(
            backgroundColor: palette.scaffoldBackground,
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (isSelectionMode)
                    _buildSelectionHeader(uiState)
                  else
                    _buildTopHeader(
                      currentTab,
                      uiState,
                      layoutSize: layoutSize,
                    ),
                  if (uiState.connectionState is ServerOffline)
                    _OfflineHintStrip(),
                  Expanded(child: buildActiveTab()),
                  MiniPlayerBar(
                    playerState: playerState,
                    resolveCover: repo.resolveCoverSource,
                    onExpand: widget.onOpenNowPlaying,
                    onTogglePlayPause: playerController.togglePlayPause,
                    onPrevious: playerController.previous,
                    onNext: playerController.next,
                    onCyclePlayMode: playerController.cyclePlayMode,
                    onOpenQueue: () => showPlayQueueSheet(
                      context: context,
                      playerController: playerController,
                    ),
                  ),
                  _EditorialBottomNavBar(
                    selectedIndex: _selectedTabIndex,
                    onSelect: _selectTab,
                  ),
                ],
              ),
            ),
          );
        }

        final selectedPlaylistId =
            _resolveSelectedPlaylistId(uiState.playlists);
        final hideTopHeaderForExpandedPlaylist =
            layoutSize == WindowLayoutSize.expanded &&
                currentTab == _MainTab.playlists &&
                uiState.playlists.isNotEmpty;

        return Scaffold(
          backgroundColor: palette.scaffoldBackground,
          body: Row(
            children: [
              _TabletNavigationPanel(
                expanded: layoutSize == WindowLayoutSize.expanded,
                selectedIndex: _selectedTabIndex,
                connectionState: uiState.connectionState,
                isOnline: uiState.isOnline,
                playlists: uiState.playlists,
                selectedPlaylistId: currentTab == _MainTab.playlists
                    ? selectedPlaylistId
                    : null,
                onSelectTab: _selectTab,
                onSelectPlaylist: (id) {
                  setState(() {
                    _selectedTabIndex = _MainTab.playlists.index;
                    _selectedPlaylistId = id;
                    _selectedHashes = <String>{};
                    if (_isSearchActive) {
                      _isSearchActive = false;
                      _searchController.clear();
                      _controller.onSearchQueryChange('');
                    }
                  });
                },
                onCreatePlaylist: _openCreatePlaylistDialog,
                onOpenPlaylistMenu: (playlist) =>
                    _showPlaylistMenu(playlist, uiState.isOnline),
              ),
              VerticalDivider(width: 1, thickness: 0.7, color: palette.border),
              Expanded(
                child: SafeArea(
                  left: false,
                  bottom: false,
                  child: Column(
                    children: [
                      if (isSelectionMode)
                        _buildSelectionHeader(uiState)
                      else if (!hideTopHeaderForExpandedPlaylist)
                        _buildTopHeader(
                          currentTab,
                          uiState,
                          layoutSize: layoutSize,
                        ),
                      if (uiState.connectionState is ServerOffline)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _OfflineHintStrip(),
                        ),
                      Expanded(child: buildActiveTab()),
                      MiniPlayerBar(
                        docked: true,
                        playerState: playerState,
                        resolveCover: repo.resolveCoverSource,
                        onExpand: widget.onOpenNowPlaying,
                        onTogglePlayPause: playerController.togglePlayPause,
                        onPrevious: playerController.previous,
                        onNext: playerController.next,
                        onCyclePlayMode: playerController.cyclePlayMode,
                        onOpenQueue: () => showPlayQueueSheet(
                          context: context,
                          playerController: playerController,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  int? _resolveSelectedPlaylistId(List<LocalPlaylist> playlists) {
    if (playlists.isEmpty) return null;
    if (_selectedPlaylistId != null &&
        playlists.any((p) => p.id == _selectedPlaylistId)) {
      return _selectedPlaylistId;
    }
    return playlists.first.id;
  }

  Widget _buildTopHeader(
    _MainTab currentTab,
    MainUiState uiState, {
    required WindowLayoutSize layoutSize,
  }) {
    final palette = context.palette;
    final isTablet = layoutSize != WindowLayoutSize.compact;

    if (!isTablet && currentTab == _MainTab.library && _isSearchActive) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Container(
          height: 42,
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(21),
            border: Border.all(color: palette.border),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                color: palette.inkSecondary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  autofocus: true,
                  style: TextStyle(color: palette.inkPrimary, fontSize: 14),
                  cursorColor: palette.accent,
                  decoration: InputDecoration(
                    hintText: '搜索曲名、艺术家或专辑',
                    hintStyle:
                        TextStyle(color: palette.inkSecondary, fontSize: 14),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: _controller.onSearchQueryChange,
                ),
              ),
              IconButton(
                onPressed: () {
                  setState(() => _isSearchActive = false);
                  _searchController.clear();
                  _controller.onSearchQueryChange('');
                },
                icon: Icon(
                  Icons.close_rounded,
                  color: palette.inkSecondary,
                  size: 18,
                ),
                tooltip: '关闭搜索',
                constraints:
                    const BoxConstraints.tightFor(width: 28, height: 28),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      );
    }

    final dotColor = switch (uiState.connectionState) {
      ServerOnline() => palette.onlineGreen,
      ServerOffline() => palette.offlineAmber,
      _ => palette.inkSecondary.withValues(alpha: 0.4),
    };

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isTablet ? 24 : 20,
        vertical: 12,
      ),
      child: Row(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                currentTab.label,
                style: TextStyle(
                  color: palette.inkPrimary,
                  fontSize: isTablet ? 28 : 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (currentTab == _MainTab.library ||
                  currentTab == _MainTab.playlists) ...[
                const SizedBox(width: 10),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
          const Spacer(),
          if (currentTab == _MainTab.library && isTablet)
            SizedBox(
              width: layoutSize == WindowLayoutSize.expanded ? 320 : 240,
              height: 40,
              child: Container(
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: palette.border),
                ),
                padding: const EdgeInsets.only(left: 14, right: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      color: palette.inkSecondary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        style:
                            TextStyle(color: palette.inkPrimary, fontSize: 13),
                        cursorColor: palette.accent,
                        decoration: InputDecoration(
                          hintText: '搜索曲名、艺术家或专辑',
                          hintStyle: TextStyle(
                            color: palette.inkSecondary,
                            fontSize: 13,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isCollapsed: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                        onChanged: _controller.onSearchQueryChange,
                      ),
                    ),
                    if (_searchController.text.isNotEmpty)
                      IconButton(
                        onPressed: () {
                          _searchController.clear();
                          _controller.onSearchQueryChange('');
                        },
                        icon: Icon(
                          Icons.close_rounded,
                          color: palette.inkSecondary,
                          size: 16,
                        ),
                        tooltip: '清除搜索',
                        constraints: const BoxConstraints.tightFor(
                          width: 28,
                          height: 28,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                  ],
                ),
              ),
            )
          else if (currentTab == _MainTab.library)
            _HeaderCircleAction(
              icon: Icons.search_rounded,
              tooltip: '搜索',
              onTap: () => setState(() => _isSearchActive = true),
            )
          else if (currentTab == _MainTab.playlists && uiState.isOnline)
            isTablet
                ? FilledButton.icon(
                    onPressed: _openCreatePlaylistDialog,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('新建歌单'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                    ),
                  )
                : _HeaderCircleAction(
                    icon: Icons.add_rounded,
                    tooltip: '新建歌单',
                    onTap: _openCreatePlaylistDialog,
                  ),
        ],
      ),
    );
  }

  Widget _buildSelectionHeader(MainUiState uiState) {
    final palette = context.palette;
    final cs = Theme.of(context).colorScheme;
    final selectedTracks = uiState.visibleTracks
        .where((t) => _selectedHashes.contains(t.hash))
        .toList();
    final undownloaded = selectedTracks
        .where((t) => !t.isDownloaded)
        .map((t) => t.hash)
        .toList();
    final downloadedSelected = selectedTracks
        .where((t) => t.isDownloaded)
        .map((t) => t.hash)
        .toList();

    return Container(
      color: palette.card,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          IconButton(
            onPressed: () => setState(() => _selectedHashes = <String>{}),
            icon: Icon(Icons.close_rounded, color: palette.inkPrimary),
            tooltip: '取消多选',
          ),
          Expanded(
            child: Text(
              '已选 ${_selectedHashes.length} 首',
              style: TextStyle(
                color: palette.inkPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            onPressed: () {
              final visible = uiState.visibleTracks;
              setState(() {
                if (_selectedHashes.length == visible.length) {
                  _selectedHashes = <String>{};
                } else {
                  _selectedHashes = visible.map((t) => t.hash).toSet();
                }
              });
            },
            icon: Icon(Icons.select_all_rounded, color: palette.inkPrimary),
            tooltip: '全选',
          ),
          if (uiState.libraryFilter != LibraryFilter.archived &&
              uiState.isOnline) ...[
            if (undownloaded.isNotEmpty)
              IconButton(
                onPressed: () {
                  _controller.downloadTracks(undownloaded);
                  setState(() => _selectedHashes = <String>{});
                },
                icon: Icon(Icons.download_rounded, color: palette.inkPrimary),
                tooltip: '批量下载',
              ),
            IconButton(
              onPressed: () {
                final hashes = _selectedHashes.toList();
                setState(() => _selectedHashes = <String>{});
                _openAddToPlaylist(hashes);
              },
              icon: Icon(Icons.playlist_add_rounded, color: palette.inkPrimary),
              tooltip: '添加到歌单',
            ),
            IconButton(
              onPressed: () {
                final hashes = _selectedHashes.toList();
                setState(() => _selectedHashes = <String>{});
                _confirmDeleteFromServer(hashes);
              },
              icon: Icon(Icons.delete_outline_rounded, color: cs.error),
              tooltip: '从服务端删除',
            ),
          ],
          if (downloadedSelected.isNotEmpty)
            TextButton(
              onPressed: () {
                _controller.deleteTracksCache(downloadedSelected);
                setState(() => _selectedHashes = <String>{});
              },
              child: Text('删缓存', style: TextStyle(color: palette.accent)),
            ),
        ],
      ),
    );
  }

  Widget _buildLibraryTab({
    required MainUiState uiState,
    required PlayerUiState playerState,
    required CoverSource? Function(String? coverHash) resolveCover,
    required WindowLayoutSize layoutSize,
  }) {
    final palette = context.palette;
    final visibleTracks = uiState.visibleTracks;
    final currentPlayingHash = playerState.currentTrack?.hash;
    final isTablet = layoutSize != WindowLayoutSize.compact;
    final isExpanded = layoutSize == WindowLayoutSize.expanded;
    final hPad = isTablet ? 24.0 : 20.0;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isTablet ? 460 : double.infinity,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: palette.segmentTrack,
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    Expanded(
                      child: _SegmentFilterItem(
                        label: '全部 (${uiState.syncedTracks.length})',
                        selected: uiState.libraryFilter == LibraryFilter.all,
                        onTap: () {
                          setState(() => _selectedHashes = <String>{});
                          _controller.onLibraryFilterChange(LibraryFilter.all);
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _SegmentFilterItem(
                        label: '已下载 (${uiState.downloadedTracks.length})',
                        selected:
                            uiState.libraryFilter == LibraryFilter.downloaded,
                        onTap: () {
                          setState(() => _selectedHashes = <String>{});
                          _controller
                              .onLibraryFilterChange(LibraryFilter.downloaded);
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _SegmentFilterItem(
                        label: '归档 (${uiState.archivedTracks.length})',
                        selected:
                            uiState.libraryFilter == LibraryFilter.archived,
                        onTap: () {
                          setState(() => _selectedHashes = <String>{});
                          _controller
                              .onLibraryFilterChange(LibraryFilter.archived);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (uiState.libraryFilter == LibraryFilter.archived &&
            uiState.archivedTracks.isNotEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 6),
            child: Container(
              decoration: BoxDecoration(
                color: palette.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.border),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '已从服务端移除但保留本地缓存的曲目',
                      style: TextStyle(
                        color: palette.inkSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed:
                        (uiState.isOnline && uiState.restoringHashes.isEmpty)
                            ? _controller.restoreAllArchivedTracksToServer
                            : null,
                    child: const Text('全部重传'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: visibleTracks.isEmpty
              ? _buildLibraryEmptyState(uiState)
              : Padding(
                  padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.zero,
                      itemCount: visibleTracks.length,
                      itemBuilder: (context, index) {
                    final track = visibleTracks[index];
                    final isFirst = index == 0;
                    final isLast = index == visibleTracks.length - 1;
                    final playable = track.canPlay(isOnline: uiState.isOnline);
                    final isSelected = _selectedHashes.contains(track.hash);
                    final isPlaying = track.hash == currentPlayingHash;
                    final progress = uiState.downloadProgress[track.hash];
                    final isRestoring =
                        uiState.restoringHashes.contains(track.hash);

                    final radius = BorderRadius.only(
                      topLeft: Radius.circular(isFirst ? 20 : 0),
                      topRight: Radius.circular(isFirst ? 20 : 0),
                      bottomLeft: Radius.circular(isLast ? 20 : 0),
                      bottomRight: Radius.circular(isLast ? 20 : 0),
                    );

                    final fmt = formatAudioFormat(track.mimeType);
                    final baseSub = isExpanded
                        ? (track.artist.trim().isEmpty
                            ? '未知艺术家'
                            : track.artist.trim())
                        : formatTrackSubtitle(track);
                    final detail = switch (track.downloadStatus) {
                      DownloadStatus.downloading =>
                        '下载中 ${((progress ?? 0.0) * 100).round()}% · $baseSub',
                      DownloadStatus.queued => '等待下载 · $baseSub',
                      _ when !uiState.isOnline && !track.isDownloaded =>
                        '未下载 · $baseSub',
                      _ when !isExpanded && fmt.isNotEmpty => '$fmt · $baseSub',
                      _ => baseSub,
                    };
                    final albumText = (track.album ?? '').trim();

                    return ClipRRect(
                      borderRadius: radius,
                      child: Material(
                        color: isPlaying ? palette.accentSoft : palette.card,
                        child: Opacity(
                          opacity: playable ? 1.0 : 0.48,
                          child: Column(
                            children: [
                              InkWell(
                                onTap: () {
                                  if (_selectedHashes.isNotEmpty) {
                                    setState(() {
                                      final next =
                                          Set<String>.from(_selectedHashes);
                                      if (!next.remove(track.hash)) {
                                        next.add(track.hash);
                                      }
                                      _selectedHashes = next;
                                    });
                                  } else {
                                    _playTracks(visibleTracks, index);
                                  }
                                },
                                onLongPress: () {
                                  setState(() {
                                    final next =
                                        Set<String>.from(_selectedHashes);
                                    if (!next.remove(track.hash)) {
                                      next.add(track.hash);
                                    }
                                    _selectedHashes = next;
                                  });
                                },
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(14, 10, 6, 10),
                                  child: Row(
                                    children: [
                                      if (_selectedHashes.isNotEmpty)
                                        Checkbox(
                                          value: isSelected,
                                          onChanged: (_) {
                                            setState(() {
                                              final next = Set<String>.from(
                                                _selectedHashes,
                                              );
                                              if (!next.remove(track.hash)) {
                                                next.add(track.hash);
                                              }
                                              _selectedHashes = next;
                                            });
                                          },
                                        )
                                      else
                                        Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            TrackCover(
                                              source: resolveCover(
                                                track.coverHash,
                                              ),
                                              size: 46,
                                              cornerRadius: 11,
                                            ),
                                            if (isPlaying)
                                              Container(
                                                width: 22,
                                                height: 22,
                                                decoration: BoxDecoration(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.92),
                                                  shape: BoxShape.circle,
                                                ),
                                                alignment: Alignment.center,
                                                child: Icon(
                                                  Icons.graphic_eq_rounded,
                                                  color: palette.accent,
                                                  size: 14,
                                                ),
                                              ),
                                          ],
                                        ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        flex: 3,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: isPlaying
                                                    ? palette.accent
                                                    : palette.inkPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              detail,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.inkSecondary,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (isExpanded) ...[
                                        const SizedBox(width: 12),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            albumText.isEmpty ? '—' : albumText,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.inkSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                        if (fmt.isNotEmpty) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            decoration: BoxDecoration(
                                              color: palette.segmentTrack,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 3,
                                            ),
                                            child: Text(
                                              fmt,
                                              style: TextStyle(
                                                color: palette.inkSecondary,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                      const SizedBox(width: 6),
                                      _buildTrackTrailingActions(
                                        track: track,
                                        isOnline: uiState.isOnline,
                                        progress: progress,
                                        isRestoring: isRestoring,
                                        uiState: uiState,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (!isLast)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 72,
                                    right: 14,
                                  ),
                                  child: Divider(
                                    height: 0.7,
                                    thickness: 0.7,
                                    color: palette.border,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTrackTrailingActions({
    required LocalTrack track,
    required bool isOnline,
    required double? progress,
    required bool isRestoring,
    required MainUiState uiState,
  }) {
    final palette = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (track.isArchived)
          if (isRestoring)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              onPressed: isOnline
                  ? () => _controller.restoreArchivedTrackToServer(track.hash)
                  : null,
              icon: Icon(
                Icons.cloud_upload_outlined,
                color: isOnline ? palette.accent : palette.inkSecondary,
                size: 19,
              ),
              tooltip: '重新添加到服务端',
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              padding: EdgeInsets.zero,
            )
        else if (track.isDownloaded)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.download_done_rounded,
              color: palette.accent,
              size: 18,
            ),
          )
        else if (progress != null ||
            track.downloadStatus == DownloadStatus.downloading)
          IconButton(
            onPressed: () => _controller.cancelDownload(track.hash),
            tooltip: '取消下载',
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
            icon: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                value: progress ?? 0,
                strokeWidth: 2,
                color: palette.accent,
              ),
            ),
          )
        else if (track.downloadStatus == DownloadStatus.queued)
          IconButton(
            onPressed: () => _controller.cancelDownload(track.hash),
            tooltip: '取消排队',
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
            icon: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: palette.accent,
              ),
            ),
          )
        else if (isOnline)
          IconButton(
            onPressed: () => _controller.downloadTrack(track.hash),
            icon: Icon(
              Icons.download_rounded,
              color: palette.inkSecondary,
              size: 18,
            ),
            tooltip: '下载曲目',
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
          ),
        Text(
          formatDurationSeconds(track.duration),
          style: TextStyle(color: palette.inkSecondary, fontSize: 11),
        ),
        IconButton(
          onPressed: () => _showTrackSheet(track, uiState),
          icon: Icon(
            Icons.more_horiz_rounded,
            color: palette.inkSecondary,
            size: 18,
          ),
          tooltip: '更多操作',
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          padding: EdgeInsets.zero,
        ),
      ],
    );
  }

  Widget _buildLibraryEmptyState(MainUiState uiState) {
    if (uiState.searchQuery.trim().isNotEmpty) {
      return _EmptyStateCard(
        title: '未找到匹配曲目',
        subtitle: '换个关键词试试吧。',
        actionLabel: '清除搜索',
        onAction: () {
          setState(() => _isSearchActive = false);
          _searchController.clear();
          _controller.onSearchQueryChange('');
        },
      );
    }
    if (uiState.libraryFilter == LibraryFilter.downloaded) {
      return _EmptyStateCard(
        title: '暂无已下载曲目',
        subtitle: '在「全部」中点击下载图标缓存后即可离线播放。',
        actionLabel: '查看全部曲库',
        onAction: () => _controller.onLibraryFilterChange(LibraryFilter.all),
      );
    }
    if (uiState.libraryFilter == LibraryFilter.archived) {
      return _EmptyStateCard(
        title: '暂无本地归档',
        subtitle: '服务端移除已下载曲目且选择保留缓存时，会归入此处。',
        actionLabel: '查看全部曲库',
        onAction: () => _controller.onLibraryFilterChange(LibraryFilter.all),
      );
    }
    if (uiState.connectionState is ServerOnline) {
      return _EmptyStateCard(
        title: '曲库为空',
        subtitle: '服务端运行正常，当前暂无曲目。',
        actionLabel: '立即同步',
        onAction: () => _connectWithPermissionCheck(saveFirst: false),
      );
    }
    if (uiState.connectionState is ServerChecking) {
      return _EmptyStateCard(
        title: '正在同步曲库...',
        subtitle: '正在连接 music-server 获取列表。',
        actionLabel: '前往设置',
        onAction: () => _selectTab(_MainTab.settings.index),
      );
    }
    final offlineReason = uiState.connectionState is ServerOffline
        ? (uiState.connectionState as ServerOffline).reason
        : '请前往「设置」配置服务端地址。';
    return _EmptyStateCard(
      title: '暂无本地缓存曲目',
      subtitle: offlineReason,
      actionLabel: '前往设置',
      onAction: () => _selectTab(_MainTab.settings.index),
    );
  }

  Widget _buildPlaylistsTab({
    required MainUiState uiState,
    required CoverSource? Function(String? coverHash) resolveCover,
    required WindowLayoutSize layoutSize,
  }) {
    final palette = context.palette;
    if (uiState.playlists.isEmpty) {
      return _EmptyStateCard(
        title: uiState.isOnline ? '暂无歌单' : '暂无缓存歌单',
        subtitle: uiState.isOnline
            ? '点击右上角创建你的第一个歌单。'
            : '连接服务端后将自动同步歌单列表。',
        actionLabel: uiState.isOnline ? '新建歌单' : '前往设置',
        onAction: uiState.isOnline
            ? _openCreatePlaylistDialog
            : () => _selectTab(_MainTab.settings.index),
      );
    }

    if (layoutSize == WindowLayoutSize.expanded) {
      final selectedId = _resolveSelectedPlaylistId(uiState.playlists);
      if (selectedId == null) {
        return Center(
          child: Text(
            '请在左侧导航栏选择一个歌单',
            style: TextStyle(color: palette.inkSecondary),
          ),
        );
      }
      return PlaylistDetailScreen(
        key: ValueKey('embedded-playlist-$selectedId'),
        playlistId: selectedId,
        onOpenNowPlaying: widget.onOpenNowPlaying,
        embedded: true,
        onPlaylistDeleted: () {
          setState(() => _selectedPlaylistId = null);
        },
      );
    }

    if (layoutSize == WindowLayoutSize.medium) {
      return GridView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 340,
          mainAxisExtent: 98,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
        ),
        itemCount: uiState.playlists.length,
        itemBuilder: (context, index) {
          final playlist = uiState.playlists[index];
          return Material(
            color: palette.card,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => widget.onOpenPlaylist(playlist.id),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: palette.border),
                ),
                padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                child: Row(
                  children: [
                    TrackCover(
                      source: resolveCover(playlist.coverHash),
                      size: 62,
                      cornerRadius: 13,
                      placeholderIcon: Icons.queue_music_rounded,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            playlist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.inkPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '共 ${playlist.trackCount} 首 · 已下载 ${playlist.downloadedCount} 首',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.inkSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          _showPlaylistMenu(playlist, uiState.isOnline),
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: palette.inkSecondary,
                      ),
                      tooltip: '歌单操作',
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: uiState.playlists.length,
          itemBuilder: (context, index) {
        final playlist = uiState.playlists[index];
        final isFirst = index == 0;
        final isLast = index == uiState.playlists.length - 1;
        final radius = BorderRadius.only(
          topLeft: Radius.circular(isFirst ? 20 : 0),
          topRight: Radius.circular(isFirst ? 20 : 0),
          bottomLeft: Radius.circular(isLast ? 20 : 0),
          bottomRight: Radius.circular(isLast ? 20 : 0),
        );

        return ClipRRect(
          borderRadius: radius,
          child: Material(
            color: palette.card,
            child: Column(
              children: [
                InkWell(
                  onTap: () => widget.onOpenPlaylist(playlist.id),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                    child: Row(
                      children: [
                        TrackCover(
                          source: resolveCover(playlist.coverHash),
                          size: 50,
                          cornerRadius: 12,
                          placeholderIcon: Icons.queue_music_rounded,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                playlist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.inkPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '共 ${playlist.trackCount} 首 · 已下载 ${playlist.downloadedCount} 首',
                                style: TextStyle(
                                  color: palette.inkSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () =>
                              _showPlaylistMenu(playlist, uiState.isOnline),
                          icon: Icon(
                            Icons.more_horiz_rounded,
                            color: palette.inkSecondary,
                          ),
                          tooltip: '歌单操作',
                        ),
                      ],
                    ),
                  ),
                ),
                if (!isLast)
                  Padding(
                    padding: const EdgeInsets.only(left: 76, right: 14),
                    child: Divider(
                      height: 0.7,
                      thickness: 0.7,
                      color: palette.border,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
        ),
      ),
    );
  }

  Widget _buildSettingsTab({
    required MainUiState uiState,
    required ThemeMode themeMode,
    required WindowLayoutSize layoutSize,
  }) {
    final palette = context.palette;
    final perms = ref.read(platformPermissionsProvider);
    final bgSettings = ref.watch(backgroundSettingsProvider);
    final bgNotifier = ref.read(backgroundSettingsProvider.notifier);
    final bgFile = bgNotifier.resolveImageFile(bgSettings);
    final hasBgImage = bgFile != null;

    final isIosLocalNetworkOffline =
        defaultTargetPlatform == TargetPlatform.iOS &&
            uiState.connectionState is ServerOffline &&
            LocalNetworkPermission.isLocalNetworkUrl(uiState.serverUrl);

    final serverCard = _EditorialSectionCard(
      title: '服务端连接',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _serverUrlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'music-server 地址',
              hintText: 'http://192.168.x.x:6782',
            ),
            onChanged: _controller.onServerUrlChange,
            onSubmitted: (_) {
              FocusScope.of(context).unfocus();
              if (uiState.connectionState is! ServerChecking) {
                _connectWithPermissionCheck(saveFirst: true);
              }
            },
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: uiState.connectionState is ServerChecking
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    _connectWithPermissionCheck(saveFirst: true);
                  },
            child: Text(
              uiState.connectionState is ServerChecking
                  ? '正在连接...'
                  : '保存并测试连接',
            ),
          ),
          const SizedBox(height: 12),
          _ConnectionStatusRow(status: uiState.connectionState),
        ],
      ),
    );

    final iosPermCard = isIosLocalNetworkOffline
        ? _EditorialSectionCard(
            title: '本地网络权限提示',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'iOS 访问局域网服务端需要开启「本地网络」权限。若之前选择了不允许，请前往系统设置中开启后重新连接。',
                  style: TextStyle(color: palette.inkSecondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: perms.openAppSettings,
                  child: const Text('打开系统设置'),
                ),
              ],
            ),
          )
        : null;

    final androidPermCard =
        (_localNetworkRequired && !_hasLocalNetworkPermission)
            ? _EditorialSectionCard(
                title: '本地网络权限',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Android 17 访问局域网 IP 需要授予「附近设备 / 本地网络」权限，否则连接会超时。',
                      style:
                          TextStyle(color: palette.inkSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        FilledButton(
                          onPressed: () => _requestLocalNetworkPermission(
                            refreshOnGrant: true,
                          ),
                          child: const Text('授予权限'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: perms.openAppSettings,
                          child: const Text('系统设置'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            : null;

    final themeCard = _EditorialSectionCard(
      title: '外观主题',
      child: Container(
        decoration: BoxDecoration(
          color: palette.segmentTrack,
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            Expanded(
              child: _SegmentFilterItem(
                label: '跟随系统',
                selected: themeMode == ThemeMode.system,
                onTap: () => ref
                    .read(themeModeProvider.notifier)
                    .setThemeMode(ThemeMode.system),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: _SegmentFilterItem(
                label: '浅色',
                selected: themeMode == ThemeMode.light,
                onTap: () => ref
                    .read(themeModeProvider.notifier)
                    .setThemeMode(ThemeMode.light),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: _SegmentFilterItem(
                label: '深色',
                selected: themeMode == ThemeMode.dark,
                onTap: () => ref
                    .read(themeModeProvider.notifier)
                    .setThemeMode(ThemeMode.dark),
              ),
            ),
          ],
        ),
      ),
    );

    final backgroundCard = _EditorialSectionCard(
      title: '背景图',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '自定义应用背景图片，支持调节模糊度与不透明度，图片将保存在本地应用目录的 background 文件夹中。',
            style: TextStyle(color: palette.inkSecondary, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _pickBackgroundImage,
                icon: const Icon(Icons.image_outlined, size: 17),
                label: Text(hasBgImage ? '更换背景图' : '选择背景图'),
              ),
              if (hasBgImage)
                OutlinedButton(
                  onPressed: _clearBackgroundImage,
                  child: const Text('清除背景图'),
                ),
            ],
          ),
          if (hasBgImage) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 124,
                decoration: BoxDecoration(
                  border: Border.all(color: palette.border),
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.file(
                  bgFile,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  gaplessPlayback: true,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '模糊度',
                  style: TextStyle(
                    color: palette.inkPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${bgSettings.blur} px',
                  style: TextStyle(
                    color: palette.inkSecondary,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Slider(
              value: bgSettings.blur.toDouble(),
              min: BackgroundSettings.minBlur.toDouble(),
              max: BackgroundSettings.maxBlur.toDouble(),
              divisions:
                  BackgroundSettings.maxBlur - BackgroundSettings.minBlur,
              onChanged: (v) => bgNotifier.previewBlur(v.round()),
              onChangeEnd: (v) => bgNotifier.commitBlur(v.round()),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '不透明度',
                  style: TextStyle(
                    color: palette.inkPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${bgSettings.opacity}%',
                  style: TextStyle(
                    color: palette.inkSecondary,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Slider(
              value: bgSettings.opacity.toDouble(),
              min: BackgroundSettings.minOpacity.toDouble(),
              max: BackgroundSettings.maxOpacity.toDouble(),
              divisions:
                  BackgroundSettings.maxOpacity - BackgroundSettings.minOpacity,
              onChanged: (v) => bgNotifier.previewOpacity(v.round()),
              onChangeEnd: (v) => bgNotifier.commitOpacity(v.round()),
            ),
          ],
        ],
      ),
    );

    final cacheCard = _EditorialSectionCard(
      title: '离线缓存与本地归档',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '已下载 ${uiState.cacheSummary.downloadedTrackCount} 首 · 本地归档 ${uiState.cacheSummary.archivedTrackCount} 首',
            style: TextStyle(
              color: palette.inkPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '占用空间：${formatBytes(uiState.cacheSummary.totalBytes)}（音频 ${formatBytes(uiState.cacheSummary.audioBytes)} · 封面 ${formatBytes(uiState.cacheSummary.coverBytes)}）',
            style: TextStyle(color: palette.inkSecondary, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () {
                  _controller.onLibraryFilterChange(LibraryFilter.archived);
                  _selectTab(_MainTab.library.index);
                },
                child: const Text('查看本地归档'),
              ),
              OutlinedButton(
                onPressed: uiState.cacheSummary.downloadedTrackCount > 0
                    ? _confirmClearAudioCache
                    : null,
                child: const Text('清理音频缓存'),
              ),
            ],
          ),
        ],
      ),
    );

    final footerHint = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Text(
        '前台自动每 15 秒静默轮询同步曲库与歌单；离开内网后自动进入离线模式，仅可播放已下载曲目并禁用编辑操作。',
        style: TextStyle(color: palette.inkSecondary, fontSize: 12),
      ),
    );

    if (layoutSize == WindowLayoutSize.expanded) {
      return SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          serverCard,
                          if (iosPermCard != null) ...[
                            const SizedBox(height: 14),
                            iosPermCard,
                          ],
                          if (androidPermCard != null) ...[
                            const SizedBox(height: 14),
                            androidPermCard,
                          ],
                          const SizedBox(height: 14),
                          cacheCard,
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          themeCard,
                          const SizedBox(height: 14),
                          backgroundCard,
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                footerHint,
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.symmetric(
        horizontal: layoutSize == WindowLayoutSize.medium ? 24 : 20,
        vertical: 8,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: layoutSize == WindowLayoutSize.medium
                ? 680
                : double.infinity,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              serverCard,
              if (iosPermCard != null) ...[
                const SizedBox(height: 14),
                iosPermCard,
              ],
              if (androidPermCard != null) ...[
                const SizedBox(height: 14),
                androidPermCard,
              ],
              const SizedBox(height: 14),
              themeCard,
              const SizedBox(height: 14),
              backgroundCard,
              const SizedBox(height: 14),
              cacheCard,
              const SizedBox(height: 14),
              footerHint,
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabletNavigationPanel extends StatelessWidget {
  const _TabletNavigationPanel({
    required this.expanded,
    required this.selectedIndex,
    required this.connectionState,
    required this.isOnline,
    required this.playlists,
    required this.selectedPlaylistId,
    required this.onSelectTab,
    required this.onSelectPlaylist,
    required this.onCreatePlaylist,
    required this.onOpenPlaylistMenu,
  });

  final bool expanded;
  final int selectedIndex;
  final ServerConnectionState connectionState;
  final bool isOnline;
  final List<LocalPlaylist> playlists;
  final int? selectedPlaylistId;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onSelectPlaylist;
  final VoidCallback onCreatePlaylist;
  final ValueChanged<LocalPlaylist> onOpenPlaylistMenu;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final statusColor = switch (connectionState) {
      ServerOnline() => palette.onlineGreen,
      ServerOffline() => palette.offlineAmber,
      _ => palette.inkSecondary.withValues(alpha: 0.45),
    };
    final statusLabel = switch (connectionState) {
      ServerOnline() => '已连接',
      ServerOffline() => '离线模式',
      ServerChecking() => '同步中...',
      ServerIdle() => '等待连接',
    };

    return Container(
      width: expanded ? 232 : 88,
      color: palette.card,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment:
              expanded ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                expanded ? 18 : 12,
                16,
                expanded ? 16 : 12,
                18,
              ),
              child: expanded
                  ? Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFF2DD4BF),
                                Color(0xFF38BDF8),
                                Color(0xFF818CF8),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.graphic_eq_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Neapu Music',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.inkPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    statusLabel,
                                    style: TextStyle(
                                      color: palette.inkSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF2DD4BF),
                            Color(0xFF38BDF8),
                            Color(0xFF818CF8),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 10),
              child: Column(
                children: [
                  for (var i = 0; i < _MainTab.values.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Material(
                        color: i == selectedIndex
                            ? palette.accentSoft
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => onSelectTab(i),
                          child: expanded
                              ? Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _MainTab.values[i].icon,
                                        size: 21,
                                        color: i == selectedIndex
                                            ? palette.accent
                                            : palette.inkSecondary,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          _MainTab.values[i].label,
                                          style: TextStyle(
                                            color: i == selectedIndex
                                                ? palette.accent
                                                : palette.inkPrimary,
                                            fontSize: 14,
                                            fontWeight: i == selectedIndex
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : SizedBox(
                                  width: 68,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _MainTab.values[i].icon,
                                          size: 22,
                                          color: i == selectedIndex
                                              ? palette.accent
                                              : palette.inkSecondary,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          _MainTab.values[i].label,
                                          style: TextStyle(
                                            color: i == selectedIndex
                                                ? palette.accent
                                                : palette.inkSecondary,
                                            fontSize: 11,
                                            fontWeight: i == selectedIndex
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (expanded) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 10, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Divider(height: 1, color: palette.border),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '我的歌单 (${playlists.length})',
                            style: TextStyle(
                              color: palette.inkSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (isOnline)
                          Tooltip(
                            message: '新建歌单',
                            child: InkResponse(
                              onTap: onCreatePlaylist,
                              radius: 16,
                              child: SizedBox(
                                width: 26,
                                height: 26,
                                child: Center(
                                  child: Icon(
                                    Icons.add_rounded,
                                    size: 17,
                                    color: palette.inkSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: playlists.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          '暂无歌单',
                          style: TextStyle(
                            color: palette.inkSecondary.withValues(alpha: 0.7),
                            fontSize: 12,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                        itemCount: playlists.length,
                        itemBuilder: (context, index) {
                          final playlist = playlists[index];
                          final isActive = playlist.id == selectedPlaylistId;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Material(
                              color: isActive
                                  ? palette.accentSoft
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => onSelectPlaylist(playlist.id),
                                onLongPress: () => onOpenPlaylistMenu(playlist),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    10,
                                    7,
                                    4,
                                    7,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.queue_music_rounded,
                                        size: 16,
                                        color: isActive
                                            ? palette.accent
                                            : palette.inkSecondary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              playlist.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: isActive
                                                    ? palette.accent
                                                    : palette.inkPrimary,
                                                fontSize: 13,
                                                fontWeight: isActive
                                                    ? FontWeight.w600
                                                    : FontWeight.normal,
                                              ),
                                            ),
                                            Text(
                                              '${playlist.trackCount} 首',
                                              style: TextStyle(
                                                color: palette.inkSecondary,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Tooltip(
                                        message: '歌单操作',
                                        child: InkResponse(
                                          onTap: () =>
                                              onOpenPlaylistMenu(playlist),
                                          radius: 14,
                                          child: SizedBox(
                                            width: 26,
                                            height: 26,
                                            child: Center(
                                              child: Icon(
                                                Icons.more_horiz_rounded,
                                                size: 15,
                                                color: palette.inkSecondary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ] else
              const Spacer(),
          ],
        ),
      ),
    );
  }
}

class _HeaderCircleAction extends StatelessWidget {
  const _HeaderCircleAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: palette.card,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: palette.inkPrimary, size: 19),
        ),
      ),
    );
  }
}

class _EditorialBottomNavBar extends StatelessWidget {
  const _EditorialBottomNavBar({
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      color: palette.card,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Divider(height: 0.5, thickness: 0.5, color: palette.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var i = 0; i < _MainTab.values.length; i++)
                    InkWell(
                      onTap: () => onSelect(i),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 4,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _MainTab.values[i].icon,
                              size: 22,
                              color: i == selectedIndex
                                  ? palette.accent
                                  : palette.inkSecondary,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _MainTab.values[i].label,
                              style: TextStyle(
                                color: i == selectedIndex
                                    ? palette.accent
                                    : palette.inkSecondary,
                                fontSize: 11,
                                fontWeight: i == selectedIndex
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfflineHintStrip extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      child: Container(
        decoration: BoxDecoration(
          color: palette.offlineBannerBg,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 15,
              color: palette.offlineBannerInk,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '离线模式 · 仅可播放已下载曲目，编辑已禁用（将自动重连）',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.offlineBannerInk,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentFilterItem extends StatelessWidget {
  const _SegmentFilterItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: selected ? palette.card : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? palette.inkPrimary : palette.inkSecondary,
            fontSize: 12,
            fontWeight: selected ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _EditorialSectionCard extends StatelessWidget {
  const _EditorialSectionCard({
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: palette.inkPrimary,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _ConnectionStatusRow extends StatelessWidget {
  const _ConnectionStatusRow({required this.status});

  final ServerConnectionState status;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final (IconData icon, Color tint, String title, String detail) =
        switch (status) {
      ServerIdle() => (
          Icons.settings_rounded,
          palette.inkSecondary,
          '等待连接',
          '保存地址后将自动同步',
        ),
      ServerChecking() => (
          Icons.refresh_rounded,
          palette.accent,
          '正在同步...',
          '正在验证服务端连通性',
        ),
      ServerOnline(:final health) => (
          Icons.check_circle_rounded,
          palette.onlineGreen,
          '在线 (${health.status})',
          '运行时间 ${health.uptime.toStringAsFixed(1)}s · 自动轮询中',
        ),
      ServerOffline(:final reason) => (
          Icons.error_outline_rounded,
          palette.offlineAmber,
          '离线模式',
          reason,
        ),
    };

    return Container(
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: tint, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: palette.inkPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(color: palette.inkSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  const _EmptyStateCard({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.inkPrimary,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.inkSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
