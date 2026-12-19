import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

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

class BackgroundSettingsNotifier extends Notifier<BackgroundSettings> {
  @override
  BackgroundSettings build() {
    final loaded = ref.watch(appConfigStoreProvider).getBackgroundSettings();
    if (!loaded.hasImage) return loaded;
    final fileStore = ref.watch(trackFileStoreProvider);
    if (fileStore.existingBackgroundFile(loaded.imageFilename) == null) {
      return loaded.copyWith(imageFilename: '');
    }
    return loaded;
  }

  File? resolveImageFile([BackgroundSettings? target]) {
    final current = target ?? state;
    if (!current.hasImage) return null;
    return ref
        .read(trackFileStoreProvider)
        .existingBackgroundFile(current.imageFilename);
  }

  Future<void> setBackgroundBytes(Uint8List bytes) async {
    final fileStore = ref.read(trackFileStoreProvider);
    final newFilename = await fileStore.saveBackgroundBytes(
      bytes,
      previousFilename: state.imageFilename,
    );
    final next = state.copyWith(imageFilename: newFilename);
    state = next;
    await ref.read(appConfigStoreProvider).setBackgroundSettings(next);
  }

  Future<void> clearBackground() async {
    final prev = state.imageFilename;
    final next = state.copyWith(imageFilename: '');
    state = next;
    await ref.read(trackFileStoreProvider).deleteBackgroundFile(prev);
    await ref.read(appConfigStoreProvider).setBackgroundSettings(next);
  }

  void previewBlur(int blur) {
    final next = state.copyWith(blur: blur);
    if (next != state) {
      state = next;
    }
  }

  Future<void> commitBlur(int blur) async {
    final next = state.copyWith(blur: blur);
    state = next;
    await ref.read(appConfigStoreProvider).setBackgroundSettings(next);
  }

  void previewOpacity(int opacity) {
    final next = state.copyWith(opacity: opacity);
    if (next != state) {
      state = next;
    }
  }

  Future<void> commitOpacity(int opacity) async {
    final next = state.copyWith(opacity: opacity);
    state = next;
    await ref.read(appConfigStoreProvider).setBackgroundSettings(next);
  }
}

final backgroundSettingsProvider =
    NotifierProvider<BackgroundSettingsNotifier, BackgroundSettings>(
  BackgroundSettingsNotifier.new,
);
