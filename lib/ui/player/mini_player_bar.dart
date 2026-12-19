import 'package:material_ui/material_ui.dart';

import '../../data/models/music_models.dart';
import '../../player/player_controller.dart';
import '../components/track_cover.dart';
import '../theme/app_theme.dart';

class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.playerState,
    required this.resolveCover,
    required this.onExpand,
    required this.onTogglePlayPause,
    required this.onNext,
    required this.onOpenQueue,
  });

  final PlayerUiState playerState;
  final CoverSource? Function(String? coverHash) resolveCover;
  final VoidCallback onExpand;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onNext;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final track = playerState.currentTrack;
    if (track == null) return const SizedBox.shrink();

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
