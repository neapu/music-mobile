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

String formatBitrate(double bitrate) {
  if (!bitrate.isFinite || bitrate <= 0) return '';
  return '${bitrate.round()} kbps';
}

String formatSampleRate(int? sampleRate) {
  if (sampleRate == null || sampleRate <= 0) return '';
  if (sampleRate >= 1000) {
    final khz = (sampleRate / 1000.0 * 100).round() / 100.0;
    final formatted = khz == khz.truncateToDouble()
        ? khz.toInt().toString()
        : khz.toString().replaceAll(RegExp(r'\.?0+$'), '');
    return '$formatted kHz';
  }
  return '$sampleRate Hz';
}

String formatBitDepth(int? bitsPerSample) {
  if (bitsPerSample == null || bitsPerSample <= 0) return '';
  return '$bitsPerSample-bit';
}

String formatCodecLabel(String? codec, String mimeType) {
  final raw = codec?.trim() ?? '';
  if (raw.isNotEmpty) {
    if (RegExp(r'^mpeg\s*1\s*layer\s*3$', caseSensitive: false).hasMatch(raw) ||
        RegExp(r'^mp3$', caseSensitive: false).hasMatch(raw)) {
      return 'MP3';
    }
    if (RegExp(r'^mpeg-?4/aac', caseSensitive: false).hasMatch(raw) ||
        RegExp(r'^aac\b', caseSensitive: false).hasMatch(raw)) {
      return 'AAC';
    }
    if (RegExp(r'^alac$', caseSensitive: false).hasMatch(raw)) return 'ALAC';
    if (RegExp(r'^flac$', caseSensitive: false).hasMatch(raw)) return 'FLAC';
    if (RegExp(r'^opus$', caseSensitive: false).hasMatch(raw)) return 'Opus';
    if (RegExp(r'^vorbis$', caseSensitive: false).hasMatch(raw)) return 'Vorbis';
    if (RegExp(r'monkey', caseSensitive: false).hasMatch(raw)) return 'APE';
    if (RegExp(r'^windows media audio', caseSensitive: false).hasMatch(raw) ||
        RegExp(r'^wma$', caseSensitive: false).hasMatch(raw)) {
      return 'WMA';
    }
    if (RegExp(r'^pcm$', caseSensitive: false).hasMatch(raw)) return 'PCM';
    return raw;
  }
  return formatAudioFormat(mimeType);
}

String formatCodecWithContainer(String? codec, String mimeType) {
  final codecLabel = formatCodecLabel(codec, mimeType);
  final containerLabel = formatAudioFormat(mimeType);
  if (codecLabel.isNotEmpty &&
      containerLabel.isNotEmpty &&
      containerLabel != 'AUDIO' &&
      !codecLabel.toUpperCase().contains(containerLabel.toUpperCase())) {
    return '$codecLabel ($containerLabel)';
  }
  return codecLabel.isNotEmpty ? codecLabel : containerLabel;
}

enum AudioQualityTier {
  hiRes('Hi-Res 无损'),
  lossless('无损'),
  lossy('有损');

  const AudioQualityTier(this.label);
  final String label;
}

AudioQualityTier? resolveAudioQualityTier(LocalTrack track) {
  if (track.lossless == true) {
    final isHiRes = (track.bitsPerSample != null && track.bitsPerSample! >= 24) ||
        (track.sampleRate != null && track.sampleRate! > 48000);
    return isHiRes ? AudioQualityTier.hiRes : AudioQualityTier.lossless;
  }
  if (track.lossless == false) {
    return AudioQualityTier.lossy;
  }
  return null;
}

String formatTrackQuality(LocalTrack track) {
  final parts = <String>[];
  final fmt = formatCodecLabel(track.codec, track.mimeType);
  if (fmt.isNotEmpty) parts.add(fmt);
  final bitDepth = formatBitDepth(track.bitsPerSample);
  final sampleRate = formatSampleRate(track.sampleRate);
  if (bitDepth.isNotEmpty && sampleRate.isNotEmpty) {
    parts.add('$bitDepth / $sampleRate');
  } else if (sampleRate.isNotEmpty) {
    parts.add(sampleRate);
  } else if (bitDepth.isNotEmpty) {
    parts.add(bitDepth);
  }
  final br = formatBitrate(track.bitrate);
  if (br.isNotEmpty) parts.add(br);
  return parts.join(' · ');
}

String formatTrackSubtitle(LocalTrack track) {
  final artist = track.artist.trim().isEmpty ? '未知艺术家' : track.artist;
  final album = track.album?.trim();
  if (album != null && album.isNotEmpty) {
    return '$artist · $album';
  }
  return artist;
}
