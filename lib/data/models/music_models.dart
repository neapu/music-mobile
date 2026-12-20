import 'dart:io';

enum TrackSyncState {
  synced('SYNCED'),
  pendingRemovalDecision('PENDING_REMOVAL_DECISION'),
  archived('ARCHIVED');

  const TrackSyncState(this.dbValue);
  final String dbValue;

  static TrackSyncState fromDb(String? value) {
    for (final v in values) {
      if (v.dbValue == value) return v;
    }
    return TrackSyncState.synced;
  }
}

enum DownloadStatus {
  notDownloaded('NOT_DOWNLOADED'),
  queued('QUEUED'),
  downloading('DOWNLOADING'),
  downloaded('DOWNLOADED'),
  failed('FAILED');

  const DownloadStatus(this.dbValue);
  final String dbValue;

  static DownloadStatus fromDb(String? value) {
    for (final v in values) {
      if (v.dbValue == value) return v;
    }
    return DownloadStatus.notDownloaded;
  }
}

class HealthResponse {
  const HealthResponse({
    required this.status,
    required this.uptime,
    required this.timestamp,
  });

  final String status;
  final double uptime;
  final String timestamp;

  factory HealthResponse.fromJson(Map<String, dynamic> json) {
    return HealthResponse(
      status: (json['status'] as String?) ?? 'ok',
      uptime: (json['uptime'] as num?)?.toDouble() ?? 0.0,
      timestamp: (json['timestamp'] as String?) ?? '',
    );
  }
}

class TrackInfo {
  const TrackInfo({
    required this.hash,
    required this.title,
    this.artist = '',
    this.album,
    this.duration = 0.0,
    this.bitrate = 0.0,
    this.sampleRate,
    this.bitsPerSample,
    this.codec,
    this.lossless,
    this.mimeType = '',
    this.lyrics,
    this.coverHash,
    this.createdAt = '',
  });

  final String hash;
  final String title;
  final String artist;
  final String? album;
  final double duration;
  final double bitrate;
  final int? sampleRate;
  final int? bitsPerSample;
  final String? codec;
  final bool? lossless;
  final String mimeType;
  final String? lyrics;
  final String? coverHash;
  final String createdAt;

  factory TrackInfo.fromJson(Map<String, dynamic> json) {
    final rawLossless = json['lossless'];
    final bool? parsedLossless;
    if (rawLossless is bool) {
      parsedLossless = rawLossless;
    } else if (rawLossless is num) {
      parsedLossless = rawLossless != 0;
    } else {
      parsedLossless = null;
    }
    return TrackInfo(
      hash: (json['hash'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      artist: (json['artist'] as String?) ?? '',
      album: json['album'] as String?,
      duration: (json['duration'] as num?)?.toDouble() ?? 0.0,
      bitrate: (json['bitrate'] as num?)?.toDouble() ?? 0.0,
      sampleRate: (json['sample_rate'] as num?)?.toInt(),
      bitsPerSample: (json['bits_per_sample'] as num?)?.toInt(),
      codec: json['codec'] as String?,
      lossless: parsedLossless,
      mimeType: (json['mime_type'] as String?) ?? '',
      lyrics: json['lyrics'] as String?,
      coverHash: json['cover_hash'] as String?,
      createdAt: (json['created_at'] as String?) ?? '',
    );
  }
}

class CoverInfo {
  const CoverInfo({
    required this.hash,
    required this.mimeType,
    required this.createdAt,
  });

  final String hash;
  final String mimeType;
  final String createdAt;

  factory CoverInfo.fromJson(Map<String, dynamic> json) {
    return CoverInfo(
      hash: (json['hash'] as String?) ?? '',
      mimeType: (json['mime_type'] as String?) ?? '',
      createdAt: (json['created_at'] as String?) ?? '',
    );
  }
}

class PlaylistInfo {
  const PlaylistInfo({
    required this.id,
    required this.name,
    this.trackCount = 0,
    this.createdAt = '',
  });

  final int id;
  final String name;
  final int trackCount;
  final String createdAt;

  factory PlaylistInfo.fromJson(Map<String, dynamic> json) {
    return PlaylistInfo(
      id: (json['id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      trackCount: (json['track_count'] as num?)?.toInt() ?? 0,
      createdAt: (json['created_at'] as String?) ?? '',
    );
  }
}

class PlaylistDetail {
  const PlaylistDetail({
    required this.id,
    required this.name,
    this.trackCount = 0,
    this.createdAt = '',
    this.tracks = const [],
  });

  final int id;
  final String name;
  final int trackCount;
  final String createdAt;
  final List<TrackInfo> tracks;

  factory PlaylistDetail.fromJson(Map<String, dynamic> json) {
    final rawTracks = (json['tracks'] as List<dynamic>?) ?? const [];
    return PlaylistDetail(
      id: (json['id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      trackCount: (json['track_count'] as num?)?.toInt() ?? rawTracks.length,
      createdAt: (json['created_at'] as String?) ?? '',
      tracks: rawTracks
          .whereType<Map<String, dynamic>>()
          .map(TrackInfo.fromJson)
          .toList(),
    );
  }
}

class OnlineLyricsResult {
  const OnlineLyricsResult({
    this.id = 0,
    this.trackName = '',
    this.artistName = '',
    this.albumName = '',
    this.duration = 0.0,
    this.instrumental = false,
    this.plainLyrics,
    this.syncedLyrics,
  });

  final int id;
  final String trackName;
  final String artistName;
  final String albumName;
  final double duration;
  final bool instrumental;
  final String? plainLyrics;
  final String? syncedLyrics;

  factory OnlineLyricsResult.fromJson(Map<String, dynamic> json) {
    return OnlineLyricsResult(
      id: (json['id'] as num?)?.toInt() ?? 0,
      trackName: (json['trackName'] as String?) ?? '',
      artistName: (json['artistName'] as String?) ?? '',
      albumName: (json['albumName'] as String?) ?? '',
      duration: (json['duration'] as num?)?.toDouble() ?? 0.0,
      instrumental: (json['instrumental'] as bool?) ?? false,
      plainLyrics: json['plainLyrics'] as String?,
      syncedLyrics: json['syncedLyrics'] as String?,
    );
  }
}

class TrackPatch {
  const TrackPatch({
    this.title,
    this.artist,
    this.album,
    this.includeAlbum = false,
    this.coverHash,
    this.includeCoverHash = false,
  });

  final String? title;
  final String? artist;
  final String? album;
  final bool includeAlbum;
  final String? coverHash;
  final bool includeCoverHash;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (title != null) map['title'] = title;
    if (artist != null) map['artist'] = artist;
    if (includeAlbum) map['album'] = album;
    if (includeCoverHash) map['cover_hash'] = coverHash;
    return map;
  }
}

sealed class ServerConnectionState {
  const ServerConnectionState();

  bool get isOnline => this is ServerOnline;
}

class ServerIdle extends ServerConnectionState {
  const ServerIdle();
}

class ServerChecking extends ServerConnectionState {
  const ServerChecking();
}

class ServerOnline extends ServerConnectionState {
  const ServerOnline(this.health);
  final HealthResponse health;
}

class ServerOffline extends ServerConnectionState {
  const ServerOffline(this.reason);
  final String reason;
}

class OfflineModeException implements Exception {
  const OfflineModeException([this.message = '当前处于离线状态，无法执行编辑操作']);
  final String message;

  @override
  String toString() => message;
}

class ApiHttpException extends IOException {
  ApiHttpException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class CacheStorageSummary {
  const CacheStorageSummary({
    this.downloadedTrackCount = 0,
    this.archivedTrackCount = 0,
    this.audioBytes = 0,
    this.coverBytes = 0,
  });

  final int downloadedTrackCount;
  final int archivedTrackCount;
  final int audioBytes;
  final int coverBytes;

  int get totalBytes => audioBytes + coverBytes;
}

class BatchPlaylistAddResult {
  const BatchPlaylistAddResult({
    required this.added,
    required this.skippedAlreadyInPlaylist,
    required this.failed,
  });

  final int added;
  final int skippedAlreadyInPlaylist;
  final int failed;
}

class TrackEntity {
  const TrackEntity({
    required this.hash,
    required this.title,
    this.artist = '',
    this.album,
    this.duration = 0.0,
    this.bitrate = 0.0,
    this.sampleRate,
    this.bitsPerSample,
    this.codec,
    this.lossless,
    this.mimeType = '',
    this.coverHash,
    this.createdAt = '',
    this.serverOrder = 0,
    this.syncState = TrackSyncState.synced,
    this.downloadStatus = DownloadStatus.notDownloaded,
    this.localFilePath,
    this.localFileSize = 0,
    this.downloadedAt,
    this.lyrics,
    this.lyricsCached = false,
  });

  final String hash;
  final String title;
  final String artist;
  final String? album;
  final double duration;
  final double bitrate;
  final int? sampleRate;
  final int? bitsPerSample;
  final String? codec;
  final bool? lossless;
  final String mimeType;
  final String? coverHash;
  final String createdAt;
  final int serverOrder;
  final TrackSyncState syncState;
  final DownloadStatus downloadStatus;
  final String? localFilePath;
  final int localFileSize;
  final int? downloadedAt;
  final String? lyrics;
  final bool lyricsCached;

  bool get isDownloaded =>
      downloadStatus == DownloadStatus.downloaded &&
      localFilePath != null &&
      localFilePath!.trim().isNotEmpty;

  TrackEntity copyWith({
    String? title,
    String? artist,
    String? album,
    bool clearAlbum = false,
    double? duration,
    double? bitrate,
    int? sampleRate,
    bool clearSampleRate = false,
    int? bitsPerSample,
    bool clearBitsPerSample = false,
    String? codec,
    bool clearCodec = false,
    bool? lossless,
    bool clearLossless = false,
    String? mimeType,
    String? coverHash,
    bool clearCoverHash = false,
    String? createdAt,
    int? serverOrder,
    TrackSyncState? syncState,
    DownloadStatus? downloadStatus,
    String? localFilePath,
    bool clearLocalFilePath = false,
    int? localFileSize,
    int? downloadedAt,
    bool clearDownloadedAt = false,
    String? lyrics,
    bool clearLyrics = false,
    bool? lyricsCached,
  }) {
    return TrackEntity(
      hash: hash,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: clearAlbum ? null : (album ?? this.album),
      duration: duration ?? this.duration,
      bitrate: bitrate ?? this.bitrate,
      sampleRate: clearSampleRate ? null : (sampleRate ?? this.sampleRate),
      bitsPerSample:
          clearBitsPerSample ? null : (bitsPerSample ?? this.bitsPerSample),
      codec: clearCodec ? null : (codec ?? this.codec),
      lossless: clearLossless ? null : (lossless ?? this.lossless),
      mimeType: mimeType ?? this.mimeType,
      coverHash: clearCoverHash ? null : (coverHash ?? this.coverHash),
      createdAt: createdAt ?? this.createdAt,
      serverOrder: serverOrder ?? this.serverOrder,
      syncState: syncState ?? this.syncState,
      downloadStatus: downloadStatus ?? this.downloadStatus,
      localFilePath: clearLocalFilePath ? null : (localFilePath ?? this.localFilePath),
      localFileSize: localFileSize ?? this.localFileSize,
      downloadedAt: clearDownloadedAt ? null : (downloadedAt ?? this.downloadedAt),
      lyrics: clearLyrics ? null : (lyrics ?? this.lyrics),
      lyricsCached: lyricsCached ?? this.lyricsCached,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'hash': hash,
      'title': title,
      'artist': artist,
      'album': album,
      'duration': duration,
      'bitrate': bitrate,
      'sampleRate': sampleRate,
      'bitsPerSample': bitsPerSample,
      'codec': codec,
      'lossless': lossless == null ? null : (lossless! ? 1 : 0),
      'mimeType': mimeType,
      'coverHash': coverHash,
      'createdAt': createdAt,
      'serverOrder': serverOrder,
      'syncState': syncState.dbValue,
      'downloadStatus': downloadStatus.dbValue,
      'localFilePath': localFilePath,
      'localFileSize': localFileSize,
      'downloadedAt': downloadedAt,
      'lyrics': lyrics,
      'lyricsCached': lyricsCached ? 1 : 0,
    };
  }

  factory TrackEntity.fromMap(Map<String, Object?> map) {
    final rawLossless = map['lossless'];
    return TrackEntity(
      hash: map['hash'] as String,
      title: (map['title'] as String?) ?? '',
      artist: (map['artist'] as String?) ?? '',
      album: map['album'] as String?,
      duration: (map['duration'] as num?)?.toDouble() ?? 0.0,
      bitrate: (map['bitrate'] as num?)?.toDouble() ?? 0.0,
      sampleRate: (map['sampleRate'] as num?)?.toInt(),
      bitsPerSample: (map['bitsPerSample'] as num?)?.toInt(),
      codec: map['codec'] as String?,
      lossless: rawLossless == null ? null : ((rawLossless as num).toInt() != 0),
      mimeType: (map['mimeType'] as String?) ?? '',
      coverHash: map['coverHash'] as String?,
      createdAt: (map['createdAt'] as String?) ?? '',
      serverOrder: (map['serverOrder'] as num?)?.toInt() ?? 0,
      syncState: TrackSyncState.fromDb(map['syncState'] as String?),
      downloadStatus: DownloadStatus.fromDb(map['downloadStatus'] as String?),
      localFilePath: map['localFilePath'] as String?,
      localFileSize: (map['localFileSize'] as num?)?.toInt() ?? 0,
      downloadedAt: (map['downloadedAt'] as num?)?.toInt(),
      lyrics: map['lyrics'] as String?,
      lyricsCached: ((map['lyricsCached'] as num?)?.toInt() ?? 0) != 0,
    );
  }

  LocalTrack toLocalTrack() {
    return LocalTrack(
      hash: hash,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      bitrate: bitrate,
      sampleRate: sampleRate,
      bitsPerSample: bitsPerSample,
      codec: codec,
      lossless: lossless,
      mimeType: mimeType,
      coverHash: coverHash,
      createdAt: createdAt,
      syncState: syncState,
      downloadStatus: downloadStatus,
      localFilePath: localFilePath,
      localFileSize: localFileSize,
      lyrics: lyrics,
      lyricsCached: lyricsCached,
    );
  }
}

class PlaylistEntity {
  const PlaylistEntity({
    required this.id,
    required this.name,
    this.trackCount = 0,
    this.createdAt = '',
    this.coverHash,
  });

  final int id;
  final String name;
  final int trackCount;
  final String createdAt;
  final String? coverHash;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'trackCount': trackCount,
      'createdAt': createdAt,
      'coverHash': coverHash,
    };
  }

  factory PlaylistEntity.fromMap(Map<String, Object?> map) {
    return PlaylistEntity(
      id: (map['id'] as num).toInt(),
      name: (map['name'] as String?) ?? '',
      trackCount: (map['trackCount'] as num?)?.toInt() ?? 0,
      createdAt: (map['createdAt'] as String?) ?? '',
      coverHash: map['coverHash'] as String?,
    );
  }
}

class PlaylistTrackCrossRef {
  const PlaylistTrackCrossRef({
    required this.playlistId,
    required this.trackHash,
    required this.position,
  });

  final int playlistId;
  final String trackHash;
  final int position;

  Map<String, Object?> toMap() {
    return {
      'playlistId': playlistId,
      'trackHash': trackHash,
      'position': position,
    };
  }
}

class LocalTrack {
  const LocalTrack({
    required this.hash,
    required this.title,
    this.artist = '',
    this.album,
    this.duration = 0.0,
    this.bitrate = 0.0,
    this.sampleRate,
    this.bitsPerSample,
    this.codec,
    this.lossless,
    this.mimeType = '',
    this.coverHash,
    this.createdAt = '',
    this.syncState = TrackSyncState.synced,
    this.downloadStatus = DownloadStatus.notDownloaded,
    this.localFilePath,
    this.localFileSize = 0,
    this.lyrics,
    this.lyricsCached = false,
  });

  final String hash;
  final String title;
  final String artist;
  final String? album;
  final double duration;
  final double bitrate;
  final int? sampleRate;
  final int? bitsPerSample;
  final String? codec;
  final bool? lossless;
  final String mimeType;
  final String? coverHash;
  final String createdAt;
  final TrackSyncState syncState;
  final DownloadStatus downloadStatus;
  final String? localFilePath;
  final int localFileSize;
  final String? lyrics;
  final bool lyricsCached;

  bool get isDownloaded =>
      downloadStatus == DownloadStatus.downloaded &&
      localFilePath != null &&
      localFilePath!.trim().isNotEmpty;

  bool get isArchived => syncState == TrackSyncState.archived;

  bool canPlay({required bool isOnline}) => isDownloaded || isOnline;

  LocalTrack copyWith({
    String? title,
    String? artist,
    String? album,
    bool clearAlbum = false,
    double? duration,
    double? bitrate,
    int? sampleRate,
    bool clearSampleRate = false,
    int? bitsPerSample,
    bool clearBitsPerSample = false,
    String? codec,
    bool clearCodec = false,
    bool? lossless,
    bool clearLossless = false,
    String? mimeType,
    String? coverHash,
    bool clearCoverHash = false,
    String? createdAt,
    TrackSyncState? syncState,
    DownloadStatus? downloadStatus,
    String? localFilePath,
    bool clearLocalFilePath = false,
    int? localFileSize,
    String? lyrics,
    bool clearLyrics = false,
    bool? lyricsCached,
  }) {
    return LocalTrack(
      hash: hash,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: clearAlbum ? null : (album ?? this.album),
      duration: duration ?? this.duration,
      bitrate: bitrate ?? this.bitrate,
      sampleRate: clearSampleRate ? null : (sampleRate ?? this.sampleRate),
      bitsPerSample:
          clearBitsPerSample ? null : (bitsPerSample ?? this.bitsPerSample),
      codec: clearCodec ? null : (codec ?? this.codec),
      lossless: clearLossless ? null : (lossless ?? this.lossless),
      mimeType: mimeType ?? this.mimeType,
      coverHash: clearCoverHash ? null : (coverHash ?? this.coverHash),
      createdAt: createdAt ?? this.createdAt,
      syncState: syncState ?? this.syncState,
      downloadStatus: downloadStatus ?? this.downloadStatus,
      localFilePath: clearLocalFilePath ? null : (localFilePath ?? this.localFilePath),
      localFileSize: localFileSize ?? this.localFileSize,
      lyrics: clearLyrics ? null : (lyrics ?? this.lyrics),
      lyricsCached: lyricsCached ?? this.lyricsCached,
    );
  }
}

class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    this.trackCount = 0,
    this.downloadedCount = 0,
    this.createdAt = '',
    this.coverHash,
  });

  final int id;
  final String name;
  final int trackCount;
  final int downloadedCount;
  final String createdAt;
  final String? coverHash;

  factory LocalPlaylist.fromSummaryMap(Map<String, Object?> map) {
    return LocalPlaylist(
      id: (map['id'] as num).toInt(),
      name: (map['name'] as String?) ?? '',
      trackCount: (map['trackCount'] as num?)?.toInt() ?? 0,
      downloadedCount: (map['downloadedCount'] as num?)?.toInt() ?? 0,
      createdAt: (map['createdAt'] as String?) ?? '',
      coverHash: map['coverHash'] as String?,
    );
  }
}

sealed class CoverSource {
  const CoverSource();
}

class LocalCoverFile extends CoverSource {
  const LocalCoverFile(this.file);
  final File file;
}

class RemoteCoverUrl extends CoverSource {
  const RemoteCoverUrl(this.url);
  final String url;
}

class MemoryCoverBytes extends CoverSource {
  const MemoryCoverBytes(this.bytes);
  final List<int> bytes;
}
