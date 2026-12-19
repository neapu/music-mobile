import 'package:material_ui/material_ui.dart';

import '../../data/models/music_models.dart';
import '../../player/audio_handler.dart';
import '../../player/player_controller.dart';
import '../components/format_utils.dart';
import '../components/track_cover.dart';
import '../theme/app_theme.dart';
import '../theme/responsive_layout.dart';

class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.playerState,
    required this.resolveCover,
    required this.onExpand,
    required this.onTogglePlayPause,
    required this.onNext,
    required this.onOpenQueue,
    this.onPrevious,
    this.onCyclePlayMode,
    this.docked = false,
  });

  final PlayerUiState playerState;
  final CoverSource? Function(String? coverHash) resolveCover;
  final VoidCallback onExpand;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onNext;
  final VoidCallback onOpenQueue;
  final VoidCallback? onPrevious;
  final VoidCallback? onCyclePlayMode;
  final bool docked;

  @override
  Widget build(BuildContext context) {
    final track = playerState.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final useTabletDock = docked || context.isTablet;
    if (useTabletDock) {
      return _buildTabletDock(context, track);
    }
    return _buildCompactCard(context, track);
  }

  Widget _buildTabletDock(BuildContext context, LocalTrack track) {
    final palette = context.palette;
    final progress = playerState.durationMs > 0
        ? (playerState.positionMs / playerState.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final baseSub = formatTrackSubtitle(track);
    final subtitle =
        playerState.isPlayingLocalFile ? '$baseSub · 本地缓存' : baseSub;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final useThreeZone = constraints.maxWidth >= 680;
            final showDuration = constraints.maxWidth >= 760;

            final trackInfo = Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                TrackCover(
                  source: resolveCover(track.coverHash),
                  size: 46,
                  cornerRadius: 11,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.inkPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: playerState.isPlayingLocalFile
                              ? palette.accent
                              : palette.inkSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final transportGroup = Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (onPrevious != null) ...[
                  _DockIconButton(
                    onPressed: onPrevious!,
                    tooltip: '上一曲',
                    icon: Icons.skip_previous_rounded,
                    color: palette.inkPrimary,
                    size: 26,
                  ),
                  const SizedBox(width: 6),
                ],
                InkWell(
                  onTap: onTogglePlayPause,
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: playerState.isBuffering
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            playerState.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                  ),
                ),
                const SizedBox(width: 6),
                _DockIconButton(
                  onPressed: onNext,
                  tooltip: '下一曲',
                  icon: Icons.skip_next_rounded,
                  color: palette.inkPrimary,
                  size: 26,
                ),
              ],
            );

            final rightExtras = Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showDuration) ...[
                  Text(
                    '${formatDurationMs(playerState.positionMs)} / ${formatDurationMs(playerState.durationMs)}',
                    style: TextStyle(
                      color: palette.inkSecondary,
                      fontSize: 12,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                if (onCyclePlayMode != null) ...[
                  _DockIconButton(
                    onPressed: onCyclePlayMode!,
                    tooltip: switch (playerState.playMode) {
                      PlayMode.listLoop => '列表循环',
                      PlayMode.singleLoop => '单曲循环',
                      PlayMode.shuffle => '随机播放',
                    },
                    icon: switch (playerState.playMode) {
                      PlayMode.listLoop => Icons.repeat_rounded,
                      PlayMode.singleLoop => Icons.repeat_one_rounded,
                      PlayMode.shuffle => Icons.shuffle_rounded,
                    },
                    color: palette.inkSecondary,
                    size: 20,
                  ),
                  const SizedBox(width: 2),
                ],
                _DockIconButton(
                  onPressed: onOpenQueue,
                  tooltip: '播放队列',
                  icon: Icons.queue_music_rounded,
                  color: palette.inkSecondary,
                  size: 21,
                ),
              ],
            );

            return Container(
              decoration: BoxDecoration(
                color: palette.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: palette.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: onExpand,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: useThreeZone
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(child: trackInfo),
                                    const SizedBox(width: 16),
                                    transportGroup,
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: rightExtras,
                                      ),
                                    ),
                                  ],
                                )
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(child: trackInfo),
                                    const SizedBox(width: 12),
                                    transportGroup,
                                    const SizedBox(width: 4),
                                    rightExtras,
                                  ],
                                ),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 2.5,
                      width: double.infinity,
                      child: ColoredBox(
                        color: palette.progressTrack,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: progress,
                            child: ColoredBox(color: palette.accent),
                          ),
                        ),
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

  Widget _buildCompactCard(BuildContext context, LocalTrack track) {
    final palette = context.palette;
    final progress = playerState.durationMs > 0
        ? (playerState.positionMs / playerState.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final artist = track.artist.trim().isEmpty ? '未知艺术家' : track.artist;
    final subtitle =
        playerState.isPlayingLocalFile ? '$artist · 本地缓存' : artist;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Container(
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: palette.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: onExpand,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      TrackCover(
                        source: resolveCover(track.coverHash),
                        size: 42,
                        cornerRadius: 10,
                      ),
                      const SizedBox(width: 10),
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
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: playerState.isPlayingLocalFile
                                    ? palette.accent
                                    : palette.inkSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: onTogglePlayPause,
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: palette.accent,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: playerState.isBuffering
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  playerState.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                        ),
                      ),
                      IconButton(
                        onPressed: onNext,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: palette.inkPrimary,
                          size: 22,
                        ),
                        tooltip: '下一曲',
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                      IconButton(
                        onPressed: onOpenQueue,
                        icon: Icon(
                          Icons.queue_music_rounded,
                          color: palette.inkSecondary,
                          size: 20,
                        ),
                        tooltip: '播放队列',
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: 2,
                width: double.infinity,
                child: ColoredBox(
                  color: palette.progressTrack,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress,
                      child: ColoredBox(color: palette.accent),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({
    required this.onPressed,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.size,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onPressed,
        radius: 20,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Center(
            child: Icon(icon, color: color, size: size),
          ),
        ),
      ),
    );
  }
}
