import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cerita_core/cerita_core.dart';
import 'package:test/test.dart';

/// The story observer (backlog CE-10, engine §11).

class _Loader extends EngineLoader {
  final Map<String, Map<String, dynamic>> files;
  final Map<String, dynamic>? clues;

  _Loader(this.files, {this.clues});

  @override
  Future<EnginePackage> initialLoad() async => EnginePackage(
    profiles: ProfileData.fromJson({
      "profiles": [
        {
          "id": "dinda",
          "name": "Dinda",
          "sprites": ["dinda.png"],
        },
      ],
    }),
    conversation: await loadConversation(Conversation.indexKey),
    clues: clues == null ? ClueCatalog.empty : ClueCatalog.fromJson(clues!),
  );

  @override
  Future<Conversation> loadConversation(String conversationId) async =>
      Conversation.fromJson(files[conversationId]!, key: conversationId);
}

/// Keeps every event it gets.
class _Recorder implements StoryObserver {
  final events = <StoryEvent>[];

  @override
  void onEvent(StoryEvent event) => events.add(event);

  List<String> get names => [for (final event in events) event.name];

  StoryEvent last(StoryEventType type) => events.lastWhere((event) => event.type == type);
}

Map<String, dynamic> _conversation(
  List<Map<String, dynamic>> items, {
  String? chapter,
  bool checkpoint = false,
  Map<String, dynamic> scene = const {"mode": "VN"},
}) => {
  "conversation_id": "cvn",
  "source_locale": "id",
  "locales": ["id", "en"],
  "chapter": ?chapter,
  "checkpoint": checkpoint,
  "scene": scene,
  "conversations": items,
};

Map<String, dynamic> _text(String text, {String? id}) => {
  "type": "TEXT",
  "id": ?id,
  "text": text,
  "profile": "dinda:0",
};

const _ending = {"type": "ENDING", "ending_id": "home", "title": "Home", "category": "GOOD", "summary": "."};

/// Day 1 asks a name and a PIN and puts the name in a choice value. Day 2 calls into a flashback of another
/// chapter and returns.
Map<String, Map<String, dynamic>> _story() => {
  "index": _conversation(
    [
      _text("Halo."),
      {"type": "INPUT", "text": "Siapa namamu?", "variable": "NAME", "default_value": "Kamu"},
      {"type": "INPUT", "text": "PIN?", "variable": "PIN", "keyboard": "digits"},
      {
        "type": "CHOICE",
        "id": "pick",
        "text": "Jadi?",
        "variable": "PICKED",
        "choices": [
          {"text": "Panggil aku {{NAME}}", "value": "{{NAME}}"},
          {
            "text": {"id": "Pulang saja", "en": "Just go home"},
          },
          {"text": "Tiga", "value": 3},
        ],
      },
      _text("Oke {{NAME}}, {{PIN}}."),
      {"type": "MEDIA", "media_type": "IMAGE", "uri": "pier.png", "unlock_id": "pier", "title": "Pier"},
      {"type": "JUMP", "target": "day2"},
    ],
    chapter: "Hari 1",
    checkpoint: true,
  ),
  "day2": _conversation(
    [
      _text("Hari dua.", id: "day2_start"),
      {"type": "CALL", "target": "flash"},
      _text("Kembali."),
      _ending,
    ],
    chapter: "Hari 2",
    checkpoint: true,
  ),
  "flash": _conversation([
    _text("Dulu."),
    {"type": "RETURN"},
  ], chapter: "Kilas"),
};

const _name = "Zelphineq";
const _pin = "8642";

({RealFsseEngine engine, _Recorder recorder, StoryObservers observers, InMemoryStoryStorage storage}) _setup(
  Map<String, Map<String, dynamic>> files, {
  StoryGate? gate,
  List<StoryObserver> extra = const [],
  Map<String, dynamic>? clues,
}) {
  final recorder = _Recorder();
  final observers = StoryObservers([recorder, ...extra], random: Random(1), sessionId: "session");
  final storage = InMemoryStoryStorage();
  final engine = RealFsseEngine(
    _Loader(files, clues: clues),
    storage: storage,
    gate: gate,
    observers: observers,
  );
  return (engine: engine, recorder: recorder, observers: observers, storage: storage);
}

/// Plays Day 1 up to the line after the choice, answering with [_name], [_pin] and option [option].
Future<void> _playDay1(RealFsseEngine engine, {int option = 0}) async {
  await engine.next(); // Halo.
  await engine.next(); // name prompt
  await engine.next(prevResult: const ItemResult.input("NAME", _name));
  final choice = await engine.next(prevResult: const ItemResult.input("PIN", _pin)) as ChoiceItemType;
  final picked = choice.choices.firstWhere((choice) => choice.index == option);
  await engine.next(prevResult: ItemResult.choice(choice.variable, picked).withTiming(seconds: 4.2, timedOut: null));
}

void main() {
  test('no event carries the name, the PIN or shown text, nor does the playtest log (PRD 10.4)', () async {
    final storage = InMemoryStoryStorage();
    final log = PlaytestLog(storage);
    final s = _setup(_story(), extra: [log]);
    final engine = s.engine..locale = "en";
    await engine.start();
    await _playDay1(engine, option: 0);
    // The stored value is the name, sent nowhere.
    expect(engine.dataMap["PICKED"], _name);
    final choice = engine.rollback() as ChoiceItemType;
    final goHome = choice.choices.firstWhere((choice) => choice.index == 1);
    await engine.next(prevResult: ItemResult.choice(choice.variable, goHome));
    expect(engine.dataMap["PICKED"], "Pulang saja");
    while (await engine.next() is! EndingItemType) {}
    engine.report(StoryEventType.sessionPaused, {"reason": "closed"});
    await s.observers.flush();

    final texts = [for (final event in s.recorder.events) jsonEncode(event.toJson()), await log.export()];
    for (final text in texts) {
      expect(text, isNot(contains(_name)));
      expect(text, isNot(contains(_pin)));
      expect(text, isNot(contains("Pulang")));
      expect(text, isNot(contains("go home")));
      expect(text, isNot(contains("{{NAME}}")));
    }
    final choices = s.recorder.events.where((event) => event.type == StoryEventType.choiceMade).toList();
    expect([for (final choice in choices) choice.data["option"]], [0, 1]);
    expect(choices.every((choice) => !choice.data.containsKey("value")), isTrue);
    expect(choices.first.data["seconds"], 4.2);
    expect(s.recorder.events.where((event) => event.type == StoryEventType.inputAnswered).length, 2);
  });

  test('an authored value without a variable is sent as written', () async {
    final s = _setup(_story());
    await s.engine.start();
    await _playDay1(s.engine, option: 2);
    await s.observers.flush();
    final choice = s.recorder.last(StoryEventType.choiceMade);
    expect(choice.data, containsPair("value", 3));
    expect(choice.at, const StoryPosition("index", 3, label: "pick"));
    expect(choice.data["again"], isFalse);
    expect(choice.data["memory"], isFalse);
  });

  test('New game starts a playthrough, and play sends chapters, unlocks and the ending', () async {
    final s = _setup(_story());
    final engine = s.engine;
    await engine.start();
    await _playDay1(engine, option: 2);
    while (await engine.next() is! EndingItemType) {}
    await s.observers.flush();

    expect(s.recorder.names, [
      "playthrough_started",
      "input_answered",
      "input_answered",
      "choice_made",
      "gallery_unlocked",
      "checkpoint_unlocked",
      "chapter_started", // Hari 2
      "chapter_started", // Kilas, by a CALL. The RETURN sends nothing.
      "ending_reached",
    ]);
    final events = s.recorder.events;
    expect(events.first.data, {"how": "new_game"});
    expect(events.first.chapter, "Hari 1");
    expect({for (final event in events) event.playthrough}.single, engine.playthroughId);
    expect(events.every((event) => event.kind == StoryEventKind.action && event.session == "session"), isTrue);
    expect([for (final event in events) event.seq], List.generate(events.length, (i) => i + 1));
    expect(s.recorder.last(StoryEventType.galleryUnlocked).data, {"item": "pier", "first": true});
    expect(s.recorder.last(StoryEventType.checkpointUnlocked).data, {"checkpoint": "day2", "first": true});
    final day2 = events.firstWhere((event) => event.type == StoryEventType.chapterStarted);
    expect(day2.chapter, "Hari 2");
    expect(day2.at, const StoryPosition("day2", 0, label: "day2_start"));
    expect(day2.data, {"seen_before": false});
    expect(s.recorder.last(StoryEventType.endingReached).chapter, "Hari 2");
    expect(s.recorder.last(StoryEventType.endingReached).data, {"ending": "home", "first": true});

    // A second run: the same unlocks are no longer first, and the chapter's opening was seen.
    await s.observers.flush();
    s.recorder.events.clear();
    await engine.start();
    await _playDay1(engine, option: 2);
    while (await engine.next() is! EndingItemType) {}
    await s.observers.flush();
    expect(s.recorder.last(StoryEventType.galleryUnlocked).data["first"], isFalse);
    expect(s.recorder.last(StoryEventType.endingReached).data["first"], isFalse);
    expect(
      s.recorder.events.firstWhere((event) => event.type == StoryEventType.chapterStarted).data["seen_before"],
      isTrue,
    );
  });

  test('a load keeps the playthrough and sends one Position restored, an old save gets a new id', () async {
    final s = _setup(_story());
    final engine = s.engine;
    await engine.start();
    await _playDay1(engine, option: 2);
    final id = engine.playthroughId;
    final save = engine.snapshot(slotId: 2);
    expect(save.playthrough?.id, id);
    final restored = SaveSlot.fromJson(jsonDecode(jsonEncode(save.toJson())) as Map<String, dynamic>);
    expect(restored.playthrough?.chapter, "Hari 1");

    await s.observers.flush();

    s.recorder.events.clear();
    await engine.start(save: restored);
    await s.observers.flush();
    expect(s.recorder.names, ["position_restored"]);
    final event = s.recorder.events.single;
    expect(event.kind, StoryEventKind.restore);
    expect(event.data, {"why": "load", "slot": "manual"});
    expect(event.playthrough, id);
    expect(event.chapter, "Hari 1");

    // A save made before the observer existed.
    final old = SaveSlot.fromJson(Map.of(save.toJson())..remove("playthrough"));
    await s.observers.flush();
    s.recorder.events.clear();
    await engine.start(save: old);
    await s.observers.flush();
    expect(s.recorder.names, ["playthrough_started", "position_restored"]);
    expect(s.recorder.events.first.data, {"how": "old_save"});
    expect(s.recorder.events.every((event) => event.kind == StoryEventKind.restore), isTrue);
    expect(engine.playthroughId, isNot(id));
    expect(s.recorder.events.first.playthrough, engine.playthroughId);

    // Reopening after a gate during play.
    await s.observers.flush();
    s.recorder.events.clear();
    await engine.start(save: restored.copyWith(slotId: SaveSlot.autoSlotId), reopened: true);
    await s.observers.flush();
    expect(s.recorder.events.single.data, {"why": "gate_reopened"});
  });

  test('a checkpoint start and a replay make new ids, and a replay marks every event', () async {
    final files = _story()
      ..["flash"] = _conversation([
        _text("Dulu."),
        {"type": "RETURN"},
      ]);
    final s = _setup(files);
    final engine = s.engine;
    await engine.start();
    await _playDay1(engine, option: 2);
    await engine.next(); // the photo
    await engine.next(); // Hari dua.
    final first = engine.playthroughId;
    final checkpoint = engine.meta.unlockedCheckpoints["day2"]!;

    await s.observers.flush();

    s.recorder.events.clear();
    await engine.start(checkpoint: checkpoint);
    await s.observers.flush();
    expect(s.recorder.names, ["playthrough_started"]);
    expect(s.recorder.events.single.data, {"how": "checkpoint", "checkpoint": "day2"});
    expect(engine.playthroughId, isNot(first));

    await s.observers.flush();

    s.recorder.events.clear();
    await engine.start(checkpoint: checkpoint, replay: true);
    while (await engine.next() is! EndingItemType) {}
    await s.observers.flush();
    expect(s.recorder.names, ["playthrough_started", "ending_reached"]);
    expect(s.recorder.events.first.data, {"how": "replay", "checkpoint": "day2"});
    expect(s.recorder.events.every((event) => event.kind == StoryEventKind.replay), isTrue);
  });

  test('rollback sends Position restored, and a choice answered again says so', () async {
    final s = _setup(_story());
    final engine = s.engine;
    await engine.start();
    await _playDay1(engine, option: 2); // now on "Oke ..."
    await engine.next(); // the photo
    await s.observers.flush();
    s.recorder.events.clear();

    // Back over the photo and the line, to the choice.
    engine.rollback(historyIndex: engine.history.indexWhere((entry) => entry.itemType is ChoiceItemType));
    await s.observers.flush();
    final restored = s.recorder.events.single;
    expect(restored.type, StoryEventType.positionRestored);
    expect(restored.kind, StoryEventKind.restore);
    expect(restored.data["why"], "rollback");
    expect(restored.data["from"], {"conversation": "index", "index": 5});
    expect(restored.data["lines"], 2);
    expect(restored.at, const StoryPosition("index", 3, label: "pick"));

    await engine.next(prevResult: ItemResult.choice("PICKED", const Choice("", index: 1)));
    await s.observers.flush();
    expect(s.recorder.last(StoryEventType.choiceMade).data["again"], isTrue);
  });

  test('developer changes mark the playthrough, a hang-up does not', () async {
    final files = {
      "index": _conversation([
        _text("Halo."),
        {"type": "JUMP", "target": "call"},
      ], chapter: "Hari 1"),
      "call": _conversation(
        [_text("Halo?"), _text("Masih di sana?")],
        scene: {"mode": "CALL", "ring": "ring.mp3", "hangup": "after"},
      ),
      "after": _conversation([_text("Sudah.")]),
    };
    final s = _setup(files);
    final engine = s.engine;
    await engine.start();
    await engine.next();
    await engine.next(); // Halo?
    await engine.hangUp(declined: false);
    expect((await engine.next() as TextItemType).text, "Sudah.");
    await s.observers.flush();
    final hungUp = s.recorder.last(StoryEventType.callHungUp);
    expect(hungUp.data, {"call": "call", "declined": false});
    expect(hungUp.modified, isFalse);
    expect(engine.playthroughModified, isFalse);
    await expectLater(engine.hangUp(), throwsStateError);

    await engine.setVariable("trust", 3);
    await engine.jumpTo("call");
    await engine.next();
    await s.observers.flush();
    final changes = s.recorder.events.where((event) => event.type == StoryEventType.developerChange).toList();
    expect(
      [for (final change in changes) change.data],
      [
        {"change": "variable", "variable": "trust"},
        {"change": "jump", "target": "call"},
      ],
    );
    expect(changes.every((change) => change.modified), isTrue);
    expect(engine.snapshot().playthrough?.modified, isTrue);
  });

  test('the gate is reported during play and for a blocked entry', () async {
    var open = true;
    final s = _setup(_story(), gate: (conversation) => open || conversation.key == "index");
    final engine = s.engine;
    open = false;
    await engine.start();
    await _playDay1(engine, option: 2);
    await engine.next();
    await expectLater(engine.next(), throwsA(isA<StoryGateException>()));
    await s.observers.flush();
    final during = s.recorder.last(StoryEventType.gateReached);
    expect(during.data, {"closed": "day2", "during": "play"});
    expect(during.playthrough, engine.playthroughId);
    expect(during.at?.conversation, "index");

    final blocked = _setup(_story(), gate: (_) => false);
    await expectLater(blocked.engine.start(), throwsA(isA<StoryGateException>()));
    await blocked.observers.flush();
    final entry = blocked.recorder.events.single;
    expect(entry.data, {"closed": "index", "during": "new_game"});
    expect(entry.playthrough, isNull);
    expect(entry.at, isNull);
  });

  test('evidence answers name what played and the attempt', () async {
    final files = {
      "index": _conversation([
        {
          "type": "TEXT",
          "text": "Lihat.",
          "profile": "dinda:0",
          "effects": [
            {"variable": "clue_photo", "op": "set", "value": true},
          ],
        },
        {
          "type": "CHOICE",
          "id": "ask",
          "source": "clues",
          "text": "Buktinya?",
          "retries": 1,
          "responses": [
            {"clue": "message", "target": "#right"},
          ],
          "fallback": {"target": "#wrong"},
        },
        _text("Benar.", id: "right"),
        _text("Salah.", id: "wrong"),
      ]),
    };
    final s = _setup(
      files,
      clues: {
        "clues": [
          {"id": "photo", "title": "Photo"},
          {"id": "message", "title": "Message"},
        ],
      },
    );
    final engine = s.engine;
    await engine.start();
    await engine.next();
    final question = await engine.next() as EvidenceItemType;
    final photo = engine.clues.byId("photo")!;
    await engine.next(prevResult: ItemResult.present(question, photo)); // asked again
    await engine.next(prevResult: ItemResult.present(question, photo)); // no retries left
    await s.observers.flush();
    final answers = s.recorder.events.where((event) => event.type == StoryEventType.evidenceAnswered).toList();
    expect(
      [for (final answer in answers) (answer.data["played"], answer.data["attempt"], answer.data["clue"])],
      [("ask_again", 1, "photo"), ("fallback", 2, "photo")],
    );
    expect(s.recorder.last(StoryEventType.clueFound).data, {"clue": "photo", "first": true});

    // With no clue found, the question is passed.
    final none = _setup(
      {
        "index": _conversation([
          files["index"]!["conversations"][1] as Map<String, dynamic>,
          _text("Benar.", id: "right"),
          _text("Salah.", id: "wrong"),
        ]),
      },
      clues: {
        "clues": [
          {"id": "message", "title": "Message"},
        ],
      },
    );
    await none.engine.start();
    expect((await none.engine.next() as TextItemType).text, "Salah.");
    await none.observers.flush();
    expect(none.recorder.last(StoryEventType.evidenceAnswered).data, {
      "result": "no_clues",
      "played": "fallback",
      "attempt": null,
      "seconds": null,
      "timed_out": null,
    });
  });

  test('headless runs send nothing', () async {
    final engine = RealFsseEngine(_Loader(_story()), storage: InMemoryStoryStorage());
    await engine.start();
    await _playDay1(engine);
    expect(engine.observers, isNull);
    expect(engine.playthroughId, hasLength(32));
  });

  group('delivery', () {
    test('a stalled observer drops its oldest events and says how many, and nothing waits on it', () async {
      final stall = Completer<void>();
      final stalled = <StoryEvent>[];
      final recorder = _Recorder();
      final observers = StoryObservers([
        _Callback((event) {
          stalled.add(event);
          return stalled.length == 1 ? stall.future : null;
        }),
        recorder,
      ], queueSize: 3);
      final engine = RealFsseEngine(_Loader(_story()), storage: InMemoryStoryStorage(), observers: observers);
      await engine.start();
      for (var i = 0; i < 6; i++) {
        engine.report(StoryEventType.saved, {"slot": "manual", "slot_id": i});
        await Future<void>.delayed(Duration.zero);
      }
      expect(recorder.events, hasLength(7));
      expect(stalled, hasLength(1));

      stall.complete();
      await observers.flush();
      expect([for (final event in stalled) event.data["slot_id"]], [null, 3, 4, 5]);
      expect(stalled[1].dropped, 3);
      expect(stalled[1].toJson()["dropped"], 3);
      expect(recorder.events.every((event) => event.dropped == 0), isTrue);
      expect(stalled[2].dropped, 0);
    });

    test('an observer that throws keeps getting events', () async {
      var calls = 0;
      final observers = StoryObservers([
        _Callback((event) {
          calls++;
          throw StateError("broken");
        }),
      ]);
      final engine = RealFsseEngine(_Loader(_story()), storage: InMemoryStoryStorage(), observers: observers);
      await engine.start();
      engine.report(StoryEventType.auto, {"on": true, "by": "player"});
      await observers.flush();
      expect(calls, 2);
    });
  });

  group('playtest log', () {
    StoryEvent event(int seq, StoryEventType type, {String conversation = "index"}) => StoryEvent(
      type: type,
      kind: StoryEventKind.action,
      time: DateTime.utc(2026, 12, 13),
      seq: seq,
      session: "s",
      playthrough: "p",
      at: StoryPosition(conversation, seq),
    );

    test('is written when the session pauses, and survives reset progress', () async {
      final storage = InMemoryStoryStorage();
      final log = PlaytestLog(storage);
      await log.onEvent(event(1, StoryEventType.choiceMade));
      expect(await storage.loadPlaytestLog(), isNull);
      await log.onEvent(event(2, StoryEventType.sessionPaused));
      await storage.clear();

      final reopened = PlaytestLog(storage);
      expect(await reopened.length, 2);
      await reopened.onEvent(event(3, StoryEventType.chapterStarted, conversation: "day2"));
      final lines = const LineSplitter().convert(await reopened.export());
      expect(jsonDecode(lines.first), {
        "playtest_log": 1,
        "events": 3,
        "dropped": 0,
        "last_position": {"conversation": "day2", "index": 3},
        "last_position_is": "last_observed",
      });
      expect([for (final line in lines.skip(1)) (jsonDecode(line) as Map)["seq"]], [1, 2, 3]);

      await reopened.clear();
      expect(await storage.loadPlaytestLog(), isNull);
      expect(await reopened.length, 0);
    });

    test('drops its oldest events past its size and counts them', () async {
      final storage = InMemoryStoryStorage();
      final size = utf8.encode(jsonEncode(event(1, StoryEventType.saved).toJson())).length + 1;
      final log = PlaytestLog(storage, maxBytes: size * 2 + 20);
      for (var i = 1; i <= 5; i++) {
        await log.onEvent(event(i, StoryEventType.saved));
      }
      await log.onEvent(event(6, StoryEventType.sessionPaused));
      final summary = jsonDecode(const LineSplitter().convert(await log.export()).first) as Map;
      expect(summary["events"], 2);
      expect(summary["dropped"], 4);
      expect(summary["last_position_is"], "session_paused");
      expect(await PlaytestLog(storage).length, 2);
    });
  });
}

class _Callback implements StoryObserver {
  final FutureOr<void> Function(StoryEvent event) callback;

  _Callback(this.callback);

  @override
  FutureOr<void> onEvent(StoryEvent event) => callback(event);
}
