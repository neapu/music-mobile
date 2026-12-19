import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api/music_api_client.dart';
import '../data/cache/track_download_manager.dart';
import '../data/cache/track_file_store.dart';
import '../data/config/app_config_store.dart';
import '../data/config/local_network_permission.dart';
import '../data/db/music_dao.dart';
import '../data/repository/music_repository.dart';
import '../player/audio_handler.dart';
import '../player/player_controller.dart';

final appConfigStoreProvider = Provider<AppConfigStore>((ref) {
  throw UnimplementedError('appConfigStoreProvider must be overridden');
});

final musicDaoProvider = Provider<MusicDao>((ref) {
  throw UnimplementedError('musicDaoProvider must be overridden');
});

final trackFileStoreProvider = Provider<TrackFileStore>((ref) {
  throw UnimplementedError('trackFileStoreProvider must be overridden');
});

final audioPlaybackEngineProvider = Provider<AudioPlaybackEngine>((ref) {
  throw UnimplementedError('audioPlaybackEngineProvider must be overridden');
});

final platformPermissionsProvider = Provider<PlatformPermissions>((ref) {
  return MethodChannelPlatformPermissions();
});

final musicApiClientProvider = Provider<MusicApiClient>((ref) {
  return MusicApiClient();
});

final trackDownloadManagerProvider = Provider<TrackDownloadManager>((ref) {
  final manager = TrackDownloadManager(
    dao: ref.watch(musicDaoProvider),
    apiClient: ref.watch(musicApiClientProvider),
    configStore: ref.watch(appConfigStoreProvider),
    fileStore: ref.watch(trackFileStoreProvider),
  );
  ref.onDispose(() => unawaited(manager.dispose()));
  return manager;
});

final musicRepositoryProvider = Provider<MusicRepository>((ref) {
  final repo = OfflineFirstMusicRepository(
    configStore: ref.watch(appConfigStoreProvider),
    dao: ref.watch(musicDaoProvider),
    apiClient: ref.watch(musicApiClientProvider),
    fileStore: ref.watch(trackFileStoreProvider),
    downloadManager: ref.watch(trackDownloadManagerProvider),
  );
  ref.onDispose(() => unawaited(repo.dispose()));
  return repo;
});

final playerControllerProvider = Provider<PlayerController>((ref) {
  final controller = PlayerController(
    repository: ref.watch(musicRepositoryProvider),
    engine: ref.watch(audioPlaybackEngineProvider),
  );
  ref.onDispose(controller.dispose);
  return controller;
});

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    return ref.watch(appConfigStoreProvider).getThemeMode();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    await ref.read(appConfigStoreProvider).setThemeMode(mode);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
