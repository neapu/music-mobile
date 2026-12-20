import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neapu_music/data/models/music_models.dart';
import 'package:neapu_music/ui/components/format_utils.dart';
import 'package:neapu_music/ui/player/track_quality_card.dart';
import 'package:neapu_music/ui/theme/app_theme.dart';

void main() {
  group('Audio quality formatters', () {
    test('formatSampleRate formats standard and Hi-Res rates cleanly', () {
      expect(formatSampleRate(44100), '44.1 kHz');
      expect(formatSampleRate(48000), '48 kHz');
      expect(formatSampleRate(88200), '88.2 kHz');
      expect(formatSampleRate(96000), '96 kHz');
      expect(formatSampleRate(176400), '176.4 kHz');
      expect(formatSampleRate(192000), '192 kHz');
      expect(formatSampleRate(null), '');
      expect(formatSampleRate(0), '');
    });

    test('formatBitDepth formats bit depths and omits null/zero', () {
      expect(formatBitDepth(16), '16-bit');
      expect(formatBitDepth(24), '24-bit');
      expect(formatBitDepth(32), '32-bit');
      expect(formatBitDepth(null), '');
      expect(formatBitDepth(0), '');
    });

    test('formatCodecLabel and formatCodecWithContainer distinguish ALAC vs AAC in M4A', () {
      expect(formatCodecLabel('MPEG 1 Layer 3', 'audio/mpeg'), 'MP3');
      expect(formatCodecLabel('MPEG-4/AAC', 'audio/mp4'), 'AAC');
      expect(formatCodecWithContainer('MPEG-4/AAC', 'audio/mp4'), 'AAC (M4A)');
      expect(formatCodecWithContainer('ALAC', 'audio/mp4'), 'ALAC (M4A)');
      expect(formatCodecWithContainer('FLAC', 'audio/flac'), 'FLAC');
      expect(formatCodecWithContainer(null, 'audio/ogg'), 'OGG');
    });

    test('resolveAudioQualityTier classifies Hi-Res, lossless, and lossy tracks', () {
      expect(
        resolveAudioQualityTier(
          const LocalTrack(
            hash: 'h1',
            title: 'HiRes',
            sampleRate: 96000,
            bitsPerSample: 24,
            lossless: true,
          ),
        ),
        AudioQualityTier.hiRes,
      );
      expect(
        resolveAudioQualityTier(
          const LocalTrack(
            hash: 'h2',
            title: 'HiRes24_44',
            sampleRate: 44100,
            bitsPerSample: 24,
            lossless: true,
          ),
        ),
        AudioQualityTier.hiRes,
      );
      expect(
        resolveAudioQualityTier(
          const LocalTrack(
            hash: 'h3',
            title: 'CDQuality',
            sampleRate: 44100,
            bitsPerSample: 16,
            lossless: true,
          ),
        ),
        AudioQualityTier.lossless,
      );
      expect(
        resolveAudioQualityTier(
          const LocalTrack(
            hash: 'h4',
            title: 'MP3',
            sampleRate: 44100,
            lossless: false,
          ),
        ),
        AudioQualityTier.lossy,
      );
      expect(
        resolveAudioQualityTier(const LocalTrack(hash: 'h5', title: 'Unknown')),
        isNull,
      );
    });
  });

  group('TrackQualityCard widget', () {
    testWidgets('renders full Hi-Res lossless specs including bit depth', (tester) async {
      const track = LocalTrack(
        hash: 'h1',
        title: 'Hi-Res Song',
        bitrate: 2850,
        sampleRate: 96000,
        bitsPerSample: 24,
        codec: 'ALAC',
        lossless: true,
        mimeType: 'audio/mp4',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: NeapuMusicTheme.light(),
          home: const Scaffold(
            body: TrackQualityCard(
              track: track,
              isPlayingLocalFile: true,
            ),
          ),
        ),
      );

      expect(find.text('本地缓存'), findsOneWidget);
      expect(find.text('Hi-Res 无损'), findsOneWidget);
      expect(find.text('ALAC (M4A)'), findsOneWidget);
      expect(find.text('2850 kbps'), findsOneWidget);
      expect(find.text('96 kHz'), findsOneWidget);
      expect(find.text('24-bit'), findsOneWidget);
    });

    testWidgets('omits bit depth cell for lossy MP3 tracks', (tester) async {
      const track = LocalTrack(
        hash: 'h2',
        title: 'Lossy Song',
        bitrate: 320,
        sampleRate: 44100,
        codec: 'MPEG 1 Layer 3',
        lossless: false,
        mimeType: 'audio/mpeg',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: NeapuMusicTheme.dark(),
          home: const Scaffold(
            body: TrackQualityCard(
              track: track,
              isPlayingLocalFile: false,
            ),
          ),
        ),
      );

      expect(find.text('在线流式'), findsOneWidget);
      expect(find.text('有损'), findsOneWidget);
      expect(find.text('MP3'), findsOneWidget);
      expect(find.text('320 kbps'), findsOneWidget);
      expect(find.text('44.1 kHz'), findsOneWidget);
      expect(find.text('位深'), findsNothing);
    });
  });
}
