import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'data/cache/track_file_store.dart';
import 'data/config/app_config_store.dart';
import 'data/db/music_dao.dart';
import 'data/db/music_database.dart';
import 'player/audio_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final prefs = await SharedPreferences.getInstance();
  final configStore = SharedPreferencesConfigStore(prefs);
  final db = await MusicDatabase.open();
  final dao = SqfliteMusicDao(db);
  final fileStore = await TrackFileStore.createDefault();
  final audioHandler = await initNeapuAudioHandler();

  runApp(
    ProviderScope(
      overrides: [
        appConfigStoreProvider.overrideWithValue(configStore),
        musicDaoProvider.overrideWithValue(dao),
        trackFileStoreProvider.overrideWithValue(fileStore),
        audioPlaybackEngineProvider.overrideWithValue(audioHandler),
      ],
      child: const NeapuMusicApp(),
    ),
  );
}
