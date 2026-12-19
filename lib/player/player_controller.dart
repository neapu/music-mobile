import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/models/music_models.dart';
import '../data/repository/music_repository.dart';
import 'audio_handler.dart';
import 'lrc_parser.dart';

class PlayerUiState {
  const PlayerUiState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.playMode = PlayMode.listLoop,
    this.stopAfterCurrent = false,
    this.isPlayingLocalFile = false,
    this.rawLyrics = '',
    this.parsedLyrics = ParsedLyrics.empty,
    this.isLoadingLyrics = false,
    this.lyricsError,
  });

  final List<LocalTrack> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isBuffering;
  final int positionMs;
  final int durationMs;
  final PlayMode playMode;
  final bool stopAfterCurrent;
  final bool isPlayingLocalFile;
  final String rawLyrics;
  final ParsedLyrics parsedLyrics;
  final bool isLoadingLyrics;
  final String? lyricsError;

  LocalTrack? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length)
          ? queue[currentIndex]
          : null;

  PlayerUiState copyWith({
    List<LocalTrack>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isBuffering,
    int? positionMs,
    int? durationMs,
    PlayMode? playMode,
    bool? stopAfterCurrent,
    bool? isPlayingLocalFile,
    String? rawLyrics,
    ParsedLyrics? parsedLyrics,
    bool? isLoadingLyrics,
    String? lyricsError,
    bool clearLyricsError = false,
  }) {
    return PlayerUiState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      playMode: playMode ?? this.playMode,
      stopAfterCurrent: stopAfterCurrent ?? this.stopAfterCurrent,
      isPlayingLocalFile: isPlayingLocalFile ?? this.isPlayingLocalFile,
      rawLyrics: rawLyrics ?? this.rawLyrics,
      parsedLyrics: parsedLyrics ?? this.parsedLyrics,
      isLoadingLyrics: isLoadingLyrics ?? this.isLoadingLyrics,
      lyricsError: clearLyricsError ? null : (lyricsError ?? this.lyricsError),
    );
  }
}

class PlayerController extends ChangeNotifier {
  PlayerController({
    required this._repository,
    required this._engine,
  }) {
    _stateSub = _engine.stateStream.listen(_handleEngineState);
    _errorSub = _engine.errorStream.listen(_handleEngineError);
    _autoTransSub = _engine.autoTransitionStream.listen(_handleAutoTransition);
  }

  final MusicRepository _repository;
  final AudioPlaybackEngine _engine;

  PlayerUiState _state = const PlayerUiState();
  PlayerUiState get state => _state;

  final StreamController<String> _messageController =
      StreamController<String>.broadcast();
  Stream<String> get messages => _messageController.stream;

  StreamSubscription<PlaybackEngineEvent>? _stateSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<int>? _autoTransSub;

  String? _loadedLyricsHash;
  int _lyricsRequestId = 0;

  void _update(PlayerUiState next) {
    _state = next;
    notifyListeners();
  }

  void _emitMessage(String msg) {
    if (!_messageController.isClosed) {
      _messageController.add(msg);
    }
  }

  void _handleEngineState(PlaybackEngineEvent event) {
    final track = (event.currentIndex >= 0 &&
            event.currentIndex < _state.queue.length)
        ? _state.queue[event.currentIndex]
        : null;
    final fallbackDuration =
        track != null ? (track.duration * 1000).round().clamp(0, 1 << 60) : 0;
    final actualDuration = event.durationMs > 0
        ? event.durationMs
        : (_state.durationMs > 0 ? _state.durationMs : fallbackDuration);
    final indexChanged = event.currentIndex != _state.currentIndex;

    _update(
      _state.copyWith(
        currentIndex: track != null ? event.currentIndex : _state.currentIndex,
        isPlaying: event.isPlaying,
        isBuffering: event.isBuffering,
        positionMs: event.positionMs,
        durationMs: indexChanged
            ? (event.durationMs > 0 ? event.durationMs : fallbackDuration)
            : actualDuration,
        isPlayingLocalFile: event.currentUri?.scheme == 'file',
        stopAfterCurrent: event.isCompleted ? false : _state.stopAfterCurrent,
      ),
    );

    if (track != null && track.hash != _loadedLyricsHash) {
      unawaited(loadLyricsForTrack(track.hash));
    }
  }

  void _handleAutoTransition(int newIndex) {
    if (_state.stopAfterCurrent) {
      _update(_state.copyWith(stopAfterCurrent: false, isPlaying: false));
    }
    if (newIndex >= 0 && newIndex < _state.queue.length) {
      final track = _state.queue[newIndex];
      if (track.hash != _loadedLyricsHash) {
        unawaited(loadLyricsForTrack(track.hash));
      }
    }
  }

  void _handleEngineError(String error) {
    final track = _state.currentTrack;
    final isOnline = _repository.currentConnectionState.isOnline;
    final msg = (!isOnline && track != null && !track.isDownloaded)
        ? '当前处于离线状态，「${track.title}」未下载，无法播放'
        : '播放「${track?.title ?? "曲目"}」失败：$error';
    _update(_state.copyWith(isPlaying: false, isBuffering: false));
    _emitMessage(msg);
  }

  Future<void> playFromList(List<LocalTrack> tracks, int startIndex) async {
    if (tracks.isEmpty || startIndex < 0 || startIndex >= tracks.length) return;
    final clicked = tracks[startIndex];
    final clickedUri = _repository.resolveAudioUri(clicked);
    if (clickedUri == null) {
      _emitMessage('当前处于离线状态，「${clicked.title}」未下载，无法播放');
      return;
    }

    final playablePairs = <(LocalTrack, Uri)>[];
    for (final track in tracks) {
      final uri = _repository.resolveAudioUri(track);
      if (uri != null) {
        playablePairs.add((track, uri));
      }
    }
    if (playablePairs.isEmpty) {
      _emitMessage('当前列表暂无可播放的曲目');
      return;
    }

    final foundIdx = playablePairs.indexWhere((e) => e.$1.hash == clicked.hash);
    final targetIndex = foundIdx < 0 ? 0 : foundIdx;
    final queueTracks = playablePairs.map((e) => e.$1).toList();
    final entries =
        playablePairs.map((pair) => _buildEntry(pair.$1, pair.$2)).toList();

    final skippedCount = tracks.length - queueTracks.length;
    if (skippedCount > 0 && !_repository.currentConnectionState.isOnline) {
      _emitMessage('离线模式：已自动跳过 $skippedCount 首未下载曲目');
    }

    _update(
      _state.copyWith(
        queue: queueTracks,
        currentIndex: targetIndex,
        positionMs: 0,
        durationMs: (clicked.duration * 1000).round().clamp(0, 1 << 60),
        isPlayingLocalFile: clickedUri.scheme == 'file',
        stopAfterCurrent: false,
      ),
    );

    try {
      await _engine.setQueueAndPlay(entries, targetIndex, _state.playMode);
    } catch (e) {
      _emitMessage('播放失败：$e');
    }
    unawaited(loadLyricsForTrack(clicked.hash));
  }

  Future<void> playAtQueueIndex(int index) async {
    if (index < 0 || index >= _state.queue.length) return;
    final track = _state.queue[index];
    if (_repository.resolveAudioUri(track) == null) {
      _emitMessage('当前处于离线状态，「${track.title}」未下载，无法播放');
      return;
    }
    await _engine.skipToIndex(index);
  }

  Future<void> togglePlayPause() => _engine.togglePlayPause();

  Future<void> next() => _engine.next();

  Future<void> previous() => _engine.previous();

  Future<void> seekTo(int positionMs) async {
    final safePos = positionMs < 0 ? 0 : positionMs;
    _update(_state.copyWith(positionMs: safePos));
    await _engine.seekTo(Duration(milliseconds: safePos));
  }

  Future<void> cyclePlayMode() async {
    final nextMode = switch (_state.playMode) {
      PlayMode.listLoop => PlayMode.singleLoop,
      PlayMode.singleLoop => PlayMode.shuffle,
      PlayMode.shuffle => PlayMode.listLoop,
    };
    _update(_state.copyWith(playMode: nextMode));
    await _engine.setPlayMode(
      nextMode,
      stopAfterCurrent: _state.stopAfterCurrent,
    );
  }

  Future<void> toggleStopAfterCurrent() async {
    final next = !_state.stopAfterCurrent;
    _update(_state.copyWith(stopAfterCurrent: next));
    await _engine.setStopAfterCurrent(next, _state.playMode);
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _state.queue.length) return;
    final updatedQueue = List<LocalTrack>.from(_state.queue)..removeAt(index);
    await _engine.removeAt(index);

    var nextIdx = _state.currentIndex;
    if (updatedQueue.isEmpty) {
      nextIdx = -1;
    } else if (index < nextIdx) {
      nextIdx -= 1;
    } else if (nextIdx >= updatedQueue.length) {
      nextIdx = updatedQueue.length - 1;
    }

    _update(
      _state.copyWith(
        queue: updatedQueue,
        currentIndex: nextIdx,
        isPlaying: updatedQueue.isEmpty ? false : _state.isPlaying,
      ),
    );
    if (updatedQueue.isEmpty) {
      _clearLyricsState();
    }
  }

  Future<void> clearQueue() async {
    await _engine.clearQueue();
    _loadedLyricsHash = null;
    _update(
      _state.copyWith(
        queue: const [],
        currentIndex: -1,
        isPlaying: false,
        isBuffering: false,
        positionMs: 0,
        durationMs: 0,
        stopAfterCurrent: false,
        rawLyrics: '',
        parsedLyrics: ParsedLyrics.empty,
        isLoadingLyrics: false,
        clearLyricsError: true,
      ),
    );
  }

  void syncUpdatedTrack(LocalTrack updated) {
    final idx = _state.queue.indexWhere((t) => t.hash == updated.hash);
    if (idx < 0) return;
    final nextQueue = List<LocalTrack>.from(_state.queue);
    nextQueue[idx] = updated;
    _update(_state.copyWith(queue: nextQueue));
  }

  Future<void> removeTracksByHashes(Set<String> hashes) async {
    if (hashes.isEmpty) return;
    if (!_state.queue.any((t) => hashes.contains(t.hash))) return;

    final indicesToRemove = <int>[];
    for (var i = _state.queue.length - 1; i >= 0; i--) {
      if (hashes.contains(_state.queue[i].hash)) {
        indicesToRemove.add(i);
      }
    }

    final mutableQueue = List<LocalTrack>.from(_state.queue);
    var nextIdx = _state.currentIndex;
    for (final idx in indicesToRemove) {
      mutableQueue.removeAt(idx);
      await _engine.removeAt(idx);
      if (idx < nextIdx) {
        nextIdx -= 1;
      }
    }

    if (mutableQueue.isEmpty) {
      nextIdx = -1;
    } else {
      nextIdx = nextIdx.clamp(0, mutableQueue.length - 1);
    }

    _update(
      _state.copyWith(
        queue: mutableQueue,
        currentIndex: nextIdx,
        isPlaying: mutableQueue.isEmpty ? false : _state.isPlaying,
      ),
    );
    if (mutableQueue.isEmpty) {
      _clearLyricsState();
    }
  }

  Future<void> loadLyricsForTrack(String hash) async {
    _loadedLyricsHash = hash;
    final requestId = ++_lyricsRequestId;
    _update(_state.copyWith(isLoadingLyrics: true, clearLyricsError: true));
    try {
      final lyrics = await _repository.getLyrics(hash);
      if (requestId != _lyricsRequestId || _state.currentTrack?.hash != hash) {
        return;
      }
      final raw = lyrics ?? '';
      _update(
        _state.copyWith(
          rawLyrics: raw,
          parsedLyrics: LrcParser.parse(raw),
          isLoadingLyrics: false,
          clearLyricsError: true,
        ),
      );
    } catch (e) {
      if (requestId != _lyricsRequestId || _state.currentTrack?.hash != hash) {
        return;
      }
      _update(
        _state.copyWith(
          isLoadingLyrics: false,
          lyricsError: e.toString(),
        ),
      );
    }
  }

  void updateCurrentTrackLyricsLocal(String hash, String rawLyrics) {
    if (_state.currentTrack?.hash != hash) return;
    _update(
      _state.copyWith(
        rawLyrics: rawLyrics,
        parsedLyrics: LrcParser.parse(rawLyrics),
        clearLyricsError: true,
      ),
    );
  }

  void _clearLyricsState() {
    _loadedLyricsHash = null;
    _lyricsRequestId++;
    _update(
      _state.copyWith(
        rawLyrics: '',
        parsedLyrics: ParsedLyrics.empty,
        isLoadingLyrics: false,
        clearLyricsError: true,
      ),
    );
  }

  QueueMediaEntry _buildEntry(LocalTrack track, Uri resolvedUri) {
    final cover = _repository.resolveCoverSource(track.coverHash);
    final Uri? artworkUri;
    if (cover is LocalCoverFile) {
      artworkUri = Uri.file(cover.file.path);
    } else if (cover is RemoteCoverUrl) {
      artworkUri = Uri.tryParse(cover.url);
    } else {
      artworkUri = null;
    }

    return QueueMediaEntry(
      id: track.hash,
      uri: resolvedUri,
      title: track.title,
      artist: track.artist.trim().isEmpty ? '未知艺术家' : track.artist,
      album: track.album,
      durationMs: (track.duration * 1000).round(),
      artworkUri: artworkUri,
    );
  }

  @override
  void dispose() {
    unawaited(_stateSub?.cancel());
    unawaited(_errorSub?.cancel());
    unawaited(_autoTransSub?.cancel());
    unawaited(_messageController.close());
    super.dispose();
  }
}
