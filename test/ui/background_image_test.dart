import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neapu_music/app/app.dart';
import 'package:neapu_music/app/providers.dart';
import 'package:neapu_music/data/api/music_api_client.dart';
import 'package:neapu_music/data/cache/track_download_manager.dart';
import 'package:neapu_music/data/cache/track_file_store.dart';
import 'package:neapu_music/data/config/app_config_store.dart';
import 'package:neapu_music/data/config/local_network_permission.dart';
import 'package:neapu_music/data/db/music_dao.dart';
import 'package:neapu_music/data/models/music_models.dart';
import 'package:neapu_music/player/audio_handler.dart';

import 'main_screen_notifier_test.dart';

// Valid 1x1 transparent PNG bytes
final Uint8List _oneByOnePng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  test('BackgroundSettings defaults and clamping match PC client spec', () {
    const defaults = BackgroundSettings();
    expect(defaults.hasImage, isFalse);
    expect(defaults.blur, 12);
    expect(defaults.opacity, 35);

    final clamped = defaults.copyWith(blur: 99, opacity: -10);
    expect(clamped.blur, 40);
    expect(clamped.opacity, 0);
  });

  test('TrackFileStore saves, replaces, and deletes background images', () async {
    final tmpDir = Directory.systemTemp.createTempSync('neapu_bg_store_');
    addTearDown(() {
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });
    final store = TrackFileStore(filesDir: tmpDir, cacheDir: tmpDir);

    final first = await store.saveBackgroundBytes(_oneByOnePng);
    expect(first.endsWith('.png'), isTrue);
    expect(store.existingBackgroundFile(first), isNotNull);

    // Ensure distinct timestamp for replacement
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final second = await store.saveBackgroundBytes(
      _oneByOnePng,
      previousFilename: first,
    );
    expect(second, isNot(equals(first)));
    expect(store.existingBackgroundFile(first), isNull);
    expect(store.existingBackgroundFile(second), isNotNull);

    await store.deleteBackgroundFile(second);
    expect(store.existingBackgroundFile(second), isNull);
  });

  testWidgets(
    'App renders background layer, exposes blur/opacity sliders in Settings, and clears cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final tmpDir = Directory.systemTemp.createTempSync('neapu_bg_widget_');
      final dao = _NoopMusicDao();
      final configStore = _MemoryConfigStore();
      final fileStore = TrackFileStore(filesDir: tmpDir, cacheDir: tmpDir);
      final fakeRepo = FakeMusicRepository();
      final downloadManager = TrackDownloadManager(
        dao: dao,
        apiClient: MusicApiClient(),
        configStore: configStore,
        fileStore: fileStore,
      );
      final fakeEngine = _FakeAudioEngine();

      final container = ProviderContainer(
        overrides: [
          appConfigStoreProvider.overrideWithValue(configStore),
          musicDaoProvider.overrideWithValue(dao),
          trackFileStoreProvider.overrideWithValue(fileStore),
          trackDownloadManagerProvider.overrideWithValue(downloadManager),
          musicRepositoryProvider.overrideWithValue(fakeRepo),
          audioPlaybackEngineProvider.overrideWithValue(fakeEngine),
          platformPermissionsProvider.overrideWithValue(_FakePermissions()),
        ],
      );

      addTearDown(() async {
        container.dispose();
        await fakeRepo.dispose();
        await fakeEngine.dispose();
        await downloadManager.dispose();
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const NeapuMusicApp(enableForegroundPolling: false),
        ),
      );
      await tester.pumpAndSettle();

      // Open Settings tab
      await tester.tap(find.text('设置').first);
      await tester.pumpAndSettle();
      expect(find.text('背景图'), findsOneWidget);
      expect(find.text('选择背景图'), findsOneWidget);
      expect(find.text('清除背景图'), findsNothing);

      // Apply background image via notifier (simulating picked gallery bytes)
      await tester.runAsync(
        () => container
            .read(backgroundSettingsProvider.notifier)
            .setBackgroundBytes(_oneByOnePng),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final bgSettings = container.read(backgroundSettingsProvider);
      expect(bgSettings.hasImage, isTrue);
      expect(
        find.byKey(ValueKey('app-bg-${bgSettings.imageFilename}')),
        findsOneWidget,
      );
      expect(find.text('更换背景图'), findsOneWidget);
      expect(find.text('清除背景图'), findsOneWidget);
      expect(find.text('12 px'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);

      // Update blur & opacity
      await tester.runAsync(() async {
        await container
            .read(backgroundSettingsProvider.notifier)
            .commitBlur(24);
        await container
            .read(backgroundSettingsProvider.notifier)
            .commitOpacity(60);
      });
      await tester.pump();
      expect(find.text('24 px'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(configStore.getBackgroundSettings().blur, 24);
      expect(configStore.getBackgroundSettings().opacity, 60);

      // Clear background via button
      await tester.runAsync(() async {
        await tester.tap(find.text('清除背景图'));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(container.read(backgroundSettingsProvider).hasImage, isFalse);
      expect(find.text('选择背景图'), findsOneWidget);
      expect(find.text('清除背景图'), findsNothing);
    },
  );
}

class _MemoryConfigStore implements AppConfigStore {
  String _url = 'http://127.0.0.1:6782';
  ThemeMode _mode = ThemeMode.light;
  BackgroundSettings _bg = const BackgroundSettings();

  @override
  String getServerUrl() => _url;

  @override
  Future<String> setServerUrl(String url) async {
    _url = url;
    return url;
  }

  @override
  ThemeMode getThemeMode() => _mode;

  @override
  Future<void> setThemeMode(ThemeMode mode) async {
    _mode = mode;
  }

  @override
  BackgroundSettings getBackgroundSettings() => _bg;

  @override
  Future<void> setBackgroundSettings(BackgroundSettings settings) async {
    _bg = settings;
  }
}

class _FakePermissions implements PlatformPermissions {
  @override
  Future<void> ensureNotificationPermission() async {}
  @override
  Future<bool> isLocalNetworkPermissionGranted() async => true;
  @override
  Future<bool> isLocalNetworkPermissionRequired() async => false;
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<bool> requestLocalNetworkPermission() async => true;
}

class _NoopMusicDao implements MusicDao {
  @override
  Stream<List<TrackEntity>> observeSyncedTracks() => const Stream.empty();
  @override
  Stream<List<TrackEntity>> observeDownloadedSyncedTracks() =>
      const Stream.empty();
  @override
  Stream<List<TrackEntity>> observeArchivedTracks() => const Stream.empty();
  @override
  Stream<List<TrackEntity>> observePendingRemovalTracks() =>
      const Stream.empty();
  @override
  Future<List<TrackEntity>> getAllTracks() async => const [];
  @override
  Future<TrackEntity?> getTrackByHash(String hash) async => null;
  @override
  Future<List<String>> getReferencedDownloadedCoverHashes() async => const [];
  @override
  Future<void> upsertTracks(List<TrackEntity> tracks) async {}
  @override
  Future<void> upsertTrack(TrackEntity track) async {}
  @override
  Future<void> deleteTracksByHashes(List<String> hashes) async {}
  @override
  Future<void> deleteTrackByHash(String hash) async {}
  @override
  Future<void> updateTracksSyncState(
    List<String> hashes,
    TrackSyncState syncState,
  ) async {}
  @override
  Future<void> updateDownloadStatus(String hash, DownloadStatus status) async {}
  @override
  Future<void> markTrackDownloaded({
    required String hash,
    required String localFilePath,
    required int localFileSize,
    required int downloadedAt,
  }) async {}
  @override
  Future<void> clearTrackDownload(String hash) async {}
  @override
  Future<void> updateTrackLyrics(String hash, String? lyrics) async {}
  @override
  Future<void> applyTrackReconcile(
    List<TrackEntity> upserts,
    List<String> deletes,
  ) async {}
  @override
  Stream<List<LocalPlaylist>> observePlaylistSummaries() =>
      const Stream.empty();
  @override
  Stream<LocalPlaylist?> observePlaylistSummary(int playlistId) =>
      const Stream.empty();
  @override
  Stream<List<TrackEntity>> observePlaylistTracks(int playlistId) =>
      const Stream.empty();
  @override
  Future<PlaylistEntity?> getPlaylistById(int playlistId) async => null;
  @override
  Future<void> upsertPlaylist(PlaylistEntity playlist) async {}
  @override
  Future<void> deletePlaylistRefsByTrackHashes(List<String> hashes) async {}
  @override
  Future<void> replaceAllPlaylistsAndRefs(
    List<PlaylistEntity> playlists,
    List<PlaylistTrackCrossRef> refs,
  ) async {}
  @override
  Future<void> replacePlaylistDetail(
    PlaylistEntity playlist,
    List<PlaylistTrackCrossRef> refs,
  ) async {}
  @override
  Future<void> deletePlaylistAndRefs(int playlistId) async {}
  @override
  Future<void> dispose() async {}
}

class _FakeAudioEngine implements AudioPlaybackEngine {
  final _stateCtrl = StreamController<PlaybackEngineEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final _transCtrl = StreamController<int>.broadcast();

  @override
  Stream<PlaybackEngineEvent> get stateStream => _stateCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;
  @override
  Stream<int> get autoTransitionStream => _transCtrl.stream;

  @override
  Future<void> clearQueue() async {}
  @override
  Future<void> dispose() async {
    await _stateCtrl.close();
    await _errCtrl.close();
    await _transCtrl.close();
  }

  @override
  Future<void> next() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> previous() async {}
  @override
  Future<void> removeAt(int index) async {}
  @override
  Future<void> seekTo(Duration position) async {}
  @override
  Future<void> setPlayMode(
    PlayMode mode, {
    bool stopAfterCurrent = false,
  }) async {}
  @override
  Future<void> setQueueAndPlay(
    List<QueueMediaEntry> entries,
    int initialIndex,
    PlayMode playMode,
  ) async {}
  @override
  Future<void> setStopAfterCurrent(bool enabled, PlayMode playMode) async {}
  @override
  Future<void> skipToIndex(int index) async {}
  @override
  Future<void> togglePlayPause() async {}
}
