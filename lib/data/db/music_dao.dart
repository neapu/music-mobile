import 'dart:async';

import 'package:sqflite/sqflite.dart';

import '../models/music_models.dart';

abstract interface class MusicDao {
  Stream<List<TrackEntity>> observeSyncedTracks();
  Stream<List<TrackEntity>> observeDownloadedSyncedTracks();
  Stream<List<TrackEntity>> observeArchivedTracks();
  Stream<List<TrackEntity>> observePendingRemovalTracks();

  Future<List<TrackEntity>> getAllTracks();
  Future<TrackEntity?> getTrackByHash(String hash);
  Future<List<String>> getReferencedDownloadedCoverHashes();

  Future<void> upsertTracks(List<TrackEntity> tracks);
  Future<void> upsertTrack(TrackEntity track);
  Future<void> deleteTracksByHashes(List<String> hashes);
  Future<void> deleteTrackByHash(String hash);
  Future<void> updateTracksSyncState(List<String> hashes, TrackSyncState syncState);
  Future<void> updateDownloadStatus(String hash, DownloadStatus status);
  Future<void> markTrackDownloaded({
    required String hash,
    required String localFilePath,
    required int localFileSize,
    required int downloadedAt,
  });
  Future<void> clearTrackDownload(String hash);
  Future<void> updateTrackLyrics(String hash, String? lyrics);
  Future<void> applyTrackReconcile(List<TrackEntity> upserts, List<String> deletes);

  Stream<List<LocalPlaylist>> observePlaylistSummaries();
  Stream<LocalPlaylist?> observePlaylistSummary(int playlistId);
  Stream<List<TrackEntity>> observePlaylistTracks(int playlistId);

  Future<PlaylistEntity?> getPlaylistById(int playlistId);
  Future<void> upsertPlaylist(PlaylistEntity playlist);
  Future<void> deletePlaylistRefsByTrackHashes(List<String> hashes);
  Future<void> replaceAllPlaylistsAndRefs(
    List<PlaylistEntity> playlists,
    List<PlaylistTrackCrossRef> refs,
  );
  Future<void> replacePlaylistDetail(
    PlaylistEntity playlist,
    List<PlaylistTrackCrossRef> refs,
  );
  Future<void> deletePlaylistAndRefs(int playlistId);

  Future<void> dispose();
}

class SqfliteMusicDao implements MusicDao {
  SqfliteMusicDao(this._db);

  final Database _db;
  final StreamController<void> _changeController =
      StreamController<void>.broadcast();
  bool _disposed = false;

  void _notifyChanged() {
    if (!_disposed && !_changeController.isClosed) {
      _changeController.add(null);
    }
  }

  Stream<T> _watch<T>(Future<T> Function() query) {
    late StreamController<T> controller;
    StreamSubscription<void>? sub;
    var running = false;
    var pending = false;

    Future<void> emit() async {
      if (controller.isClosed) return;
      if (running) {
        pending = true;
        return;
      }
      running = true;
      try {
        do {
          pending = false;
          final data = await query();
          if (!controller.isClosed) {
            controller.add(data);
          }
        } while (pending && !controller.isClosed);
      } catch (e, st) {
        if (!controller.isClosed) {
          controller.addError(e, st);
        }
      } finally {
        running = false;
      }
    }

    controller = StreamController<T>(
      onListen: () {
        unawaited(emit());
        sub = _changeController.stream.listen((_) => unawaited(emit()));
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Stream<List<TrackEntity>> observeSyncedTracks() => _watch(() async {
        final rows = await _db.query(
          'tracks',
          where: 'syncState = ?',
          whereArgs: [TrackSyncState.synced.dbValue],
          orderBy: 'serverOrder ASC, createdAt ASC',
        );
        return rows.map(TrackEntity.fromMap).toList();
      });

  @override
  Stream<List<TrackEntity>> observeDownloadedSyncedTracks() => _watch(() async {
        final rows = await _db.query(
          'tracks',
          where: 'downloadStatus = ? AND syncState = ?',
          whereArgs: [
            DownloadStatus.downloaded.dbValue,
            TrackSyncState.synced.dbValue,
          ],
          orderBy: 'downloadedAt DESC, serverOrder ASC',
        );
        return rows.map(TrackEntity.fromMap).toList();
      });

  @override
  Stream<List<TrackEntity>> observeArchivedTracks() => _watch(() async {
        final rows = await _db.query(
          'tracks',
          where: 'syncState = ?',
          whereArgs: [TrackSyncState.archived.dbValue],
          orderBy: 'downloadedAt DESC, title ASC',
        );
        return rows.map(TrackEntity.fromMap).toList();
      });

  @override
  Stream<List<TrackEntity>> observePendingRemovalTracks() => _watch(() async {
        final rows = await _db.query(
          'tracks',
          where: 'syncState = ?',
          whereArgs: [TrackSyncState.pendingRemovalDecision.dbValue],
          orderBy: 'title ASC',
        );
        return rows.map(TrackEntity.fromMap).toList();
      });

  @override
  Future<List<TrackEntity>> getAllTracks() async {
    final rows = await _db.query('tracks');
    return rows.map(TrackEntity.fromMap).toList();
  }

  @override
  Future<TrackEntity?> getTrackByHash(String hash) async {
    final rows = await _db.query(
      'tracks',
      where: 'hash = ?',
      whereArgs: [hash],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return TrackEntity.fromMap(rows.first);
  }

  @override
  Future<List<String>> getReferencedDownloadedCoverHashes() async {
    final rows = await _db.rawQuery(
      '''
      SELECT DISTINCT coverHash FROM tracks
      WHERE coverHash IS NOT NULL AND downloadStatus = 'DOWNLOADED'
      ''',
    );
    return rows
        .map((row) => row['coverHash'] as String?)
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .toList();
  }

  @override
  Future<void> upsertTracks(List<TrackEntity> tracks) async {
    if (tracks.isEmpty) return;
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final track in tracks) {
        batch.insert(
          'tracks',
          track.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    _notifyChanged();
  }

  @override
  Future<void> upsertTrack(TrackEntity track) async {
    await _db.insert(
      'tracks',
      track.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _notifyChanged();
  }

  @override
  Future<void> deleteTracksByHashes(List<String> hashes) async {
    if (hashes.isEmpty) return;
    final placeholders = List.filled(hashes.length, '?').join(',');
    await _db.delete(
      'tracks',
      where: 'hash IN ($placeholders)',
      whereArgs: hashes,
    );
    _notifyChanged();
  }

  @override
  Future<void> deleteTrackByHash(String hash) async {
    await _db.delete('tracks', where: 'hash = ?', whereArgs: [hash]);
    _notifyChanged();
  }

  @override
  Future<void> updateTracksSyncState(
    List<String> hashes,
    TrackSyncState syncState,
  ) async {
    if (hashes.isEmpty) return;
    final placeholders = List.filled(hashes.length, '?').join(',');
    await _db.update(
      'tracks',
      {'syncState': syncState.dbValue},
      where: 'hash IN ($placeholders)',
      whereArgs: hashes,
    );
    _notifyChanged();
  }

  @override
  Future<void> updateDownloadStatus(String hash, DownloadStatus status) async {
    await _db.update(
      'tracks',
      {'downloadStatus': status.dbValue},
      where: 'hash = ?',
      whereArgs: [hash],
    );
    _notifyChanged();
  }

  @override
  Future<void> markTrackDownloaded({
    required String hash,
    required String localFilePath,
    required int localFileSize,
    required int downloadedAt,
  }) async {
    await _db.update(
      'tracks',
      {
        'downloadStatus': DownloadStatus.downloaded.dbValue,
        'localFilePath': localFilePath,
        'localFileSize': localFileSize,
        'downloadedAt': downloadedAt,
      },
      where: 'hash = ?',
      whereArgs: [hash],
    );
    _notifyChanged();
  }

  @override
  Future<void> clearTrackDownload(String hash) async {
    await _db.update(
      'tracks',
      {
        'downloadStatus': DownloadStatus.notDownloaded.dbValue,
        'localFilePath': null,
        'localFileSize': 0,
        'downloadedAt': null,
      },
      where: 'hash = ?',
      whereArgs: [hash],
    );
    _notifyChanged();
  }

  @override
  Future<void> updateTrackLyrics(String hash, String? lyrics) async {
    await _db.update(
      'tracks',
      {'lyrics': lyrics, 'lyricsCached': 1},
      where: 'hash = ?',
      whereArgs: [hash],
    );
    _notifyChanged();
  }

  @override
  Future<void> applyTrackReconcile(
    List<TrackEntity> upserts,
    List<String> deletes,
  ) async {
    if (upserts.isEmpty && deletes.isEmpty) return;
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final track in upserts) {
        batch.insert(
          'tracks',
          track.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (deletes.isNotEmpty) {
        final placeholders = List.filled(deletes.length, '?').join(',');
        batch.delete(
          'tracks',
          where: 'hash IN ($placeholders)',
          whereArgs: deletes,
        );
        batch.delete(
          'playlist_tracks',
          where: 'trackHash IN ($placeholders)',
          whereArgs: deletes,
        );
      }
      await batch.commit(noResult: true);
    });
    _notifyChanged();
  }

  @override
  Stream<List<LocalPlaylist>> observePlaylistSummaries() => _watch(() async {
        final rows = await _db.rawQuery('''
          SELECT p.id, p.name, p.trackCount, p.createdAt, p.coverHash,
                 COUNT(CASE WHEN t.downloadStatus = 'DOWNLOADED' THEN 1 END) AS downloadedCount
          FROM playlists p
          LEFT JOIN playlist_tracks pt ON p.id = pt.playlistId
          LEFT JOIN tracks t ON pt.trackHash = t.hash
          GROUP BY p.id
          ORDER BY p.id ASC
        ''');
        return rows.map(LocalPlaylist.fromSummaryMap).toList();
      });

  @override
  Stream<LocalPlaylist?> observePlaylistSummary(int playlistId) =>
      _watch(() async {
        final rows = await _db.rawQuery(
          '''
          SELECT p.id, p.name, p.trackCount, p.createdAt, p.coverHash,
                 COUNT(CASE WHEN t.downloadStatus = 'DOWNLOADED' THEN 1 END) AS downloadedCount
          FROM playlists p
          LEFT JOIN playlist_tracks pt ON p.id = pt.playlistId
          LEFT JOIN tracks t ON pt.trackHash = t.hash
          WHERE p.id = ?
          GROUP BY p.id
          LIMIT 1
          ''',
          [playlistId],
        );
        if (rows.isEmpty) return null;
        return LocalPlaylist.fromSummaryMap(rows.first);
      });

  @override
  Stream<List<TrackEntity>> observePlaylistTracks(int playlistId) =>
      _watch(() async {
        final rows = await _db.rawQuery(
          '''
          SELECT t.* FROM tracks t
          INNER JOIN playlist_tracks pt ON t.hash = pt.trackHash
          WHERE pt.playlistId = ?
          ORDER BY pt.position ASC
          ''',
          [playlistId],
        );
        return rows.map(TrackEntity.fromMap).toList();
      });

  @override
  Future<PlaylistEntity?> getPlaylistById(int playlistId) async {
    final rows = await _db.query(
      'playlists',
      where: 'id = ?',
      whereArgs: [playlistId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PlaylistEntity.fromMap(rows.first);
  }

  @override
  Future<void> upsertPlaylist(PlaylistEntity playlist) async {
    await _db.insert(
      'playlists',
      playlist.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _notifyChanged();
  }

  @override
  Future<void> deletePlaylistRefsByTrackHashes(List<String> hashes) async {
    if (hashes.isEmpty) return;
    final placeholders = List.filled(hashes.length, '?').join(',');
    await _db.delete(
      'playlist_tracks',
      where: 'trackHash IN ($placeholders)',
      whereArgs: hashes,
    );
    _notifyChanged();
  }

  @override
  Future<void> replaceAllPlaylistsAndRefs(
    List<PlaylistEntity> playlists,
    List<PlaylistTrackCrossRef> refs,
  ) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      batch.delete('playlist_tracks');
      batch.delete('playlists');
      for (final playlist in playlists) {
        batch.insert(
          'playlists',
          playlist.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final ref in refs) {
        batch.insert(
          'playlist_tracks',
          ref.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    _notifyChanged();
  }

  @override
  Future<void> replacePlaylistDetail(
    PlaylistEntity playlist,
    List<PlaylistTrackCrossRef> refs,
  ) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      batch.insert(
        'playlists',
        playlist.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      batch.delete(
        'playlist_tracks',
        where: 'playlistId = ?',
        whereArgs: [playlist.id],
      );
      for (final ref in refs) {
        batch.insert(
          'playlist_tracks',
          ref.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    _notifyChanged();
  }

  @override
  Future<void> deletePlaylistAndRefs(int playlistId) async {
    await _db.transaction((txn) async {
      await txn.delete(
        'playlist_tracks',
        where: 'playlistId = ?',
        whereArgs: [playlistId],
      );
      await txn.delete(
        'playlists',
        where: 'id = ?',
        whereArgs: [playlistId],
      );
    });
    _notifyChanged();
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _changeController.close();
  }
}
