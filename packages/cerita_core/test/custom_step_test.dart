import 'dart:convert';
import 'dart:io';

import 'package:cerita_core/cerita_core.dart';
import 'package:cerita_core/io.dart';
import 'package:test/test.dart';

/// Custom item types (backlog CE-11). See `specs/data-schema.md` section 4.13 and engine §12.

class _Loader extends EngineLoader {
  final Map<String, Map<String, dynamic>> files;

  _Loader(this.files);

  @override
  Future<EnginePackage> initialLoad() async => EnginePackage(
    profiles: ProfileData.fromJson({
      "profiles": [
        {
          "id": "rin",
          "name": "Rin",
          "sprites": ["rin.png"],
        },
      ],
    }),
    conversation: await loadConversation(Conversation.indexKey),
  );

  @override
  Future<Conversation> loadConversation(String conversationId) async =>
      Conversation.fromJson(files[conversationId]!, key: conversationId);

  @override
  Future<List<String>> listConversationKeys() async => files.keys.toList();
}

class _Recorder implements StoryObserver {
  final events = <StoryEvent>[];

  @override
  void onEvent(StoryEvent event) => events.add(event);

  StoryEvent last(StoryEventType type) => events.lastWhere((event) => event.type == type);
}

Map<String, dynamic> _text(String text, {String? id}) => {"type": "TEXT", "id": ?id, "text": text, "profile": "rin:0"};

/// The lock screen from data schema §4.13, with a reply on each outcome.
Map<String, dynamic> _lock({Map<String, dynamic>? fallback, List<Map<String, dynamic>>? effects}) => {
  "type": "CUSTOM",
  "custom": "lock_screen",
  "id": "napkin_code",
  "text": {"id": "Masukkan kode {{NAME}}", "en": "Enter the code, {{NAME}}"},
  "labels": {
    "hint": {"id": "Tahun kita", "en": "Our year, {{NAME}}"},
  },
  "variable": "PASSCODE",
  "params": {"digits": 4, "title": "{{NAME}}"},
  "effects": ?effects,
  "outcomes": [
    {
      "value": "2019",
      "effects": [
        {"variable": "knows_passcode", "op": "set", "value": true},
      ],
      "reply": {"id": "Kode {b}{{PASSCODE}}{/b}", "en": "Code {b}{{PASSCODE}}{/b}"},
      "target": "#unlocked",
    },
    {"value": 530, "target": "#number"},
    {"value": true, "target": "#flag"},
  ],
  "fallback": ?fallback,
  "samples": ["0000"],
  "default_result": "2019",
};

Map<String, Map<String, dynamic>> _story(Map<String, dynamic> step, {String mode = "VN"}) => {
  Conversation.indexKey: {
    "conversation_id": "cvn",
    "scene": {"mode": mode, if (mode == "CHAT") "channel_id": "thread_rin"},
    "conversations": [
      {
        "type": "SET",
        "effects": [
          {"variable": "NAME", "op": "set", "value": "Rin"},
        ],
      },
      _text("Before"),
      step,
      _text("After"),
      {"type": "JUMP", "target": "#end"},
      {..._text("Unlocked", id: "unlocked"), "condition": "knows_passcode == true"},
      {"type": "JUMP", "target": "#end"},
      _text("Number", id: "number"),
      {"type": "JUMP", "target": "#end"},
      _text("Flag", id: "flag"),
      {"type": "JUMP", "target": "#end"},
      _text("Locked out", id: "locked_out"),
      {"type": "ENDING", "id": "end", "ending_id": "end", "title": "End", "category": "GOOD", "summary": "."},
    ],
  },
};

Future<({RealFsseEngine engine, _Recorder recorder, StoryObservers observers})> _start(
  Map<String, Map<String, dynamic>> files, {
  StoryStorage? storage,
  SaveSlot? save,
  String? locale,
}) async {
  final recorder = _Recorder();
  final observers = StoryObservers([recorder], sessionId: "session");
  final engine = RealFsseEngine(_Loader(files), storage: storage, observers: observers);
  engine.locale = locale;
  await engine.start(save: save);
  return (engine: engine, recorder: recorder, observers: observers);
}

Future<CustomItemType> _toStep(RealFsseEngine engine) async {
  await engine.next(); // Before
  return await engine.next() as CustomItemType;
}

void main() {
  group("CustomItemType", () {
    test("reads the step and its outcomes from story data", () {
      final step = ItemType.fromJson(_lock(), localizer: const Localizer(locale: "en")) as CustomItemType;
      expect(step.name, "lock_screen");
      expect(step.text, "Enter the code, {{NAME}}");
      expect(step.labels, {"hint": "Our year, {{NAME}}"});
      expect(step.params, {"digits": 4, "title": "{{NAME}}"});
      expect(step.variable, "PASSCODE");
      expect(step.declaredResults, ["2019", 530, true, "0000"]);
      expect(step.defaultResult, "2019");
    });

    test("matches by value and kind", () {
      final step = ItemType.fromJson(_lock()) as CustomItemType;
      expect(step.outcomeFor("2019")?.target, "#unlocked");
      expect(step.outcomeFor(2019), isNull);
      expect(step.outcomeFor(530)?.target, "#number");
      expect(step.outcomeFor(530.0)?.target, "#number");
      expect(step.outcomeFor("530"), isNull);
      expect(step.outcomeFor(true)?.target, "#flag");
      expect(step.outcomeFor(1), isNull);
      expect(CustomItemType.isResult(double.nan), isFalse);
      expect(CustomItemType.isResult(const ["2019"]), isFalse);
    });

    test("needs a name", () {
      expect(() => ItemType.fromJson({"type": "CUSTOM", "text": "?"}), throwsFormatException);
    });

    test("fills text, labels and replies but never params", () async {
      final s = await _start(_story(_lock()), locale: "en");
      final step = await _toStep(s.engine);
      expect(step.text, "Enter the code, Rin");
      expect(step.labels, {"hint": "Our year, Rin"});
      expect(step.params["title"], "{{NAME}}");
    });
  });

  group("answer", () {
    test("stores the result, plays the outcome and adds its reply in every language", () async {
      final s = await _start(_story(_lock()));
      await _toStep(s.engine);
      final next = await s.engine.next(prevResult: const ItemResult.custom("2019"));
      expect(next.getText(), "Unlocked");
      expect(s.engine.dataMap["PASSCODE"], "2019");
      expect(s.engine.dataMap["knows_passcode"], true);
      final reply = s.engine.history.lastWhere((entry) => entry.isPlayer).playerText!;
      expect(reply.resolve("en"), "Code 2019");
      expect(reply.resolve("id"), "Kode 2019");
    });

    test("matches numbers and booleans by kind", () async {
      for (final (result, line) in [(530, "Number"), (530.0, "Number"), (true, "Flag"), ("530", "After")]) {
        final s = await _start(_story(_lock()));
        await _toStep(s.engine);
        expect((await s.engine.next(prevResult: ItemResult.custom(result))).getText(), line, reason: "$result");
        expect(s.engine.dataMap["PASSCODE"], result);
      }
    });

    test("plays the fallback, else carries on, and sends no player line without a reply", () async {
      final withFallback = await _start(_story(_lock(fallback: {"target": "#locked_out"})));
      await _toStep(withFallback.engine);
      final length = withFallback.engine.history.length;
      expect((await withFallback.engine.next(prevResult: const ItemResult.custom("1111"))).getText(), "Locked out");
      expect(withFallback.engine.history.skip(length).where((entry) => entry.isPlayer), isEmpty);

      final without = await _start(_story(_lock()));
      await _toStep(without.engine);
      expect((await without.engine.next(prevResult: const ItemResult.custom("1111"))).getText(), "After");
    });

    test("refuses a result of the wrong kind and keeps the step pending", () async {
      final s = await _start(_story(_lock()));
      await _toStep(s.engine);
      for (final bad in <Object?>[
        null,
        const ["2019"],
        double.infinity,
        const {"code": "2019"},
      ]) {
        await expectLater(s.engine.next(prevResult: ItemResult.custom(bad)), throwsArgumentError, reason: "$bad");
      }
      expect(s.engine.dataMap.containsKey("PASSCODE"), isFalse);
      expect((await s.engine.next(prevResult: const ItemResult.custom("2019"))).getText(), "Unlocked");
    });

    test("a step without a variable finishes with no result", () async {
      final s = await _start(_story({"type": "CUSTOM", "custom": "slide_to_unlock"}));
      final step = await _toStep(s.engine);
      expect(step.variable, isNull);
      expect(step.getText(), isNull);
      await expectLater(s.engine.next(prevResult: const ItemResult.custom("x")), throwsArgumentError);
      expect((await s.engine.next(prevResult: const ItemResult.custom())).getText(), "After");
      await s.observers.flush();
      expect(s.recorder.last(StoryEventType.customStepAnswered).data["played"], "none");
    });

    test("an answer to something else is refused", () async {
      final s = await _start(_story(_lock()));
      await s.engine.next(); // Before
      await expectLater(s.engine.next(prevResult: const ItemResult.custom("2019")), throwsStateError);
    });

    test("a CHAT reply goes to the thread", () async {
      final s = await _start(_story(_lock(), mode: "CHAT"));
      await _toStep(s.engine);
      await s.engine.next(prevResult: const ItemResult.custom("2019"));
      final reply = s.engine.history.lastWhere((entry) => entry.isPlayer);
      expect(reply.channelId, "thread_rin");
    });
  });

  group("observer", () {
    test("sends the step name and what played, never the result", () async {
      final s = await _start(_story(_lock(fallback: {"target": "#locked_out"})));
      await _toStep(s.engine);
      await s.engine.next(prevResult: const ItemResult.custom(530).withTiming(seconds: 2.5));
      await s.observers.flush();
      final event = s.recorder.last(StoryEventType.customStepAnswered);
      expect(event.data, {"step": "lock_screen", "played": "outcome", "outcome": 1, "seconds": 2.5, "timed_out": null});

      final again = await _start(_story(_lock(fallback: {"target": "#locked_out"})));
      await _toStep(again.engine);
      await again.engine.next(prevResult: const ItemResult.custom("1234"));
      await again.observers.flush();
      final fallback = again.recorder.last(StoryEventType.customStepAnswered);
      expect(fallback.data["played"], "fallback");
      expect(fallback.data.containsKey("outcome"), isFalse);
      expect(fallback.toJson().toString(), isNot(contains("1234")));
    });
  });

  group("saves and rollback", () {
    test("a save made while the step is up shows it again on load", () async {
      final storage = InMemoryStoryStorage();
      final s = await _start(_story(_lock()), storage: storage);
      await _toStep(s.engine);
      await s.engine.saveTo(1);
      final loaded = await _start(_story(_lock()), storage: storage, save: await storage.loadSlot(1));
      expect(await loaded.engine.next(), isA<CustomItemType>());
      expect((await loaded.engine.next(prevResult: const ItemResult.custom("2019"))).getText(), "Unlocked");
    });

    test("item effects apply when shown, and a save rewinds them", () async {
      final storage = InMemoryStoryStorage();
      final step = _lock(
        effects: [
          {"variable": "saw_lock", "op": "set", "value": true},
        ],
      );
      final s = await _start(_story(step), storage: storage);
      await _toStep(s.engine);
      expect(s.engine.dataMap["saw_lock"], true);
      await s.engine.saveTo(1);
      expect((await storage.loadSlot(1))!.dataMap.containsKey("saw_lock"), isFalse);
    });

    test("rolling back shows the step again with the variable as it was before", () async {
      final s = await _start(_story(_lock()));
      await s.engine.next(); // Before
      await s.engine.setVariable("PASSCODE", "old");
      await s.engine.next(); // the step
      await s.engine.next(prevResult: const ItemResult.custom("2019"));
      expect(s.engine.dataMap["PASSCODE"], "2019");
      expect(s.engine.rollback(), isA<CustomItemType>());
      expect(s.engine.dataMap["PASSCODE"], "old");
      expect(s.engine.dataMap.containsKey("knows_passcode"), isFalse);
      expect(s.engine.history.where((entry) => entry.isPlayer), isEmpty);
      expect((await s.engine.next(prevResult: const ItemResult.custom(530))).getText(), "Number");
    });
  });

  group("linter", lintTests);
  group("unlocker", unlockerTests);
}

/// The issues as text, without "story stops" warnings unless [stops].
Future<List<String>> _lint(
  Map<String, Map<String, dynamic>> files, {
  Set<String> custom = const {"lock_screen"},
  bool stops = false,
}) async => [
  for (final issue in await StoryLinter(_Loader(files), customSteps: custom).lint())
    if (stops || !issue.message.startsWith("The story can stop here")) "$issue",
];

Map<String, dynamic> _step(Map<String, dynamic> fields) => {"type": "CUSTOM", "custom": "lock_screen", ...fields};

void lintTests() {
  test("a clean step has no issues", () async {
    expect(await _lint(_story(_lock(fallback: {"target": "#locked_out"}))), isEmpty);
  });

  test("names the app doesn't register are errors", () async {
    expect(
      await _lint(_story(_lock()), custom: {}),
      contains("error   index.json #2 custom  Custom step 'lock_screen' isn't registered"),
    );
    expect(
      [
        for (final issue in await StoryLinter(
          _Loader(_story(_lock())),
          customStepsHint: "Name it with --custom",
        ).lint())
          if (issue.isError) issue.message,
      ],
      ["Custom step 'lock_screen' isn't registered. Name it with --custom"],
    );
  });

  test("bad steps", () async {
    final issues = await _lint(
      _story({
          "type": "SET",
          "effects": [
            {"variable": "X", "op": "set", "value": 1},
          ],
        })
        ..[Conversation.indexKey]!["conversations"] = [
          _step({
            "variable": "CODE",
            "outcomes": [
              {"value": "1"},
              {"value": 1},
              {"value": 1.0},
              {
                "value": [1],
              },
            ],
            "samples": ["1", "2"],
            "default_result": "3",
          }),
          _step({
            "variable": "persistent.code",
            "samples": [false],
          }),
          _step({"variable": "EMPTY"}),
          _step({"outcomes": [], "default_result": 1}),
          _step({
            "variable": "CODE",
            "samples": ["x"],
            "default_result": {"a": 1},
          }),
          {"type": "ENDING", "ending_id": "end", "title": "End", "category": "GOOD", "summary": "."},
        ],
    );
    expect(issues, [
      "error   index.json #0 outcomes[2]  Two outcomes for 1.0",
      "error   index.json #0 outcomes[3]  Outcome value [1] isn't a string, number or boolean",
      "error   index.json #0 samples[0]  Sample \"1\" is an outcome value. Samples match no outcome",
      "error   index.json #0 default_result  default_result \"3\" is neither an outcome value nor a sample",
      "error   index.json #1 variable  A custom step stores its result in a playthrough variable, not 'persistent.code'",
      "error   index.json #2  Custom step 'lock_screen' needs an outcome or a sample, so the tools have a result to try",
      "error   index.json #3 outcomes  A custom step without a variable takes no outcomes",
      "error   index.json #3 default_result  A custom step without a variable takes no default_result",
      "error   index.json #4 default_result  default_result {a: 1} isn't a string, number or boolean",
    ]);
  });

  test("warns about a missing fallback only when an outcome has a target", () async {
    expect(await _lint(_story(_lock())), [
      "warning index.json #2  Custom step 'lock_screen' has no fallback: a result that matches no outcome carries on after it",
    ]);
    final noTargets = _step({
      "variable": "PASSCODE",
      "outcomes": [
        {
          "value": "2019",
          "effects": [
            {"variable": "knows_passcode", "op": "set", "value": true},
          ],
        },
      ],
    });
    final files = _story(noTargets);
    (files[Conversation.indexKey]!["conversations"] as List).add(_text("{{knows_passcode}}"));
    expect(await _lint(files), isEmpty);
  });

  test("labels and replies are text: tags are checked and variables read", () async {
    final step = _lock(fallback: {"reply": "{shaek}no {{MOOD}}", "target": "#locked_out"})
      ..["labels"] = {"hint": "{wobble}{{HINT}}"};
    final issues = await _lint(_story(step));
    expect(issues, [
      "warning index.json #2 labels.hint  Unknown text tag '{wobble}'",
      "warning index.json #2 fallback.reply  Unknown text tag '{shaek}'. Did you mean '{shake}'?",
      "warning index.json #2 labels.hint  Variable 'HINT' is read but never set",
      "warning index.json #2 fallback.reply  Variable 'MOOD' is read but never set",
    ]);
  });

  test("leads on when every outcome and the fallback have a target", () async {
    Map<String, Map<String, dynamic>> files(Map<String, dynamic>? fallback) => {
      Conversation.indexKey: {
        "conversation_id": "cvn",
        "scene": {"mode": "VN"},
        "conversations": [
          _step({
            "variable": "CODE",
            "outcomes": [
              {"value": "1", "target": "end"},
            ],
            "fallback": ?fallback,
          }),
        ],
      },
      "end": {
        "conversation_id": "cvn",
        "conversations": [
          {"type": "ENDING", "ending_id": "end", "title": "End", "category": "GOOD", "summary": "."},
        ],
      },
    };
    Future<List<String>> stops(Map<String, dynamic>? fallback) async => [
      for (final issue in await _lint(files(fallback), stops: true))
        if (issue.contains("can stop")) issue,
    ];

    expect(await stops({"target": "end"}), isEmpty);
    expect(await stops({"reply": "No"}), hasLength(1));
    expect(await stops(null), hasLength(1));
  });

  test("a reply followed by the same player line in a chat is reported", () async {
    final files = _story(
      _step({
        "variable": "CODE",
        "outcomes": [
          {"value": "1", "reply": "One", "target": "#one"},
          {"value": "2", "reply": "Two"},
        ],
        "fallback": {"reply": "Other", "target": "#one"},
      }),
      mode: "CHAT",
    );
    final items = files[Conversation.indexKey]!["conversations"] as List;
    items.insert(3, {"type": "TEXT", "text": "Two", "profile": "player", "condition": "CODE == '2'"});
    items.add({"type": "TEXT", "id": "one", "text": "One", "profile": "player"});
    final doubled = [
      for (final issue in await StoryLinter(_Loader(files), customSteps: const {"lock_screen"}).lint())
        if (issue.message.contains("shows twice")) "${issue.part} ${issue.message.split(".").last.trim()}",
    ];
    expect(doubled, ["outcomes[0] Remove its reply", "outcomes[1] Remove its reply", "fallback Remove its reply"]);
  });

  test("the graph labels outcome links with the reply, else the value", () {
    final conversation = Conversation.fromJson(
      _story(_lock(fallback: {"target": "#locked_out"}))[Conversation.indexKey]!,
      key: Conversation.indexKey,
    );
    final links = StoryLink.of(conversation).where((link) => link.itemIndex == 2).toList();
    expect(
      [for (final link in links) (link.label, link.kind, link.path.join("."))],
      [
        ("Kode {b}{{PASSCODE}}{/b}", LinkKind.choice, "outcomes.0.target"),
        ("530", LinkKind.choice, "outcomes.1.target"),
        ("true", LinkKind.choice, "outcomes.2.target"),
        (null, LinkKind.fallback, "fallback.target"),
      ],
    );
  });

  test("cerita lint takes --custom", () async {
    final story = Directory.systemTemp.createTempSync("cerita_custom");
    addTearDown(() => story.deleteSync(recursive: true));
    File("${story.path}/profiles.json").writeAsStringSync(
      jsonEncode({
        "profiles": [
          {"id": "rin", "name": "Rin"},
        ],
      }),
    );
    final index = _story(_lock(fallback: {"target": "#locked_out"}))[Conversation.indexKey]!;
    (index["conversations"] as List).insert(
      2,
      _step({
        "custom": "map",
        "variable": "PLACE",
        "samples": ["pier"],
      }),
    );
    (index["conversations"] as List).add(_text("{{PLACE}}"));
    File("${story.path}/index.json").writeAsStringSync(jsonEncode(index));

    Future<String> lint(List<String> flags) async {
      final out = StringBuffer();
      await runCli(["lint", ...flags, story.path], out: out);
      return "$out";
    }

    expect(await lint([]), contains("Custom step 'lock_screen' isn't registered. Name it with --custom"));
    expect(
      await lint(["--custom=lock_screen"]),
      allOf(contains("'map' isn't"), isNot(contains("'lock_screen' isn't"))),
    );
    expect(await lint(["--custom=lock_screen, map"]), isNot(contains("isn't registered")));
    expect(await lint(["--custom=lock_screen", "--custom=map"]), isNot(contains("isn't registered")));
  });
}

void unlockerTests() {
  Map<String, Map<String, dynamic>> story(Map<String, dynamic> step) => {
    Conversation.indexKey: {
      "conversation_id": "cvn",
      "scene": {"mode": "VN"},
      "conversations": [
        step,
        {"type": "JUMP", "target": "vault"},
      ],
    },
    "vault": {
      "conversation_id": "cvn",
      "chapter": "Vault",
      "checkpoint": true,
      "conversations": [
        _text("Inside"),
        {"type": "ENDING", "ending_id": "end", "title": "End", "category": "GOOD", "summary": "."},
      ],
    },
  };

  test("a custom step gets its default_result", () async {
    final meta = GlobalMetaState();
    final report = await StoryUnlocker(
      _Loader(
        story(
          _step({
            "variable": "CODE",
            "samples": ["0000"],
            "default_result": 4,
          }),
        ),
      ),
    ).unlockAll(meta);
    expect(meta.unlockedCheckpoints["vault"]!.dataMap, containsPair("CODE", 4));
    expect([...report.unplayedChapters, ...report.stops], isEmpty);
  });

  test("a step without a variable finishes with no result", () async {
    final meta = GlobalMetaState();
    final report = await StoryUnlocker(_Loader(story(_step({})))).unlockAll(meta);
    expect(meta.unlockedCheckpoints["vault"]!.dataMap, isNot(contains("CODE")));
    expect(report.unplayedChapters, isEmpty);
  });

  test("a step without a default_result stops the run and is named", () async {
    final meta = GlobalMetaState();
    final report = await StoryUnlocker(
      _Loader(
        story(
          _step({
            "variable": "CODE",
            "samples": ["0000"],
          }),
        ),
      ),
    ).unlockAll(meta);
    expect(report.unplayedChapters, ["vault"]);
    expect(report.stops, ["lock_screen"]);
    expect(meta.unlockedCheckpoints["vault"]!.dataMap, isEmpty);
  });
}
