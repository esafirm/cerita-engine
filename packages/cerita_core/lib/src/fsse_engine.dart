import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;
import 'dart:math';

import 'data/channel.dart';
import 'data/clue.dart';
import 'data/conversation.dart';
import 'data/item_result.dart';
import 'data/items/base.dart';
import 'data/items/branch.dart';
import 'data/items/choice.dart';
import 'data/items/custom.dart';
import 'data/items/ending.dart';
import 'data/items/evidence.dart';
import 'data/items/flow.dart';
import 'data/items/input.dart';
import 'data/items/media.dart';
import 'data/items/narration.dart';
import 'data/items/phone.dart';
import 'data/items/stage.dart';
import 'data/items/text.dart';
import 'data/items/profile_info.dart';
import 'data/profile.dart';
import 'data/effect.dart';
import 'data/scene.dart';
import 'l10n/localized_text.dart';
import 'loader.dart';
import 'observer/story_observer.dart';
import 'state/meta_state.dart';
import 'state/rollback.dart';
import 'state/save_slot.dart';
import 'state/stage_state.dart';
import 'state/story_state.dart';
import 'state/story_storage.dart';
import 'state/transcript.dart';
import 'utils/condition_evaluator.dart';
import 'utils/text_markup.dart';
import 'utils/var_replacer.dart';

export 'loader.dart';

abstract class FsseEngine {
  /// Advance to the next eligible item, optionally applying [prevResult]
  /// from an INPUT or CHOICE item.
  Future<ItemType> next({ItemResult? prevResult});

  /// Return the current active item without advancing the index.
  Future<ItemType> get();

  /// Read the current playthrough's variable and stats store.
  Map<String, dynamic> getDataMap();

  /// Resolve the character Profile for a given [itemType].
  Profile? getProfile(ItemType itemType);
}

abstract mixin class EngineListener {
  /// Called when a new conversation starts with its scene (mode, background, music...).
  void onNewScene(Scene scene);

  void onConversationStarted(Conversation conversation) {}

  /// [item] is in the active language, so it can be named by its `title`.
  void onMediaUnlocked(MediaItemType item) {}

  void onEndingUnlocked(EndingItemType ending) {}

  void onCheckpointUnlocked(Checkpoint checkpoint) {}

  /// Called once for each clue a step of the story finds, in `clues.json` order. Not called when a load,
  /// checkpoint or rollback restores clues.
  void onClueFound(Clue clue) {}
}

/// What the story did at an item, for [RealFsseEngine.tracer].
enum ItemPass {
  /// Its condition was false, or a `CHOICE` had no option to show, so the story went on after it.
  skipped,

  /// Delivered, or for a silent `SET`, `JUMP`, `CALL` or `RETURN`, applied.
  played,

  /// A `BRANCH` took the route at the given index, or with -1 none of them: its fallback, or the next item.
  branch,

  /// The `CHOICE` option at the given index was picked.
  option,

  /// An evidence question played the response at the given index, or a `CUSTOM` step the outcome at it.
  response,

  /// An evidence question played its retry, or asked again, after a clue without a response.
  retry,

  /// An evidence question played its fallback, or nothing when it has none: no retries left, no clue found, or a
  /// timeout without a timeout outcome. A `CUSTOM` step got a result that matches no outcome.
  fallback,

  /// An evidence question played its timeout outcome.
  timeout,
}

/// Told about each item the story passes, silent and skipped ones included: its conversation key and index, what
/// happened there, and the option or route index for [ItemPass.branch], [ItemPass.option] and [ItemPass.response].
/// For tools such as route coverage (authoring tools §6).
typedef ItemTracer = void Function(String conversationKey, int index, ItemPass pass, int? option);

/// Thrown by [FsseEngine.next] when a conversation runs out of items without a target.
class EndOfStoryException implements Exception {
  final String conversationKey;

  const EndOfStoryException(this.conversationKey);

  @override
  String toString() => "EndOfStoryException: no more items in '$conversationKey'";
}

/// Asked before the story enters a [Conversation]: false keeps the player out of it. A story that sells part of
/// itself decides here, by chapter or key, without the engine knowing about the store.
typedef StoryGate = FutureOr<bool> Function(Conversation conversation);

/// Thrown by [RealFsseEngine.start], [RealFsseEngine.next] and [RealFsseEngine.jumpTo] when the
/// [RealFsseEngine.gate] keeps the story out of [conversation]. The engine is left part way through the move, so
/// play goes on from a save or a fresh [RealFsseEngine.start], not from another `next`.
class StoryGateException implements Exception {
  final Conversation conversation;

  const StoryGateException(this.conversation);

  @override
  String toString() => "StoryGateException: '${conversation.key}' is closed";
}

/* Impl */
/* ------------------------------------------ */

class RealFsseEngine extends FsseEngine {
  static const _tag = "FSSE";
  static const _maxJumps = 64;
  static const _maxRollback = 100;

  final EngineLoader loader;
  final StoryStorage? storage;
  final ConditionEvaluator evaluator;
  EngineListener? listener;

  /// Asked before every conversation the story enters, see [StoryGate]. Null lets the story go anywhere.
  StoryGate? gate;

  /// Receive story events (engine §11). Null, the default, sends nothing, as headless runs need.
  StoryObservers? observers;

  /// Plays without a transcript, rollback frames, read lines or choice marks, for tools that play many routes:
  /// route coverage and the admin unlocker (authoring tools §6.2). [history] stays empty, [rollback] finds nothing,
  /// and [GlobalMetaState.seenItems] and [GlobalMetaState.chosenChoices] aren't written.
  bool headless = false;

  /// Told about every item the story passes, see [ItemTracer]. Null, the default, costs nothing.
  ItemTracer? tracer;

  RealFsseEngine(
    this.loader, {
    this.listener,
    this.storage,
    this.gate,
    this.observers,
    this.evaluator = const ConditionEvaluator(),
  });

  /// A copy of the playthrough that plays on from the same point without touching this one (authoring tools
  /// §6.2). A pending `CHOICE` or `INPUT` stays pending, so the copy is answered with `next(prevResult: ...)`.
  ///
  /// The copy shares what the engine loaded, the loader, the evaluator (and so the source of `random()`), the
  /// [gate] and the [tracer]. It copies the variables, position, scene, call stack, `once` options used, evidence
  /// retries, stage and the meta-state. It has no [storage], [listener] or [observers]: what a copy plays is
  /// never saved, shown or reported, and it has no [playthroughId]. A [headless] copy copies no transcript,
  /// rollback frames or read lines.
  RealFsseEngine fork() {
    final copy = RealFsseEngine(loader, gate: gate, evaluator: evaluator)
      ..headless = headless
      ..tracer = tracer
      ..playthroughModified = playthroughModified
      .._chapter = _chapter
      .._chapterPending = _chapterPending
      ..profileData = profileData
      ..channels = channels
      ..clues = clues
      .._cluesById = _cluesById
      ..storyLocales = storyLocales
      .._locale = _locale
      ..playerFallbackName = playerFallbackName
      ..meta = meta.copy(withSeenItems: !headless)
      ..currentConversation = currentConversation
      ..dialogIndex = dialogIndex
      .._scene = _scene
      ..stage = stage.copy()
      .._replay = _replay
      .._replayChapter = _replayChapter
      ..lastItemPreviouslySeen = lastItemPreviouslySeen
      .._awaitingResult = _awaitingResult
      .._preAwaitingDataMap = _preAwaitingDataMap == null ? null : Map.of(_preAwaitingDataMap!)
      .._lastItemKey = _lastItemKey
      .._started = _started;
    copy.dataMap.addAll(dataMap);
    copy._callStack.addAll(_callStack);
    copy._chosen.addAll(_chosen);
    copy._viewedClues.addAll(_viewedClues);
    copy._evidenceTries.addAll(_evidenceTries);
    copy._cluesFoundOnce.addAll(_cluesFoundOnce);
    if (headless) {
      copy._rolls.restore(base: _rolls.position);
    } else {
      copy._history.addAll(_history);
      copy._frames.addAll(_frames);
      copy._conversations.addAll(_conversations);
      copy._answers.addAll(_answers);
      copy._undoneAnswers.addAll(_undoneAnswers);
      copy._rolls.restore(rolls: _rolls.rolls, base: _rolls.base, position: _rolls.position);
    }
    return copy;
  }

  RealFsseEngine.withListener(this.loader, this.listener) : storage = null, evaluator = const ConditionEvaluator();

  static final Random _idRandom = Random.secure();

  /// The playthrough's id for the story observer, kept in saves (engine §11.6). Null before [start].
  String? playthroughId;

  /// The developer panel changed this playthrough: every later event is marked `modified`.
  bool playthroughModified = false;

  /// The current chapter in the source language, as the observer reports it.
  String? _chapter;

  /// The story entered a new chapter, and Chapter started waits for its first delivered item.
  bool _chapterPending = false;

  /// While [start] runs: which entry it is, so a gate that blocks it says so. Story events aren't sent then.
  String? _entry;

  /// The playthrough id of the save [start] loads, for a gate that blocks the load.
  String? _entryPlaythrough;

  bool _returning = false;

  /// Choices answered since [start]: their `<conversation_key>#<index>` and the transcript length then.
  final List<(String, int)> _answers = [];

  /// Choices whose answer a rollback went back past.
  final Set<String> _undoneAnswers = {};

  /// Clues found since [start], not rolled back.
  final Set<String> _cluesFoundOnce = {};

  /// `random()` results, replayed after a rollback.
  late final RollLog _rolls = RollLog(evaluator.random);

  /// [evaluator] drawing its random numbers from [_rolls].
  late final ConditionEvaluator _evaluator = ConditionEvaluator(_rolls);

  /// The cast. Empty until [start] reads the story.
  ProfileData profileData = const ProfileData([]);
  List<Channel> channels = const [];
  ClueCatalog clues = ClueCatalog.empty;
  Map<String, Clue> _cluesById = const {};

  /// The story's languages, from `index.json`.
  StoryLocales storyLocales = const StoryLocales();
  String? _locale;
  Map<String, Profile>? _localizedProfilesById;
  Map<String, Channel>? _localizedChannelsById;

  /// Name of the player profile until `NAME` is set.
  String playerFallbackName = "You";
  GlobalMetaState meta = GlobalMetaState();

  Conversation? currentConversation;
  int dialogIndex = 0;

  /// Scene of [currentConversation], or the one it continues when it has no `scene`.
  Scene? _scene;

  /// Playthrough variables. Expressions see them through [state], together with `persistent.*` and the
  /// read-only `meta.*` memory.
  final Map<String, dynamic> dataMap = {};
  late final StoryState state = StoryState(dataMap, () => meta);

  /// The VN stage. Saved with the playthrough.
  StageState stage = StageState();

  final List<TranscriptEntry> _history = [];
  final List<CallFrame> _callStack = [];

  /// `once` choices picked in this playthrough.
  final Set<String> _chosen = {};

  /// Clues the player has seen on the Case Board.
  final Set<String> _viewedClues = {};

  /// Retries used by evidence questions waiting for a final answer, by `<conversation_key>#<index>`.
  final Map<String, int> _evidenceTries = {};

  /// State after each recently delivered item, oldest first. The last one is the current state.
  final List<RollbackFrame> _frames = [];

  /// The latest loaded copy of every conversation a frame or the pointer is in, by key.
  final Map<String, Conversation> _conversations = {};

  bool _replay = false;

  /// The chapter being replayed (in the story's source language). Entering a conversation of another chapter ends
  /// the replay.
  String? _replayChapter;

  /// Whether the last item returned by [next] had been delivered in an earlier playthrough.
  bool lastItemPreviouslySeen = false;

  /// True while the last returned item is a CHOICE / INPUT waiting for its [ItemResult].
  bool _awaitingResult = false;

  /// Playthrough variables before a pending CHOICE / INPUT applied its item-level effects, so [snapshot] doesn't
  /// replay those effects when the prompt is reissued on load.
  Map<String, dynamic>? _preAwaitingDataMap;

  /// Set by [_enterConversation] when a new scene becomes active, read by [nextOrPause].
  bool _enteredNewScene = false;

  /// `<conversation_key>#<index>` of the last returned item.
  String? _lastItemKey;

  bool _metaDirty = false;
  bool _seenDirty = false;
  bool _started = false;

  late final List<TranscriptEntry> history = UnmodifiableListView(_history);

  /// Where each pending `CALL` returns to, oldest first.
  late final List<CallFrame> callStack = UnmodifiableListView(_callStack);

  /// The `once` options picked in this playthrough, as `<conversation_key>#<index>#<option>`.
  late final Set<String> chosenOnce = UnmodifiableSetView(_chosen);

  /// Retries used by evidence questions waiting for a final answer, by `<conversation_key>#<index>`.
  late final Map<String, int> evidenceTries = UnmodifiableMapView(_evidenceTries);

  Scene? get currentScene => _scene;

  /// True while replaying a single chapter, see [start].
  bool get replaying => _replay;

  /// The player's language. Null shows the story's source language. Can change at any time: the next item,
  /// profiles and channels follow it, and [history] keeps every language.
  String? get locale => _locale;

  set locale(String? locale) {
    if (locale == _locale) return;
    _locale = locale;
    _localizedProfilesById = null;
    _localizedChannelsById = null;
  }

  Localizer get localizer => Localizer(locale: _locale, sourceLocale: storyLocales.source);

  /// Source-language chapter heading, used for replay boundaries regardless of active locale or partial translations.
  String? _sourceChapter(Conversation conversation) =>
      conversation.chapterText?.resolve(storyLocales.source, source: storyLocales.source);

  /// Starts a playthrough: fresh from `index.json`, from a [save] slot, or from a [checkpoint].
  /// With [replay], only the [checkpoint]'s chapter is played: entering a conversation of another
  /// chapter throws [EndOfStoryException]. Throws [StoryGateException] when the [gate] keeps the story out of the
  /// conversation it starts in. With [reopened], the [save] is the autosave the story plays on from after a gate
  /// closed it during play, which the observer reports as such.
  Future<void> start({SaveSlot? save, Checkpoint? checkpoint, bool replay = false, bool reopened = false}) async {
    final package = await loader.initialLoad();
    profileData = package.profiles;
    channels = package.channels;
    clues = package.clues;
    _cluesById = {for (final clue in clues.clues) clue.id: clue};
    storyLocales = package.conversation.locales;
    _localizedProfilesById = null;
    _localizedChannelsById = null;
    meta = await storage?.loadMeta() ?? meta;

    dataMap.clear();
    _history.clear();
    _callStack.clear();
    _chosen.clear();
    _viewedClues.clear();
    _evidenceTries.clear();
    _frames.clear();
    _conversations.clear();
    _rolls.restore();
    _replay = false;
    _replayChapter = null;
    stage = StageState();
    currentConversation = null;
    _scene = null;
    _awaitingResult = false;
    _preAwaitingDataMap = null;
    _lastItemKey = null;
    _chapter = null;
    _chapterPending = false;
    _answers.clear();
    _undoneAnswers.clear();
    _started = true;
    _entry = save != null
        ? "load"
        : checkpoint == null
        ? "new_game"
        : replay
        ? "replay"
        : "checkpoint";
    _entryPlaythrough = save?.playthrough?.id;
    try {
      await _startAt(package, save: save, checkpoint: checkpoint, replay: replay);
    } finally {
      _entry = null;
      _entryPlaythrough = null;
    }
    _cluesFoundOnce
      ..clear()
      ..addAll(_foundIds());
    _reportEntry(save: save, checkpoint: checkpoint, reopened: reopened);
    developer.log("Package loaded", name: _tag);
  }

  Future<void> _startAt(EnginePackage package, {SaveSlot? save, Checkpoint? checkpoint, bool replay = false}) async {
    if (save != null) {
      _chapter = save.playthrough?.chapter ?? save.chapter?.resolve(storyLocales.source, source: storyLocales.source);
      dataMap.addAll(save.dataMap);
      _history.addAll(save.history);
      _callStack.addAll(save.callStack);
      _chosen.addAll(save.chosen);
      _evidenceTries.addAll(save.evidenceTries);
      // Older saves didn't record viewed clues: what was found counts as seen.
      _viewedClues.addAll(save.viewedClues ?? _foundIds());
      _scene = save.scene;
      final conversation = await loader.loadConversation(save.conversationKey);
      await _enterConversation(conversation, index: save.dialogIndex);
      // A conversation without a scene kept the saved one, but the listener has not seen it yet.
      if (!conversation.hasScene && _scene != null) listener?.onNewScene(_scene!);
      if (save.stage != null) stage = _copyStage(save.stage!);
      _hearMusic();
      final log = save.rollback;
      if (log != null && log.frames.isNotEmpty) {
        await _restoreFrames(log);
        _lastItemKey = log.frames.last.lastItemKey;
      } else {
        // An older save: the loaded line is the first rollback target.
        final last = _history.lastWhere(
          (entry) => !entry.isPlayer && entry.conversationKey == conversation.key,
          orElse: () => TranscriptEntry(conversationKey: conversation.key, mode: SceneMode.vn),
        );
        if (last.itemType case final item?) _pushFrame(item);
      }
    } else if (checkpoint != null) {
      dataMap.addAll(checkpoint.dataMap);
      _viewedClues.addAll(_foundIds());
      final conversation = await loader.loadConversation(checkpoint.conversationKey);
      if (replay) {
        _replay = true;
        _replayChapter = _sourceChapter(conversation);
      }
      await _enterConversation(conversation);
    } else {
      await _enterConversation(package.conversation);
    }
  }

  /// Gives the playthrough its id and sends what the entry sends (engine §11.3).
  void _reportEntry({SaveSlot? save, Checkpoint? checkpoint, required bool reopened}) {
    final info = save?.playthrough;
    if (save != null && info != null) {
      playthroughId = info.id;
      playthroughModified = info.modified;
    } else {
      playthroughId = observers?.newId() ?? _newId();
      playthroughModified = false;
    }
    if (save == null) {
      _send(StoryEventType.playthroughStarted, {
        "how": checkpoint == null
            ? "new_game"
            : _replay
            ? "replay"
            : "checkpoint",
        if (checkpoint != null) "checkpoint": checkpoint.conversationKey,
      });
      return;
    }
    if (info == null) _send(StoryEventType.playthroughStarted, {"how": "old_save"}, restore: true);
    _send(StoryEventType.positionRestored, {
      "why": reopened ? "gate_reopened" : "load",
      if (!reopened)
        "slot": switch (save.slotId) {
          SaveSlot.autoSlotId => "auto",
          SaveSlot.quickSlotId => "quick",
          _ => "manual",
        },
    }, restore: true);
  }

  static String _newId() =>
      [for (var i = 0; i < 16; i++) _idRandom.nextInt(256).toRadixString(16).padLeft(2, "0")].join();

  /// Sends a story event of the Flutter layer (skip, auto, saves, session pauses) with the engine's envelope.
  void report(StoryEventType type, [Map<String, Object?> data = const {}]) => _send(type, data);

  /// The item [key] (`<conversation_key>#<index>`) names, with its label.
  StoryPosition? _positionOf(String? key) {
    if (key == null) return null;
    final hash = key.lastIndexOf("#");
    return StoryPosition(key.substring(0, hash), int.parse(key.substring(hash + 1)), label: _rawItem(key)?.id);
  }

  /// The last item delivered, or where the story stands when none was.
  StoryPosition? get position {
    if (_lastItemKey != null) return _positionOf(_lastItemKey);
    final conversation = currentConversation;
    if (conversation == null) return null;
    return _positionOf("${conversation.key}#${max(dialogIndex - 1, 0)}");
  }

  void _send(
    StoryEventType type,
    Map<String, Object?> data, {
    StoryPosition? at,
    bool restore = false,
    bool blockedEntry = false,
  }) {
    final observers = this.observers;
    if (observers == null || observers.isEmpty) return;
    observers.add(
      StoryEvent(
        type: type,
        kind: _replay
            ? StoryEventKind.replay
            : restore
            ? StoryEventKind.restore
            : StoryEventKind.action,
        time: DateTime.now(),
        seq: observers.nextSeq(),
        session: observers.sessionId,
        playthrough: blockedEntry ? _entryPlaythrough : playthroughId,
        modified: !blockedEntry && playthroughModified,
        locale: localizer.activeLocale,
        chapter: blockedEntry ? null : _chapter,
        at: blockedEntry ? null : at ?? position,
        data: data,
      ),
    );
  }

  /// Whether [condition] reads cross-playthrough memory.
  static bool _readsMemory(String? condition) =>
      condition != null && ConditionEvaluator.variablesOf(condition).any(StoryState.isMeta);

  /// The item as written in the story, at [key] (`<conversation_key>#<index>`).
  ItemType? _rawItem(String? key) {
    if (key == null) return null;
    final hash = key.lastIndexOf("#");
    final name = key.substring(0, hash);
    final conversation = _conversations[name] ?? (currentConversation?.key == name ? currentConversation : null);
    return conversation?.conversations.elementAtOrNull(int.parse(key.substring(hash + 1)));
  }

  @override
  Future<ItemType> next({ItemResult? prevResult}) async => (await nextOrPause(prevResult: prevResult))!;

  /// Advances the story like [next], but stops before resolving or executing items in a newly entered scene when
  /// [stopAtScene] returns true (e.g. a ringing call waiting to be answered). Returns `null` when paused there so
  /// the next [next] / [nextOrPause] call executes that scene's first item. With [deferSeenFlush], newly seen item
  /// flags are buffered until the next [saveTo], [flushMeta], urgent meta change, or end of story.
  Future<ItemType?> nextOrPause({
    ItemResult? prevResult,
    bool Function(Scene scene)? stopAtScene,
    bool deferSeenFlush = false,
  }) async {
    if (!headless) developer.log("Request next with index: $dialogIndex", name: _tag);

    await _ensureStarted();
    // Only a listener or an observer hears about clues found. A headless run with neither skips the check.
    final tellClues = !headless || listener != null || !(observers?.isEmpty ?? true);
    final found = tellClues ? _foundIds() : const <String>{};
    void notifyNewClues() {
      if (!tellClues) return;
      final variables = _clueVariables;
      for (final (index, clue) in clues.clues.indexed) {
        if (dataMap[variables[index]] != true || found.contains(clue.id)) continue;
        listener?.onClueFound(clue);
        _send(StoryEventType.clueFound, {"clue": clue.id, "first": _cluesFoundOnce.add(clue.id)});
      }
    }

    try {
      _enteredNewScene = false;
      await _handleResult(prevResult);
      if (stopAtScene != null && _enteredNewScene && _scene != null && stopAtScene(_scene!)) {
        await _flushMeta();
        notifyNewClues();
        return null;
      }

      final resolved = await _resolveCurrentItem(execute: true, stopAtScene: stopAtScene);
      if (resolved == null) {
        await _flushMeta();
        notifyNewClues();
        return null;
      }
      final (item, prePrepared, effectsApplied) = resolved;
      final executed = await _execute(item, prePrepared: prePrepared, effectsApplied: effectsApplied);
      if (headless) {
        // No rollback, so no roll needs keeping.
        _rolls.dropBefore(_rolls.position);
      } else {
        _pushFrame(executed);
      }
      await _flushMeta(includeSeen: !deferSeenFlush);
      notifyNewClues();
      return executed;
    } on EndOfStoryException {
      await _flushMeta();
      notifyNewClues();
      rethrow;
    }
  }

  /// Writes any buffered meta-state changes (such as deferred `seenItems` during skip mode) to storage.
  Future<void> flushMeta() => _flushMeta();

  /// Continues the story at [target] (`conv`, `#label` or `conv#label`), keeping the variables. For the
  /// developer panel: the next [next] returns the item there. Marks the playthrough as changed by the developer
  /// (engine §11.6). Hanging up a call is [hangUp], which isn't.
  Future<void> jumpTo(String target) async {
    await _ensureStarted();
    _developerChange({"change": "jump", "target": target});
    _awaitingResult = false;
    _preAwaitingDataMap = null;
    await _jump(target);
  }

  /// Ends the call of the current `CALL` scene and continues at its `hangup` target, keeping the variables: the
  /// player's End or Decline, for the UI and for headless tools (engine §8.2). [declined]: it was still ringing.
  /// Throws [StateError] when the scene isn't a call with a `hangup` target, and [StoryGateException] when the gate
  /// keeps the story out of it.
  Future<void> hangUp({bool declined = false}) async {
    await _ensureStarted();
    final scene = _scene;
    final target = scene?.hangUp;
    if (scene == null || scene.mode != SceneMode.call || target == null) {
      throw StateError("Can't hang up: '${currentConversation?.key}' isn't a call with a hangup target");
    }
    _send(StoryEventType.callHungUp, {"call": currentConversation!.key, "declined": declined});
    _awaitingResult = false;
    _preAwaitingDataMap = null;
    await _jump(target);
  }

  void _developerChange(Map<String, Object?> data) {
    playthroughModified = true;
    _send(StoryEventType.developerChange, data);
  }

  /// Reads the current conversation again and returns the current item as it is written now, for a
  /// developer reload. Its effects are not applied again, and its transcript line is replaced. The
  /// pointer stays, so if items were added or removed above it, this may be another item. Null when
  /// there is no current item.
  Future<ItemType?> reloadCurrent() async {
    final current = currentConversation;
    if (current == null) return null;
    loader.clearCache();
    final conversation = await loader.loadConversation(current.key);
    currentConversation = conversation;
    _conversations[conversation.key] = conversation;
    final index = dialogIndex - 1;
    if (index < 0 || index >= conversation.conversations.length) return null;

    dialogIndex = index;
    final item = _prepare(conversation.conversations[index]);
    dialogIndex = index + 1;
    final last = _history.lastOrNull;
    if (item is! StageItemType && last != null && !last.isPlayer && last.conversationKey == conversation.key) {
      _history[_history.length - 1] = TranscriptEntry(
        conversationKey: last.conversationKey,
        mode: last.mode,
        channelId: last.channelId,
        owner: last.owner,
        item: item.toJson(),
      );
    }
    _awaitingResult = _isPrompt(item);
    if (!_awaitingResult) _preAwaitingDataMap = null;
    return item;
  }

  /// Sets [variable], a playthrough or `persistent.*` one, from the developer panel. Marks the playthrough as
  /// changed by the developer (engine §11.6).
  Future<void> setVariable(String variable, dynamic value) async {
    _developerChange({"change": "variable", "variable": variable});
    state[variable] = value;
    if (_preAwaitingDataMap != null && !StoryState.isPersistent(variable) && !StoryState.isMeta(variable)) {
      _preAwaitingDataMap![variable] = value;
    }
    await _flushMeta();
  }

  /// Whether [clue] is found in this playthrough: its `clue_<id>` variable is `true`.
  bool isClueFound(Clue clue) => dataMap[clue.variable] == true;

  /// The clues found in this playthrough, in `clues.json` order.
  List<Clue> get foundClues => clues.clues.where(isClueFound).toList();

  Set<String> _foundIds() {
    final variables = _clueVariables;
    return {
      for (final (index, clue) in clues.clues.indexed)
        if (dataMap[variables[index]] == true) clue.id,
    };
  }

  bool _anyClueFound() => _clueVariables.any((variable) => dataMap[variable] == true);

  ClueCatalog? _clueVariablesOf;
  List<String> _clueVariablesCache = const [];

  /// The variable of each of [clues], in `clues.json` order, built once per catalog.
  List<String> get _clueVariables {
    if (!identical(_clueVariablesOf, clues)) {
      _clueVariablesOf = clues;
      _clueVariablesCache = [for (final clue in clues.clues) clue.variable];
    }
    return _clueVariablesCache;
  }

  /// Ids of the clues the player has seen on the Case Board.
  Set<String> get viewedClues => Set.unmodifiable(_viewedClues);

  /// Found clues the player hasn't seen on the Case Board yet.
  List<Clue> get newClues => foundClues.where((clue) => !_viewedClues.contains(clue.id)).toList();

  /// Marks clues as seen on the Case Board. Saved with the playthrough, not rolled back.
  void markCluesViewed(Iterable<String> ids) => _viewedClues.addAll(ids);

  /// Whether [rollback] has a line to go back to. With [historyIndex], whether the line at that
  /// transcript index can be rolled back to.
  bool canRollback({int? historyIndex}) => _rollbackTarget(historyIndex) != null;

  /// Where the story goes before it shows its next item, without going there: null while the next item is in the
  /// current conversation, else the conversation it is in and the scene it plays in. The record's `next` is null
  /// when the story ends first. Follows conditions, `BRANCH`, `JUMP`, `CALL` and `RETURN` as [next] does, but
  /// applies no effects, so a condition that reads a variable set on the way is read as it is now.
  Future<({Conversation? next, Scene? scene})?> peekExit() async {
    var conversation = currentConversation;
    if (conversation == null) return null;
    var index = dialogIndex;
    var scene = _scene;
    final callStack = _callStack.toList();
    // Isolated evaluator over recorded rolls only, so preview never consumes or guesses live randomness.
    final previewEvaluator = ConditionEvaluator(_rolls.preview(() => throw const _UndeterminedPreview()));
    final previewData = Map.of(dataMap);
    GlobalMetaState? previewMeta;
    final previewState = StoryState(previewData, () => previewMeta ?? meta);

    void applyPreviewEffects(List<Effect> effects) {
      for (final effect in effects) {
        if (effect.op == EffectOp.metaSet || StoryState.isPersistent(effect.variable)) {
          previewMeta ??= GlobalMetaState.fromJson(meta.toJson());
        }
        if (effect.op == EffectOp.metaSet) {
          previewMeta!.rememberedFacts.add(effect.variable);
        } else {
          effect.apply(previewState, previewEvaluator);
        }
      }
    }

    Future<bool> enter(String key, int at) async {
      final entered = _conversations[key] ?? await loader.loadConversation(key);
      final chapter = _replayChapter;
      final enteredChapter = _sourceChapter(entered);
      if (chapter != null && enteredChapter != null && enteredChapter != chapter) return false;
      conversation = entered;
      index = at;
      if (entered.hasScene) scene = entered.scene;
      return true;
    }

    try {
      for (var steps = 0; steps < _maxJumps; steps++) {
        final current = conversation!;
        if (index >= current.conversations.length) {
          if (callStack.isEmpty) return (next: null, scene: null);
          final frame = callStack.removeLast();
          if (!await enter(frame.conversationKey, frame.dialogIndex)) return (next: null, scene: null);
          continue;
        }
        final item = current.conversations[index];
        if (!previewEvaluator.evaluate(item.condition, previewState)) {
          index++;
          continue;
        }
        final String target;
        switch (item) {
          case BranchItemType():
            applyPreviewEffects(item.effects);
            final branch =
                item.branches
                    .where((branch) => previewEvaluator.evaluate(branch.condition, previewState))
                    .firstOrNull
                    ?.target ??
                item.fallbackTarget;
            if (branch == null) {
              index++;
              continue;
            }
            target = branch;
          case JumpItemType():
            applyPreviewEffects(item.effects);
            target = item.target;
          case CallItemType():
            applyPreviewEffects(item.effects);
            callStack.add(CallFrame(current.key, index + 1));
            target = item.target;
          case ReturnItemType():
            applyPreviewEffects(item.effects);
            if (callStack.isEmpty) return (next: null, scene: null);
            final frame = callStack.removeLast();
            if (!await enter(frame.conversationKey, frame.dialogIndex)) return (next: null, scene: null);
            continue;
          case FlowItemType():
            applyPreviewEffects(item.effects);
            index++;
            continue;
          default:
            return identical(current, currentConversation) ? null : (next: current, scene: scene);
        }
        final hash = target.indexOf("#");
        final key = hash < 0 ? target : target.substring(0, hash);
        final label = hash < 0 ? null : target.substring(hash + 1);
        if (key.isNotEmpty && !await enter(key, 0)) return (next: null, scene: null);
        if (label != null) {
          index = conversation!.conversations.indexWhere((item) => item.id == label);
          if (index < 0) return null;
        } else if (key.isEmpty) {
          index = 0;
        }
      }
    } on _UndeterminedPreview {
      return null;
    } on ConditionException {
      return null;
    }
    return null;
  }

  /// Restores the state right after the previous line was delivered, or after the line at transcript
  /// [historyIndex], and returns that line. Null if there is none. The meta-state is not rolled back.
  ItemType? rollback({int? historyIndex}) {
    final index = _rollbackTarget(historyIndex);
    if (index == null) return null;
    final frame = _frames[index];
    final lines = _frames.skip(index + 1).where((frame) => frame.isTarget).length;
    final from = position;
    _frames.removeRange(index + 1, _frames.length);

    final previousScene = _scene;
    final previousConversation = currentConversation;
    _restoreFrame(frame);
    _chapter = frame.chapter ?? _sourceChapter(currentConversation!) ?? _chapter;
    _chapterPending = false;
    // A choice answered after this line will be answered again.
    while (_answers.isNotEmpty && _answers.last.$2 >= frame.historyLength) {
      _undoneAnswers.add(_answers.removeLast().$1);
    }
    _send(StoryEventType.positionRestored, {"why": "rollback", "from": from?.toJson(), "lines": lines}, restore: true);

    if (!_sameScene(previousScene, _scene) && _scene != null) listener?.onNewScene(_scene!);
    if (previousConversation?.key != currentConversation!.key) listener?.onConversationStarted(currentConversation!);
    // The frame may come from a save, or the player may have switched language since.
    return frame.item.localized(localizer);
  }

  void _restoreFrame(RollbackFrame frame) {
    currentConversation = _conversations[frame.conversationKey];
    dialogIndex = frame.dialogIndex;
    _scene = frame.scene;
    dataMap
      ..clear()
      ..addAll(frame.dataMap);
    _history.removeRange(frame.historyLength, _history.length);
    _callStack
      ..clear()
      ..addAll(frame.callStack);
    _chosen
      ..clear()
      ..addAll(frame.chosen);
    _evidenceTries
      ..clear()
      ..addAll(frame.evidenceTries);
    stage = _copyStage(frame.stage);
    _awaitingResult = frame.awaitingResult;
    _preAwaitingDataMap = frame.preAwaitingDataMap == null ? null : Map.of(frame.preAwaitingDataMap!);
    _lastItemKey = frame.lastItemKey;
    lastItemPreviouslySeen = frame.previouslySeen;
    _rolls.position = frame.roll;
  }

  static bool _sameScene(Scene? a, Scene? b) => identical(a, b) || a == b;

  /// Index in [_frames] of the newest line before the current one (or at [historyIndex]).
  int? _rollbackTarget(int? historyIndex) {
    for (var i = _frames.length - 2; i >= 0; i--) {
      final frame = _frames[i];
      if (frame.isTarget && (historyIndex == null || frame.historyLength - 1 == historyIndex)) return i;
    }
    return null;
  }

  void _pushFrame(ItemType item) {
    final conversation = currentConversation!;
    _conversations[conversation.key] = conversation;
    _frames.add(
      RollbackFrame(
        item: item,
        conversationKey: conversation.key,
        dialogIndex: dialogIndex,
        scene: _scene,
        dataMap: Map.of(dataMap),
        historyLength: _history.length,
        callStack: _callStack.toList(),
        chosen: _chosen.toSet(),
        evidenceTries: Map.of(_evidenceTries),
        stage: _copyStage(stage),
        awaitingResult: _awaitingResult,
        lastItemKey: _lastItemKey,
        previouslySeen: lastItemPreviouslySeen,
        roll: _rolls.position,
        preAwaitingDataMap: _preAwaitingDataMap == null ? null : Map.of(_preAwaitingDataMap!),
        chapter: _chapter,
      ),
    );
    if (_frames.length > _maxRollback) {
      _frames.removeAt(0);
      _rolls.dropBefore(_frames.first.roll);
    }
  }

  /// The rollback frames for a save: the rollback targets, then the state the save is made in. A pending
  /// CHOICE / INPUT is asked again on restore, so its frame is left out. Null when there are none.
  RollbackLog? _rollbackLog() {
    final frames = _frames.toList();
    if (_awaitingResult && frames.isNotEmpty) frames.removeLast();
    if (frames.isEmpty) return null;
    final kept = [
      for (final (index, frame) in frames.indexed)
        if (frame.isTarget || index == frames.length - 1) frame,
    ];
    final base = kept.first.roll;
    return RollbackLog(frames: kept, rolls: _rolls.rollsFrom(base), rollBase: base);
  }

  /// Puts back the rollback frames of a save. Its last frame is the state the save was made in.
  Future<void> _restoreFrames(RollbackLog log) async {
    for (final key in {for (final frame in log.frames) frame.conversationKey}) {
      _conversations[key] ??= await loader.loadConversation(key);
    }
    _frames.addAll(log.frames);
    _rolls.restore(rolls: log.rolls, base: log.rollBase, position: log.frames.last.roll);
  }

  @override
  Future<ItemType> get() async {
    if (!headless) developer.log("Request get with index: $dialogIndex", name: _tag);
    await _ensureStarted();
    try {
      final (raw, prePrepared, _) = (await _resolveCurrentItem(execute: false))!;
      final item = prePrepared ?? _prepare(raw);
      await _flushMeta();
      return item;
    } on EndOfStoryException {
      await _flushMeta();
      rethrow;
    }
  }

  @override
  Map<String, dynamic> getDataMap() => dataMap;

  @override
  Profile? getProfile(ItemType itemType) {
    final info = itemType.getProfileInfo();
    return info == null ? null : getProfileById(info.id);
  }

  Profile? getProfileById(String id) {
    if (id == ProfileInfo.playerId) {
      return Profile(id: ProfileInfo.playerId, name: dataMap["NAME"]?.toString() ?? playerFallbackName);
    }
    final byId = _localizedProfilesById ??= {
      for (final profile in profileData.profiles) profile.id: profile.localized(localizer),
    };
    return byId[id];
  }

  Channel? getChannel(String? id) {
    if (id == null) return null;
    final byId = _localizedChannelsById ??= {for (final channel in channels) channel.id: channel.localized(localizer)};
    return byId[id];
  }

  bool evaluate(String? condition) => _evaluator.evaluate(condition, state);

  /// Current playthrough state. A pending CHOICE / INPUT is rewound so it is asked again on restore.
  SaveSlot snapshot({int slotId = SaveSlot.autoSlotId}) {
    final conversation = currentConversation!;
    var index = dialogIndex;
    var history = _history.toList();
    if (_awaitingResult) {
      index -= 1;
      if (history.isNotEmpty && !history.last.isPlayer) history.removeLast();
    }
    return SaveSlot(
      slotId: slotId,
      conversationKey: conversation.key,
      dialogIndex: index,
      dataMap: Map.of(_awaitingResult && _preAwaitingDataMap != null ? _preAwaitingDataMap! : dataMap),
      history: history,
      updatedAt: DateTime.now(),
      callStack: _callStack.toList(),
      chosen: _chosen.toSet(),
      stage: _copyStage(stage),
      scene: _scene,
      chapter: conversation.chapterText,
      title: conversation.titleText,
      rollback: _rollbackLog(),
      viewedClues: _viewedClues.toSet(),
      evidenceTries: Map.of(_evidenceTries),
      playthrough: playthroughId == null
          ? null
          : PlaythroughInfo(playthroughId!, modified: playthroughModified, chapter: _chapter),
    );
  }

  Future<void> saveTo(int slotId) async {
    final storage = this.storage;
    if (storage == null) return;
    await storage.saveSlot(snapshot(slotId: slotId));
    if (slotId == SaveSlot.autoSlotId) {
      await _flushMeta();
    } else {
      await _saveMetaNow();
    }
  }

  Future<void> _ensureStarted() async {
    if (!_started) await start();
  }

  StageState _copyStage(StageState stage) => stage.copy();

  /// Records the stage music for the music room.
  void _hearMusic() {
    final music = stage.music;
    if (music != null && meta.heardMusic.add(music)) _metaDirty = true;
  }

  void _applyEffects(List<Effect> effects) {
    for (final effect in effects) {
      effect.apply(state, _evaluator);
    }
  }

  Future<void> _saveMetaNow() async {
    _metaDirty = false;
    _seenDirty = false;
    state.persistentDirty = false;
    await storage?.saveMeta(meta);
  }

  Future<void> _flushMeta({bool includeSeen = true}) async {
    if (!_metaDirty && !state.persistentDirty && !(includeSeen && _seenDirty)) return;
    await _saveMetaNow();
  }

  /// Skips items whose condition fails or that have nothing to pick, and follows
  /// BRANCH / JUMP / CALL / RETURN / SET.
  Future<(ItemType, ItemType?, bool)?> _resolveCurrentItem({
    required bool execute,
    bool Function(Scene scene)? stopAtScene,
  }) async {
    bool shouldPause() => stopAtScene != null && _enteredNewScene && _scene != null && stopAtScene(_scene!);

    for (var jumps = 0; jumps < _maxJumps;) {
      final conversation = currentConversation;
      if (conversation == null) {
        throw Exception("Empty conversation. Are you already load the assets?");
      }
      if (dialogIndex >= conversation.conversations.length) {
        if (_callStack.isEmpty) throw EndOfStoryException(conversation.key);
        _enteredNewScene = false;
        await _return();
        if (shouldPause()) return null;
        jumps++;
        continue;
      }

      final item = conversation.conversations[dialogIndex];
      final tracer = execute ? this.tracer : null;
      if (!evaluate(item.condition)) {
        tracer?.call(conversation.key, dialogIndex, ItemPass.skipped, null);
        dialogIndex += 1;
        continue;
      }

      switch (item) {
        case BranchItemType():
          _applyEffects(item.effects);
          final taken = item.branches.indexWhere((branch) => evaluate(branch.condition));
          tracer?.call(conversation.key, dialogIndex, ItemPass.branch, taken);
          final target = taken < 0 ? item.fallbackTarget : item.branches[taken].target;
          if (target == null) {
            dialogIndex += 1;
          } else {
            _enteredNewScene = false;
            await _jump(target);
            if (shouldPause()) return null;
            jumps++;
          }
          continue;
        case FlowItemType():
          tracer?.call(conversation.key, dialogIndex, ItemPass.played, null);
          _applyEffects(item.effects);
          dialogIndex += 1;
          switch (item) {
            case JumpItemType(:final target):
              _enteredNewScene = false;
              await _jump(target);
              if (shouldPause()) return null;
              jumps++;
            case CallItemType(:final target):
              _callStack.add(CallFrame(conversation.key, dialogIndex));
              _enteredNewScene = false;
              await _jump(target);
              if (shouldPause()) return null;
              jumps++;
            case ReturnItemType():
              if (_callStack.isEmpty) throw EndOfStoryException(conversation.key);
              _enteredNewScene = false;
              await _return();
              if (shouldPause()) return null;
              jumps++;
          }
          continue;
        // Nothing to present: the question isn't asked and its fallback plays.
        case EvidenceItemType(:final fallback) when !_anyClueFound():
          tracer?.call(conversation.key, dialogIndex, ItemPass.fallback, null);
          if (execute) {
            _send(StoryEventType.evidenceAnswered, {
              "result": "no_clues",
              "played": fallback == null ? "none" : "fallback",
              "attempt": null,
              "seconds": null,
              "timed_out": null,
            }, at: _positionOf("${conversation.key}#$dialogIndex"));
          }
          _evidenceTries.remove("${conversation.key}#$dialogIndex");
          dialogIndex += 1;
          _enteredNewScene = false;
          if (await _playOutcome(fallback)) {
            if (shouldPause()) return null;
            jumps++;
          }
          continue;
        case EvidenceItemType():
          break;
        case ChoiceItemType():
          if (item.effects.isEmpty) {
            final prepared = _prepare(item) as ChoiceItemType;
            if (prepared.availableChoices.isEmpty) {
              tracer?.call(conversation.key, dialogIndex, ItemPass.skipped, null);
              dialogIndex += 1;
              continue;
            }
            return (item, prepared, false);
          }
          final available = _choiceHasAvailableOptions(item);
          if (available == false) {
            tracer?.call(conversation.key, dialogIndex, ItemPass.skipped, null);
            dialogIndex += 1;
            continue;
          }
          if (available == null && execute) {
            _preAwaitingDataMap = Map.of(dataMap);
            _applyEffects(item.effects);
            final prepared = _prepare(item) as ChoiceItemType;
            if (prepared.availableChoices.isEmpty) {
              tracer?.call(conversation.key, dialogIndex, ItemPass.skipped, null);
              _preAwaitingDataMap = null;
              dialogIndex += 1;
              continue;
            }
            return (item, prepared, true);
          }
          return (item, null, false);
      }
      return (item, null, false);
    }
    throw Exception("Too many jumps. Is there a loop in the story?");
  }

  /// Checks whether [item] will have at least one selectable option after its item-level effects, using scratch
  /// state so a skipped choice never mutates live playthrough variables, meta-state, or random rolls. Returns `null`
  /// when an unrecorded `random()` makes availability undetermined until execution.
  bool? _choiceHasAvailableOptions(ChoiceItemType item) {
    final scratchData = Map.of(dataMap);
    GlobalMetaState? scratchMeta;
    final scratchState = StoryState(scratchData, () => scratchMeta ?? meta);
    final scratchEval = ConditionEvaluator(_rolls.preview(() => throw const _UndeterminedPreview()));
    try {
      for (final effect in item.effects) {
        if (effect.op == EffectOp.metaSet || StoryState.isPersistent(effect.variable)) {
          scratchMeta ??= GlobalMetaState.fromJson(meta.toJson());
        }
        if (effect.op == EffectOp.metaSet) {
          scratchMeta!.rememberedFacts.add(effect.variable);
        } else {
          effect.apply(scratchState, scratchEval);
        }
      }
      final itemKey = "${currentConversation!.key}#$dialogIndex";
      for (final choice in item.choices) {
        final key = "$itemKey#${choice.index}";
        if (choice.once && _chosen.contains(key)) continue;
        if (scratchEval.evaluate(choice.condition, scratchState)) return true;
      }
      return false;
    } on _UndeterminedPreview {
      return null;
    }
  }

  /// Interpolates [item] and, for a CHOICE, hides picked `once` choices and locked memory-gated ones, and flags
  /// locked / chosen ones. Must be called while [dialogIndex] points at [item].
  ItemType _prepare(ItemType item) {
    final cloned = item.cloneWithData(state, localizer: localizer);
    // An evidence question's options are the found clues, which the UI reads from the engine.
    if (cloned is! ChoiceItemType || cloned is EvidenceItemType) return cloned;
    final itemKey = "${currentConversation!.key}#$dialogIndex";
    final choices = <Choice>[];
    for (final choice in cloned.choices) {
      final key = "$itemKey#${choice.index}";
      if (choice.once && _chosen.contains(key)) continue;
      final locked = !evaluate(choice.condition);
      // A past-run reward isn't shown as a lock, so a first run looks as it would without memory.
      if (locked && choice.readsMemory) continue;
      choices.add(choice.copyWith(locked: locked, chosen: meta.chosenChoices.contains(key)));
    }
    return cloned.withChoices(choices);
  }

  Future<ItemType> _execute(ItemType item, {ItemType? prePrepared, bool effectsApplied = false}) async {
    if (!effectsApplied) {
      _preAwaitingDataMap = _isPrompt(item) && item.effects.isNotEmpty ? Map.of(dataMap) : null;
      _applyEffects(item.effects);
    }
    final prepared = prePrepared ?? _prepare(item);
    final conversation = currentConversation!;
    _lastItemKey = "${conversation.key}#$dialogIndex";
    tracer?.call(conversation.key, dialogIndex, ItemPass.played, null);

    if (prepared is StageItemType) {
      for (final action in prepared.actions) {
        if (stage.startsPage(action)) stage.pageStart = _history.length;
        stage.apply(action);
      }
      _hearMusic();
    } else {
      _placeSpeaker(prepared);
      if (!headless) {
        _history.add(
          TranscriptEntry(
            conversationKey: conversation.key,
            mode: _scene!.mode,
            channelId: _scene!.channelId,
            owner: _scene!.owner,
            item: prepared.toJson(),
          ),
        );
      }
    }
    if (headless) {
      lastItemPreviouslySeen = false;
    } else if (meta.seenItems.add(_lastItemKey!)) {
      lastItemPreviouslySeen = false;
      _seenDirty = true;
    } else {
      lastItemPreviouslySeen = true;
    }
    if (_chapterPending) {
      _chapterPending = false;
      _send(StoryEventType.chapterStarted, {"seen_before": lastItemPreviouslySeen});
    }
    _awaitingResult = _isPrompt(prepared);
    dialogIndex += 1;

    await _registerUnlocks(prepared);
    return prepared;
  }

  /// Makes the item's character the speaker. A `TEXT` line puts its speaker on stage: at the line's `position`,
  /// its current slot, or center. Other items (a `CHOICE` or `INPUT` prompt, a `MEDIA` sender) only change the
  /// expression of a character already on stage, and an offstage line leaves the stage as it is. A speaker who
  /// isn't on stage leaves everyone on stage dimmed.
  void _placeSpeaker(ItemType item) {
    final info = item.getProfileInfo();
    if (info == null || info.isPlayer || item is NarrationItemType) {
      stage.speakerId = null;
      return;
    }
    stage.speakerId = info.id;
    if (item is TextItemType && item.offstage) return;
    if (item is TextItemType) {
      stage.place(info, item.position);
    } else if (stage.slotOf(info.id) != null) {
      stage.place(info);
    }
  }

  Future<void> _registerUnlocks(ItemType item) async {
    final unlocks = [
      if (item is MediaItemType) item,
      if (item is PhoneItemType) ?item.galleryItem(localizer: localizer),
      if (item is StageItemType)
        for (final action in item.actions.whereType<CgAction>()) ?action.galleryItem(localizer: localizer),
    ];
    for (final media in unlocks) {
      final id = media.unlockId;
      if (id == null) continue;
      final first = meta.unlockedMediaIds.add(id);
      _send(StoryEventType.galleryUnlocked, {"item": id, "first": first});
      if (!first) continue;
      await _saveMetaNow();
      listener?.onMediaUnlocked(media);
    }
    if (item is EndingItemType) {
      final first = meta.unlockedEndingIds.add(item.endingId);
      _send(StoryEventType.endingReached, {"ending": item.endingId, "first": first});
      await _saveMetaNow();
      listener?.onEndingUnlocked(item);
    }
  }

  Future<void> _handleResult(ItemResult? itemResult) async {
    if (itemResult == null) return;
    if (itemResult.custom) return _answerCustom(itemResult);
    _awaitingResult = false;
    _preAwaitingDataMap = null;
    if (itemResult.presentedClue != null || itemResult.evidenceTimedOut) return _answerEvidence(itemResult);

    if (itemResult.variable != null) {
      if (itemResult.value == null) {
        throw Exception("Variable exists but value is null");
      }
      state[itemResult.variable!] = itemResult.value;
    }

    final choiceIndex = itemResult.choiceIndex;
    if (choiceIndex != null && _lastItemKey != null) {
      final key = "$_lastItemKey#$choiceIndex";
      _chosen.add(key);
      if (!headless && meta.chosenChoices.add(key)) _metaDirty = true;
      tracer?.call(currentConversation!.key, dialogIndex - 1, ItemPass.option, choiceIndex);
    }
    _reportAnswer(itemResult);

    _applyEffects(itemResult.effects);

    final scene = _scene;
    final playerText =
        itemResult.localizedText ??
        switch (itemResult.text) {
          final text? => LocalizedText(text),
          null => null,
        };
    if (playerText != null && scene != null && !headless) {
      _history.add(
        TranscriptEntry(
          conversationKey: currentConversation!.key,
          mode: scene.mode,
          channelId: scene.channelId,
          owner: scene.owner,
          playerText: playerText,
        ),
      );
    }

    final target = itemResult.target;
    if (target != null) await _jump(target);
  }

  /// Sends Choice made or Input answered for [result], the answer to the item returned last. Only ids and numbers
  /// the story owns go out (engine §11.5): the option's `value` is read from the story JSON, never from [result].
  void _reportAnswer(ItemResult result) {
    final key = _lastItemKey;
    final item = _rawItem(key);
    final timing = {"seconds": result.seconds, "timed_out": result.timedOut};
    if (item is InputItemType) {
      _send(StoryEventType.inputAnswered, {"result": result.defaulted ? "default" : "answered", ...timing});
      return;
    }
    final index = result.choiceIndex;
    if (item is! ChoiceItemType || index == null || key == null) return;
    final choice = item.choices.where((choice) => choice.index == index).firstOrNull;
    final raw = (item.json["choices"] as List<dynamic>?)?.elementAtOrNull(index);
    final value = raw is Map ? raw["value"] : null;
    final again = _undoneAnswers.remove(key);
    _answers.add((key, _history.length));
    _send(StoryEventType.choiceMade, {
      "option": index,
      if (value is num || value is bool || (value is String && !value.contains("{{"))) "value": value,
      "memory": (choice?.readsMemory ?? false) || _readsMemory(item.condition),
      "again": again,
      ...timing,
    });
  }

  /// Answers the evidence question that was returned last: a presented clue or a timeout. See
  /// `specs/data-schema.md` section 4.4.
  Future<void> _answerEvidence(ItemResult result) async {
    final conversation = currentConversation!;
    final index = dialogIndex - 1;
    final key = "${conversation.key}#$index";
    final question = conversation.conversations.elementAtOrNull(index);
    if (_lastItemKey != key || question is! EvidenceItemType) {
      throw StateError("Evidence answer, but the last item isn't an evidence question ($_lastItemKey)");
    }

    final clueId = result.presentedClue;
    final attempt = (_evidenceTries[key] ?? 0) + 1;
    EvidenceOutcome? outcome;
    var askAgain = false;
    String played;
    if (clueId == null) {
      _evidenceTries.remove(key);
      outcome = question.timeout ?? question.fallback;
      played = question.timeout != null ? "timeout" : (outcome == null ? "none" : "fallback");
    } else {
      final clue = _cluesById[clueId] ?? (throw ArgumentError.value(clueId, "presentedClue", "No such clue"));
      if (result.variable != null) state[result.variable!] = clue.id;
      // The title in every language, so the reply follows a language switch like the rest of the history.
      if (!headless) {
        _history.add(
          TranscriptEntry(
            conversationKey: conversation.key,
            mode: _scene!.mode,
            channelId: _scene!.channelId,
            owner: _scene!.owner,
            playerText: clue.title,
            clueId: clue.id,
          ),
        );
      }
      final used = _evidenceTries[key] ?? 0;
      if (question.responseFor(clue.id) case final response?) {
        _evidenceTries.remove(key);
        outcome = response;
        played = "response";
      } else if (used < question.retries) {
        _evidenceTries[key] = used + 1;
        outcome = question.retry;
        askAgain = outcome?.target == null;
        played = askAgain ? "ask_again" : "retry";
      } else {
        _evidenceTries.remove(key);
        outcome = question.fallback;
        played = outcome == null ? "none" : "fallback";
      }
    }
    if (tracer case final tracer?) {
      final response = clueId == null ? -1 : question.responses.indexWhere((response) => response.clue == clueId);
      final pass = switch (played) {
        "response" => ItemPass.response,
        "timeout" => ItemPass.timeout,
        "retry" || "ask_again" => ItemPass.retry,
        _ => ItemPass.fallback,
      };
      tracer(conversation.key, index, pass, pass == ItemPass.response ? response : null);
    }
    _send(StoryEventType.evidenceAnswered, {
      "result": clueId == null ? "timeout" : "presented",
      "clue": ?clueId,
      "played": played,
      "attempt": attempt,
      "seconds": result.seconds,
      "timed_out": result.timedOut,
    });

    if (!await _playOutcome(outcome) && askAgain) dialogIndex = index;
  }

  /// Answers the CUSTOM step returned last with [result]'s value (engine §12.2). A result of the wrong kind
  /// throws [ArgumentError] and leaves the step pending.
  Future<void> _answerCustom(ItemResult result) async {
    final conversation = currentConversation!;
    final key = "${conversation.key}#${dialogIndex - 1}";
    final step = conversation.conversations.elementAtOrNull(dialogIndex - 1);
    if (_lastItemKey != key || step is! CustomItemType || !_awaitingResult) {
      throw StateError("Custom step answer, but the last item isn't a pending custom step ($_lastItemKey)");
    }
    final value = result.value;
    if (!step.accepts(value)) {
      throw ArgumentError.value(
        value,
        "result",
        step.variable == null ? "Custom step '${step.name}' takes no result" : "Not a string, number or boolean",
      );
    }
    _awaitingResult = false;
    _preAwaitingDataMap = null;
    if (step.variable case final variable?) state[variable] = value;

    final response = step.outcomeFor(value);
    final outcome = response ?? step.fallback;
    _send(StoryEventType.customStepAnswered, {
      "step": step.name,
      "played": response != null ? "outcome" : (outcome == null ? "none" : "fallback"),
      if (response != null) "outcome": step.outcomes.indexOf(response),
      "seconds": result.seconds,
      "timed_out": null,
    });
    tracer?.call(
      conversation.key,
      dialogIndex - 1,
      response != null ? ItemPass.response : ItemPass.fallback,
      response != null ? step.outcomes.indexOf(response) : null,
    );
    if (outcome == null) return;

    _applyEffects(outcome.effects);
    if (outcome.reply != null && !headless) {
      // Filled now, so it can quote the result. Tags removed, every language kept.
      final reply = outcome.reply!.map((text) => TextMarkup.plain(text.replaceWithVars(state, escapeTags: true)));
      _history.add(
        TranscriptEntry(
          conversationKey: conversation.key,
          mode: _scene!.mode,
          channelId: _scene!.channelId,
          owner: _scene!.owner,
          playerText: reply,
        ),
      );
    }
    if (outcome.target case final target?) await _jump(target);
  }

  static bool _isPrompt(ItemType item) => item is ChoiceItemType || item is InputItemType || item is CustomItemType;

  /// Applies the [outcome]'s effects and follows its target. True if it jumped.
  Future<bool> _playOutcome(EvidenceOutcome? outcome) async {
    if (outcome == null) return false;
    _applyEffects(outcome.effects);
    final target = outcome.target;
    if (target == null) return false;
    await _jump(target);
    return true;
  }

  /// Continues at [target]: `conv`, `#label` (current conversation) or `conv#label`.
  Future<void> _jump(String target) async {
    final hash = target.indexOf("#");
    final key = hash < 0 ? target : target.substring(0, hash);
    final label = hash < 0 ? null : target.substring(hash + 1);

    final conversation = key.isEmpty ? currentConversation! : await loader.loadConversation(key);
    var index = 0;
    if (label != null) {
      index = conversation.conversations.indexWhere((item) => item.id == label);
      if (index < 0) throw Exception("No item with id '$label' in '${conversation.key}' (target '$target')");
    }

    if (key.isEmpty) {
      dialogIndex = index;
    } else {
      await _enterConversation(conversation, index: index);
    }
  }

  Future<void> _return() async {
    final frame = _callStack.removeLast();
    if (frame.conversationKey == currentConversation?.key) {
      dialogIndex = frame.dialogIndex;
    } else {
      // The caller's chapter comes back without a Chapter started.
      _returning = true;
      try {
        await _enterConversation(await loader.loadConversation(frame.conversationKey), index: frame.dialogIndex);
      } finally {
        _returning = false;
      }
    }
  }

  /// Called after initial load and after a new conversation is loaded.
  Future<void> _enterConversation(Conversation conversation, {int index = 0}) async {
    final chapter = _replayChapter;
    final enteredChapter = _sourceChapter(conversation);
    if (chapter != null && enteredChapter != null && enteredChapter != chapter) {
      throw EndOfStoryException(conversation.key);
    }
    // Before anything changes, so a closed conversation is never current and its checkpoint stays locked.
    final gate = this.gate;
    if (gate != null && !await gate(conversation)) {
      final entry = _entry;
      _send(StoryEventType.gateReached, {
        "closed": conversation.key,
        "during": entry ?? "play",
      }, blockedEntry: entry != null);
      throw StoryGateException(conversation);
    }
    final previous = _scene;
    currentConversation = conversation;
    _conversations[conversation.key] = conversation;
    dialogIndex = index;
    if (conversation.hasScene || previous == null) {
      _scene = conversation.scene;
      _enteredNewScene = true;
      stage.enterScene(conversation.scene, previous: previous);
      stage.pageStart = _history.length;
      _hearMusic();
      listener?.onNewScene(conversation.scene);
    }
    listener?.onConversationStarted(conversation);
    if (enteredChapter != null && enteredChapter != _chapter) {
      _chapter = enteredChapter;
      _chapterPending = _entry == null && !_returning;
    }

    if (conversation.checkpoint && index == 0) {
      final first = !meta.unlockedCheckpoints.containsKey(conversation.key);
      final checkpoint = Checkpoint(
        conversationKey: conversation.key,
        chapter: conversation.chapterText,
        title: conversation.titleText,
        day: _scene!.day,
        dataMap: Map.of(dataMap),
        unlockedAt: DateTime.now(),
      );
      meta.unlockedCheckpoints[conversation.key] = checkpoint;
      await _saveMetaNow();
      listener?.onCheckpointUnlocked(checkpoint);
      if (_entry == null) {
        _send(StoryEventType.checkpointUnlocked, {
          "checkpoint": conversation.key,
          "first": first,
        }, at: _positionOf("${conversation.key}#0"));
      }
    }
  }
}

class _UndeterminedPreview implements Exception {
  const _UndeterminedPreview();
}
