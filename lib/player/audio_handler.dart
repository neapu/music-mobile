import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

enum PlayMode {
  listLoop,
  singleLoop,
  shuffle,
}

class PlaybackEngineEvent {
  const PlaybackEngineEvent({
    required this.isPlaying,
    required this.isBuffering,
    required this.isCompleted,
    required this.positionMs,
    required this.durationMs,
    required this.currentIndex,
    required this.currentUri,
  });

  final bool isPlaying;
  final bool isBuffering;
  final bool isCompleted;
  final int positionMs;
  final int durationMs;
  final int currentIndex;
  final Uri? currentUri;
}

class QueueMediaEntry {
  const QueueMediaEntry({
    required this.id,
    required this.uri,
    required this.title,
    required this.artist,
    this.album,
    this.durationMs,
    this.artworkUri,
  });

  final String id;
  final Uri uri;
  final String title;
  final String artist;
  final String? album;
  final int? durationMs;
  final Uri? artworkUri;

  MediaItem toMediaItem() => MediaItem(
        id: id,
        title: title,
        artist: artist,
        album: album,
        duration: durationMs != null && durationMs! > 0
            ? Duration(milliseconds: durationMs!)
            : null,
        artUri: artworkUri,
        extras: {'uri': uri.toString()},
      );
}

abstract interface class AudioPlaybackEngine {
  Stream<PlaybackEngineEvent> get stateStream;
  Stream<String> get errorStream;
  Stream<int> get autoTransitionStream;

  Future<void> setQueueAndPlay(
    List<QueueMediaEntry> entries,
    int initialIndex,
    PlayMode playMode,
  );
  Future<void> skipToIndex(int index);
  Future<void> togglePlayPause();
  Future<void> play();
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  Future<void> seekTo(Duration position);
  Future<void> setPlayMode(PlayMode mode, {bool stopAfterCurrent = false});
  Future<void> setStopAfterCurrent(bool enabled, PlayMode playMode);
  Future<void> removeAt(int index);
  Future<void> clearQueue();
  Future<void> dispose();
}

class NeapuAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler
    implements AudioPlaybackEngine {
  NeapuAudioHandler() {
    _initFuture = _init();
  }

  late final Future<void> _initFuture;
  final AudioPlayer _player = AudioPlayer();
  final StreamController<PlaybackEngineEvent> _stateController =
      StreamController<PlaybackEngineEvent>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  final StreamController<int> _autoTransitionController =
      StreamController<int>.broadcast();

  final List<StreamSubscription<dynamic>> _subs = [];
  List<QueueMediaEntry> _entries = [];
  PlayMode _playMode = PlayMode.listLoop;
  bool _stopAfterCurrent = false;
  bool _manualNavigation = false;
  int _lastIndex = -1;

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _subs.add(
      session.becomingNoisyEventStream.listen((_) {
        unawaited(_player.pause());
      }),
    );

    _subs.add(
      _player.playbackEventStream.listen(
        (event) {
          _broadcastPlaybackState(event);
          _emitEngineState();
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!_errorController.isClosed) {
            _errorController.add(error.toString());
          }
          _emitEngineState();
        },
      ),
    );

    _subs.add(
      _player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed &&
            _stopAfterCurrent) {
          _stopAfterCurrent = false;
          unawaited(_player.pause());
          unawaited(_player.seek(Duration.zero));
          unawaited(_applyLoopAndShuffle(_playMode, stopAfterCurrent: false));
          if (!_autoTransitionController.isClosed) {
            _autoTransitionController.add(_player.currentIndex ?? -1);
          }
        }
        _emitEngineState();
      }),
    );

    _subs.add(
      _player.currentIndexStream.listen((index) {
        final safeIdx = index ?? -1;
        if (safeIdx >= 0 && safeIdx < _entries.length) {
          mediaItem.add(_entries[safeIdx].toMediaItem());
        } else {
          mediaItem.add(null);
        }

        final isAuto = !_manualNavigation &&
            _lastIndex >= 0 &&
            safeIdx != _lastIndex &&
            safeIdx >= 0;
        _lastIndex = safeIdx;
        _manualNavigation = false;

        if (isAuto) {
          if (_stopAfterCurrent) {
            _stopAfterCurrent = false;
            unawaited(_player.pause());
            unawaited(_player.seek(Duration.zero));
            unawaited(_applyLoopAndShuffle(_playMode, stopAfterCurrent: false));
          }
          if (!_autoTransitionController.isClosed) {
            _autoTransitionController.add(safeIdx);
          }
        }
        _emitEngineState();
      }),
    );

    _subs.add(
      _player.positionStream.listen((_) {
        _emitEngineState();
      }),
    );

    _subs.add(
      _player.durationStream.listen((duration) {
        final idx = _player.currentIndex ?? -1;
        if (duration != null && idx >= 0 && idx < _entries.length) {
          final current = _entries[idx].toMediaItem();
          mediaItem.add(current.copyWith(duration: duration));
        }
        _emitEngineState();
      }),
    );
  }

  void _broadcastPlaybackState(PlaybackEvent event) {
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (_player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: event.currentIndex,
        repeatMode: switch (_playMode) {
          PlayMode.listLoop => AudioServiceRepeatMode.all,
          PlayMode.singleLoop => AudioServiceRepeatMode.one,
          PlayMode.shuffle => AudioServiceRepeatMode.all,
        },
        shuffleMode: _playMode == PlayMode.shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  void _emitEngineState() {
    if (_stateController.isClosed) return;
    final idx = _player.currentIndex ?? -1;
    final uri = (idx >= 0 && idx < _entries.length) ? _entries[idx].uri : null;
    final state = _player.playerState;
    _stateController.add(
      PlaybackEngineEvent(
        isPlaying: _player.playing,
        isBuffering: state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering,
        isCompleted: state.processingState == ProcessingState.completed,
        positionMs: _player.position.inMilliseconds.clamp(0, 1 << 60),
        durationMs: _player.duration?.inMilliseconds ?? 0,
        currentIndex: idx,
        currentUri: uri,
      ),
    );
  }

  @override
  Stream<PlaybackEngineEvent> get stateStream => _stateController.stream;

  @override
  Stream<String> get errorStream => _errorController.stream;

  @override
  Stream<int> get autoTransitionStream => _autoTransitionController.stream;

  @override
  Future<void> setQueueAndPlay(
    List<QueueMediaEntry> entries,
    int initialIndex,
    PlayMode playMode,
  ) async {
    await _initFuture;
    _entries = List<QueueMediaEntry>.from(entries);
    _playMode = playMode;
    _stopAfterCurrent = false;
    _manualNavigation = true;
    _lastIndex = initialIndex;

    final items = entries.map((e) => e.toMediaItem()).toList();
    queue.add(items);
    if (initialIndex >= 0 && initialIndex < items.length) {
      mediaItem.add(items[initialIndex]);
    }

    final sources = entries
        .map((e) => AudioSource.uri(e.uri, tag: e.toMediaItem()))
        .toList();

    await _player.setAudioSources(
      sources,
      initialIndex: initialIndex,
      initialPosition: Duration.zero,
    );
    await _applyLoopAndShuffle(playMode, stopAfterCurrent: false);
    await _player.play();
  }

  @override
  Future<void> skipToIndex(int index) async {
    if (index < 0 || index >= _entries.length) return;
    _manualNavigation = true;
    await _player.seek(Duration.zero, index: index);
    await _player.play();
  }

  @override
  Future<void> skipToQueueItem(int index) => skipToIndex(index);

  @override
  Future<void> togglePlayPause() async {
    if (_player.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> play() async {
    if (_entries.isEmpty) return;
    await _initFuture;
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    await _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> next() async {
    if (_entries.isEmpty) return;
    _manualNavigation = true;
    if (_player.hasNext) {
      await _player.seekToNext();
    } else {
      await _player.seek(Duration.zero, index: 0);
    }
    await _player.play();
  }

  @override
  Future<void> skipToNext() => next();

  @override
  Future<void> previous() async {
    if (_entries.isEmpty) return;
    if (_player.position.inMilliseconds > 3000) {
      await _player.seek(Duration.zero);
      return;
    }
    _manualNavigation = true;
    if (_player.hasPrevious) {
      await _player.seekToPrevious();
    } else {
      await _player.seek(Duration.zero, index: _entries.length - 1);
    }
    await _player.play();
  }

  @override
  Future<void> skipToPrevious() => previous();

  @override
  Future<void> seek(Duration position) => seekTo(position);

  @override
  Future<void> seekTo(Duration position) async {
    final safePos = position.isNegative ? Duration.zero : position;
    await _player.seek(safePos);
  }

  @override
  Future<void> setPlayMode(
    PlayMode mode, {
    bool stopAfterCurrent = false,
  }) async {
    _playMode = mode;
    _stopAfterCurrent = stopAfterCurrent;
    await _applyLoopAndShuffle(mode, stopAfterCurrent: stopAfterCurrent);
  }

  @override
  Future<void> setStopAfterCurrent(bool enabled, PlayMode playMode) async {
    _stopAfterCurrent = enabled;
    _playMode = playMode;
    await _applyLoopAndShuffle(playMode, stopAfterCurrent: enabled);
  }

  Future<void> _applyLoopAndShuffle(
    PlayMode mode, {
    required bool stopAfterCurrent,
  }) async {
    switch (mode) {
      case PlayMode.listLoop:
        await _player.setShuffleModeEnabled(false);
        await _player.setLoopMode(LoopMode.all);
      case PlayMode.singleLoop:
        await _player.setShuffleModeEnabled(false);
        await _player.setLoopMode(
          stopAfterCurrent ? LoopMode.off : LoopMode.one,
        );
      case PlayMode.shuffle:
        await _player.setShuffleModeEnabled(true);
        await _player.setLoopMode(LoopMode.all);
    }
  }

  @override
  Future<void> removeAt(int index) async {
    if (index < 0 || index >= _entries.length) return;
    _manualNavigation = true;
    _entries.removeAt(index);
    queue.add(_entries.map((e) => e.toMediaItem()).toList());
    await _player.removeAudioSourceAt(index);
  }

  @override
  Future<void> clearQueue() async {
    _manualNavigation = true;
    _entries.clear();
    _stopAfterCurrent = false;
    _lastIndex = -1;
    queue.add(const []);
    mediaItem.add(null);
    await _player.stop();
    await _player.clearAudioSources();
    _emitEngineState();
  }

  @override
  Future<void> dispose() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
    await _player.dispose();
    await _stateController.close();
    await _errorController.close();
    await _autoTransitionController.close();
  }
}

Future<NeapuAudioHandler> initNeapuAudioHandler() {
  return AudioService.init(
    builder: NeapuAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.neapu.music.channel.audio',
      androidNotificationChannelName: 'Neapu Music 播放控制',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
}
