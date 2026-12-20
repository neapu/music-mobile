import '../models/music_models.dart';

class TrackReconcileResult {
  const TrackReconcileResult({
    required this.upserts,
    required this.deletes,
    required this.newlyPendingRemovalHashes,
  });

  final List<TrackEntity> upserts;
  final List<String> deletes;
  final List<String> newlyPendingRemovalHashes;
}

/// Pure reconciliation logic between remote music-server tracks and local cached TrackEntity rows.
class TrackReconciler {
  static TrackReconcileResult reconcile({
    required List<TrackEntity> existingLocal,
    required List<TrackInfo> remoteTracks,
    bool Function(TrackEntity entity)? hasLocalAudioFile,
  }) {
    final audioCheck = hasLocalAudioFile ?? ((e) => e.isDownloaded);
    final existingByHash = <String, TrackEntity>{
      for (final track in existingLocal) track.hash: track,
    };
    final remoteHashes = <String>{};
    final upserts = <TrackEntity>[];
    final deletes = <String>[];
    final newlyPendingRemoval = <String>[];

    for (var index = 0; index < remoteTracks.length; index++) {
      final remote = remoteTracks[index];
      remoteHashes.add(remote.hash);
      final existing = existingByHash[remote.hash];
      final localAudioPresent = existing != null && audioCheck(existing);

      final DownloadStatus preservedDownloadStatus;
      if (existing == null) {
        preservedDownloadStatus = DownloadStatus.notDownloaded;
      } else if (localAudioPresent) {
        preservedDownloadStatus = DownloadStatus.downloaded;
      } else if (existing.downloadStatus == DownloadStatus.queued ||
          existing.downloadStatus == DownloadStatus.downloading) {
        preservedDownloadStatus = existing.downloadStatus;
      } else {
        preservedDownloadStatus = DownloadStatus.notDownloaded;
      }

      upserts.add(
        TrackEntity(
          hash: remote.hash,
          title: remote.title,
          artist: remote.artist,
          album: remote.album,
          duration: remote.duration,
          bitrate: remote.bitrate,
          sampleRate: remote.sampleRate,
          bitsPerSample: remote.bitsPerSample,
          codec: remote.codec,
          lossless: remote.lossless,
          mimeType: remote.mimeType,
          coverHash: remote.coverHash,
          createdAt: remote.createdAt,
          serverOrder: index,
          syncState: TrackSyncState.synced,
          downloadStatus: preservedDownloadStatus,
          localFilePath: localAudioPresent ? existing.localFilePath : null,
          localFileSize: localAudioPresent ? existing.localFileSize : 0,
          downloadedAt: localAudioPresent ? existing.downloadedAt : null,
          lyrics: existing?.lyrics,
          lyricsCached: existing?.lyricsCached ?? false,
        ),
      );
    }

    for (final local in existingLocal) {
      if (remoteHashes.contains(local.hash)) continue;
      final hasAudio = audioCheck(local);
      if (!hasAudio) {
        deletes.add(local.hash);
        continue;
      }
      switch (local.syncState) {
        case TrackSyncState.synced:
          upserts.add(
            local.copyWith(
              syncState: TrackSyncState.pendingRemovalDecision,
              downloadStatus: DownloadStatus.downloaded,
            ),
          );
          newlyPendingRemoval.add(local.hash);
        case TrackSyncState.pendingRemovalDecision:
        case TrackSyncState.archived:
          // Keep state as-is so archived tracks never re-prompt and pending tracks stay pending.
          break;
      }
    }

    return TrackReconcileResult(
      upserts: upserts,
      deletes: deletes,
      newlyPendingRemovalHashes: newlyPendingRemoval,
    );
  }
}
