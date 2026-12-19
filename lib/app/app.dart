import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/main/main_screen.dart';
import '../ui/player/now_playing_screen.dart';
import '../ui/playlist/playlist_detail_screen.dart';
import '../ui/theme/app_theme.dart';
import 'providers.dart';

class NeapuMusicApp extends ConsumerWidget {
  const NeapuMusicApp({
    super.key,
    this.enableForegroundPolling = true,
  });

  final bool enableForegroundPolling;

  void _openNowPlaying(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const NowPlayingScreen(),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      ),
    );
  }

  void _openPlaylist(BuildContext context, int playlistId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => PlaylistDetailScreen(
          playlistId: playlistId,
          onOpenNowPlaying: () => _openNowPlaying(ctx),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'Neapu Music',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: NeapuMusicTheme.light(),
      darkTheme: NeapuMusicTheme.dark(),
      builder: (context, child) {
        final brightness = Theme.of(context).brightness;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: NeapuMusicTheme.overlayStyleFor(brightness),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: Builder(
        builder: (homeContext) => MainScreen(
          enableForegroundPolling: enableForegroundPolling,
          onOpenPlaylist: (id) => _openPlaylist(homeContext, id),
          onOpenNowPlaying: () => _openNowPlaying(homeContext),
        ),
      ),
    );
  }
}
