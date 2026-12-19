import 'package:material_ui/material_ui.dart';

import '../../player/player_controller.dart';
import '../components/format_utils.dart';
import '../theme/app_theme.dart';
import '../theme/responsive_layout.dart';

Future<void> showPlayQueueSheet({
  required BuildContext context,
  required PlayerController playerController,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: ResponsiveLayout.sheetConstraintsFor(context),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: PlayQueuePanel(
            playerController: playerController,
            expandList: false,
            onTrackSelected: () => Navigator.of(ctx).pop(),
            onCleared: () => Navigator.of(ctx).pop(),
          ),
        ),
      );
    },
  );
}

class PlayQueuePanel extends StatelessWidget {
  const PlayQueuePanel({
    super.key,
    required this.playerController,
    this.expandList = true,
    this.onTrackSelected,
    this.onCleared,
  });

  final PlayerController playerController;
  final bool expandList;
  final VoidCallback? onTrackSelected;
  final VoidCallback? onCleared;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: playerController,
      builder: (context, _) {
        final state = playerController.state;
        final palette = context.palette;

        final listBody = state.queue.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '当前播放队列为空',
                    style: TextStyle(
                      color: palette.inkSecondary,
                      fontSize: 14,
                    ),
                  ),
                ),
              )
            : ListView.builder(
                shrinkWrap: !expandList,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: state.queue.length,
                itemBuilder: (context, index) {
                  final track = state.queue[index];
                  final isCurrent = index == state.currentIndex;
                  return ListTile(
                    tileColor: isCurrent ? palette.accentSoft : null,
                    leading: isCurrent
                        ? Icon(
                            Icons.graphic_eq_rounded,
                            color: palette.accent,
                          )
                        : SizedBox(
                            width: 24,
                            child: Text(
                              '${index + 1}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.inkSecondary,
                                fontSize: 12,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                    title: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight:
                            isCurrent ? FontWeight.w600 : FontWeight.normal,
                        color: isCurrent ? palette.accent : palette.inkPrimary,
                      ),
                    ),
                    subtitle: Text(
                      formatTrackSubtitle(track),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.inkSecondary),
                    ),
                    trailing: IconButton(
                      onPressed: () => playerController.removeFromQueue(index),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      tooltip: '从队列移除',
                    ),
                    onTap: () {
                      playerController.playAtQueueIndex(index);
                      onTrackSelected?.call();
                    },
                  );
                },
              );

        return Column(
          mainAxisSize: expandList ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '播放队列 (${state.queue.length})',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  FilterChip(
                    selected: state.stopAfterCurrent,
                    onSelected: (_) =>
                        playerController.toggleStopAfterCurrent(),
                    avatar: const Icon(Icons.timer_outlined, size: 16),
                    label: const Text(
                      '播完本首停止',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: state.queue.isEmpty
                        ? null
                        : () {
                            playerController.clearQueue();
                            onCleared?.call();
                          },
                    child: const Text('清空'),
                  ),
                ],
              ),
            ),
            const Divider(),
            if (expandList)
              Expanded(child: listBody)
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: listBody,
              ),
          ],
        );
      },
    );
  }
}
