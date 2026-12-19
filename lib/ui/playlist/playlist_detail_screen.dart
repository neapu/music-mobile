import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/models/music_models.dart';
import '../components/format_utils.dart';
import '../components/music_dialogs.dart';
import '../components/track_cover.dart';
import '../player/mini_player_bar.dart';
import '../player/play_queue_sheet.dart';
import '../theme/app_theme.dart';
import '../theme/responsive_layout.dart';
import 'playlist_detail_notifier.dart';

class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    required this.onOpenNowPlaying,
    this.embedded = false,
    this.onPlaylistDeleted,
  });

  final int playlistId;
  final VoidCallback onOpenNowPlaying;
  final bool embedded;
  final VoidCallback? onPlaylistDeleted;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  late PlaylistDetailController _controller;
  StreamSubscription<String>? _msgSub;
  StreamSubscription<void>? _deletedSub;

  bool _isReorderMode = false;
  List<LocalTrack> _reorderList = [];

  @override
  void initState() {
    super.initState();
    _initController();
  }

  void _initController() {
    _controller = PlaylistDetailController(
      playlistId: widget.playlistId,
      repository: ref.read(musicRepositoryProvider),
      playerController: ref.read(playerControllerProvider),
    );
    _msgSub = _controller.messages.listen((msg) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    });
    _deletedSub = _controller.deletedEvent.listen((_) {
      if (!mounted) return;
      if (widget.embedded) {
        widget.onPlaylistDeleted?.call();
      } else {
        Navigator.of(context).pop();
      }
    });
  }

  void _disposeController() {
    unawaited(_msgSub?.cancel());
    unawaited(_deletedSub?.cancel());
    _controller.dispose();
  }

  @override
  void didUpdateWidget(covariant PlaylistDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId != widget.playlistId) {
      _disposeController();
      _isReorderMode = false;
      _reorderList = [];
      _initController();
    }
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  void _enterReorderMode(List<LocalTrack> tracks) {
    setState(() {
      _reorderList = List<LocalTrack>.from(tracks);
      _isReorderMode = true;
    });
  }

  void _onReorderItem(int oldIndex, int newIndex) {
    setState(() {
      final moved = _reorderList.removeAt(oldIndex);
      _reorderList.insert(newIndex, moved);
    });
  }

  void _moveItem(int from, int to) {
    if (to < 0 || to >= _reorderList.length) return;
    setState(() {
      final moved = _reorderList.removeAt(from);
      _reorderList.insert(to, moved);
    });
  }

  Future<void> _renamePlaylist(LocalPlaylist playlist) async {
    final name = await showCreateOrRenamePlaylistDialog(
      context: context,
      title: '重命名歌单',
      initialName: playlist.name,
      confirmLabel: '保存',
    );
    if (name != null && mounted) {
      await _controller.renamePlaylist(name);
    }
  }

  Future<void> _deletePlaylist(LocalPlaylist playlist) async {
    final confirmed = await showConfirmActionDialog(
      context: context,
      title: '删除歌单',
      message: '确定要删除歌单「${playlist.name}」吗？曲目本身不会从音乐库中删除。',
      confirmLabel: '删除',
      isDestructive: true,
    );
    if (confirmed && mounted) {
      await _controller.deletePlaylist();
    }
  }

  Future<void> _showTrackSheet(LocalTrack track, bool isOnline) async {
    final repo = ref.read(musicRepositoryProvider);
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
                    leading: const Icon(Icons.remove_circle_outline_rounded),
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
                  leading: const Icon(Icons.remove_circle_outline_rounded),
                  title: Text(isOnline ? '从本歌单移除' : '从本歌单移除（离线不可用）'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _controller.removeTrackFromPlaylist(track.hash);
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
                  title: Text(isOnline ? '从服务端音乐库永久删除' : '删除曲目（离线不可用）'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    final confirmed = await showConfirmActionDialog(
                      context: context,
                      title: '从服务端删除曲目',
                      message:
                          '确定要从服务端音乐库永久删除「${track.title}」吗？音频文件也将被删除。',
                      confirmLabel: '删除',
                      isDestructive: true,
                    );
                    if (confirmed && mounted) {
                      await _controller.deleteTrackFromServer(track.hash);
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

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(musicRepositoryProvider);
    final playerController = ref.watch(playerControllerProvider);
    final palette = context.palette;

    return ListenableBuilder(
      listenable: Listenable.merge([_controller, playerController]),
      builder: (context, _) {
        final uiState = _controller.state;
        final playerState = playerController.state;
        if (!uiState.isOnline && _isReorderMode) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _isReorderMode) {
              setState(() => _isReorderMode = false);
            }
          });
        }

        final displayedTracks = _isReorderMode ? _reorderList : uiState.tracks;
        final currentPlayingHash = playerState.currentTrack?.hash;
        final playlist = uiState.playlist;

        final content = Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 12,
              ),
              child: Row(
                children: [
                  if (!widget.embedded || _isReorderMode)
                    _CircleIconBtn(
                      onTap: () {
                        if (_isReorderMode) {
                          setState(() => _isReorderMode = false);
                        } else {
                          Navigator.of(context).pop();
                        }
                      },
                      tooltip: _isReorderMode ? '取消调整顺序' : '返回',
                      child: Icon(
                        _isReorderMode && widget.embedded
                            ? Icons.close_rounded
                            : Icons.arrow_back_rounded,
                        color: palette.inkPrimary,
                        size: 20,
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: (!widget.embedded || _isReorderMode) ? 12 : 0,
                        right: 12,
                      ),
                      child: Text(
                        _isReorderMode
                            ? '拖拽调整顺序'
                            : (playlist?.name ?? '歌单'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.inkPrimary,
                          fontSize: widget.embedded ? 20 : 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                      if (_isReorderMode)
                        InkWell(
                          onTap: (uiState.isOnline && !uiState.isMutating)
                              ? () {
                                  _controller.saveTrackOrder(
                                    _reorderList.map((t) => t.hash).toList(),
                                  );
                                  setState(() => _isReorderMode = false);
                                }
                              : null,
                          customBorder: const CircleBorder(),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: palette.accent,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        )
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (uiState.isOnline && uiState.tracks.length > 1) ...[
                              _CircleIconBtn(
                                onTap: () => _enterReorderMode(uiState.tracks),
                                tooltip: '调整顺序',
                                child: Icon(
                                  Icons.swap_vert_rounded,
                                  color: palette.inkPrimary,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            if (playlist != null)
                              PopupMenuButton<String>(
                                onSelected: (value) {
                                  if (value == 'rename') {
                                    _renamePlaylist(playlist);
                                  } else if (value == 'delete') {
                                    _deletePlaylist(playlist);
                                  }
                                },
                                itemBuilder: (context) => [
                                  PopupMenuItem(
                                    value: 'rename',
                                    enabled: uiState.isOnline,
                                    child: ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(Icons.edit_outlined),
                                      title: Text(
                                        uiState.isOnline
                                            ? '重命名歌单'
                                            : '重命名歌单（离线不可用）',
                                      ),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    enabled: uiState.isOnline,
                                    child: ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(
                                        Icons.delete_outline_rounded,
                                      ),
                                      title: Text(
                                        uiState.isOnline
                                            ? '删除歌单'
                                            : '删除歌单（离线不可用）',
                                      ),
                                    ),
                                  ),
                                ],
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: palette.card,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: palette.border),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.more_horiz_rounded,
                                    color: palette.inkPrimary,
                                    size: 20,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (!uiState.isOnline)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                    child: Container(
                      decoration: BoxDecoration(
                        color: palette.offlineBannerBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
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
                              '离线模式 · 仅可播放已下载曲目，编辑已禁用',
                              style: TextStyle(
                                color: palette.offlineBannerInk,
                                fontSize: 12,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_isReorderMode)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    child: Container(
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.border),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.drag_indicator_rounded,
                            size: 16,
                            color: palette.accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '按住右侧拖拽把手上下拖动，或点击箭头微调顺序，完成后点右上角对勾保存',
                              style: TextStyle(
                                color: palette.inkSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (playlist != null && !_isReorderMode)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: palette.border),
                      ),
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          TrackCover(
                            source: repo.resolveCoverSource(playlist.coverHash),
                            size: 76,
                            cornerRadius: 14,
                            placeholderIcon: Icons.queue_music_rounded,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  playlist.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.inkPrimary,
                                    fontSize: 19,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '共 ${uiState.tracks.length} 首 · 已下载 ${playlist.downloadedCount} 首',
                                  style: TextStyle(
                                    color: palette.inkSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: uiState.tracks.isEmpty
                                          ? null
                                          : () {
                                              var startIdx = 0;
                                              if (!uiState.isOnline) {
                                                final firstDl = uiState.tracks
                                                    .indexWhere(
                                                  (t) => t.isDownloaded,
                                                );
                                                startIdx =
                                                    firstDl < 0 ? 0 : firstDl;
                                              }
                                              playerController.playFromList(
                                                uiState.tracks,
                                                startIdx,
                                              );
                                            },
                                      icon: const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        '播放全部',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                      style: FilledButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 6,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                    ),
                                    if (uiState.isOnline &&
                                        uiState.tracks
                                            .any((t) => !t.isDownloaded))
                                      OutlinedButton.icon(
                                        onPressed:
                                            _controller.downloadAllUndownloaded,
                                        icon: const Icon(
                                          Icons.download_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          '下载全部',
                                          style: TextStyle(fontSize: 13),
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: displayedTracks.isEmpty
                      ? Center(
                          child: Text(
                            '该歌单暂无曲目',
                            style: TextStyle(
                              color: palette.inkSecondary,
                              fontSize: 14,
                            ),
                          ),
                        )
                      : _isReorderMode
                          ? ReorderableListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 6,
                              ),
                              buildDefaultDragHandles: false,
                              itemCount: displayedTracks.length,
                              onReorderItem: _onReorderItem,
                              itemBuilder: (context, index) {
                                final track = displayedTracks[index];
                                return _buildReorderTrackTile(
                                  track: track,
                                  index: index,
                                  total: displayedTracks.length,
                                  resolveCover: repo.resolveCoverSource,
                                );
                              },
                            )
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 6,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: ListView.builder(
                                  padding: EdgeInsets.zero,
                                  itemCount: displayedTracks.length,
                                  itemBuilder: (context, index) {
                                final track = displayedTracks[index];
                                final isFirst = index == 0;
                                final isLast =
                                    index == displayedTracks.length - 1;
                                final playable =
                                    track.canPlay(isOnline: uiState.isOnline);
                                final isPlaying =
                                    track.hash == currentPlayingHash;
                                final progress =
                                    uiState.downloadProgress[track.hash];
                                return _buildTrackRow(
                                  track: track,
                                  isFirst: isFirst,
                                  isLast: isLast,
                                  playable: playable,
                                  isPlaying: isPlaying,
                                  isOnline: uiState.isOnline,
                                  progress: progress,
                                  coverSource:
                                      repo.resolveCoverSource(track.coverHash),
                                  onTap: () => playerController.playFromList(
                                    uiState.tracks,
                                    index,
                                  ),
                                  onMore: () =>
                                      _showTrackSheet(track, uiState.isOnline),
                                );
                              },
                                ),
                              ),
                            ),
                ),
                if (!widget.embedded)
                  SafeArea(
                    top: false,
                    bottom: !context.isTablet,
                    child: MiniPlayerBar(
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
                  ),
              ],
            );

        if (widget.embedded) {
          return ColoredBox(
            color: palette.scaffoldBackground,
            child: content,
          );
        }

        return Scaffold(
          backgroundColor: palette.scaffoldBackground,
          body: SafeArea(
            bottom: false,
            child: content,
          ),
        );
      },
    );
  }

  Widget _buildReorderTrackTile({
    required LocalTrack track,
    required int index,
    required int total,
    required CoverSource? Function(String? coverHash) resolveCover,
  }) {
    final palette = context.palette;
    return Container(
      key: ValueKey(track.hash),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(
        children: [
          TrackCover(
            source: resolveCover(track.coverHash),
            size: 42,
            cornerRadius: 10,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.inkPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  formatTrackSubtitle(track),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.inkSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: index > 0 ? () => _moveItem(index, index - 1) : null,
            icon: const Icon(Icons.arrow_upward_rounded, size: 18),
            tooltip: '上移',
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
          ),
          IconButton(
            onPressed:
                index < total - 1 ? () => _moveItem(index, index + 1) : null,
            icon: const Icon(Icons.arrow_downward_rounded, size: 18),
            tooltip: '下移',
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
          ),
          ReorderableDragStartListener(
            index: index,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                Icons.drag_handle_rounded,
                color: palette.inkSecondary,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackRow({
    required LocalTrack track,
    required bool isFirst,
    required bool isLast,
    required bool playable,
    required bool isPlaying,
    required bool isOnline,
    required double? progress,
    required CoverSource? coverSource,
    required VoidCallback onTap,
    required VoidCallback onMore,
  }) {
    final palette = context.palette;
    final radius = BorderRadius.only(
      topLeft: Radius.circular(isFirst ? 20 : 0),
      topRight: Radius.circular(isFirst ? 20 : 0),
      bottomLeft: Radius.circular(isLast ? 20 : 0),
      bottomRight: Radius.circular(isLast ? 20 : 0),
    );
    final fmt = formatAudioFormat(track.mimeType);
    final baseSub = formatTrackSubtitle(track);
    final sub = (!isOnline && !track.isDownloaded)
        ? '未下载 · $baseSub'
        : (fmt.isNotEmpty ? '$fmt · $baseSub' : baseSub);

    return ClipRRect(
      borderRadius: radius,
      child: Material(
        color: isPlaying ? palette.accentSoft : palette.card,
        child: Opacity(
          opacity: playable ? 1.0 : 0.48,
          child: Column(
            children: [
              InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                  child: Row(
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          TrackCover(
                            source: coverSource,
                            size: 46,
                            cornerRadius: 11,
                          ),
                          if (isPlaying)
                            Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.92),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                              sub,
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
                      if (track.isDownloaded)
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
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              value: progress ?? 0,
                              strokeWidth: 2,
                              color: palette.accent,
                            ),
                          ),
                        ),
                      Text(
                        formatDurationSeconds(track.duration),
                        style: TextStyle(
                          color: palette.inkSecondary,
                          fontSize: 11,
                        ),
                      ),
                      IconButton(
                        onPressed: onMore,
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          color: palette.inkSecondary,
                          size: 18,
                        ),
                        tooltip: '曲目操作',
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              ),
              if (!isLast)
                Padding(
                  padding: const EdgeInsets.only(left: 72, right: 14),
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
  }
}

class _CircleIconBtn extends StatelessWidget {
  const _CircleIconBtn({
    required this.onTap,
    required this.tooltip,
    required this.child,
  });

  final VoidCallback onTap;
  final String tooltip;
  final Widget child;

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
          child: child,
        ),
      ),
    );
  }
}
