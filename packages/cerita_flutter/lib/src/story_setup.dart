import 'package:cerita_core/cerita_core.dart';
import 'package:flutter/widgets.dart';

import 'asset_engine_loader.dart';
import 'audio_helper.dart';
import 'common/custom_step_view.dart';
import 'l10n/localized_assets.dart';
import 'player_prefs.dart';
import 'shared_prefs_story_storage.dart';

/// Everything a story screen needs: asset locations, the loader, the save storage, the player settings
/// and the audio.
class StorySetup {
  final LoaderConfig config;
  final EngineLoader loader;
  final StoryStorage storage;
  final PlayerPrefs settings;

  /// Creates the audio of each story screen, which disposes it when it closes.
  final AudioHelper Function() audio;

  /// Adds the developer panel to the in-game menu: variables, jumps, story check and reload.
  /// For writers, keep it off in release builds.
  final bool developer;

  /// Finds per-locale voice clips.
  final LocalizedAssets assets;

  /// Asked before the story enters each conversation, see [StoryGate]. Null lets the story go anywhere.
  final StoryGate? gate;

  /// The screen shown over the story when [gate] keeps it out of a conversation, e.g. a store page. Null shows
  /// a plain notice with a way back.
  final StoryGateBuilder? gateBuilder;

  /// The built-in playtest log (presentation modes §9.3), when `playtestLog` is on. The developer panel and the
  /// admin sheet export and clear it.
  final PlaytestLog? playtestLog;

  /// The app's share action for an exported playtest log. Null offers only Copy.
  final Future<void> Function(String text)? sharePlaytestLog;

  /// The widget for each custom step name the story uses (presentation modes §10). A step whose name is missing
  /// stops the story with a notice.
  final Map<String, CustomStepBuilder> customSteps;

  final List<StoryObserver> _observers;

  /// Receive the story events of every story screen of this setup, with one session id (presentation modes §9).
  /// Null without observers or a playtest log, and then no event is made.
  late final StoryObservers? observers = _observers.isEmpty && playtestLog == null
      ? null
      : StoryObservers([..._observers, ?playtestLog]);

  StorySetup({
    required this.config,
    required this.loader,
    required this.storage,
    PlayerPrefs? settings,
    this.audio = AudioHelper.new,
    this.developer = false,
    LocalizedAssets? assets,
    this.gate,
    this.gateBuilder,
    List<StoryObserver> observers = const [],
    bool playtestLog = false,
    this.sharePlaytestLog,
    this.customSteps = const {},
  }) : settings = settings ?? PlayerPrefs(storage),
       assets = assets ?? LocalizedAssets(),
       playtestLog = playtestLog ? PlaytestLog(storage) : null,
       _observers = List.unmodifiable(observers);

  factory StorySetup.assets({
    LoaderConfig config = const LoaderConfig(),
    StoryStorage? storage,
    PlayerPrefs? settings,
    AudioHelper Function() audio = AudioHelper.new,
    bool developer = false,
    AssetBundle? bundle,
    StoryGate? gate,
    StoryGateBuilder? gateBuilder,
    List<StoryObserver> observers = const [],
    bool playtestLog = false,
    Future<void> Function(String text)? sharePlaytestLog,
    Map<String, CustomStepBuilder> customSteps = const {},
  }) {
    return StorySetup(
      config: config,
      loader: AssetEngineLoader(config, bundle: bundle),
      storage: storage ?? SharedPrefsStoryStorage(),
      settings: settings,
      audio: audio,
      developer: developer,
      assets: LocalizedAssets(bundle),
      gate: gate,
      gateBuilder: gateBuilder,
      observers: observers,
      playtestLog: playtestLog,
      sharePlaytestLog: sharePlaytestLog,
      customSteps: customSteps,
    );
  }

  /// CGs live in `bg/`; photos, voice notes and videos in `media/`.
  String mediaPath(MediaItemType item) => config.mediaPath(item);
}

/// What [StorySetup.gateBuilder] gets when the gate keeps the story out of [conversation].
class StoryGateRequest {
  final Conversation conversation;

  /// Plays on from where the story stood before the gate, once it may have opened (e.g. after a purchase). Null
  /// when there's nowhere to play on from, as in a chapter replay.
  final Future<void> Function()? reopen;

  /// Closes the story screen.
  final VoidCallback leave;

  const StoryGateRequest({required this.conversation, required this.reopen, required this.leave});
}

typedef StoryGateBuilder = Widget Function(BuildContext context, StoryGateRequest request);
