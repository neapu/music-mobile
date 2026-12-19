import 'package:flutter_test/flutter_test.dart';
import 'package:neapu_music/player/lrc_parser.dart';

void main() {
  group('LrcParser', () {
    test('parse timed and bilingual lines merges same timestamp', () {
      const raw = '''
[ti:Test Song]
[ar:Neapu]
[00:10.50]First line original
[00:10.52]第一行翻译
[00:20.00][00:40.00]Chorus repeated
''';

      final parsed = LrcParser.parse(raw);
      expect(parsed.hasTimestamps, isTrue);
      expect(parsed.lines.length, 3);

      expect(parsed.lines[0].timeMs, 10500);
      expect(parsed.lines[0].texts, ['First line original', '第一行翻译']);

      expect(parsed.lines[1].timeMs, 20000);
      expect(parsed.lines[1].texts, ['Chorus repeated']);

      expect(parsed.lines[2].timeMs, 40000);
      expect(parsed.lines[2].texts, ['Chorus repeated']);
    });

    test('parse plain text with translation prefix', () {
      const raw = '''
Hello world
↳ 你好世界
Second line
''';

      final parsed = LrcParser.parse(raw);
      expect(parsed.hasTimestamps, isFalse);
      expect(parsed.lines.length, 2);
      expect(parsed.lines[0].texts, ['Hello world', '你好世界']);
      expect(parsed.lines[1].texts, ['Second line']);
    });

    test('findActiveLineIndex tracks playback position with 150ms lead', () {
      final parsed = LrcParser.parse('''
[00:05.00]Line 0
[00:12.00]Line 1
[00:25.00]Line 2
''');
      expect(LrcParser.findActiveLineIndex(parsed.lines, 1000), -1);
      expect(LrcParser.findActiveLineIndex(parsed.lines, 4900), 0);
      expect(LrcParser.findActiveLineIndex(parsed.lines, 12000), 1);
      expect(LrcParser.findActiveLineIndex(parsed.lines, 30000), 2);
    });
  });
}
