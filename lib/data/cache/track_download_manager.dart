import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';

import '../api/music_api_client.dart';
import '../config/app_config_store.dart';
import '../db/music_dao.dart';
import '../models/music_models.dart';
import 'track_file_store.dart';

class DownloadErrorEvent {
  const DownloadErrorEvent({
    required this.hash,
    required this.title,
    required this.message,
  });

  final String hash;
  final String title;
  final String message;
}

class TrackDownloadManager {
  TrackDownloadManager({
    required this._dao,
    required this._apiClient,
    required this._configStore,
    required this._fileStore,
    this.maxConcurrentDownloads = 2,
  });

  final MusicDao _dao;
  final MusicApiClient _apiClient;
  final AppConfigStore _configStore;
  final TrackFileStore _fileStore;
  final int maxConcurrentDownloads;

  final Queue<String> _pendingQueue = Queue<String>();
  final Set<String> _enqueuedOrActive = <String>{};
  final Map<String, CancelToken> _activeTokens = <String, CancelToken>{};
  final Map<String, double> _progressMap = <String, double>{};
  int _activeCount = 0;

  final StreamController<Map<String, double>> _progressController =
      StreamController<Map<String, double>>.broadcast();
  final StreamController<DownloadErrorEvent> _errorController =
      StreamController<DownloadErrorEvent>.broadcast();

  Map<String, double> get currentProgress => Map.unmodifiable(_progressMap);
  Stream<Map<String, double>> get progressStream => _progressController.stream;
  Stream<DownloadErrorEvent> get errors => _errorController.stream;

  void enqueueDownload(String hash) => enqueueDownloads([hash]);

  void enqueueDownloads(List<String> hashes) {
    final seen = <String>{};
    for (final hash in hashes) {
      if (!seen.add(hash)) continue;
      if (_enqueuedOrActive.contains(hash)) continue;
      _enqueuedOrActive.add(hash);
      unawaited(_prepareAndQueue(hash));
    }
  }

  Future<void> _prepareAndQueue(String hash) async {
    try {
      final track = await _dao.getTrackByHash(hash);
      if (track == null) {
        _enqueuedOrActive.remove(hash);
        return;
      }
      if (track.isDownloaded &&
          _fileStore.hasTrackFile(hash, preferredPath: track.localFilePath)) {
        _enqueuedOrActive.remove(hash);
        return;
      }
      await _dao.updateDownloadStatus(hash, DownloadStatus.queued);
      _setProgress(hash, 0.0);
      _pendingQueue.addLast(hash);
      _pumpQueue();
    } catch (_) {
      _enqueuedOrActive.remove(hash);
    }
  }

  void _pumpQueue() {
    while (_activeCount < maxConcurrentDownloads && _pendingQueue.isNotEmpty) {
      final hash = _pendingQueue.removeFirst();
      if (!_enqueuedOrActive.contains(hash)) continue;
      _activeCount++;
      final token = CancelToken();
      _activeTokens[hash] = token;
      unawaited(_runSingleDownload(hash, token));
    }
  }

  Future<void> _runSingleDownload(String hash, CancelToken token) async {
    try {
      await _downloadSingleTrack(hash, token);
    } finally {
      _activeTokens.remove(hash);
      _enqueuedOrActive.remove(hash);
      _removeProgress(hash);
      _activeCount--;
      _pumpQueue();
    }
  }

  void cancelDownload(String hash) {
    _enqueuedOrActive.remove(hash);
    _pendingQueue.remove(hash);
    final token = _activeTokens.remove(hash);
    if (token != null && !token.isCancelled) {
      token.cancel('Cancelled by user');
    }
    _removeProgress(hash);
    unawaited(_resetStatusIfNotDownloaded(hash));
  }

  Future<void> _resetStatusIfNotDownloaded(String hash) async {
    final current = await _dao.getTrackByHash(hash);
    if (current != null &&
        !_fileStore.hasTrackFile(hash, preferredPath: current.localFilePath)) {
      await _dao.updateDownloadStatus(hash, DownloadStatus.notDownloaded);
    }
  }

  Future<void> deleteTrackCache(String hash) async {
    cancelDownload(hash);
    final track = await _dao.getTrackByHash(hash);
    await _fileStore.deleteTrackFile(hash, preferredPath: track?.localFilePath);
    if (track != null) {
      if (track.syncState == TrackSyncState.synced) {
        await _dao.clearTrackDownload(hash);
      } else {
        await _dao.deleteTrackByHash(hash);
      }
    }
    await cleanupOrphanCovers();
  }

  Future<void> deleteAllAudioCache({bool includeArchived = false}) async {
    _pendingQueue.clear();
    _enqueuedOrActive.clear();
    for (final token in _activeTokens.values) {
      if (!token.isCancelled) token.cancel('Cleared all cache');
    }
    _activeTokens.clear();
    _progressMap.clear();
    _emitProgress();

    final allTracks = await _dao.getAllTracks();
    for (final track in allTracks) {
      if (!includeArchived && track.syncState == TrackSyncState.archived) {
        continue;
      }
      if (track.isDownloaded ||
          _fileStore.hasTrackFile(
            track.hash,
            preferredPath: track.localFilePath,
          )) {
        await _fileStore.deleteTrackFile(
          track.hash,
          preferredPath: track.localFilePath,
        );
        if (track.syncState == TrackSyncState.synced) {
          await _dao.clearTrackDownload(track.hash);
        } else {
          await _dao.deleteTrackByHash(track.hash);
        }
      }
    }
    await cleanupOrphanCovers();
  }

  Future<void> cleanupOrphanCovers() async {
    final referenced =
        (await _dao.getReferencedDownloadedCoverHashes()).toSet();
    await _fileStore.cleanupOrphanCovers(referenced);
  }

  Future<void> _downloadSingleTrack(String hash, CancelToken token) async {
    final track = await _dao.getTrackByHash(hash);
    if (track == null) return;

    final baseUrl = _configStore.getServerUrl();
    final tempAudio = _fileStore.tempFile('track_$hash');

    await _dao.updateDownloadStatus(hash, DownloadStatus.downloading);
    try {
      var lastEmitMs = 0;
      final result = await _apiClient.downloadFile(
        url: _apiClient.streamUrl(baseUrl, hash),
        targetTempFile: tempAudio,
        cancelToken: token,
        onProgress: (downloaded, total) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastEmitMs >= 120 || (total > 0 && downloaded >= total)) {
            lastEmitMs = now;
            final fraction =
                total > 0 ? (downloaded / total).clamp(0.0, 1.0) : 0.0;
            _setProgress(hash, fraction);
          }
        },
      );

      if (result.sha256.toLowerCase() != hash.toLowerCase()) {
        if (await tempAudio.exists()) await tempAudio.delete();
        throw IOExceptionImpl('音频校验失败（SHA-256 不匹配）');
      }

      final targetMime = (result.contentType?.isNotEmpty ?? false)
          ? result.contentType!
          : track.mimeType;
      final finalFile = await _fileStore.promoteTempFile(
        tempAudio,
        _fileStore.trackFileForMime(hash, targetMime),
      );

      // Best-effort cover persistence for offline playback & archive re-upload
      final coverHash = track.coverHash;
      if (coverHash != null &&
          coverHash.trim().isNotEmpty &&
          !_fileStore.hasCoverFile(coverHash)) {
        try {
          final tempCover = _fileStore.tempFile('cover_$coverHash');
          final coverResult = await _apiClient.downloadFile(
            url: _apiClient.coverUrl(baseUrl, coverHash),
            targetTempFile: tempCover,
          );
          if (coverResult.sha256.toLowerCase() == coverHash.toLowerCase()) {
            await _fileStore.promoteTempFile(
              tempCover,
              _fileStore.coverFile(coverHash),
            );
          } else if (await tempCover.exists()) {
            await tempCover.delete();
          }
        } catch (_) {}
      }

      // Best-effort lyrics caching for offline playback
      try {
        final lyrics = await _apiClient.getTrackLyrics(baseUrl, hash);
        await _dao.updateTrackLyrics(hash, lyrics);
      } catch (_) {}

      await _dao.markTrackDownloaded(
        hash: hash,
        localFilePath: finalFile.path,
        localFileSize: await finalFile.length(),
        downloadedAt: DateTime.now().millisecondsSinceEpoch,
      );
    } on DioException catch (e) {
      if (await tempAudio.exists()) {
        try {
          await tempAudio.delete();
        } catch (_) {}
      }
      if (e.type == DioExceptionType.cancel) {
        await _resetStatusIfNotDownloaded(hash);
        return;
      }
      await _dao.updateDownloadStatus(hash, DownloadStatus.failed);
      if (!_errorController.isClosed) {
        _errorController.add(
          DownloadErrorEvent(
            hash: hash,
            title: track.title,
            message: e.message ?? '下载失败',
          ),
        );
      }
    } catch (e) {
      if (await tempAudio.exists()) {
        try {
          await tempAudio.delete();
        } catch (_) {}
      }
      await _dao.updateDownloadStatus(hash, DownloadStatus.failed);
      if (!_errorController.isClosed) {
        _errorController.add(
          DownloadErrorEvent(
            hash: hash,
            title: track.title,
            message: e.toString(),
          ),
        );
      }
    }
  }

  void _setProgress(String hash, double value) {
    _progressMap[hash] = value;
    _emitProgress();
  }

  void _removeProgress(String hash) {
    if (_progressMap.remove(hash) != null) {
      _emitProgress();
    }
  }

  void _emitProgress() {
    if (!_progressController.isClosed) {
      _progressController.add(Map.unmodifiable(_progressMap));
    }
  }

  Future<void> dispose() async {
    for (final token in _activeTokens.values) {
      if (!token.isCancelled) token.cancel('Disposed');
    }
    _activeTokens.clear();
    await _progressController.close();
    await _errorController.close();
  }
}
