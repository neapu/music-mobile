import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class TrackFileStore {
  TrackFileStore({
    required Directory filesDir,
    required Directory cacheDir,
  })  : _tracksDir = Directory(p.join(filesDir.path, 'tracks')),
        _coversDir = Directory(p.join(filesDir.path, 'covers')),
        _backgroundDir = Directory(p.join(filesDir.path, 'background')),
        _tempDir = Directory(p.join(cacheDir.path, 'downloads')) {
    _tracksDir.createSync(recursive: true);
    _coversDir.createSync(recursive: true);
    _backgroundDir.createSync(recursive: true);
    _tempDir.createSync(recursive: true);
  }

  static Future<TrackFileStore> createDefault() async {
    final filesDir = await getApplicationDocumentsDirectory();
    final cacheDir = await getTemporaryDirectory();
    return TrackFileStore(filesDir: filesDir, cacheDir: cacheDir);
  }

  final Directory _tracksDir;
  final Directory _coversDir;
  final Directory _backgroundDir;
  final Directory _tempDir;
  int _tempCounter = 0;

  /// Returns the target audio file path for [hash], appending an extension based on [mimeType]
  /// so both Android ExoPlayer and iOS AVPlayer can reliably identify container formats.
  File trackFileForMime(String hash, String mimeType) {
    final ext = extensionForMimeType(mimeType);
    return File(p.join(_tracksDir.path, ext.isEmpty ? hash : '$hash.$ext'));
  }

  File? existingTrackFile(String hash, {String? preferredPath}) {
    if (preferredPath != null && preferredPath.trim().isNotEmpty) {
      final preferred = File(preferredPath);
      if (preferred.existsSync() && preferred.lengthSync() > 0) {
        return preferred;
      }
    }
    if (!_tracksDir.existsSync()) return null;
    final exact = File(p.join(_tracksDir.path, hash));
    if (exact.existsSync() && exact.lengthSync() > 0) {
      return exact;
    }
    final prefix = '$hash.';
    for (final entity in _tracksDir.listSync()) {
      if (entity is File && p.basename(entity.path).startsWith(prefix)) {
        if (entity.lengthSync() > 0) return entity;
      }
    }
    return null;
  }

  bool hasTrackFile(String hash, {String? preferredPath}) {
    return existingTrackFile(hash, preferredPath: preferredPath) != null;
  }

  File coverFile(String coverHash) => File(p.join(_coversDir.path, coverHash));

  bool hasCoverFile(String coverHash) {
    final file = coverFile(coverHash);
    return file.existsSync() && file.lengthSync() > 0;
  }

  File? existingCoverFile(String? coverHash) {
    if (coverHash == null || coverHash.trim().isEmpty) return null;
    final file = coverFile(coverHash);
    if (file.existsSync() && file.lengthSync() > 0) return file;
    return null;
  }

  File? existingBackgroundFile(String? filename) {
    if (filename == null || filename.trim().isEmpty) return null;
    final safeName = p.basename(filename.trim());
    if (safeName.isEmpty) return null;
    final file = File(p.join(_backgroundDir.path, safeName));
    if (file.existsSync() && file.lengthSync() > 0) return file;
    return null;
  }

  Future<String> saveBackgroundBytes(
    Uint8List bytes, {
    String? previousFilename,
  }) async {
    await _backgroundDir.create(recursive: true);
    final mime = detectImageMimeTypeFromBytes(bytes);
    final ext = switch (mime) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      'image/bmp' => 'bmp',
      _ => 'jpg',
    };
    final newFilename = 'bg_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final target = File(p.join(_backgroundDir.path, newFilename));
    await target.writeAsBytes(bytes, flush: true);

    if (previousFilename != null &&
        previousFilename.trim().isNotEmpty &&
        p.basename(previousFilename.trim()) != newFilename) {
      await deleteBackgroundFile(previousFilename);
    }
    return newFilename;
  }

  Future<void> deleteBackgroundFile(String? filename) async {
    if (filename == null || filename.trim().isEmpty) return;
    final safeName = p.basename(filename.trim());
    if (safeName.isEmpty) return;
    final file = File(p.join(_backgroundDir.path, safeName));
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  File tempFile(String name) {
    _tempCounter++;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return File(p.join(_tempDir.path, '$name.$stamp.$_tempCounter.tmp'));
  }

  Future<File> promoteTempFile(File tempFile, File targetFile) async {
    await targetFile.parent.create(recursive: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    try {
      return await tempFile.rename(targetFile.path);
    } catch (_) {
      final copied = await tempFile.copy(targetFile.path);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      return copied;
    }
  }

  Future<bool> deleteTrackFile(String hash, {String? preferredPath}) async {
    var ok = true;
    if (preferredPath != null && preferredPath.trim().isNotEmpty) {
      final preferred = File(preferredPath);
      if (await preferred.exists()) {
        try {
          await preferred.delete();
        } catch (_) {
          ok = false;
        }
      }
    }
    if (_tracksDir.existsSync()) {
      final prefix = '$hash.';
      for (final entity in _tracksDir.listSync()) {
        if (entity is File) {
          final name = p.basename(entity.path);
          if (name == hash || name.startsWith(prefix)) {
            try {
              await entity.delete();
            } catch (_) {
              ok = false;
            }
          }
        }
      }
    }
    return ok;
  }

  Future<void> cleanupOrphanCovers(Set<String> referencedCoverHashes) async {
    if (!await _coversDir.exists()) return;
    await for (final entity in _coversDir.list()) {
      if (entity is File) {
        final name = p.basename(entity.path);
        if (!referencedCoverHashes.contains(name)) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    }
  }

  int totalAudioBytes() => _sumDirBytes(_tracksDir);

  int totalCoverBytes() => _sumDirBytes(_coversDir);

  int _sumDirBytes(Directory dir) {
    if (!dir.existsSync()) return 0;
    var total = 0;
    for (final entity in dir.listSync()) {
      if (entity is File) {
        try {
          total += entity.lengthSync();
        } catch (_) {}
      }
    }
    return total;
  }

  String detectImageMimeType(File file) {
    final raf = file.openSync(mode: FileMode.read);
    try {
      final header = raf.readSync(12);
      return detectImageMimeTypeFromBytes(header);
    } finally {
      raf.closeSync();
    }
  }

  static String detectImageMimeTypeFromBytes(Uint8List header) {
    final len = header.length;
    if (len >= 3 && header[0] == 0xFF && header[1] == 0xD8 && header[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (len >= 8 &&
        header[0] == 0x89 &&
        header[1] == 0x50 &&
        header[2] == 0x4E &&
        header[3] == 0x47) {
      return 'image/png';
    }
    if (len >= 12 &&
        header[0] == 0x52 && // R
        header[1] == 0x49 && // I
        header[2] == 0x46 && // F
        header[3] == 0x46 && // F
        header[8] == 0x57 && // W
        header[9] == 0x45 && // E
        header[10] == 0x42 && // B
        header[11] == 0x50) { // P
      return 'image/webp';
    }
    if (len >= 6 &&
        header[0] == 0x47 && // G
        header[1] == 0x49 && // I
        header[2] == 0x46) { // F
      return 'image/gif';
    }
    if (len >= 2 && header[0] == 0x42 && header[1] == 0x4D) {
      return 'image/bmp';
    }
    return 'image/jpeg';
  }

  static String extensionForMimeType(String mimeType) {
    final lower = mimeType.toLowerCase();
    if (lower.contains('flac')) return 'flac';
    if (lower.contains('mpeg') || lower.contains('mp3')) return 'mp3';
    if (lower.contains('mp4') || lower.contains('m4a')) return 'm4a';
    if (lower.contains('aac')) return 'aac';
    if (lower.contains('opus')) return 'opus';
    if (lower.contains('ogg')) return 'ogg';
    if (lower.contains('wav')) return 'wav';
    if (lower.contains('aiff')) return 'aiff';
    if (lower.contains('ape')) return 'ape';
    return 'audio';
  }

  static String sha256Bytes(List<int> bytes) {
    return sha256.convert(bytes).toString();
  }

  static Future<String> sha256File(File file) async {
    final output = AccumulatorSink<Digest>();
    final input = sha256.startChunkedConversion(output);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return output.events.single.toString();
  }
}
