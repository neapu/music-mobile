import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/models/music_models.dart';
import '../../player/audio_handler.dart';
import '../../player/lrc_parser.dart';
import '../../player/player_controller.dart';
import '../components/format_utils.dart';
import '../components/music_dialogs.dart';
import '../components/track_cover.dart';
import '../theme/app_theme.dart';
import '../theme/responsive_layout.dart';
import 'lyrics_search_screen.dart';
import 'play_queue_sheet.dart';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  int _tabletRightTab = 0; // 0 = lyrics, 1 = queue
  bool _isDraggingSlider = false;
  double _sliderValue = 0.0;
  bool _isOnline = false;
  StreamSubscription<ServerConnectionState>? _connSub;

  @override
  void initState() {
    super.initState();
    final repo = ref.read(musicRepositoryProvider);
    _isOnline = repo.currentConnectionState.isOnline;
    _connSub = repo.connectionStateStream.listen((state) {
      if (mounted) {
        setState(() => _isOnline = state.isOnline);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_connSub?.cancel());
    _pageController.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openLyricsSearch(LocalTrack track) async {
    final repo = ref.read(musicRepositoryProvider);
    final playerController = ref.read(playerControllerProvider);

    final chosen = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => LyricsSearchScreen(
          track: track,
          coverSource: repo.resolveCoverSource(track.coverHash),
          onSearch: repo.searchOnlineLyrics,
        ),
      ),
    );
    if (chosen == null || !mounted) return;

    try {
      await repo.saveLyrics(track.hash, chosen);
      playerController.updateCurrentTrackLyricsLocal(track.hash, chosen);
      _showSnack('歌词已保存');
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<void> _openLyricsEditor(LocalTrack track, String initialLyrics) async {
    final repo = ref.read(musicRepositoryProvider);
    final playerController = ref.read(playerControllerProvider);

    final edited = await showLyricsEditorDialog(
      context: context,
      initialLyrics: initialLyrics,
    );
    if (edited == null || !mounted) return;

    try {
      await repo.saveLyrics(track.hash, edited);
      playerController.updateCurrentTrackLyricsLocal(track.hash, edited);
      _showSnack('歌词已保存');
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<void> _confirmDeleteLyrics(LocalTrack track) async {
    final repo = ref.read(musicRepositoryProvider);
    final playerController = ref.read(playerControllerProvider);

    final confirmed = await showConfirmActionDialog(
      context: context,
      title: '删除歌词',
      message: '确定要删除「${track.title}」的歌词吗？',
      confirmLabel: '删除',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    try {
      await repo.deleteLyrics(track.hash);
      playerController.updateCurrentTrackLyricsLocal(track.hash, '');
      _showSnack('已删除歌词');
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(musicRepositoryProvider);
    final playerController = ref.watch(playerControllerProvider);
    final palette = context.palette;

    return ListenableBuilder(
      listenable: playerController,
      builder: (context, _) {
        final playerState = playerController.state;
        final track = playerState.currentTrack;
        final effectiveDuration =
            playerState.durationMs > 0 ? playerState.durationMs : 1;
        final displayedPos = _isDraggingSlider
            ? (_sliderValue * effectiveDuration).round()
            : playerState.positionMs.clamp(0, effectiveDuration);

        final isTabletSplit = MediaQuery.sizeOf(context).width >=
            ResponsiveLayout.nowPlayingSplitBreakpoint;

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  palette.nowPlayingGradientTop,
                  palette.nowPlayingGradientMid,
                  palette.nowPlayingGradientBottom,
                ],
              ),
            ),
            child: SafeArea(
              child: track == null
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _CircularTopButton(
                            onTap: () => Navigator.of(context).pop(),
                            tooltip: '返回',
                            child: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: palette.inkPrimary,
                              size: 22,
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: Text(
                                '暂无正在播放的曲目',
                                style: TextStyle(color: palette.inkSecondary),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : isTabletSplit
                      ? _buildTabletSplitBody(
                          context: context,
                          track: track,
                          playerState: playerState,
                          playerController: playerController,
                          coverSource: repo.resolveCoverSource(track.coverHash),
                          displayedPos: displayedPos,
                          effectiveDuration: effectiveDuration,
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            children: [
                              Padding(
                                padding:
                                    const EdgeInsets.only(top: 10, bottom: 8),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    _CircularTopButton(
                                      onTap: () => Navigator.of(context).pop(),
                                      tooltip: '返回',
                                      child: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        color: palette.inkPrimary,
                                        size: 22,
                                      ),
                                    ),
                                    Container(
                                      decoration: BoxDecoration(
                                        color: palette.segmentTrack,
                                        borderRadius: BorderRadius.circular(50),
                                      ),
                                      padding: const EdgeInsets.all(3),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _PagerPillTab(
                                            label: '歌曲',
                                            selected: _currentPage == 0,
                                            onTap: () => _pageController
                                                .animateToPage(
                                              0,
                                              duration: const Duration(
                                                milliseconds: 260,
                                              ),
                                              curve: Curves.easeOutCubic,
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          _PagerPillTab(
                                            label: '歌词',
                                            selected: _currentPage == 1,
                                            onTap: () => _pageController
                                                .animateToPage(
                                              1,
                                              duration: const Duration(
                                                milliseconds: 260,
                                              ),
                                              curve: Curves.easeOutCubic,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    _buildTopRightAction(
                                      track: track,
                                      playerState: playerState,
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: PageView(
                                  controller: _pageController,
                                  onPageChanged: (index) =>
                                      setState(() => _currentPage = index),
                                  children: [
                                    _TrackDetailPage(
                                      track: track,
                                      coverSource: repo.resolveCoverSource(
                                        track.coverHash,
                                      ),
                                      isPlayingLocalFile:
                                          playerState.isPlayingLocalFile,
                                    ),
                                    _FullScreenLyricsPage(
                                      track: track,
                                      parsedLyrics: playerState.parsedLyrics,
                                      currentPositionMs: displayedPos,
                                      isLoading: playerState.isLoadingLyrics,
                                      errorMessage: playerState.lyricsError,
                                      canEditLyrics:
                                          _isOnline && !track.isArchived,
                                      onSeekToLine: (ms) =>
                                          playerController.seekTo(ms),
                                      onSearchLyrics: () =>
                                          _openLyricsSearch(track),
                                      onEditLyrics: () => _openLyricsEditor(
                                        track,
                                        playerState.rawLyrics,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.only(top: 8, bottom: 18),
                                child: _buildTransportControls(
                                  context: context,
                                  playerState: playerState,
                                  playerController: playerController,
                                  displayedPos: displayedPos,
                                  effectiveDuration: effectiveDuration,
                                  showQueueButton: true,
                                ),
                              ),
                            ],
                          ),
                        ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabletSplitBody({
    required BuildContext context,
    required LocalTrack track,
    required PlayerUiState playerState,
    required PlayerController playerController,
    required CoverSource? coverSource,
    required int displayedPos,
    required int effectiveDuration,
  }) {
    final palette = context.palette;
    final repo = ref.read(musicRepositoryProvider);
    final canEditLyrics = _isOnline && !track.isArchived;
    final sourceLabel = track.isArchived
        ? '本地归档'
        : playerState.isPlayingLocalFile
            ? '本地缓存'
            : '在线流式';
    final quality = formatTrackQuality(track);
    final badgeText =
        quality.isNotEmpty ? '$sourceLabel · $quality' : sourceLabel;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 20),
      child: Column(
        children: [
          Row(
            children: [
              _CircularTopButton(
                onTap: () => Navigator.of(context).pop(),
                tooltip: '返回',
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: palette.inkPrimary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Container(
                decoration: BoxDecoration(
                  color: palette.card.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(50),
                  border: Border.all(color: palette.border),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      playerState.isPlayingLocalFile
                          ? Icons.download_done_rounded
                          : Icons.cloud_done_outlined,
                      size: 14,
                      color: playerState.isPlayingLocalFile
                          ? palette.accent
                          : palette.inkSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      badgeText,
                      style: TextStyle(
                        color: palette.inkPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                decoration: BoxDecoration(
                  color: palette.segmentTrack,
                  borderRadius: BorderRadius.circular(50),
                ),
                padding: const EdgeInsets.all(3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PagerPillTab(
                      label: '歌词',
                      selected: _tabletRightTab == 0,
                      onTap: () => setState(() => _tabletRightTab = 0),
                    ),
                    const SizedBox(width: 2),
                    _PagerPillTab(
                      label: '播放队列 (${playerState.queue.length})',
                      selected: _tabletRightTab == 1,
                      onTap: () => setState(() => _tabletRightTab = 1),
                    ),
                  ],
                ),
              ),
              if (!track.isDownloaded && _isOnline) ...[
                const SizedBox(width: 10),
                _CircularTopButton(
                  onTap: () {
                    repo.enqueueDownload(track.hash);
                    _showSnack('已加入下载队列');
                  },
                  tooltip: '下载曲目',
                  child: Icon(
                    Icons.download_rounded,
                    color: palette.inkPrimary,
                    size: 19,
                  ),
                ),
              ],
              if (canEditLyrics) ...[
                const SizedBox(width: 10),
                _buildLyricsOverflowMenu(
                  track: track,
                  playerState: playerState,
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 10,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final coverByWidth = constraints.maxWidth * 0.74;
                      final coverByHeight = constraints.maxHeight * 0.44;
                      final coverSize = (coverByWidth < coverByHeight
                              ? coverByWidth
                              : coverByHeight)
                          .clamp(148.0, 340.0);
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(28),
                                    boxShadow: [
                                      BoxShadow(
                                        color: palette.accent
                                            .withValues(alpha: 0.28),
                                        blurRadius: 30,
                                        offset: const Offset(0, 14),
                                      ),
                                    ],
                                  ),
                                  child: TrackCover(
                                    source: coverSource,
                                    size: coverSize,
                                    cornerRadius: 28,
                                  ),
                                ),
                                const SizedBox(height: 24),
                                SizedBox(
                                  width: double.infinity,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.inkPrimary,
                                          fontSize: 24,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        formatTrackSubtitle(track),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.inkSecondary,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 16),
                                _buildTransportControls(
                                  context: context,
                                  playerState: playerState,
                                  playerController: playerController,
                                  displayedPos: displayedPos,
                                  effectiveDuration: effectiveDuration,
                                  showQueueButton: false,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(
                  flex: 12,
                  child: Material(
                    color: palette.card.withValues(alpha: 0.72),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                      side: BorderSide(color: palette.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _tabletRightTab == 0
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 8,
                            ),
                            child: _FullScreenLyricsPage(
                              track: track,
                              parsedLyrics: playerState.parsedLyrics,
                              currentPositionMs: displayedPos,
                              isLoading: playerState.isLoadingLyrics,
                              errorMessage: playerState.lyricsError,
                              canEditLyrics: canEditLyrics,
                              showTrackHeader: false,
                              enlargedTypography: true,
                              onSeekToLine: (ms) =>
                                  playerController.seekTo(ms),
                              onSearchLyrics: () => _openLyricsSearch(track),
                              onEditLyrics: () => _openLyricsEditor(
                                track,
                                playerState.rawLyrics,
                              ),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: PlayQueuePanel(
                              playerController: playerController,
                              expandList: true,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransportControls({
    required BuildContext context,
    required PlayerUiState playerState,
    required PlayerController playerController,
    required int displayedPos,
    required int effectiveDuration,
    required bool showQueueButton,
  }) {
    final palette = context.palette;
    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: palette.accent,
            inactiveTrackColor: palette.progressTrack,
            thumbColor: palette.accent,
            overlayColor: palette.accent.withValues(alpha: 0.14),
            trackHeight: 3.5,
            thumbShape: const RoundSliderThumbShape(
              enabledThumbRadius: 6,
            ),
          ),
          child: Slider(
            value: _isDraggingSlider
                ? _sliderValue
                : (playerState.positionMs / effectiveDuration).clamp(0.0, 1.0),
            onChanged: (v) {
              setState(() {
                _isDraggingSlider = true;
                _sliderValue = v;
              });
            },
            onChangeEnd: (v) {
              final targetMs = (v * effectiveDuration).round();
              setState(() => _isDraggingSlider = false);
              playerController.seekTo(targetMs);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatDurationMs(displayedPos),
                style: TextStyle(
                  color: palette.inkSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                formatDurationMs(playerState.durationMs),
                style: TextStyle(
                  color: palette.inkSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              onPressed: playerController.cyclePlayMode,
              tooltip: switch (playerState.playMode) {
                PlayMode.listLoop => '列表循环',
                PlayMode.singleLoop => '单曲循环',
                PlayMode.shuffle => '随机播放',
              },
              icon: Icon(
                switch (playerState.playMode) {
                  PlayMode.listLoop => Icons.repeat_rounded,
                  PlayMode.singleLoop => Icons.repeat_one_rounded,
                  PlayMode.shuffle => Icons.shuffle_rounded,
                },
                color: palette.accent,
                size: 22,
              ),
            ),
            IconButton(
              onPressed: playerController.previous,
              tooltip: '上一曲',
              icon: Icon(
                Icons.skip_previous_rounded,
                color: palette.inkPrimary,
                size: 34,
              ),
            ),
            GestureDetector(
              onTap: playerController.togglePlayPause,
              child: Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  color: palette.accent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: palette.accent.withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: playerState.isBuffering
                    ? const SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        playerState.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
              ),
            ),
            IconButton(
              onPressed: playerController.next,
              tooltip: '下一曲',
              icon: Icon(
                Icons.skip_next_rounded,
                color: palette.inkPrimary,
                size: 34,
              ),
            ),
            if (showQueueButton)
              IconButton(
                onPressed: () => showPlayQueueSheet(
                  context: context,
                  playerController: playerController,
                ),
                tooltip: '播放队列',
                icon: Icon(
                  Icons.queue_music_rounded,
                  color: palette.inkPrimary,
                  size: 22,
                ),
              )
            else
              IconButton(
                onPressed: playerController.toggleStopAfterCurrent,
                tooltip: playerState.stopAfterCurrent
                    ? '已开启播完本首停止'
                    : '播完本首停止',
                icon: Icon(
                  Icons.timer_outlined,
                  color: playerState.stopAfterCurrent
                      ? palette.accent
                      : palette.inkSecondary,
                  size: 22,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildLyricsOverflowMenu({
    required LocalTrack track,
    required PlayerUiState playerState,
  }) {
    final palette = context.palette;
    return PopupMenuButton<String>(
      onSelected: (value) {
        if (value == 'search') {
          _openLyricsSearch(track);
        } else if (value == 'edit') {
          _openLyricsEditor(track, playerState.rawLyrics);
        } else if (value == 'delete') {
          _confirmDeleteLyrics(track);
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'search',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.search_rounded),
            title: Text('在线搜索歌词'),
          ),
        ),
        const PopupMenuItem(
          value: 'edit',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.edit_outlined),
            title: Text('编辑歌词'),
          ),
        ),
        if (playerState.rawLyrics.trim().isNotEmpty)
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline_rounded),
              title: Text('删除歌词'),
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
    );
  }

  Widget _buildTopRightAction({
    required LocalTrack track,
    required PlayerUiState playerState,
  }) {
    final palette = context.palette;
    final repo = ref.read(musicRepositoryProvider);
    final canEditLyrics = _isOnline && !track.isArchived;

    if (_currentPage == 1 && canEditLyrics) {
      return _buildLyricsOverflowMenu(track: track, playerState: playerState);
    }

    if (!track.isDownloaded && _isOnline) {
      return _CircularTopButton(
        onTap: () {
          repo.enqueueDownload(track.hash);
          _showSnack('已加入下载队列');
        },
        tooltip: '下载曲目',
        child: Icon(
          Icons.download_rounded,
          color: palette.inkPrimary,
          size: 19,
        ),
      );
    }

    return const SizedBox(width: 38, height: 38);
  }
}

class _CircularTopButton extends StatelessWidget {
  const _CircularTopButton({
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

class _PagerPillTab extends StatelessWidget {
  const _PagerPillTab({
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
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? palette.card : Colors.transparent,
          borderRadius: BorderRadius.circular(50),
        ),
        child: Text(
          label,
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

class _TrackDetailPage extends StatelessWidget {
  const _TrackDetailPage({
    required this.track,
    required this.coverSource,
    required this.isPlayingLocalFile,
  });

  final LocalTrack track;
  final CoverSource? coverSource;
  final bool isPlayingLocalFile;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final sourceLabel = track.isArchived
        ? '本地归档'
        : isPlayingLocalFile
            ? '本地缓存'
            : '在线流式';
    final quality = formatTrackQuality(track);
    final badgeText =
        quality.isNotEmpty ? '$sourceLabel · $quality' : sourceLabel;

    return LayoutBuilder(
      builder: (context, constraints) {
        final coverSize =
            (constraints.maxWidth * 0.85).clamp(180.0, 288.0);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: [
                      BoxShadow(
                        color: palette.accent.withValues(alpha: 0.28),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: TrackCover(
                    source: coverSource,
                    size: coverSize,
                    cornerRadius: 26,
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.inkPrimary,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        formatTrackSubtitle(track),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.inkSecondary,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(50),
                          border: Border.all(color: palette.border),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPlayingLocalFile
                                  ? Icons.download_done_rounded
                                  : Icons.cloud_done_outlined,
                              size: 14,
                              color: isPlayingLocalFile
                                  ? palette.accent
                                  : palette.inkSecondary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              badgeText,
                              style: TextStyle(
                                color: palette.inkPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FullScreenLyricsPage extends StatefulWidget {
  const _FullScreenLyricsPage({
    required this.track,
    required this.parsedLyrics,
    required this.currentPositionMs,
    required this.isLoading,
    required this.errorMessage,
    required this.canEditLyrics,
    required this.onSeekToLine,
    required this.onSearchLyrics,
    required this.onEditLyrics,
    this.showTrackHeader = true,
    this.enlargedTypography = false,
  });

  final LocalTrack track;
  final ParsedLyrics parsedLyrics;
  final int currentPositionMs;
  final bool isLoading;
  final String? errorMessage;
  final bool canEditLyrics;
  final ValueChanged<int> onSeekToLine;
  final VoidCallback onSearchLyrics;
  final VoidCallback onEditLyrics;
  final bool showTrackHeader;
  final bool enlargedTypography;

  @override
  State<_FullScreenLyricsPage> createState() => _FullScreenLyricsPageState();
}

class _FullScreenLyricsPageState extends State<_FullScreenLyricsPage> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _lineKeys = const [];
  int _lastActiveIndex = -1;
  int _lastUserScrollMs = 0;

  @override
  void initState() {
    super.initState();
    _syncKeys();
  }

  @override
  void didUpdateWidget(covariant _FullScreenLyricsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.parsedLyrics.lines.length !=
        widget.parsedLyrics.lines.length) {
      _syncKeys();
      _lastActiveIndex = -1;
    }

    final activeIndex = widget.parsedLyrics.hasTimestamps
        ? LrcParser.findActiveLineIndex(
            widget.parsedLyrics.lines,
            widget.currentPositionMs,
          )
        : -1;

    if (activeIndex != _lastActiveIndex) {
      _lastActiveIndex = activeIndex;
      if (activeIndex >= 0 &&
          DateTime.now().millisecondsSinceEpoch - _lastUserScrollMs > 3000) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scrollToActive(activeIndex);
        });
      }
    }
  }

  void _syncKeys() {
    _lineKeys = List<GlobalKey>.generate(
      widget.parsedLyrics.lines.length,
      (_) => GlobalKey(),
    );
  }

  void _scrollToActive(int index) {
    if (!mounted || index < 0 || index >= _lineKeys.length) return;
    final ctx = _lineKeys[index].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final cs = Theme.of(context).colorScheme;
    final activeIndex = widget.parsedLyrics.hasTimestamps
        ? LrcParser.findActiveLineIndex(
            widget.parsedLyrics.lines,
            widget.currentPositionMs,
          )
        : -1;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          if (widget.showTrackHeader)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                children: [
                  Text(
                    widget.track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.inkPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    widget.track.artist.trim().isEmpty
                        ? '未知艺术家'
                        : widget.track.artist,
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
          Expanded(
            child: Center(
              child: widget.isLoading
                  ? CircularProgressIndicator(color: palette.accent)
                  : widget.errorMessage != null
                      ? Text(
                          widget.errorMessage!,
                          style: TextStyle(color: cs.error),
                          textAlign: TextAlign.center,
                        )
                      : widget.parsedLyrics.lines.isEmpty
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.canEditLyrics ? '暂无歌词' : '暂无本地缓存歌词',
                                  style: TextStyle(
                                    color: palette.inkSecondary,
                                    fontSize: 14,
                                  ),
                                ),
                                if (widget.canEditLyrics) ...[
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: widget.onSearchLyrics,
                                        icon: const Icon(
                                          Icons.search_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('在线搜索'),
                                      ),
                                      const SizedBox(width: 10),
                                      OutlinedButton.icon(
                                        onPressed: widget.onEditLyrics,
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 16,
                                        ),
                                        label: const Text('手动添加'),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            )
                          : NotificationListener<UserScrollNotification>(
                              onNotification: (_) {
                                _lastUserScrollMs =
                                    DateTime.now().millisecondsSinceEpoch;
                                return false;
                              },
                              child: ListView.separated(
                                controller: _scrollController,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 56),
                                itemCount: widget.parsedLyrics.lines.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 18),
                                itemBuilder: (context, index) {
                                  final line = widget.parsedLyrics.lines[index];
                                  final isActive = index == activeIndex;
                                  return KeyedSubtree(
                                    key: _lineKeys[index],
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: line.timeMs != null
                                          ? () {
                                              _lastUserScrollMs = 0;
                                              widget.onSeekToLine(line.timeMs!);
                                            }
                                          : null,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                          horizontal: 8,
                                        ),
                                        child: Column(
                                          children: [
                                            for (var tIdx = 0;
                                                tIdx < line.texts.length;
                                                tIdx++)
                                              Text(
                                                line.texts[tIdx],
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: tIdx == 0
                                                      ? (isActive
                                                          ? (widget.enlargedTypography
                                                              ? 22
                                                              : 19)
                                                          : (widget.enlargedTypography
                                                              ? 17
                                                              : 15))
                                                      : (isActive
                                                          ? (widget.enlargedTypography
                                                              ? 16
                                                              : 14)
                                                          : (widget.enlargedTypography
                                                              ? 13
                                                              : 12)),
                                                  fontWeight:
                                                      (isActive && tIdx == 0)
                                                          ? FontWeight.bold
                                                          : FontWeight.normal,
                                                  height:
                                                      (isActive && tIdx == 0)
                                                          ? 1.4
                                                          : 1.35,
                                                  color: isActive
                                                      ? (tIdx == 0
                                                          ? palette.inkPrimary
                                                          : palette.accent)
                                                      : palette.inkSecondary
                                                          .withValues(
                                                          alpha: tIdx == 0
                                                              ? 0.80
                                                              : 0.55,
                                                        ),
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
      ),
    );
  }
}
