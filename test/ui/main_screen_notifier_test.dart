import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neapu_music/data/models/music_models.dart';
import 'package:neapu_music/data/repository/music_repository.dart';
import 'package:neapu_music/ui/main/main_screen_notifier.dart';

void main() {
  group('MainScreenController', () {
    test('refreshAll syncs tracks and playlists into uiState', () async {
      final fakeRepo = FakeMusicRepository();
      final controller = MainScreenController(
        repository: fakeRepo,
        autoRefresh: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(controller.state.isOnline, isTrue);
      expect(controller.state.syncedTracks.length, 1);
      expect(controller.state.syncedTracks.first.title, 'Test Song');
      expect(controller.state.playlists.length, 1);

      controller.dispose();
      await fakeRepo.dispose();
    });

    test('offline mode blocks createPlaylist and emits error message', () async {
      final fakeRepo = FakeMusicRepository(syncShouldFail: true);
      final controller = MainScreenController(
        repository: fakeRepo,
        autoRefresh: true,
      );
      final messages = <String>[];
      final sub = controller.messages.listen(messages.add);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(controller.state.isOnline, isFalse);
      await controller.createPlaylist('Offline Playlist');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(messages.any((m) => m.contains('离线')), isTrue);

      await sub.cancel();
      controller.dispose();
      await fakeRepo.dispose();
    });

    test('resolveRemovedTracks archives and deletes as requested', () async {
      final fakeRepo = FakeMusicRepository();
      fakeRepo.setTracks([
        const LocalTrack(
          hash: 'h1',
          title: 'Keep Me',
          syncState: TrackSyncState.pendingRemovalDecision,
          downloadStatus: DownloadStatus.downloaded,
          localFilePath: '/tmp/h1.mp3',
        ),
        const LocalTrack(
          hash: 'h2',
          title: 'Delete Me',
          syncState: TrackSyncState.pendingRemovalDecision,
          downloadStatus: DownloadStatus.downloaded,
          localFilePath: '/tmp/h2.mp3',
        ),
      ]);

      final removedFromPlayer = <String>{};
      final controller = MainScreenController(
        repository: fakeRepo,
        autoRefresh: false,
        onTracksRemoved: removedFromPlayer.addAll,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.state.pendingRemovalTracks.length, 2);

      await controller.resolveRemovedTracks(
        deleteHashes: const ['h2'],
        archiveHashes: const ['h1'],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.state.pendingRemovalTracks, isEmpty);
      expect(controller.state.archivedTracks.length, 1);
      expect(controller.state.archivedTracks.first.hash, 'h1');
      expect(removedFromPlayer, {'h2'});

      controller.dispose();
      await fakeRepo.dispose();
    });
  });
}

class FakeMusicRepository implements MusicRepository {
  FakeMusicRepository({this.syncShouldFail = false});

  final bool syncShouldFail;
  String _url = 'http://127.0.0.1:6782';
  ServerConnectionState _connectionState = const ServerIdle();
  List<LocalTrack> _tracks = const [];
  List<LocalPlaylist> _playlists = const [];

  final _connCtrl = StreamController<ServerConnectionState>.broadcast();
  final _progressCtrl = StreamController<Map<String, double>>.broadcast();
  final _tracksCtrl = StreamController<List<LocalTrack>>.broadcast();
  final _playlistsCtrl = StreamController<List<LocalPlaylist>>.broadcast();

  void setTracks(List<LocalTrack> tracks) {
    _tracks = tracks;
    if (!_tracksCtrl.isClosed) _tracksCtrl.add(_tracks);
  }

  void setPlaylists(List<LocalPlaylist> playlists) {
    _playlists = playlists;
    if (!_playlistsCtrl.isClosed) _playlistsCtrl.add(_playlists);
  }

  Stream<List<LocalTrack>> _tracksStream() async* {
    yield _tracks;
    yield* _tracksCtrl.stream;
  }

  Stream<List<LocalPlaylist>> _playlistsStream() async* {
    yield _playlists;
    yield* _playlistsCtrl.stream;
  }

  @override
  ServerConnectionState get currentConnectionState => _connectionState;

  @override
  Stream<ServerConnectionState> get connectionStateStream => _connCtrl.stream;

  @override
  Map<String, double> get currentDownloadProgress => const {};

  @override
  Stream<Map<String, double>> get downloadProgressStream => _progressCtrl.stream;

  @override
  String getServerUrl() => _url;

  @override
  Future<String> saveServerUrl(String url) async {
    _url = url;
    return url;
  }

  @override
  void markOffline(String reason) {
    _connectionState = ServerOffline(reason);
    if (!_connCtrl.isClosed) _connCtrl.add(_connectionState);
  }

  @override
  Stream<List<LocalTrack>> observeSyncedTracks() => _tracksStream()
      .map((list) => list.where((t) => t.syncState == TrackSyncState.synced).toList());

  @override
  Stream<List<LocalTrack>> observeDownloadedSyncedTracks() => _tracksStream().map(
        (list) => list
            .where((t) => t.syncState == TrackSyncState.synced && t.isDownloaded)
            .toList(),
      );

  @override
  Stream<List<LocalTrack>> observeArchivedTracks() => _tracksStream().map(
        (list) =>
            list.where((t) => t.syncState == TrackSyncState.archived).toList(),
      );

  @override
  Stream<List<LocalTrack>> observePendingRemovalTracks() => _tracksStream().map(
        (list) => list
            .where((t) => t.syncState == TrackSyncState.pendingRemovalDecision)
            .toList(),
      );

  @override
  Stream<List<LocalPlaylist>> observePlaylists() => _playlistsStream();

  @override
  Stream<LocalPlaylist?> observePlaylist(int playlistId) => _playlistsStream().map(
        (list) {
          for (final p in list) {
            if (p.id == playlistId) return p;
          }
          return null;
        },
      );

  @override
  Stream<List<LocalTrack>> observePlaylistTracks(int playlistId) =>
      _tracksStream();

  @override
  Future<LocalTrack?> getTrackByHash(String hash) async {
    for (final t in _tracks) {
      if (t.hash == hash) return t;
    }
    return null;
  }

  @override
  Future<void> syncFromServer({String? targetUrl, bool silent = false}) async {
    if (syncShouldFail) {
      markOffline('offline');
      throw StateError('offline');
    }
    setTracks([
      const LocalTrack(
        hash: 'h1',
        title: 'Test Song',
        artist: 'Tester',
        duration: 180.0,
      ),
    ]);
    setPlaylists([
      const LocalPlaylist(
        id: 1,
        name: 'Favorites',
        trackCount: 1,
        downloadedCount: 0,
      ),
    ]);
    _connectionState = const ServerOnline(
      HealthResponse(
        status: 'ok',
        uptime: 12.3,
        timestamp: '2026-12-19T00:00:00Z',
      ),
    );
    if (!_connCtrl.isClosed) _connCtrl.add(_connectionState);
  }

  @override
  void enqueueDownload(String hash) {}
  @override
  void enqueueDownloads(List<String> hashes) {}
  @override
  void cancelDownload(String hash) {}
  @override
  Future<void> deleteTrackCache(String hash) async {}
  @override
  Future<void> deleteAllAudioCache({bool includeArchived = false}) async {}
  @override
  Future<CacheStorageSummary> getCacheStorageSummary() async =>
      const CacheStorageSummary();

  @override
  Future<void> deleteRemovedTracksCache(List<String> hashes) async {
    setTracks(_tracks.where((t) => !hashes.contains(t.hash)).toList());
  }

  @override
  Future<void> archiveRemovedTracks(List<String> hashes) async {
    setTracks(
      _tracks
          .map(
            (t) => hashes.contains(t.hash)
                ? t.copyWith(syncState: TrackSyncState.archived)
                : t,
          )
          .toList(),
    );
  }

  @override
  Future<LocalTrack> restoreArchivedTrackToServer(String hash) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    final updated = _tracks
        .firstWhere((t) => t.hash == hash)
        .copyWith(syncState: TrackSyncState.synced);
    setTracks(_tracks.map((t) => t.hash == hash ? updated : t).toList());
    return updated;
  }

  @override
  Future<LocalTrack> updateTrack(String hash, TrackPatch patch) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    return _tracks.firstWhere((t) => t.hash == hash);
  }

  @override
  Future<String> uploadCover(Uint8List bytes, String mimeType) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    return 'coverhash';
  }

  @override
  Future<void> deleteTrackFromServer(String hash) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    setTracks(_tracks.where((t) => t.hash != hash).toList());
  }

  @override
  Future<String?> getLyrics(String hash) async => null;
  @override
  Future<void> saveLyrics(String hash, String lyrics) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
  }

  @override
  Future<void> deleteLyrics(String hash) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
  }

  @override
  Future<List<OnlineLyricsResult>> searchOnlineLyrics(String query) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    return const [];
  }

  @override
  Future<LocalPlaylist> createPlaylist(String name) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    return LocalPlaylist(id: 2, name: name);
  }

  @override
  Future<void> renamePlaylist(int playlistId, String name) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
  }

  @override
  Future<void> deletePlaylist(int playlistId) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
  }

  @override
  Future<BatchPlaylistAddResult> addTracksToPlaylist(
    int playlistId,
    List<String> hashes,
  ) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    return BatchPlaylistAddResult(
      added: hashes.length,
      skippedAlreadyInPlaylist: 0,
      failed: 0,
    );
  }

  @override
  Future<void> removeTrackFromPlaylist(int playlistId, String hash) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
  }

  @override
  Future<void> reorderPlaylistTracks(int playlistId, List<String> hashes) async {
    if (!_connectionState.isOnline) throw const OfflineModeException();
    final byHash = {for (final t in _tracks) t.hash: t};
    setTracks([for (final h in hashes) ?byHash[h]]);
  }

  @override
  Uri? resolveAudioUri(LocalTrack track) =>
      Uri.parse('http://127.0.0.1:6782/api/v1/tracks/${track.hash}/stream');

  @override
  CoverSource? resolveCoverSource(String? coverHash) => null;

  Future<void> dispose() async {
    await _connCtrl.close();
    await _progressCtrl.close();
    await _tracksCtrl.close();
    await _playlistsCtrl.close();
  }
}
