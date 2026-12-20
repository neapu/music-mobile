import 'dart:async';
import 'dart:typed_data';

import '../api/music_api_client.dart';
import '../cache/track_download_manager.dart';
import '../cache/track_file_store.dart';
import '../config/app_config_store.dart';
import '../db/music_dao.dart';
import '../db/track_reconciler.dart';
import '../models/music_models.dart';

abstract interface class MusicRepository {
  ServerConnectionState get currentConnectionState;
  Stream<ServerConnectionState> get connectionStateStream;
  Map<String, double> get currentDownloadProgress;
  Stream<Map<String, double>> get downloadProgressStream;

  String getServerUrl();
  Future<String> saveServerUrl(String url);
  void markOffline(String reason);

  Stream<List<LocalTrack>> observeSyncedTracks();
  Stream<List<LocalTrack>> observeDownloadedSyncedTracks();
  Stream<List<LocalTrack>> observeArchivedTracks();
  Stream<List<LocalTrack>> observePendingRemovalTracks();
  Stream<List<LocalPlaylist>> observePlaylists();
  Stream<LocalPlaylist?> observePlaylist(int playlistId);
  Stream<List<LocalTrack>> observePlaylistTracks(int playlistId);

  Future<LocalTrack?> getTrackByHash(String hash);
  Future<void> syncFromServer({String? targetUrl, bool silent = false});

  // Manual downloads & cache management
  void enqueueDownload(String hash);
  void enqueueDownloads(List<String> hashes);
  void cancelDownload(String hash);
  Future<void> deleteTrackCache(String hash);
  Future<void> deleteAllAudioCache({bool includeArchived = false});
  Future<CacheStorageSummary> getCacheStorageSummary();

  // Server removal reconciliation decisions
  Future<void> deleteRemovedTracksCache(List<String> hashes);
  Future<void> archiveRemovedTracks(List<String> hashes);
  Future<LocalTrack> restoreArchivedTrackToServer(String hash);

  // Online-only mutations
  Future<LocalTrack> updateTrack(String hash, TrackPatch patch);
  Future<String> uploadCover(Uint8List bytes, String mimeType);
  Future<void> deleteTrackFromServer(String hash);

  Future<String?> getLyrics(String hash);
  Future<void> saveLyrics(String hash, String lyrics);
  Future<void> deleteLyrics(String hash);
  Future<List<OnlineLyricsResult>> searchOnlineLyrics(String query);

  Future<LocalPlaylist> createPlaylist(String name);
  Future<void> renamePlaylist(int playlistId, String name);
  Future<void> deletePlaylist(int playlistId);
  Future<BatchPlaylistAddResult> addTracksToPlaylist(
    int playlistId,
    List<String> hashes,
  );
  Future<void> removeTrackFromPlaylist(int playlistId, String hash);
  Future<void> reorderPlaylistTracks(int playlistId, List<String> hashes);

  // Media resolution helpers
  Uri? resolveAudioUri(LocalTrack track);
  CoverSource? resolveCoverSource(String? coverHash);
}

class OfflineFirstMusicRepository implements MusicRepository {
  OfflineFirstMusicRepository({
    required this._configStore,
    required this._dao,
    required this._apiClient,
    required this._fileStore,
    required this._downloadManager,
  });

  final AppConfigStore _configStore;
  final MusicDao _dao;
  final MusicApiClient _apiClient;
  final TrackFileStore _fileStore;
  final TrackDownloadManager _downloadManager;

  ServerConnectionState _connectionState = const ServerIdle();
  final StreamController<ServerConnectionState> _connectionController =
      StreamController<ServerConnectionState>.broadcast();

  @override
  ServerConnectionState get currentConnectionState => _connectionState;

  @override
  Stream<ServerConnectionState> get connectionStateStream =>
      _connectionController.stream;

  @override
  Map<String, double> get currentDownloadProgress =>
      _downloadManager.currentProgress;

  @override
  Stream<Map<String, double>> get downloadProgressStream =>
      _downloadManager.progressStream;

  void _setConnectionState(ServerConnectionState state) {
    _connectionState = state;
    if (!_connectionController.isClosed) {
      _connectionController.add(state);
    }
  }

  @override
  String getServerUrl() => _configStore.getServerUrl();

  @override
  Future<String> saveServerUrl(String url) => _configStore.setServerUrl(url);

  @override
  void markOffline(String reason) {
    _setConnectionState(ServerOffline(reason));
  }

  @override
  Stream<List<LocalTrack>> observeSyncedTracks() => _dao
      .observeSyncedTracks()
      .map((list) => list.map((e) => e.toLocalTrack()).toList());

  @override
  Stream<List<LocalTrack>> observeDownloadedSyncedTracks() => _dao
      .observeDownloadedSyncedTracks()
      .map((list) => list.map((e) => e.toLocalTrack()).toList());

  @override
  Stream<List<LocalTrack>> observeArchivedTracks() => _dao
      .observeArchivedTracks()
      .map((list) => list.map((e) => e.toLocalTrack()).toList());

  @override
  Stream<List<LocalTrack>> observePendingRemovalTracks() => _dao
      .observePendingRemovalTracks()
      .map((list) => list.map((e) => e.toLocalTrack()).toList());

  @override
  Stream<List<LocalPlaylist>> observePlaylists() =>
      _dao.observePlaylistSummaries();

  @override
  Stream<LocalPlaylist?> observePlaylist(int playlistId) =>
      _dao.observePlaylistSummary(playlistId);

  @override
  Stream<List<LocalTrack>> observePlaylistTracks(int playlistId) => _dao
      .observePlaylistTracks(playlistId)
      .map((list) => list.map((e) => e.toLocalTrack()).toList());

  @override
  Future<LocalTrack?> getTrackByHash(String hash) async {
    return (await _dao.getTrackByHash(hash))?.toLocalTrack();
  }

  @override
  Future<void> syncFromServer({String? targetUrl, bool silent = false}) async {
    final trimmed = targetUrl?.trim() ?? '';
    final baseUrl = trimmed.isEmpty ? getServerUrl() : trimmed;
    if (!silent) {
      _setConnectionState(const ServerChecking());
    }
    try {
      final health = await _apiClient.checkHealth(baseUrl);
      final remoteTracks = await _apiClient.getTracks(baseUrl);
      final remotePlaylists = await _apiClient.getPlaylists(baseUrl);

      final playlistEntities = <PlaylistEntity>[];
      final crossRefs = <PlaylistTrackCrossRef>[];
      for (final playlist in remotePlaylists) {
        final detail = await _apiClient.getPlaylistDetail(baseUrl, playlist.id);
        String? firstCover;
        for (final t in detail.tracks) {
          if (t.coverHash != null && t.coverHash!.trim().isNotEmpty) {
            firstCover = t.coverHash;
            break;
          }
        }
        playlistEntities.add(
          PlaylistEntity(
            id: detail.id,
            name: detail.name,
            trackCount: detail.tracks.length,
            createdAt: detail.createdAt,
            coverHash: firstCover,
          ),
        );
        for (var i = 0; i < detail.tracks.length; i++) {
          crossRefs.add(
            PlaylistTrackCrossRef(
              playlistId: detail.id,
              trackHash: detail.tracks[i].hash,
              position: i,
            ),
          );
        }
      }

      final existingLocal = await _dao.getAllTracks();
      final reconcileResult = TrackReconciler.reconcile(
        existingLocal: existingLocal,
        remoteTracks: remoteTracks,
        hasLocalAudioFile: (entity) =>
            entity.isDownloaded &&
            _fileStore.hasTrackFile(
              entity.hash,
              preferredPath: entity.localFilePath,
            ),
      );
      await _dao.applyTrackReconcile(
        reconcileResult.upserts,
        reconcileResult.deletes,
      );
      await _dao.replaceAllPlaylistsAndRefs(playlistEntities, crossRefs);
      await _downloadManager.cleanupOrphanCovers();

      _setConnectionState(ServerOnline(health));
    } catch (e) {
      final reason = e.toString().trim().isNotEmpty
          ? e.toString().trim()
          : '无法连接到服务端，已切换至离线模式';
      _setConnectionState(ServerOffline(reason));
      rethrow;
    }
  }

  @override
  void enqueueDownload(String hash) {
    if (!_connectionState.isOnline) return;
    _downloadManager.enqueueDownload(hash);
  }

  @override
  void enqueueDownloads(List<String> hashes) {
    if (!_connectionState.isOnline) return;
    _downloadManager.enqueueDownloads(hashes);
  }

  @override
  void cancelDownload(String hash) {
    _downloadManager.cancelDownload(hash);
  }

  @override
  Future<void> deleteTrackCache(String hash) =>
      _downloadManager.deleteTrackCache(hash);

  @override
  Future<void> deleteAllAudioCache({bool includeArchived = false}) =>
      _downloadManager.deleteAllAudioCache(includeArchived: includeArchived);

  @override
  Future<CacheStorageSummary> getCacheStorageSummary() async {
    final all = await _dao.getAllTracks();
    final downloadedCount = all
        .where((t) => t.isDownloaded && t.syncState == TrackSyncState.synced)
        .length;
    final archivedCount =
        all.where((t) => t.syncState == TrackSyncState.archived).length;
    return CacheStorageSummary(
      downloadedTrackCount: downloadedCount,
      archivedTrackCount: archivedCount,
      audioBytes: _fileStore.totalAudioBytes(),
      coverBytes: _fileStore.totalCoverBytes(),
    );
  }

  @override
  Future<void> deleteRemovedTracksCache(List<String> hashes) async {
    if (hashes.isEmpty) return;
    for (final hash in hashes) {
      final track = await _dao.getTrackByHash(hash);
      await _fileStore.deleteTrackFile(
        hash,
        preferredPath: track?.localFilePath,
      );
    }
    await _dao.deleteTracksByHashes(hashes);
    await _dao.deletePlaylistRefsByTrackHashes(hashes);
    await _downloadManager.cleanupOrphanCovers();
  }

  @override
  Future<void> archiveRemovedTracks(List<String> hashes) async {
    if (hashes.isEmpty) return;
    await _dao.updateTracksSyncState(hashes, TrackSyncState.archived);
    await _dao.deletePlaylistRefsByTrackHashes(hashes);
  }

  @override
  Future<LocalTrack> restoreArchivedTrackToServer(String hash) async {
    _requireOnline('离线状态下无法重新上传归档曲目到服务端');
    final existing = await _dao.getTrackByHash(hash);
    if (existing == null) {
      throw IOExceptionImpl('未找到该归档曲目');
    }
    final audioFile = _fileStore.existingTrackFile(
      hash,
      preferredPath: existing.localFilePath,
    );
    if (audioFile == null) {
      throw IOExceptionImpl('本地缓存音频文件已丢失，无法上传');
    }

    final baseUrl = getServerUrl();
    String? uploadedCoverHash;
    final localCoverHash = existing.coverHash;
    if (localCoverHash != null && localCoverHash.trim().isNotEmpty) {
      final localCoverFile = _fileStore.existingCoverFile(localCoverHash);
      if (localCoverFile != null) {
        try {
          final mime = _fileStore.detectImageMimeType(localCoverFile);
          await _apiClient.uploadCoverFile(
            baseUrl: baseUrl,
            file: localCoverFile,
            mimeType: mime,
            sha256Hash: localCoverHash,
          );
          uploadedCoverHash = localCoverHash;
        } catch (_) {}
      }
    }

    final remoteTrack = await _apiClient.uploadTrack(
      baseUrl: baseUrl,
      file: audioFile,
      hash: existing.hash,
      title: existing.title,
      artist: existing.artist,
      album: existing.album,
      duration: existing.duration,
      bitrate: existing.bitrate,
      sampleRate: existing.sampleRate,
      bitsPerSample: existing.bitsPerSample,
      codec: existing.codec,
      lossless: existing.lossless,
      mimeType: existing.mimeType,
      coverHash: uploadedCoverHash,
    );

    if (existing.lyrics != null && existing.lyrics!.trim().isNotEmpty) {
      try {
        await _apiClient.saveTrackLyrics(
          baseUrl,
          existing.hash,
          existing.lyrics!,
        );
      } catch (_) {}
    }

    final restored = existing.copyWith(
      title: remoteTrack.title,
      artist: remoteTrack.artist,
      album: remoteTrack.album,
      clearAlbum: remoteTrack.album == null,
      duration: remoteTrack.duration,
      bitrate: remoteTrack.bitrate,
      sampleRate: remoteTrack.sampleRate,
      clearSampleRate: remoteTrack.sampleRate == null,
      bitsPerSample: remoteTrack.bitsPerSample,
      clearBitsPerSample: remoteTrack.bitsPerSample == null,
      codec: remoteTrack.codec,
      clearCodec: remoteTrack.codec == null,
      lossless: remoteTrack.lossless,
      clearLossless: remoteTrack.lossless == null,
      mimeType: remoteTrack.mimeType,
      coverHash: remoteTrack.coverHash ?? uploadedCoverHash,
      clearCoverHash: (remoteTrack.coverHash ?? uploadedCoverHash) == null,
      createdAt: remoteTrack.createdAt,
      syncState: TrackSyncState.synced,
      downloadStatus: DownloadStatus.downloaded,
      localFilePath: audioFile.path,
      localFileSize: await audioFile.length(),
    );
    await _dao.upsertTrack(restored);
    return restored.toLocalTrack();
  }

  @override
  Future<LocalTrack> updateTrack(String hash, TrackPatch patch) async {
    _requireOnline('离线状态下无法编辑曲目信息');
    final updated = await _apiClient.updateTrack(getServerUrl(), hash, patch);
    final existing = await _dao.getTrackByHash(hash);
    if (existing == null) {
      throw IOExceptionImpl('本地未找到曲目记录');
    }
    final merged = existing.copyWith(
      title: updated.title,
      artist: updated.artist,
      album: updated.album,
      clearAlbum: updated.album == null,
      sampleRate: updated.sampleRate,
      clearSampleRate: updated.sampleRate == null,
      bitsPerSample: updated.bitsPerSample,
      clearBitsPerSample: updated.bitsPerSample == null,
      codec: updated.codec,
      clearCodec: updated.codec == null,
      lossless: updated.lossless,
      clearLossless: updated.lossless == null,
      coverHash: updated.coverHash,
      clearCoverHash: updated.coverHash == null,
    );
    await _dao.upsertTrack(merged);

    final newCoverHash = updated.coverHash;
    if (merged.isDownloaded &&
        newCoverHash != null &&
        newCoverHash.trim().isNotEmpty &&
        !_fileStore.hasCoverFile(newCoverHash)) {
      try {
        final temp = _fileStore.tempFile('cover_$newCoverHash');
        final res = await _apiClient.downloadFile(
          url: _apiClient.coverUrl(getServerUrl(), newCoverHash),
          targetTempFile: temp,
        );
        if (res.sha256.toLowerCase() == newCoverHash.toLowerCase()) {
          await _fileStore.promoteTempFile(
            temp,
            _fileStore.coverFile(newCoverHash),
          );
        } else if (await temp.exists()) {
          await temp.delete();
        }
      } catch (_) {}
    }
    await _downloadManager.cleanupOrphanCovers();
    return merged.toLocalTrack();
  }

  @override
  Future<String> uploadCover(Uint8List bytes, String mimeType) async {
    _requireOnline('离线状态下无法上传封面');
    final hash = TrackFileStore.sha256Bytes(bytes);
    final info = await _apiClient.uploadCover(
      baseUrl: getServerUrl(),
      bytes: bytes,
      mimeType: mimeType,
      sha256Hash: hash,
    );
    return info.hash;
  }

  @override
  Future<void> deleteTrackFromServer(String hash) async {
    _requireOnline('离线状态下无法删除服务端曲目');
    final existing = await _dao.getTrackByHash(hash);
    await _apiClient.deleteTrack(getServerUrl(), hash);
    _downloadManager.cancelDownload(hash);
    await _fileStore.deleteTrackFile(
      hash,
      preferredPath: existing?.localFilePath,
    );
    await _dao.deleteTrackByHash(hash);
    await _dao.deletePlaylistRefsByTrackHashes([hash]);
    await _downloadManager.cleanupOrphanCovers();
    await _refreshPlaylistsMetadataQuietly();
  }

  @override
  Future<String?> getLyrics(String hash) async {
    final local = await _dao.getTrackByHash(hash);
    if (_connectionState.isOnline &&
        local?.syncState != TrackSyncState.archived) {
      try {
        final lyricsText = await _apiClient.getTrackLyrics(
          getServerUrl(),
          hash,
        );
        await _dao.updateTrackLyrics(hash, lyricsText);
        return lyricsText;
      } catch (_) {}
    }
    return local?.lyrics;
  }

  @override
  Future<void> saveLyrics(String hash, String lyrics) async {
    _requireOnline('离线状态下无法编辑歌词');
    await _apiClient.saveTrackLyrics(getServerUrl(), hash, lyrics);
    await _dao.updateTrackLyrics(hash, lyrics);
  }

  @override
  Future<void> deleteLyrics(String hash) async {
    _requireOnline('离线状态下无法删除歌词');
    await _apiClient.deleteTrackLyrics(getServerUrl(), hash);
    await _dao.updateTrackLyrics(hash, null);
  }

  @override
  Future<List<OnlineLyricsResult>> searchOnlineLyrics(String query) async {
    _requireOnline('离线状态下无法搜索在线歌词');
    return _apiClient.searchOnlineLyrics(query);
  }

  @override
  Future<LocalPlaylist> createPlaylist(String name) async {
    _requireOnline('离线状态下无法创建歌单');
    final created = await _apiClient.createPlaylist(getServerUrl(), name.trim());
    final entity = PlaylistEntity(
      id: created.id,
      name: created.name,
      trackCount: created.trackCount,
      createdAt: created.createdAt,
    );
    await _dao.upsertPlaylist(entity);
    return LocalPlaylist(
      id: entity.id,
      name: entity.name,
      trackCount: entity.trackCount,
      downloadedCount: 0,
      createdAt: entity.createdAt,
    );
  }

  @override
  Future<void> renamePlaylist(int playlistId, String name) async {
    _requireOnline('离线状态下无法重命名歌单');
    final updated = await _apiClient.renamePlaylist(
      getServerUrl(),
      playlistId,
      name.trim(),
    );
    final existing = await _dao.getPlaylistById(playlistId);
    await _dao.upsertPlaylist(
      PlaylistEntity(
        id: updated.id,
        name: updated.name,
        trackCount: updated.trackCount,
        createdAt: updated.createdAt,
        coverHash: existing?.coverHash,
      ),
    );
  }

  @override
  Future<void> deletePlaylist(int playlistId) async {
    _requireOnline('离线状态下无法删除歌单');
    await _apiClient.deletePlaylist(getServerUrl(), playlistId);
    await _dao.deletePlaylistAndRefs(playlistId);
  }

  @override
  Future<BatchPlaylistAddResult> addTracksToPlaylist(
    int playlistId,
    List<String> hashes,
  ) async {
    _requireOnline('离线状态下无法修改歌单');
    var added = 0;
    var skipped = 0;
    var failed = 0;
    PlaylistDetail? lastDetail;

    for (final hash in hashes) {
      try {
        lastDetail = await _apiClient.addTrackToPlaylist(
          getServerUrl(),
          playlistId,
          hash,
        );
        added++;
      } on ApiHttpException catch (e) {
        if (e.statusCode == 409) {
          skipped++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }
    }

    if (lastDetail != null) {
      await _savePlaylistDetailToDb(lastDetail);
    }

    return BatchPlaylistAddResult(
      added: added,
      skippedAlreadyInPlaylist: skipped,
      failed: failed,
    );
  }

  @override
  Future<void> removeTrackFromPlaylist(int playlistId, String hash) async {
    _requireOnline('离线状态下无法修改歌单');
    await _apiClient.removeTrackFromPlaylist(getServerUrl(), playlistId, hash);
    final detail = await _apiClient.getPlaylistDetail(getServerUrl(), playlistId);
    await _savePlaylistDetailToDb(detail);
  }

  @override
  Future<void> reorderPlaylistTracks(int playlistId, List<String> hashes) async {
    _requireOnline('离线状态下无法调整歌单顺序');
    final detail = await _apiClient.reorderPlaylistTracks(
      getServerUrl(),
      playlistId,
      hashes,
    );
    await _savePlaylistDetailToDb(detail);
  }

  @override
  Uri? resolveAudioUri(LocalTrack track) {
    final localFile = _fileStore.existingTrackFile(
      track.hash,
      preferredPath: track.localFilePath,
    );
    if (localFile != null) {
      return Uri.file(localFile.path);
    }
    if (!_connectionState.isOnline || track.isArchived) {
      return null;
    }
    return Uri.parse(_apiClient.streamUrl(getServerUrl(), track.hash));
  }

  @override
  CoverSource? resolveCoverSource(String? coverHash) {
    if (coverHash == null || coverHash.trim().isEmpty) return null;
    final localFile = _fileStore.existingCoverFile(coverHash);
    if (localFile != null) return LocalCoverFile(localFile);
    return RemoteCoverUrl(_apiClient.coverUrl(getServerUrl(), coverHash));
  }

  void _requireOnline([String message = '当前处于离线状态，无法执行编辑操作']) {
    if (!_connectionState.isOnline) {
      throw OfflineModeException(message);
    }
  }

  Future<void> _savePlaylistDetailToDb(PlaylistDetail detail) async {
    String? firstCover;
    for (final t in detail.tracks) {
      if (t.coverHash != null && t.coverHash!.trim().isNotEmpty) {
        firstCover = t.coverHash;
        break;
      }
    }
    final entity = PlaylistEntity(
      id: detail.id,
      name: detail.name,
      trackCount: detail.tracks.length,
      createdAt: detail.createdAt,
      coverHash: firstCover,
    );
    final refs = <PlaylistTrackCrossRef>[
      for (var i = 0; i < detail.tracks.length; i++)
        PlaylistTrackCrossRef(
          playlistId: detail.id,
          trackHash: detail.tracks[i].hash,
          position: i,
        ),
    ];
    await _dao.replacePlaylistDetail(entity, refs);
  }

  Future<void> _refreshPlaylistsMetadataQuietly() async {
    try {
      final baseUrl = getServerUrl();
      final remotePlaylists = await _apiClient.getPlaylists(baseUrl);
      final entities = <PlaylistEntity>[];
      final refs = <PlaylistTrackCrossRef>[];
      for (final p in remotePlaylists) {
        final detail = await _apiClient.getPlaylistDetail(baseUrl, p.id);
        String? firstCover;
        for (final t in detail.tracks) {
          if (t.coverHash != null && t.coverHash!.trim().isNotEmpty) {
            firstCover = t.coverHash;
            break;
          }
        }
        entities.add(
          PlaylistEntity(
            id: detail.id,
            name: detail.name,
            trackCount: detail.tracks.length,
            createdAt: detail.createdAt,
            coverHash: firstCover,
          ),
        );
        for (var i = 0; i < detail.tracks.length; i++) {
          refs.add(
            PlaylistTrackCrossRef(
              playlistId: detail.id,
              trackHash: detail.tracks[i].hash,
              position: i,
            ),
          );
        }
      }
      await _dao.replaceAllPlaylistsAndRefs(entities, refs);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _connectionController.close();
  }
}
