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

    test('persists extended audio quality fields accurately', () async {
      await dao.upsertTracks([
        const TrackEntity(
          hash: 'hires1',
          title: 'Hi-Res Track',
          artist: 'Artist',
          bitrate: 2850,
          sampleRate: 96000,
          bitsPerSample: 24,
          codec: 'FLAC',
          lossless: true,
          mimeType: 'audio/flac',
        ),
        const TrackEntity(
          hash: 'lossy1',
          title: 'MP3 Track',
          artist: 'Artist',
          bitrate: 320,
          sampleRate: 44100,
          codec: 'MPEG 1 Layer 3',
          lossless: false,
          mimeType: 'audio/mpeg',
        ),
      ]);

      final hires = await dao.getTrackByHash('hires1');
      expect(hires?.sampleRate, 96000);
      expect(hires?.bitsPerSample, 24);
      expect(hires?.codec, 'FLAC');
      expect(hires?.lossless, isTrue);

      final lossy = await dao.getTrackByHash('lossy1');
      expect(lossy?.sampleRate, 44100);
      expect(lossy?.bitsPerSample, isNull);
      expect(lossy?.codec, 'MPEG 1 Layer 3');
      expect(lossy?.lossless, isFalse);
    });

    test('rebuilds database cleanly when upgrading from v1 to v2', () async {
      final dbPath =
          '${DateTime.now().microsecondsSinceEpoch}_upgrade_test.db';
      final oldDb = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await d.execute('''
              CREATE TABLE tracks (
                hash TEXT PRIMARY KEY NOT NULL,
                title TEXT NOT NULL
              )
            ''');
            await d.insert('tracks', {'hash': 'legacy', 'title': 'Old Track'});
          },
        ),
      );
      await oldDb.close();

      final upgradedDb = await MusicDatabase.open(
        customPath: dbPath,
        factory: databaseFactoryFfi,
      );
      try {
        final upgradedDao = SqfliteMusicDao(upgradedDb);
        expect(await upgradedDao.getAllTracks(), isEmpty);
        await upgradedDao.upsertTrack(
          const TrackEntity(
            hash: 'new1',
            title: 'Fresh Track',
            sampleRate: 48000,
            bitsPerSample: 16,
            codec: 'ALAC',
            lossless: true,
          ),
        );
        final saved = await upgradedDao.getTrackByHash('new1');
        expect(saved?.sampleRate, 48000);
        expect(saved?.bitsPerSample, 16);
        expect(saved?.codec, 'ALAC');
        expect(saved?.lossless, isTrue);
        await upgradedDao.dispose();
      } finally {
        await upgradedDb.close();
        await databaseFactoryFfi.deleteDatabase(dbPath);
      }
    });
  });
}
