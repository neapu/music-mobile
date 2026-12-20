import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/music_models.dart';

class DownloadedFileResult {
  const DownloadedFileResult({
    required this.sha256,
    required this.byteCount,
    this.contentType,
  });

  final String sha256;
  final int byteCount;
  final String? contentType;
}

class MusicApiClient {
  MusicApiClient({Dio? dio, Dio? transferDio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 5),
                receiveTimeout: const Duration(seconds: 15),
                sendTimeout: const Duration(seconds: 60),
                validateStatus: (_) => true,
              ),
            ),
        _transferDio = transferDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: Duration.zero,
                sendTimeout: Duration.zero,
                validateStatus: (_) => true,
              ),
            );

  final Dio _dio;
  final Dio _transferDio;

  String streamUrl(String baseUrl, String hash) =>
      _buildApiUrl(baseUrl, '/tracks/$hash/stream');

  String coverUrl(String baseUrl, String coverHash) =>
      _buildApiUrl(baseUrl, '/covers/$coverHash');

  Future<HealthResponse> checkHealth(String baseUrl) async {
    final data = await _executeJsonMap(
      () => _dio.get<dynamic>(_buildApiUrl(baseUrl, '/health')),
    );
    return HealthResponse.fromJson(data);
  }

  Future<List<TrackInfo>> getTracks(String baseUrl) async {
    final list = await _executeJsonList(
      () => _dio.get<dynamic>(_buildApiUrl(baseUrl, '/tracks')),
    );
    return list
        .whereType<Map<String, dynamic>>()
        .map(TrackInfo.fromJson)
        .toList();
  }

  Future<TrackInfo> updateTrack(
    String baseUrl,
    String hash,
    TrackPatch patch,
  ) async {
    final data = await _executeJsonMap(
      () => _dio.patch<dynamic>(
        _buildApiUrl(baseUrl, '/tracks/$hash'),
        data: patch.toJson(),
        options: Options(contentType: 'application/json; charset=utf-8'),
      ),
    );
    return TrackInfo.fromJson(data);
  }

  Future<void> deleteTrack(String baseUrl, String hash) async {
    await _executeEmpty(
      () => _dio.delete<dynamic>(_buildApiUrl(baseUrl, '/tracks/$hash')),
    );
  }

  Future<TrackInfo> uploadTrack({
    required String baseUrl,
    required File file,
    required String hash,
    required String title,
    required String artist,
    required String? album,
    required double duration,
    required double bitrate,
    int? sampleRate,
    int? bitsPerSample,
    String? codec,
    bool? lossless,
    required String mimeType,
    required String? coverHash,
  }) async {
    final query = <String, dynamic>{
      'hash': hash,
      'title': title,
      'artist': artist,
      'duration': duration.toString(),
      'bitrate': bitrate.toString(),
    };
    if (album != null && album.trim().isNotEmpty) {
      query['album'] = album;
    }
    if (sampleRate != null && sampleRate > 0) {
      query['sample_rate'] = sampleRate.toString();
    }
    if (bitsPerSample != null && bitsPerSample > 0) {
      query['bits_per_sample'] = bitsPerSample.toString();
    }
    if (codec != null && codec.trim().isNotEmpty) {
      query['codec'] = codec.trim();
    }
    if (lossless != null) {
      query['lossless'] = lossless.toString();
    }
    if (coverHash != null && coverHash.trim().isNotEmpty) {
      query['cover_hash'] = coverHash;
    }
    final safeMime = mimeType.trim().isEmpty ? 'audio/mpeg' : mimeType;
    final length = await file.length();
    final data = await _executeJsonMap(
      () => _transferDio.post<dynamic>(
        _buildApiUrl(baseUrl, '/tracks'),
        queryParameters: query,
        data: file.openRead(),
        options: Options(
          contentType: safeMime,
          headers: {Headers.contentLengthHeader: length},
        ),
      ),
    );
    return TrackInfo.fromJson(data);
  }

  Future<CoverInfo> uploadCover({
    required String baseUrl,
    required Uint8List bytes,
    required String mimeType,
    required String sha256Hash,
  }) async {
    final data = await _executeJsonMap(
      () => _transferDio.post<dynamic>(
        _buildApiUrl(baseUrl, '/covers'),
        queryParameters: {'hash': sha256Hash},
        data: Stream<List<int>>.fromIterable([bytes]),
        options: Options(
          contentType: mimeType,
          headers: {Headers.contentLengthHeader: bytes.length},
        ),
      ),
    );
    return CoverInfo.fromJson(data);
  }

  Future<CoverInfo> uploadCoverFile({
    required String baseUrl,
    required File file,
    required String mimeType,
    required String sha256Hash,
  }) async {
    final length = await file.length();
    final data = await _executeJsonMap(
      () => _transferDio.post<dynamic>(
        _buildApiUrl(baseUrl, '/covers'),
        queryParameters: {'hash': sha256Hash},
        data: file.openRead(),
        options: Options(
          contentType: mimeType,
          headers: {Headers.contentLengthHeader: length},
        ),
      ),
    );
    return CoverInfo.fromJson(data);
  }

  Future<String?> getTrackLyrics(String baseUrl, String hash) async {
    final response = await _wrapDio(
      () => _dio.get<String>(
        _buildApiUrl(baseUrl, '/tracks/$hash/lyrics'),
        options: Options(responseType: ResponseType.plain),
      ),
    );
    final status = response.statusCode ?? 0;
    if (status == 404) return null;
    if (status < 200 || status >= 300) {
      throw _parseError(status, response.data);
    }
    return response.data ?? '';
  }

  Future<void> saveTrackLyrics(
    String baseUrl,
    String hash,
    String lyrics,
  ) async {
    await _executeEmpty(
      () => _dio.put<dynamic>(
        _buildApiUrl(baseUrl, '/tracks/$hash/lyrics'),
        data: lyrics,
        options: Options(contentType: 'text/plain; charset=utf-8'),
      ),
    );
  }

  Future<void> deleteTrackLyrics(String baseUrl, String hash) async {
    await _executeEmpty(
      () => _dio.delete<dynamic>(_buildApiUrl(baseUrl, '/tracks/$hash/lyrics')),
    );
  }

  Future<List<OnlineLyricsResult>> searchOnlineLyrics(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final list = await _executeJsonList(
      () => _dio.get<dynamic>(
        'https://lrclib.net/api/search',
        queryParameters: {'q': trimmed},
        options: Options(headers: {'User-Agent': 'NeapuMusicFlutter/1.0'}),
      ),
    );
    return list
        .whereType<Map<String, dynamic>>()
        .map(OnlineLyricsResult.fromJson)
        .where(
          (r) =>
              (r.syncedLyrics?.trim().isNotEmpty ?? false) ||
              (r.plainLyrics?.trim().isNotEmpty ?? false),
        )
        .toList();
  }

  Future<List<PlaylistInfo>> getPlaylists(String baseUrl) async {
    final list = await _executeJsonList(
      () => _dio.get<dynamic>(_buildApiUrl(baseUrl, '/playlists')),
    );
    return list
        .whereType<Map<String, dynamic>>()
        .map(PlaylistInfo.fromJson)
        .toList();
  }

  Future<PlaylistDetail> getPlaylistDetail(String baseUrl, int id) async {
    final data = await _executeJsonMap(
      () => _dio.get<dynamic>(_buildApiUrl(baseUrl, '/playlists/$id')),
    );
    return PlaylistDetail.fromJson(data);
  }

  Future<PlaylistInfo> createPlaylist(String baseUrl, String name) async {
    final data = await _executeJsonMap(
      () => _dio.post<dynamic>(
        _buildApiUrl(baseUrl, '/playlists'),
        data: {'name': name},
        options: Options(contentType: 'application/json; charset=utf-8'),
      ),
    );
    return PlaylistInfo.fromJson(data);
  }

  Future<PlaylistInfo> renamePlaylist(
    String baseUrl,
    int id,
    String name,
  ) async {
    final data = await _executeJsonMap(
      () => _dio.patch<dynamic>(
        _buildApiUrl(baseUrl, '/playlists/$id'),
        data: {'name': name},
        options: Options(contentType: 'application/json; charset=utf-8'),
      ),
    );
    return PlaylistInfo.fromJson(data);
  }

  Future<void> deletePlaylist(String baseUrl, int id) async {
    await _executeEmpty(
      () => _dio.delete<dynamic>(_buildApiUrl(baseUrl, '/playlists/$id')),
    );
  }

  Future<PlaylistDetail> addTrackToPlaylist(
    String baseUrl,
    int playlistId,
    String hash,
  ) async {
    final data = await _executeJsonMap(
      () => _dio.post<dynamic>(
        _buildApiUrl(baseUrl, '/playlists/$playlistId/tracks'),
        data: {'hash': hash},
        options: Options(contentType: 'application/json; charset=utf-8'),
      ),
    );
    return PlaylistDetail.fromJson(data);
  }

  Future<void> removeTrackFromPlaylist(
    String baseUrl,
    int playlistId,
    String hash,
  ) async {
    await _executeEmpty(
      () => _dio.delete<dynamic>(
        _buildApiUrl(baseUrl, '/playlists/$playlistId/tracks/$hash'),
      ),
    );
  }

  Future<PlaylistDetail> reorderPlaylistTracks(
    String baseUrl,
    int playlistId,
    List<String> hashes,
  ) async {
    final data = await _executeJsonMap(
      () => _dio.put<dynamic>(
        _buildApiUrl(baseUrl, '/playlists/$playlistId/tracks'),
        data: {'hashes': hashes},
        options: Options(contentType: 'application/json; charset=utf-8'),
      ),
    );
    return PlaylistDetail.fromJson(data);
  }

  Future<DownloadedFileResult> downloadFile({
    required String url,
    required File targetTempFile,
    CancelToken? cancelToken,
    void Function(int downloadedBytes, int totalBytes)? onProgress,
  }) async {
    final response = await _wrapDio(
      () => _transferDio.get<ResponseBody>(
        url,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.stream),
      ),
    );

    final status = response.statusCode ?? 0;
    final body = response.data;
    if (status < 200 || status >= 300 || body == null) {
      String? errorText;
      if (body != null) {
        try {
          final bytes = await body.stream.fold<List<int>>(
            <int>[],
            (acc, chunk) => acc..addAll(chunk),
          );
          errorText = utf8.decode(bytes, allowMalformed: true);
        } catch (_) {}
      }
      throw _parseError(status, errorText);
    }

    final contentLengthHeader =
        response.headers.value(Headers.contentLengthHeader);
    final totalBytes = int.tryParse(contentLengthHeader ?? '') ?? -1;
    final rawContentType = response.headers.value(Headers.contentTypeHeader);
    final contentType = rawContentType?.split(';').first.trim();

    await targetTempFile.parent.create(recursive: true);
    final fileSink = targetTempFile.openWrite();
    final digestAccumulator = AccumulatorSink<Digest>();
    final hashSink = sha256.startChunkedConversion(digestAccumulator);
    var downloadedBytes = 0;

    try {
      await for (final chunk in body.stream) {
        if (cancelToken?.isCancelled ?? false) {
          throw DioException.requestCancelled(
            requestOptions: response.requestOptions,
            reason: 'Download cancelled',
          );
        }
        fileSink.add(chunk);
        hashSink.add(chunk);
        downloadedBytes += chunk.length;
        onProgress?.call(downloadedBytes, totalBytes);
      }
      await fileSink.flush();
      await fileSink.close();
      hashSink.close();
    } catch (e) {
      try {
        await fileSink.close();
      } catch (_) {}
      if (await targetTempFile.exists()) {
        try {
          await targetTempFile.delete();
        } catch (_) {}
      }
      rethrow;
    }

    final digest = digestAccumulator.events.single.toString();
    return DownloadedFileResult(
      sha256: digest,
      byteCount: downloadedBytes,
      contentType: contentType,
    );
  }

  Future<Map<String, dynamic>> _executeJsonMap(
    Future<Response<dynamic>> Function() call,
  ) async {
    final response = await _wrapDio(call);
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw _parseError(status, response.data);
    }
    final decoded = _decodeJson(response.data);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw ApiHttpException(status, '响应格式错误');
  }

  Future<List<dynamic>> _executeJsonList(
    Future<Response<dynamic>> Function() call,
  ) async {
    final response = await _wrapDio(call);
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw _parseError(status, response.data);
    }
    final decoded = _decodeJson(response.data);
    if (decoded is List<dynamic>) {
      return decoded;
    }
    throw ApiHttpException(status, '响应格式错误');
  }

  Future<void> _executeEmpty(
    Future<Response<dynamic>> Function() call,
  ) async {
    final response = await _wrapDio(call);
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw _parseError(status, response.data);
    }
  }

  Future<Response<T>> _wrapDio<T>(Future<Response<T>> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      final status = e.response?.statusCode;
      if (status != null) {
        throw _parseError(status, e.response?.data);
      }
      final msg = switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          '连接服务端超时，请检查网络或服务端地址',
        DioExceptionType.connectionError => '无法连接到服务端，请检查网络或服务端地址',
        _ => e.message ?? '网络请求失败',
      };
      throw IOExceptionImpl(msg);
    }
  }

  dynamic _decodeJson(dynamic data) {
    if (data is String) {
      return jsonDecode(data);
    }
    return data;
  }

  ApiHttpException _parseError(int statusCode, dynamic data) {
    String? message;
    try {
      final decoded = data is String ? jsonDecode(data) : data;
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is String && err.trim().isNotEmpty) {
          message = err.trim();
        }
      }
    } catch (_) {}
    return ApiHttpException(statusCode, message ?? 'HTTP $statusCode');
  }

  String _buildApiUrl(String baseUrl, String path) {
    var clean = baseUrl.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return '$clean/api/v1$path';
  }
}

class IOExceptionImpl implements IOException {
  IOExceptionImpl(this.message);
  final String message;

  @override
  String toString() => message;
}
