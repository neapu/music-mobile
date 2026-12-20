import 'package:material_ui/material_ui.dart';

import '../../data/models/music_models.dart';
import '../components/format_utils.dart';
import '../theme/app_theme.dart';

class TrackQualityCard extends StatelessWidget {
  const TrackQualityCard({
    super.key,
    required this.track,
    required this.isPlayingLocalFile,
    this.showPlaybackSource = true,
  });

  final LocalTrack track;
  final bool isPlayingLocalFile;
  final bool showPlaybackSource;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tier = resolveAudioQualityTier(track);
    final codecBadge = formatCodecLabel(track.codec, track.mimeType);
    final containerLabel = formatAudioFormat(track.mimeType);
    final showContainerTag = containerLabel.isNotEmpty &&
        containerLabel != 'AUDIO' &&
        !codecBadge.toUpperCase().contains(containerLabel.toUpperCase());

    final sourceLabel = track.isArchived
        ? '本地归档'
        : isPlayingLocalFile
            ? '本地缓存'
            : '在线流式';

    final specs = <({String label, String value})>[];
    final codecWithContainer =
        formatCodecWithContainer(track.codec, track.mimeType);
    if (codecWithContainer.isNotEmpty) {
      specs.add((label: '编码格式', value: codecWithContainer));
    }
    final bitrateText = formatBitrate(track.bitrate);
    if (bitrateText.isNotEmpty) {
      specs.add((label: '码率', value: bitrateText));
    }
    final sampleRateText = formatSampleRate(track.sampleRate);
    if (sampleRateText.isNotEmpty) {
      specs.add((label: '采样率', value: sampleRateText));
    }
    final bitDepthText = formatBitDepth(track.bitsPerSample);
    if (bitDepthText.isNotEmpty) {
      specs.add((label: '位深', value: bitDepthText));
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: palette.card.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (showPlaybackSource) ...[
                      Icon(
                        isPlayingLocalFile
                            ? Icons.download_done_rounded
                            : Icons.cloud_done_outlined,
                        size: 14,
                        color: isPlayingLocalFile
                            ? palette.accent
                            : palette.inkSecondary,
                      ),
                      Text(
                        sourceLabel,
                        style: TextStyle(
                          color: palette.inkPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ] else ...[
                      if (codecBadge.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: palette.segmentTrack,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: palette.border),
                          ),
                          child: Text(
                            codecBadge,
                            style: TextStyle(
                              color: palette.inkPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (showContainerTag)
                        Text(
                          containerLabel,
                          style: TextStyle(
                            color: palette.inkSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              if (tier != null) ...[
                const SizedBox(width: 8),
                _QualityTierBadge(tier: tier),
              ],
            ],
          ),
          if (specs.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Divider(
                height: 1,
                thickness: 0.8,
                color: palette.border,
              ),
            ),
            for (var i = 0; i < specs.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _QualitySpecCell(
                      label: specs[i].label,
                      value: specs[i].value,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: i + 1 < specs.length
                        ? _QualitySpecCell(
                            label: specs[i + 1].label,
                            value: specs[i + 1].value,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _QualityTierBadge extends StatelessWidget {
  const _QualityTierBadge({required this.tier});

  final AudioQualityTier tier;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color bgColor;
    final Color borderColor;
    final Color textColor;

    switch (tier) {
      case AudioQualityTier.hiRes:
        const gold = Color(0xFFF59E0B);
        bgColor = gold.withValues(alpha: isDark ? 0.18 : 0.14);
        borderColor = gold.withValues(alpha: 0.45);
        textColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
      case AudioQualityTier.lossless:
        bgColor = palette.accentSoft;
        borderColor = palette.accent.withValues(alpha: 0.42);
        textColor = palette.accent;
      case AudioQualityTier.lossy:
        bgColor = palette.segmentTrack;
        borderColor = palette.border;
        textColor = palette.inkSecondary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        tier.label,
        style: TextStyle(
          color: textColor,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _QualitySpecCell extends StatelessWidget {
  const _QualitySpecCell({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.inkSecondary,
            fontSize: 11,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.inkPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
