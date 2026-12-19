import '../../data/models/music_models.dart';

String formatDurationSeconds(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  final mins = total ~/ 60;
  final secs = total % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}

String formatDurationMs(int millis) {
  final totalSec = millis > 0 ? millis ~/ 1000 : 0;
  final mins = totalSec ~/ 60;
  final secs = totalSec % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  final kb = bytes / 1024.0;
  if (kb < 1024.0) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024.0;
  if (mb < 1024.0) return '${mb.toStringAsFixed(1)} MB';
  final gb = mb / 1024.0;
  return '${gb.toStringAsFixed(2)} GB';
}

String formatAudioFormat(String mimeType) {
  final lower = mimeType.toLowerCase();
  if (lower.contains('flac')) return 'FLAC';
  if (lower.contains('mpeg') || lower.contains('mp3')) return 'MP3';
  if (lower.contains('mp4') || lower.contains('m4a')) return 'M4A';
  if (lower.contains('aac')) return 'AAC';
  if (lower.contains('opus')) return 'OPUS';
  if (lower.contains('ogg')) return 'OGG';
  if (lower.contains('wav')) return 'WAV';
  if (lower.contains('aiff')) return 'AIFF';
  if (lower.contains('ape')) return 'APE';
  if (lower.trim().isNotEmpty) {
    final slash = lower.indexOf('/');
    final part = slash >= 0 ? lower.substring(slash + 1) : lower;
    return part.toUpperCase();
  }
  return '';
}

String formatTrackQuality(LocalTrack track) {
  final fmt = formatAudioFormat(track.mimeType);
  final br = track.bitrate.toInt();
  if (fmt.isNotEmpty && br > 0) return '$fmt · $br kbps';
  if (fmt.isNotEmpty) return fmt;
  if (br > 0) return '$br kbps';
  return '';
}

String formatTrackSubtitle(LocalTrack track) {
  final artist = track.artist.trim().isEmpty ? '未知艺术家' : track.artist;
  final album = track.album?.trim();
  if (album != null && album.isNotEmpty) {
    return '$artist · $album';
  }
  return artist;
}
