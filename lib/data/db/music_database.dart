import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class MusicDatabase {
  MusicDatabase._();

  static const String dbName = 'neapu_music.db';
  static const int dbVersion = 2;

  static Future<Database> open({
    String? customPath,
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final String path;
    if (customPath != null) {
      path = customPath;
    } else {
      final dbDir = await dbFactory.getDatabasesPath();
      path = p.join(dbDir, dbName);
    }

    return dbFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: dbVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  static Future<void> _onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    await db.execute('DROP TABLE IF EXISTS playlist_tracks');
    await db.execute('DROP TABLE IF EXISTS playlists');
    await db.execute('DROP TABLE IF EXISTS tracks');
    await _onCreate(db, newVersion);
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE tracks (
        hash TEXT PRIMARY KEY NOT NULL,
        title TEXT NOT NULL,
        artist TEXT NOT NULL DEFAULT '',
        album TEXT,
        duration REAL NOT NULL DEFAULT 0.0,
        bitrate REAL NOT NULL DEFAULT 0.0,
        sampleRate INTEGER,
        bitsPerSample INTEGER,
        codec TEXT,
        lossless INTEGER,
        mimeType TEXT NOT NULL DEFAULT '',
        coverHash TEXT,
        createdAt TEXT NOT NULL DEFAULT '',
        serverOrder INTEGER NOT NULL DEFAULT 0,
        syncState TEXT NOT NULL DEFAULT 'SYNCED',
        downloadStatus TEXT NOT NULL DEFAULT 'NOT_DOWNLOADED',
        localFilePath TEXT,
        localFileSize INTEGER NOT NULL DEFAULT 0,
        downloadedAt INTEGER,
        lyrics TEXT,
        lyricsCached INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE playlists (
        id INTEGER PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        trackCount INTEGER NOT NULL DEFAULT 0,
        createdAt TEXT NOT NULL DEFAULT '',
        coverHash TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE playlist_tracks (
        playlistId INTEGER NOT NULL,
        trackHash TEXT NOT NULL,
        position INTEGER NOT NULL,
        PRIMARY KEY (playlistId, trackHash)
      )
    ''');

    await db.execute(
      'CREATE INDEX index_playlist_tracks_playlistId ON playlist_tracks (playlistId)',
    );
    await db.execute(
      'CREATE INDEX index_playlist_tracks_trackHash ON playlist_tracks (trackHash)',
    );
  }
}
