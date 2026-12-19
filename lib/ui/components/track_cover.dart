import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/music_models.dart';
import '../theme/app_theme.dart';

class TrackCover extends StatelessWidget {
  const TrackCover({
    super.key,
    required this.source,
    this.size = 48,
    this.cornerRadius = 8,
    this.placeholderIcon = Icons.music_note_rounded,
  });

  final CoverSource? source;
  final double size;
  final double cornerRadius;
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final placeholder = _CoverPlaceholder(
      icon: placeholderIcon,
      containerSize: size,
    );

    Widget child;
    final current = source;
    if (current is LocalCoverFile) {
      child = Image.file(
        current.file,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      );
    } else if (current is MemoryCoverBytes) {
      child = Image.memory(
        Uint8List.fromList(current.bytes),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      );
    } else if (current is RemoteCoverUrl) {
      child = CachedNetworkImage(
        imageUrl: current.url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => placeholder,
      );
    } else {
      child = placeholder;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(cornerRadius),
      child: Container(
        width: size,
        height: size,
        color: palette.coverPlaceholderBg,
        child: child,
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({
    required this.icon,
    required this.containerSize,
  });

  final IconData icon;
  final double containerSize;

  @override
  Widget build(BuildContext context) {
    final iconSize = (containerSize * 0.45).clamp(20.0, 64.0);
    return Center(
      child: Icon(
        icon,
        size: iconSize,
        color: context.palette.inkSecondary,
      ),
    );
  }
}
