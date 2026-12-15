import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'demo_app.dart';
import 'lock_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The developer panel (in-game menu → Developer) is for writing the story, not for players.
  final setup = StorySetup.assets(
    developer: kDebugMode,
    // Day 2's diary code (CE-11). Story steps name it with "custom": "lock_screen".
    customSteps: {"lock_screen": (context, step) => LockScreen(step: step)},
  );
  final language = StoryLanguage();
  await language.load(setup);
  runApp(DemoApp(setup: setup, language: language));
}
