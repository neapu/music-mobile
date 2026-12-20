import 'package:flutter_test/flutter_test.dart';
import 'package:neapu_music/data/db/track_reconciler.dart';
import 'package:neapu_music/data/models/music_models.dart';

void main() {
  TrackInfo remoteTrack(
    String hash, {
    String? title,
    int? sampleRate = 96000,
    int? bitsPerSample = 24,
    String? codec = 'FLAC',
    bool? lossless = true,
  }) =>
      TrackInfo(
        hash: hash,
        title: title ?? 'Song $hash',
        artist: 'Artist',
        duration: 180.0,
        bitrate: 320.0,
        sampleRate: sampleRate,
        bitsPerSample: bitsPerSample,
        codec: codec,
        lossless: lossless,
        mimeType: 'audio/mpeg',
      );

  TrackEntity localEntity(
    String hash, {
    TrackSyncState syncState = TrackSyncState.synced,
    bool downloaded = false,
  }) =>
      TrackEntity(
        hash: hash,
        title: 'Old $hash',
        artist: 'Artist',
        duration: 180.0,
        bitrate: 320.0,
        mimeType: 'audio/mpeg',
        syncState: syncState,
        downloadStatus: downloaded
            ? DownloadStatus.downloaded
            : DownloadStatus.notDownloaded,
        localFilePath: downloaded ? '/files/tracks/$hash.mp3' : null,
        localFileSize: downloaded ? 5000000 : 0,
        lyrics: '[00:01.00]cached',
        lyricsCached: true,
      );

  group('TrackReconciler', () {
    test('preserves local download and lyrics for synced tracks', () {
      final local = [localEntity('h1', downloaded: true)];
      final remote = [remoteTrack('h1', title: 'Updated Title')];

      final result = TrackReconciler.reconcile(
        existingLocal: local,
        remoteTracks: remote,
      );

      expect(result.deletes, isEmpty);
      expect(result.newlyPendingRemovalHashes, isEmpty);
      final updated = result.upserts.single;
      expect(updated.title, 'Updated Title');
      expect(updated.sampleRate, 96000);
      expect(updated.bitsPerSample, 24);
      expect(updated.codec, 'FLAC');
      expect(updated.lossless, isTrue);
      expect(updated.syncState, TrackSyncState.synced);
      expect(updated.downloadStatus, DownloadStatus.downloaded);
      expect(updated.localFilePath, '/files/tracks/h1.mp3');
      expect(updated.lyrics, '[00:01.00]cached');
    });

    test('deletes removed undownloaded track', () {
      final local = [localEntity('h1', downloaded: false)];
      final result = TrackReconciler.reconcile(
        existingLocal: local,
        remoteTracks: const [],
      );

      expect(result.deletes, ['h1']);
      expect(result.newlyPendingRemovalHashes, isEmpty);
      expect(result.upserts, isEmpty);
    });

    test('marks removed downloaded track as pending removal decision', () {
      final local = [
        localEntity('h1', syncState: TrackSyncState.synced, downloaded: true),
      ];
      final result = TrackReconciler.reconcile(
        existingLocal: local,
        remoteTracks: const [],
      );

      expect(result.deletes, isEmpty);
      expect(result.newlyPendingRemovalHashes, ['h1']);
      final flagged = result.upserts.single;
      expect(flagged.syncState, TrackSyncState.pendingRemovalDecision);
      expect(flagged.localFilePath, '/files/tracks/h1.mp3');
    });

    test('keeps archived track without re-prompting', () {
      final local = [
        localEntity('h1', syncState: TrackSyncState.archived, downloaded: true),
      ];
      final result = TrackReconciler.reconcile(
        existingLocal: local,
        remoteTracks: const [],
      );

      expect(result.deletes, isEmpty);
      expect(result.newlyPendingRemovalHashes, isEmpty);
      expect(result.upserts, isEmpty);
    });

    test('restores archived track to synced when reappearing on server', () {
      final local = [
        localEntity('h1', syncState: TrackSyncState.archived, downloaded: true),
      ];
      final remote = [remoteTrack('h1', title: 'Back On Server')];

      final result = TrackReconciler.reconcile(
        existingLocal: local,
        remoteTracks: remote,
      );

      expect(result.deletes, isEmpty);
      final restored = result.upserts.single;
      expect(restored.syncState, TrackSyncState.synced);
      expect(restored.downloadStatus, DownloadStatus.downloaded);
      expect(restored.title, 'Back On Server');
    });
  });
}
