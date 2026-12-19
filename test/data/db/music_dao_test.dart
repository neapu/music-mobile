import 'package:flutter_test/flutter_test.dart';
import 'package:neapu_music/data/db/music_dao.dart';
import 'package:neapu_music/data/db/music_database.dart';
import 'package:neapu_music/data/models/music_models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('SqfliteMusicDao', () {
    late Database db;
    late SqfliteMusicDao dao;

    setUp(() async {
      db = await MusicDatabase.open(
        customPath: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      dao = SqfliteMusicDao(db);
    });

    tearDown(() async {
      await dao.dispose();
      await db.close();
    });

    test('upserts tracks and observes synced / downloaded / archived streams', () async {
      await dao.upsertTracks([
        const TrackEntity(
          hash: 'h1',
          title: 'Song 1',
          artist: 'A',
          serverOrder: 0,
          syncState: TrackSyncState.synced,
          downloadStatus: DownloadStatus.downloaded,
          localFilePath: '/tmp/h1.flac',
          localFileSize: 1024,
          coverHash: 'c1',
        ),
        const TrackEntity(
          hash: 'h2',
          title: 'Song 2',
          artist: 'B',
          serverOrder: 1,
          syncState: TrackSyncState.synced,
          downloadStatus: DownloadStatus.notDownloaded,
        ),
        const TrackEntity(
          hash: 'h3',
          title: 'Archived Song',
          artist: 'C',
          syncState: TrackSyncState.archived,
          downloadStatus: DownloadStatus.downloaded,
          localFilePath: '/tmp/h3.mp3',
          localFileSize: 512,
        ),
      ]);

      final synced = await dao.observeSyncedTracks().first;
      expect(synced.map((t) => t.hash), ['h1', 'h2']);

      final downloaded = await dao.observeDownloadedSyncedTracks().first;
      expect(downloaded.map((t) => t.hash), ['h1']);

      final archived = await dao.observeArchivedTracks().first;
      expect(archived.map((t) => t.hash), ['h3']);

      final covers = await dao.getReferencedDownloadedCoverHashes();
      expect(covers, ['c1']);
    });

    test('playlist summary counts downloaded tracks accurately and respects order', () async {
      await dao.upsertTracks([
        const TrackEntity(
          hash: 'h1',
          title: 'First',
          downloadStatus: DownloadStatus.downloaded,
          localFilePath: '/tmp/h1.mp3',
        ),
        const TrackEntity(
          hash: 'h2',
          title: 'Second',
          downloadStatus: DownloadStatus.notDownloaded,
        ),
      ]);

      await dao.replaceAllPlaylistsAndRefs(
        const [
          PlaylistEntity(id: 10, name: 'My List', trackCount: 2, coverHash: 'c1'),
        ],
        const [
          PlaylistTrackCrossRef(playlistId: 10, trackHash: 'h2', position: 0),
          PlaylistTrackCrossRef(playlistId: 10, trackHash: 'h1', position: 1),
        ],
      );

      final summaries = await dao.observePlaylistSummaries().first;
      expect(summaries.length, 1);
      expect(summaries.first.name, 'My List');
      expect(summaries.first.trackCount, 2);
      expect(summaries.first.downloadedCount, 1);

      final ordered = await dao.observePlaylistTracks(10).first;
      expect(ordered.map((t) => t.hash), ['h2', 'h1']);
    });
  });
}
