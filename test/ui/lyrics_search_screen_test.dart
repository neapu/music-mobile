import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neapu_music/data/models/music_models.dart';
import 'package:neapu_music/ui/player/lyrics_search_screen.dart';
import 'package:neapu_music/ui/theme/app_theme.dart';

void main() {
  const sampleTrack = LocalTrack(
    hash: 'track-1',
    title: '夜曲 (Live)',
    artist: '周杰伦',
    album: '十一月的萧邦',
    duration: 226.0,
  );

  final sampleResults = <OnlineLyricsResult>[
    const OnlineLyricsResult(
      id: 1,
      trackName: '夜曲',
      artistName: '周杰伦',
      albumName: '十一月的萧邦',
      duration: 227.0,
      plainLyrics: '一群嗜血的蚂蚁\n被腐肉所吸引',
      syncedLyrics: '[00:25.10]一群嗜血的蚂蚁\n[00:28.50]被腐肉所吸引',
    ),
    const OnlineLyricsResult(
      id: 2,
      trackName: '夜曲 (纯文本版)',
      artistName: '周杰伦',
      albumName: '合集',
      duration: 260.0,
      plainLyrics: '纯文本歌词内容第一行\n纯文本歌词内容第二行',
    ),
  ];

  testWidgets(
    'auto-searches on open, filters synced results, previews and applies chosen lyrics',
    (tester) async {
      final searchedQueries = <String>[];
      String? returnedLyrics;

      await tester.pumpWidget(
        MaterialApp(
          theme: NeapuMusicTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    returnedLyrics = await Navigator.of(context).push<String>(
                      MaterialPageRoute<String>(
                        builder: (_) => LyricsSearchScreen(
                          track: sampleTrack,
                          onSearch: (query) async {
                            searchedQueries.add(query);
                            return sampleResults;
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('打开歌词搜索'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开歌词搜索'));
      await tester.pumpAndSettle();

      // Auto-searched on open with "title artist"
      expect(searchedQueries, ['夜曲 (Live) 周杰伦']);
      expect(find.text('在线搜索歌词'), findsOneWidget);
      expect(find.text('找到 2 条结果'), findsOneWidget);
      expect(find.text('时长匹配'), findsOneWidget);
      expect(find.text('精简歌名'), findsOneWidget);

      // Filter synced only
      await tester.tap(find.text('仅同步 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('夜曲 (纯文本版)'), findsNothing);
      expect(find.text('夜曲'), findsOneWidget);

      // Open preview sheet, switch to plain lyrics, and apply
      await tester.tap(find.text('夜曲'));
      await tester.pumpAndSettle();
      expect(find.text('应用同步歌词'), findsOneWidget);

      await tester.tap(find.text('纯文本'));
      await tester.pumpAndSettle();
      expect(find.text('应用纯文本歌词'), findsOneWidget);

      await tester.tap(find.text('应用纯文本歌词'));
      await tester.pumpAndSettle();

      expect(returnedLyrics, '一群嗜血的蚂蚁\n被腐肉所吸引');
      expect(find.text('打开歌词搜索'), findsOneWidget);
    },
  );

  testWidgets('quick query chip triggers re-search and empty state offers fallback', (
    tester,
  ) async {
    final searchedQueries = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: NeapuMusicTheme.light(),
        home: LyricsSearchScreen(
          track: sampleTrack,
          onSearch: (query) async {
            searchedQueries.add(query);
            if (query == '夜曲 (Live)') {
              return [sampleResults.first];
            }
            return const [];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(searchedQueries, ['夜曲 (Live) 周杰伦']);
    expect(find.text('未找到匹配的歌词'), findsOneWidget);
    expect(find.text('尝试「仅歌名」'), findsOneWidget);

    await tester.tap(find.text('尝试「仅歌名」'));
    await tester.pumpAndSettle();

    expect(searchedQueries, ['夜曲 (Live) 周杰伦', '夜曲 (Live)']);
    expect(find.text('找到 1 条结果'), findsOneWidget);
  });
}
