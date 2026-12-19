import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/models/music_models.dart';
import '../../data/repository/music_repository.dart';
import '../../player/player_controller.dart';
import '../components/music_dialogs.dart';

class PlaylistDetailUiState {
  const PlaylistDetailUiState({
    this.playlist,
    this.tracks = const [],
    this.isOnline = false,
    this.downloadProgress = const {},
    this.isMutating = false,
  });

  final LocalPlaylist? playlist;
  final List<LocalTrack> tracks;
  final bool isOnline;
  final Map<String, double> downloadProgress;
  final bool isMutating;

  PlaylistDetailUiState copyWith({
    LocalPlaylist? playlist,
    bool clearPlaylist = false,
    List<LocalTrack>? tracks,
    bool? isOnline,
    Map<String, double>? downloadProgress,
    bool? isMutating,
  }) {
    return PlaylistDetailUiState(
      playlist: clearPlaylist ? null : (playlist ?? this.playlist),
      tracks: tracks ?? this.tracks,
      isOnline: isOnline ?? this.isOnline,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      isMutating: isMutating ?? this.isMutating,
    );
  }
}

class PlaylistDetailController extends ChangeNotifier {
  PlaylistDetailController({
    required this._playlistId,
    required MusicRepository repository,
    required this._playerController,
  })  : _repository = repository,
        _state = PlaylistDetailUiState(
          isOnline: repository.currentConnectionState.isOnline,
          downloadProgress: repository.currentDownloadProgress,
        ) {
    _subs.add(
      _repository.observePlaylist(_playlistId).listen((playlist) {
        _update(
          _state.copyWith(
            playlist: playlist,
            clearPlaylist: playlist == null,
          ),
        );
      }),
    );
    _subs.add(
      _repository.observePlaylistTracks(_playlistId).listen((tracks) {
        _update(_state.copyWith(tracks: tracks));
      }),
    );
    _subs.add(
      _repository.connectionStateStream.listen((connState) {
        _update(_state.copyWith(isOnline: connState.isOnline));
      }),
    );
    _subs.add(
      _repository.downloadProgressStream.listen((progress) {
        _update(_state.copyWith(downloadProgress: progress));
      }),
    );
  }

  final int _playlistId;
  final MusicRepository _repository;
  final PlayerController _playerController;

  PlaylistDetailUiState _state;
  PlaylistDetailUiState get state => _state;

  final StreamController<String> _messagesController =
      StreamController<String>.broadcast();
  Stream<String> get messages => _messagesController.stream;

  final StreamController<void> _deletedController =
      StreamController<void>.broadcast();
  Stream<void> get deletedEvent => _deletedController.stream;

  final List<StreamSubscription<dynamic>> _subs = [];
  bool _disposed = false;

  void _update(PlaylistDetailUiState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void _emitMessage(String msg) {
    if (!_disposed && !_messagesController.isClosed) {
      _messagesController.add(msg);
    }
  }

  void downloadTrack(String hash) {
    if (!_state.isOnline) {
      _emitMessage('当前处于离线状态，无法下载曲目');
      return;
    }
    _repository.enqueueDownload(hash);
  }

  void cancelDownload(String hash) {
    _repository.cancelDownload(hash);
  }

  void downloadAllUndownloaded() {
    if (!_state.isOnline) {
      _emitMessage('当前处于离线状态，无法下载曲目');
      return;
    }
    final targets =
        _state.tracks.where((t) => !t.isDownloaded).map((t) => t.hash).toList();
    if (targets.isEmpty) {
      _emitMessage('该歌单全部曲目已下载');
      return;
    }
    _repository.enqueueDownloads(targets);
    _emitMessage('已开始下载 ${targets.length} 首曲目');
  }

  Future<void> deleteTrackCache(String hash) async {
    try {
      await _repository.deleteTrackCache(hash);
      _emitMessage('已删除本地缓存');
    } catch (e) {
      _emitMessage(e.toString());
    }
  }

  Future<void> renamePlaylist(String newName) async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.renamePlaylist(_playlistId, newName);
      _emitMessage('已重命名歌单');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> deletePlaylist() async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.deletePlaylist(_playlistId);
      _emitMessage('已删除歌单');
      if (!_disposed && !_deletedController.isClosed) {
        _deletedController.add(null);
      }
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> removeTrackFromPlaylist(String hash) async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.removeTrackFromPlaylist(_playlistId, hash);
      _emitMessage('已从歌单移除');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> saveTrackOrder(List<String> orderedHashes) async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.reorderPlaylistTracks(_playlistId, orderedHashes);
      _emitMessage('已更新歌单顺序');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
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
      _playerController.syncUpdatedTrack(updated);
      _emitMessage('已保存曲目信息');
    } catch (e) {
      _emitMessage(e.toString());
    } finally {
      _update(_state.copyWith(isMutating: false));
    }
  }

  Future<void> deleteTrackFromServer(String hash) async {
    _update(_state.copyWith(isMutating: true));
    try {
      await _repository.deleteTrackFromServer(hash);
      await _playerController.removeTracksByHashes({hash});
      _emitMessage('已从服务端音乐库删除');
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
    unawaited(_deletedController.close());
    super.dispose();
  }
}
