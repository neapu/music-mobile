class LyricLine {
  const LyricLine({
    required this.timeMs,
    required this.texts,
  });

  final int? timeMs;
  final List<String> texts;

  LyricLine copyWith({
    int? timeMs,
    List<String>? texts,
  }) {
    return LyricLine(
      timeMs: timeMs ?? this.timeMs,
      texts: texts ?? this.texts,
    );
  }
}

class ParsedLyrics {
  const ParsedLyrics({
    required this.hasTimestamps,
    required this.lines,
  });

  static const ParsedLyrics empty = ParsedLyrics(
    hasTimestamps: false,
    lines: [],
  );

  final bool hasTimestamps;
  final List<LyricLine> lines;
}

class LrcParser {
  static final RegExp _timestampRegex =
      RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?]');
  static final RegExp _metaTagRegex = RegExp(
    r'^\[(ti|ar|al|by|offset|re|ve|x-translated):.*]$',
    caseSensitive: false,
  );
  static const String _plainTransPrefix = '↳ ';
  static const int _mergeThresholdMs = 50;
  static const int _activeLeadMs = 150;

  static ParsedLyrics parse(String raw) {
    if (raw.trim().isEmpty) return ParsedLyrics.empty;

    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');

    final timedEntries = <(int, String)>[];
    final plainLines = <LyricLine>[];

    for (final line in rawLines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (_metaTagRegex.hasMatch(trimmed)) continue;

      final matches = _timestampRegex.allMatches(trimmed).toList();
      if (matches.isNotEmpty) {
        final content = trimmed.replaceAll(_timestampRegex, '').trim();
        if (content.isEmpty) continue;
        for (final match in matches) {
          final mins = int.tryParse(match.group(1) ?? '');
          final secs = int.tryParse(match.group(2) ?? '');
          if (mins == null || secs == null) continue;
          final frac = match.group(3) ?? '';
          final int ms;
          switch (frac.length) {
            case 0:
              ms = 0;
            case 1:
              ms = (int.tryParse(frac) ?? 0) * 100;
            case 2:
              ms = (int.tryParse(frac) ?? 0) * 10;
            default:
              ms = int.tryParse(frac.substring(0, 3)) ?? 0;
          }
          final totalMs = (mins * 60 + secs) * 1000 + ms;
          timedEntries.add((totalMs, content));
        }
      } else if (trimmed.startsWith(_plainTransPrefix) &&
          plainLines.isNotEmpty) {
        final transText =
            trimmed.substring(_plainTransPrefix.length).trim();
        if (transText.isNotEmpty) {
          final prev = plainLines.removeLast();
          plainLines.add(prev.copyWith(texts: [...prev.texts, transText]));
        }
      } else {
        plainLines.add(LyricLine(timeMs: null, texts: [trimmed]));
      }
    }

    if (timedEntries.isEmpty) {
      return ParsedLyrics(hasTimestamps: false, lines: plainLines);
    }

    timedEntries.sort((a, b) => a.$1.compareTo(b.$1));

    final merged = <LyricLine>[];
    for (final entry in timedEntries) {
      final timeMs = entry.$1;
      final text = entry.$2;
      final last = merged.isNotEmpty ? merged.last : null;
      if (last != null &&
          last.timeMs != null &&
          (last.timeMs! - timeMs).abs() < _mergeThresholdMs) {
        if (!last.texts.contains(text)) {
          merged[merged.length - 1] =
              last.copyWith(texts: [...last.texts, text]);
        }
      } else {
        merged.add(LyricLine(timeMs: timeMs, texts: [text]));
      }
    }

    return ParsedLyrics(hasTimestamps: true, lines: merged);
  }

  static int findActiveLineIndex(List<LyricLine> lines, int currentPositionMs) {
    if (lines.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      final time = lines[i].timeMs;
      if (time == null) continue;
      if (currentPositionMs + _activeLeadMs >= time) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }
}
