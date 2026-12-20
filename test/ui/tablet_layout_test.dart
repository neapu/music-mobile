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
import 'package:neapu_music/ui/player/lyrics_search_screen.dart';
import 'package:neapu_music/ui/player/now_playing_screen.dart';
import 'package:neapu_music/ui/theme/app_theme.dart';
import 'package:neapu_music/ui/theme/responsive_layout.dart';

import 'main_screen_notifier_test.dart';

void main() {
  test('ResponsiveLayout resolves compact, medium, and expanded breakpoints', () {
    expect(ResponsiveLayout.ofWidth(390), WindowLayoutSize.compact);
    expect(ResponsiveLayout.ofWidth(599), WindowLayoutSize.compact);
    expect(ResponsiveLayout.ofWidth(600), WindowLayoutSize.medium);
    expect(ResponsiveLayout.ofWidth(820), WindowLayoutSize.medium);
    expect(ResponsiveLayout.ofWidth(960), WindowLayoutSize.expanded);
    expect(ResponsiveLayout.ofWidth(1366), WindowLayoutSize.expanded);
  });

  testWidgets('Expanded tablet shell renders sidebar, master-detail playlists, and 2-col settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final harness = _TabletTestHarness();
    addTearDown(harness.dispose);

    await tester.pumpWidget(harness.wrap(const NeapuMusicApp(enableForegroundPolling: false)));
    await tester.pumpAndSettle();

    // Expanded sidebar displays brand header and playlist list
    expect(find.text('Neapu Music'), findsOneWidget);
    expect(find.text('我的歌单 (1)'), findsOneWidget);
    expect(find.text('Track Alpha'), findsOneWidget);
    expect(find.text('Album One'), findsOneWidget);

    // Switch to Playlists tab: playlists list only appears in left sidebar, right shows detail directly
    await tester.tap(find.text('歌单').first);
    await tester.pumpAndSettle();
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.byTooltip('调整顺序'), findsOneWidget);
    expect(find.byTooltip('歌单操作'), findsOneWidget);

    // Switch to Settings tab: renders both columns simultaneously without scrolling
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    expect(find.text('服务端连接'), findsOneWidget);
    expect(find.text('外观主题'), findsOneWidget);
    expect(find.text('离线缓存与本地归档'), findsOneWidget);
  });

  testWidgets('Compact phone viewport keeps bottom nav layout without sidebar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final harness = _TabletTestHarness();
    addTearDown(harness.dispose);

    await tester.pumpWidget(harness.wrap(const NeapuMusicApp(enableForegroundPolling: false)));
    await tester.pumpAndSettle();

    expect(find.text('Neapu Music'), findsNothing);
    expect(find.text('我的歌单'), findsNothing);
    expect(find.text('Track Alpha'), findsOneWidget);
    expect(find.byTooltip('搜索'), findsOneWidget);
  });

  testWidgets('NowPlayingScreen renders side-by-side split view on tablet with lyrics & queue toggle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final harness = _TabletTestHarness();
    addTearDown(harness.dispose);

    final container = harness.createContainer();
    addTearDown(container.dispose);

    await harness.fakeRepo.syncFromServer();
    final player = container.read(playerControllerProvider);
    await player.playFromList(harness.tracks, 0);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: NeapuMusicTheme.light(),
          home: const NowPlayingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Side-by-side layout shows track title, quality card, AND lyrics simultaneously (no PageView needed)
    expect(find.text('Track Alpha'), findsOneWidget);
    expect(find.text('Hi-Res 无损'), findsOneWidget);
    expect(find.text('96 kHz'), findsOneWidget);
    expect(find.text('24-bit'), findsOneWidget);
    expect(find.text('第一句歌词'), findsOneWidget);
    expect(find.text('播放队列 (2)'), findsOneWidget);

    // Toggle right pane to live play queue
    await tester.tap(find.text('播放队列 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Track Beta'), findsOneWidget);
    expect(find.text('播完本首停止'), findsOneWidget);
  });

  testWidgets('NowPlayingScreen renders always-visible quality card on phone viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final harness = _TabletTestHarness();
    addTearDown(harness.dispose);

    final container = harness.createContainer();
    addTearDown(container.dispose);

    await harness.fakeRepo.syncFromServer();
    final player = container.read(playerControllerProvider);
    await player.playFromList(harness.tracks, 0);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: NeapuMusicTheme.light(),
          home: const NowPlayingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Track Alpha'), findsOneWidget);
    expect(find.text('Hi-Res 无损'), findsOneWidget);
    expect(find.text('96 kHz'), findsOneWidget);
    expect(find.text('24-bit'), findsOneWidget);
    expect(find.text('2850 kbps'), findsOneWidget);
  });

  testWidgets('LyricsSearchScreen renders split inline preview on tablet width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const track = LocalTrack(
      hash: 'h1',
      title: '夜曲',
      artist: '周杰伦',
      duration: 226,
    );
    const results = [
      OnlineLyricsResult(
        id: 10,
        trackName: '夜曲',
        artistName: '周杰伦',
        albumName: '十一月的萧邦',
        duration: 226,
        syncedLyrics: '[00:10.00]一群嗜血的蚂蚁\n[00:15.00]被腐肉所吸引',
        plainLyrics: '一群嗜血的蚂蚁\n被腐肉所吸引',
      ),
    ];

    String? applied;
    await tester.pumpWidget(
      MaterialApp(
        theme: NeapuMusicTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                applied = await Navigator.of(context).push<String>(
                  MaterialPageRoute<String>(
                    builder: (_) => LyricsSearchScreen(
                      track: track,
                      onSearch: (_) async => results,
                    ),
                  ),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    // Inline preview renders immediately on the right without opening a modal sheet
    expect(find.text('应用同步歌词'), findsOneWidget);
    expect(find.text('返回列表'), findsNothing);

    await tester.tap(find.text('应用同步歌词'));
    await tester.pumpAndSettle();

    expect(applied, '[00:10.00]一群嗜血的蚂蚁\n[00:15.00]被腐肉所吸引');
  });
}

class _TabletTestHarness {
  _TabletTestHarness()
      : tmpDir = Directory.systemTemp.createTempSync('neapu_tablet_test_'),
        dao = _NoopMusicDao(),
        configStore = _TestConfigStore(),
        fakeRepo = _TabletFakeRepository(),
        fakeEngine = _FakeAudioEngine() {
    fileStore = TrackFileStore(filesDir: tmpDir, cacheDir: tmpDir);
    downloadManager = TrackDownloadManager(
      dao: dao,
      apiClient: MusicApiClient(),
      configStore: configStore,
      fileStore: fileStore,
    );
  }

  final Directory tmpDir;
  final MusicDao dao;
  final AppConfigStore configStore;
  late final TrackFileStore fileStore;
  late final TrackDownloadManager downloadManager;
  final _TabletFakeRepository fakeRepo;
  final _FakeAudioEngine fakeEngine;

  List<LocalTrack> get tracks => fakeRepo.initialTracks;

  ProviderContainer createContainer() => ProviderContainer(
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

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [
        appConfigStoreProvider.overrideWithValue(configStore),
        musicDaoProvider.overrideWithValue(dao),
        trackFileStoreProvider.overrideWithValue(fileStore),
        trackDownloadManagerProvider.overrideWithValue(downloadManager),
        musicRepositoryProvider.overrideWithValue(fakeRepo),
        audioPlaybackEngineProvider.overrideWithValue(fakeEngine),
        platformPermissionsProvider.overrideWithValue(_FakePermissions()),
      ],
      child: child,
    );
  }

  Future<void> dispose() async {
    await fakeRepo.dispose();
    await fakeEngine.dispose();
    await downloadManager.dispose();
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  }
}

class _TabletFakeRepository extends FakeMusicRepository {
  final List<LocalTrack> initialTracks = const [
    LocalTrack(
      hash: 'h1',
      title: 'Track Alpha',
      artist: 'Artist 1',
      album: 'Album One',
      duration: 210,
      bitrate: 2850,
      sampleRate: 96000,
      bitsPerSample: 24,
      codec: 'FLAC',
      lossless: true,
      mimeType: 'audio/flac',
    ),
    LocalTrack(
      hash: 'h2',
      title: 'Track Beta',
      artist: 'Artist 2',
      album: 'Album Two',
      duration: 185,
      bitrate: 320,
      sampleRate: 44100,
      codec: 'MPEG 1 Layer 3',
      lossless: false,
      mimeType: 'audio/mpeg',
    ),
  ];

  @override
  Future<void> syncFromServer({String? targetUrl, bool silent = false}) async {
    await super.syncFromServer(targetUrl: targetUrl, silent: silent);
    setTracks(initialTracks);
    setPlaylists(const [
      LocalPlaylist(id: 1, name: 'Roadtrip', trackCount: 2, downloadedCount: 0),
    ]);
  }

  @override
  Future<String?> getLyrics(String hash) async {
    return '[00:01.00]第一句歌词\n[00:05.00]第二句歌词';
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
