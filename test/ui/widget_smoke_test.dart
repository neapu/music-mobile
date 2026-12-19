import 'dart:async';
import 'dart:io';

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

void main() {
  testWidgets(
    'MainScreen renders tabs, switches dark mode, and opens playlist drag reorder',
    (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('neapu_widget_test_');
      final dao = _NoopMusicDao();
      final configStore = _TestConfigStore();
      final fileStore = TrackFileStore(filesDir: tmpDir, cacheDir: tmpDir);
      final fakeRepo = _TwoTrackFakeRepository();
      final downloadManager = TrackDownloadManager(
        dao: dao,
        apiClient: MusicApiClient(),
        configStore: configStore,
        fileStore: fileStore,
      );
      final fakeEngine = _FakeAudioEngine();

      addTearDown(() async {
        await fakeRepo.dispose();
        await fakeEngine.dispose();
        await downloadManager.dispose();
        if (tmpDir.existsSync()) {
          tmpDir.deleteSync(recursive: true);
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigStoreProvider.overrideWithValue(configStore),
            musicDaoProvider.overrideWithValue(dao),
            trackFileStoreProvider.overrideWithValue(fileStore),
            trackDownloadManagerProvider.overrideWithValue(downloadManager),
            musicRepositoryProvider.overrideWithValue(fakeRepo),
            audioPlaybackEngineProvider.overrideWithValue(fakeEngine),
            platformPermissionsProvider.overrideWithValue(_FakePermissions()),
          ],
          child: const NeapuMusicApp(enableForegroundPolling: false),
        ),
      );
      await tester.pumpAndSettle();

      // Library tab displays synced tracks
      expect(find.text('Track Alpha'), findsOneWidget);
      expect(find.text('Track Beta'), findsOneWidget);

      // Switch to Settings tab and toggle Dark Mode
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(find.text('外观主题'), findsOneWidget);

      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(configStore.getThemeMode(), ThemeMode.dark);

      // Switch to Playlists tab and open playlist detail
      await tester.tap(find.text('歌单'));
      await tester.pumpAndSettle();
      expect(find.text('Roadtrip'), findsOneWidget);

      await tester.tap(find.text('Roadtrip'));
      await tester.pumpAndSettle();
      expect(find.text('播放全部'), findsOneWidget);

      // Enter drag-to-reorder mode
      await tester.tap(find.byTooltip('调整顺序'));
      await tester.pumpAndSettle();
      expect(find.text('拖拽调整顺序'), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(2));
    },
  );
}

class _TwoTrackFakeRepository extends FakeMusicRepository {
  @override
  Future<void> syncFromServer({String? targetUrl, bool silent = false}) async {
    await super.syncFromServer(targetUrl: targetUrl, silent: silent);
    setTracks(const [
      LocalTrack(
        hash: 'h1',
        title: 'Track Alpha',
        artist: 'Artist 1',
        duration: 210,
      ),
      LocalTrack(
        hash: 'h2',
        title: 'Track Beta',
        artist: 'Artist 2',
        duration: 185,
      ),
    ]);
    setPlaylists(const [
      LocalPlaylist(id: 1, name: 'Roadtrip', trackCount: 2, downloadedCount: 0),
    ]);
  }
}

class _TestConfigStore implements AppConfigStore {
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
