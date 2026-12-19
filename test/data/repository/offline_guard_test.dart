import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neapu_music/data/api/music_api_client.dart';
import 'package:neapu_music/data/cache/track_download_manager.dart';
import 'package:neapu_music/data/cache/track_file_store.dart';
import 'package:neapu_music/data/config/app_config_store.dart';
import 'package:neapu_music/data/db/music_dao.dart';
import 'package:neapu_music/data/models/music_models.dart';
import 'package:neapu_music/data/repository/music_repository.dart';

void main() {
  late Directory tmpDir;
  late OfflineFirstMusicRepository repo;
  late TrackDownloadManager downloadManager;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('neapu_offline_test_');
    final configStore = _MemoryConfigStore();
    final dao = _StubMusicDao();
    final apiClient = MusicApiClient();
    final fileStore = TrackFileStore(filesDir: tmpDir, cacheDir: tmpDir);
    downloadManager = TrackDownloadManager(
      dao: dao,
      apiClient: apiClient,
      configStore: configStore,
      fileStore: fileStore,
    );
    repo = OfflineFirstMusicRepository(
      configStore: configStore,
      dao: dao,
      apiClient: apiClient,
      fileStore: fileStore,
      downloadManager: downloadManager,
    )..markOffline('simulated offline');
  });

  tearDown(() async {
    await repo.dispose();
    await downloadManager.dispose();
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  group('OfflineGuard', () {
    test('offline repository blocks all 13 mutations with OfflineModeException', () async {
      expect(repo.currentConnectionState.isOnline, isFalse);

      await expectLater(
        () => repo.updateTrack('h1', const TrackPatch(title: 'New')),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.uploadCover(Uint8List.fromList([1, 2, 3]), 'image/png'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.deleteTrackFromServer('h1'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.saveLyrics('h1', '[00:01.00]hi'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.deleteLyrics('h1'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.searchOnlineLyrics('song'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.createPlaylist('New List'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.renamePlaylist(1, 'Renamed'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.deletePlaylist(1),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.addTracksToPlaylist(1, ['h1']),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.removeTrackFromPlaylist(1, 'h1'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.reorderPlaylistTracks(1, ['h1']),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        () => repo.restoreArchivedTrackToServer('h1'),
        throwsA(isA<OfflineModeException>()),
      );
    });

    test('LocalTrack.canPlay respects download and online state', () {
      const downloaded = LocalTrack(
        hash: 'h1',
        title: 'Downloaded',
        downloadStatus: DownloadStatus.downloaded,
        localFilePath: '/files/tracks/h1.flac',
      );
      const notDownloaded = LocalTrack(
        hash: 'h2',
        title: 'Not Downloaded',
        downloadStatus: DownloadStatus.notDownloaded,
      );

      expect(downloaded.canPlay(isOnline: false), isTrue);
      expect(downloaded.canPlay(isOnline: true), isTrue);
      expect(notDownloaded.canPlay(isOnline: true), isTrue);
      expect(notDownloaded.canPlay(isOnline: false), isFalse);
    });
  });
}

class _MemoryConfigStore implements AppConfigStore {
  String _url = 'http://127.0.0.1:6782';
  ThemeMode _themeMode = ThemeMode.system;

  @override
  String getServerUrl() => _url;

  @override
  Future<String> setServerUrl(String url) async {
    _url = url;
    return url;
  }

  @override
  ThemeMode getThemeMode() => _themeMode;

  @override
  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
  }

  BackgroundSettings _bg = const BackgroundSettings();

  @override
  BackgroundSettings getBackgroundSettings() => _bg;

  @override
  Future<void> setBackgroundSettings(BackgroundSettings settings) async {
    _bg = settings;
  }
}

class _StubMusicDao implements MusicDao {
  @override
  Stream<List<TrackEntity>> observeSyncedTracks() => const Stream.empty();
  @override
  Stream<List<TrackEntity>> observeDownloadedSyncedTracks() => const Stream.empty();
  @override
  Stream<List<TrackEntity>> observeArchivedTracks() => const Stream.empty();
  @override
  Stream<List<TrackEntity>> observePendingRemovalTracks() => const Stream.empty();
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
  Future<void> updateTracksSyncState(List<String> hashes, TrackSyncState syncState) async {}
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
  Future<void> applyTrackReconcile(List<TrackEntity> upserts, List<String> deletes) async {}
  @override
  Stream<List<LocalPlaylist>> observePlaylistSummaries() => const Stream.empty();
  @override
  Stream<LocalPlaylist?> observePlaylistSummary(int playlistId) => const Stream.empty();
  @override
  Stream<List<TrackEntity>> observePlaylistTracks(int playlistId) => const Stream.empty();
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
