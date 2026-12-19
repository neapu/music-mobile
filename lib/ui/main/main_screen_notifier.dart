import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/models/music_models.dart';
import '../../data/repository/music_repository.dart';
import '../components/music_dialogs.dart';

enum LibraryFilter {
  all,
  downloaded,
  archived,
}

class MainUiState {
  const MainUiState({
    this.serverUrl = '',
    this.connectionState = const ServerIdle(),
    this.isRefreshing = false,
    this.isMutating = false,
    this.searchQuery = '',
    this.libraryFilter = LibraryFilter.all,
    this.syncedTracks = const [],
    this.downloadedTracks = const [],
    this.archivedTracks = const [],
    this.pendingRemovalTracks = const [],
    this.playlists = const [],
    this.downloadProgress = const {},
    this.restoringHashes = const {},
    this.cacheSummary = const CacheStorageSummary(),
  });

  final String serverUrl;
  final ServerConnectionState connectionState;
  final bool isRefreshing;
  final bool isMutating;
  final String searchQuery;
  final LibraryFilter libraryFilter;
  final List<LocalTrack> syncedTracks;
  final List<LocalTrack> downloadedTracks;
  final List<LocalTrack> archivedTracks;
  final List<LocalTrack> pendingRemovalTracks;
  final List<LocalPlaylist> playlists;
  final Map<String, double> downloadProgress;
  final Set<String> restoringHashes;
  final CacheStorageSummary cacheSummary;

  bool get isOnline => connectionState.isOnline;

  List<LocalTrack> get visibleTracks {
    final source = switch (libraryFilter) {
      LibraryFilter.all => syncedTracks,
      LibraryFilter.downloaded => downloadedTracks,
      LibraryFilter.archived => archivedTracks,
    };
    final keyword = searchQuery.trim().toLowerCase();
    if (keyword.isEmpty) return source;
    return source.where((track) {
      return track.title.toLowerCase().contains(keyword) ||
          track.artist.toLowerCase().contains(keyword) ||
          (track.album?.toLowerCase().contains(keyword) ?? false);
    }).toList();
  }

  MainUiState copyWith({
    String? serverUrl,
    ServerConnectionState? connectionState,
    bool? isRefreshing,
    bool? isMutating,
    String? searchQuery,
    LibraryFilter? libraryFilter,
    List<LocalTrack>? syncedTracks,
    List<LocalTrack>? downloadedTracks,
    List<LocalTrack>? archivedTracks,
    List<LocalTrack>? pendingRemovalTracks,
    List<LocalPlaylist>? playlists,
    Map<String, double>? downloadProgress,
    Set<String>? restoringHashes,
    CacheStorageSummary? cacheSummary,
  }) {
    return MainUiState(
      serverUrl: serverUrl ?? this.serverUrl,
      connectionState: connectionState ?? this.connectionState,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isMutating: isMutating ?? this.isMutating,
      searchQuery: searchQuery ?? this.searchQuery,
      libraryFilter: libraryFilter ?? this.libraryFilter,
      syncedTracks: syncedTracks ?? this.syncedTracks,
      downloadedTracks: downloadedTracks ?? this.downloadedTracks,
      archivedTracks: archivedTracks ?? this.archivedTracks,
      pendingRemovalTracks: pendingRemovalTracks ?? this.pendingRemovalTracks,
      playlists: playlists ?? this.playlists,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      restoringHashes: restoringHashes ?? this.restoringHashes,
      cacheSummary: cacheSummary ?? this.cacheSummary,
    );
  }
}

class MainScreenController extends ChangeNotifier {
  MainScreenController({
    required MusicRepository repository,
    bool autoRefresh = true,
    this._onTrackUpdated,
    this._onTracksRemoved,
  })  : _repository = repository,
        _state = MainUiState(
          serverUrl: repository.getServerUrl(),
          connectionState: repository.currentConnectionState,
          downloadProgress: repository.currentDownloadProgress,
        ) {
    _bindStreams();
    if (autoRefresh) {
      unawaited(refreshAll());
    }
  }

  final MusicRepository _repository;
  final void Function(LocalTrack updated)? _onTrackUpdated;
  final FutureOr<void> Function(Set<String> hashes)? _onTracksRemoved;

  MainUiState _state;
  MainUiState get state => _state;

  final StreamController<String> _messagesController =
      StreamController<String>.broadcast();
  Stream<String> get messages => _messagesController.stream;

  final List<StreamSubscription<dynamic>> _subs = [];
  bool _syncInFlight = false;
  int _syncToken = 0;
  bool _disposed = false;

  void _bindStreams() {
    _subs.add(
      _repository.connectionStateStream.listen((connState) {
        _update(
          _state.copyWith(
            connectionState: connState,
            isRefreshing: _syncInFlight || connState is ServerChecking,
          ),
        );
      }),
    );
    _subs.add(
      _repository.downloadProgressStream.listen((progress) {
        _update(_state.copyWith(downloadProgress: progress));
      }),
    );
    _subs.add(
      _repository.observeSyncedTracks().listen((tracks) {
        _update(_state.copyWith(syncedTracks: tracks));
      }),
    );
    _subs.add(
      _repository.observeDownloadedSyncedTracks().listen((tracks) {
        _update(_state.copyWith(downloadedTracks: tracks));
        unawaited(_refreshCacheSummaryInternal());
      }),
    );
    _subs.add(
      _repository.observeArchivedTracks().listen((tracks) {
        _update(_state.copyWith(archivedTracks: tracks));
        unawaited(_refreshCacheSummaryInternal());
      }),
    );
    _subs.add(
      _repository.observePendingRemovalTracks().listen((tracks) {
        _update(_state.copyWith(pendingRemovalTracks: tracks));
      }),
    );
    _subs.add(
      _repository.observePlaylists().listen((playlists) {
        _update(_state.copyWith(playlists: playlists));
      }),
    );
  }

  void _update(MainUiState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void _emitMessage(String msg) {
    if (!_disposed && !_messagesController.isClosed) {
      _messagesController.add(msg);
    }
  }

  void onServerUrlChange(String newUrl) {
    _update(_state.copyWith(serverUrl: newUrl));
  }

  void onSearchQueryChange(String query) {
    _update(_state.copyWith(searchQuery: query));
  }

  void onLibraryFilterChange(LibraryFilter filter) {
    _update(_state.copyWith(libraryFilter: filter));
  }

  Future<String> saveServerUrl() async {
    final normalized = await _repository.saveServerUrl(_state.serverUrl);
    _update(_state.copyWith(serverUrl: normalized));
    return normalized;
  }

  void onPermissionDenied(String message) {
    _syncToken++;
    _syncInFlight = false;
    _repository.markOffline(message);
    _update(_state.copyWith(isRefreshing: false));
  }

  Future<void> refreshAll({bool silent = false}) async {
    if (silent && (_syncInFlight || _state.isMutating)) return;
    final trimmed = _state.serverUrl.trim();
    final targetUrl = trimmed.isEmpty ? _repository.getServerUrl() : trimmed;

    final token = ++_syncToken;
    _syncInFlight = true;
    if (!silent) {
      _update(_state.copyWith(isRefreshing: true));
    }
    try {
      await _repository.syncFromServer(targetUrl: targetUrl, silent: silent);
      if (token == _syncToken) {
        await _refreshCacheSummaryInternal();
      }
    } catch (_) {
      // Repository already transitions connectionState to ServerOffline.
    } finally {
      if (token == _syncToken) {
        _syncInFlight = false;
        if (!silent) {
          _update(
            _state.copyWith(
              isRefreshing: _state.connectionState is ServerChecking,
            ),
          );
        }
      }
    }
  }

  Future<void> refreshCacheSummary() => _refreshCacheSummaryInternal();

  Future<void> _refreshCacheSummaryInternal() async {
    try {
      final summary = await _repository.getCacheStorageSummary();
      _update(_state.copyWith(cacheSummary: summary));
    } catch (_) {}
  }

  void downloadTrack(String hash) {
    if (!_state.isOnline) {
      _emitMessage('当前处于离线状态，无法下载曲目');
      return;
    }
    _repository.enqueueDownload(hash);
  }

  void downloadTracks(List<String> hashes) {
    if (!_state.isOnline) {
      _emitMessage('当前处于离线状态，无法下载曲目');
      return;
    }
    if (hashes.isEmpty) return;
    _repository.enqueueDownloads(hashes);
    _emitMessage('已将 ${hashes.length} 首曲目加入下载队列');
  }

  void cancelDownload(String hash) {
    _repository.cancelDownload(hash);
  }

  Future<void> deleteTrackCache(String hash) => deleteTracksCache([hash]);

  Future<void> deleteTracksCache(List<String> hashes) async {
    if (hashes.isEmpty) return;
    _update(_state.copyWith(isMutating: true));
    final removedArchivedOrOffline = <String>{};
    final isOnline = _state.isOnline;
    try {
      for (final hash in hashes) {
        final track = await _repository.getTrackByHash(hash);
        await _repository.deleteTrackCache(hash);
        if (track != null && (track.isArchived || !isOnline)) {
          removedArchivedOrOffline.add(hash);
        }
      }
      if (removedArchivedOrOffline.isNotEmpty) {
        await _onTracksRemoved?.call(removedArchivedOrOffline);
      }
      await _refreshCacheSummaryInternal();
      _emitMessage(
        hashes.length == 1
            ? '已删除本地缓存'
            : '已删除 ${hashes.length} 首曲目的本地缓存',
      );
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> deleteAllAudioCache({required bool includeArchived}) async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.deleteAllAudioCache(includeArchived: includeArchived);
      await _refreshCacheSummaryInternal();
      _emitMessage(
        includeArchived
            ? '已清空全部本地音频缓存'
            : '已清理已同步曲目的音频缓存（保留本地归档）',
      );
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> resolveRemovedTracks({
    required List<String> deleteHashes,
    required List<String> archiveHashes,
  }) async {
    _update(_state.copyWith(isMutating: true));
    try {
      if (deleteHashes.isNotEmpty) {
        await _repository.deleteRemovedTracksCache(deleteHashes);
        await _onTracksRemoved?.call(deleteHashes.toSet());
      }
      if (archiveHashes.isNotEmpty) {
        await _repository.archiveRemovedTracks(archiveHashes);
      }
      await _refreshCacheSummaryInternal();
      final msg = (deleteHashes.isNotEmpty && archiveHashes.isNotEmpty)
          ? '已删除 ${deleteHashes.length} 首缓存，${archiveHashes.length} 首已归入本地归档'
          : deleteHashes.isNotEmpty
              ? '已删除 ${deleteHashes.length} 首本地缓存'
              : '已将 ${archiveHashes.length} 首曲目归入「本地归档」';
      _emitMessage(msg);
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> restoreArchivedTrackToServer(String hash) async {
    _update(_state.copyWith(restoringHashes: {..._state.restoringHashes, hash}));
    try {
      final restored = await _repository.restoreArchivedTrackToServer(hash);
      _onTrackUpdated?.call(restored);
      await _refreshCacheSummaryInternal();
      _emitMessage('「${restored.title}」已重新添加到服务端音乐库');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      final next = Set<String>.from(_state.restoringHashes)..remove(hash);
      _update(_state.copyWith(restoringHashes: next));
    }
  }

  Future<void> restoreAllArchivedTracksToServer() async {
    final archived = List<LocalTrack>.from(_state.archivedTracks);
    if (archived.isEmpty) return;
    if (!_state.isOnline) {
      _emitMessage('当前处于离线状态，无法重新上传归档曲目');
      return;
    }
    var success = 0;
    var failed = 0;
    for (final track in archived) {
      _update(
        _state.copyWith(
          restoringHashes: {..._state.restoringHashes, track.hash},
        ),
      );
      try {
        final restored =
            await _repository.restoreArchivedTrackToServer(track.hash);
        _onTrackUpdated?.call(restored);
        success++;
      } catch (_) {
        failed++;
      } finally {
        final next = Set<String>.from(_state.restoringHashes)
          ..remove(track.hash);
        _update(_state.copyWith(restoringHashes: next));
      }
    }
    await _refreshCacheSummaryInternal();
    _emitMessage(
      failed == 0
          ? '已将全部 $success 首归档曲目重新添加到服务端'
          : '已重新添加 $success 首，失败 $failed 首',
    );
  }

  Future<void> updateTrack({
    required String hash,
    required String title,
    required String artist,
    required String? album,
    required CoverEditAction coverAction,
  }) async {
    _update(_state.copyWith(isMutating: true));
    try {
      final String? coverHash;
      switch (coverAction) {
        case CoverKeep():
        case CoverClear():
          coverHash = null;
        case CoverReplace(:final bytes, :final mimeType):
          coverHash = await _repository.uploadCover(bytes, mimeType);
      }
      final patch = TrackPatch(
        title: title,
        artist: artist,
        album: album,
        includeAlbum: true,
        coverHash: coverHash,
        includeCoverHash: coverAction is! CoverKeep,
      );
      final updated = await _repository.updateTrack(hash, patch);
      _onTrackUpdated?.call(updated);
      _emitMessage('已保存曲目信息');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> deleteTracksFromServer(List<String> hashes) async {
    if (hashes.isEmpty) return;
    _update(_state.copyWith(isMutating: true));
    final deleted = <String>{};
    String? lastError;
    for (final hash in hashes) {
      try {
        await _repository.deleteTrackFromServer(hash);
        deleted.add(hash);
      } catch (e) {
        lastError = e.toString();
      }
    }
    if (deleted.isNotEmpty) {
      await _onTracksRemoved?.call(deleted);
      await _refreshCacheSummaryInternal();
    }
    final String msg;
    if (deleted.length == hashes.length) {
      msg = hashes.length == 1
          ? '已从服务端音乐库删除'
          : '已从服务端删除 ${deleted.length} 首曲目';
    } else if (deleted.isEmpty) {
      msg = lastError ?? '删除失败';
    } else {
      msg = '已删除 ${deleted.length}/${hashes.length} 首，部分失败：${lastError ?? ''}';
    }
    _emitMessage(msg);
    _update(_state.copyWith(isMutating: false));
  }

  Future<void> createPlaylist(String name) async {
    _update(_state.copyWith(isMutating: true));
    try {
      final created = await _repository.createPlaylist(name);
      _emitMessage('已创建歌单「${created.name}」');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> renamePlaylist(int playlistId, String name) async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.renamePlaylist(playlistId, name);
      _emitMessage('已重命名歌单');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> deletePlaylist(int playlistId) async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.deletePlaylist(playlistId);
      _emitMessage('已删除歌单');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> addTracksToPlaylist(
    LocalPlaylist playlist,
    List<String> hashes,
  ) async {
    if (hashes.isEmpty) return;
    _update(_state.copyWith(isMutating: true));
    try {
      final result = await _repository.addTracksToPlaylist(playlist.id, hashes);
      final String msg;
      if (hashes.length == 1) {
        if (result.added == 1) {
          msg = '已添加到「${playlist.name}」';
        } else if (result.skippedAlreadyInPlaylist == 1) {
          msg = '该曲目已在「${playlist.name}」中';
        } else {
          msg = '添加到歌单失败';
        }
      } else {
        final parts = <String>[
          if (result.added > 0) '成功添加 ${result.added} 首',
          if (result.skippedAlreadyInPlaylist > 0)
            '${result.skippedAlreadyInPlaylist} 首已在歌单中',
          if (result.failed > 0) '${result.failed} 首失败',
        ];
        msg = '「${playlist.name}」：${parts.join('，')}';
      }
      _emitMessage(msg);
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    unawaited(_messagesController.close());
    super.dispose();
  }
}
