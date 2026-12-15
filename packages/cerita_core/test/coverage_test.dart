import 'dart:convert';
import 'dart:math';

import 'package:cerita_core/cerita_core.dart';
import 'package:cerita_core/coverage.dart';
import 'package:cerita_core/io.dart';
import 'package:test/test.dart';

/// Route coverage (backlog CE-09, authoring tools §6), and the engine's fork and headless mode it plays with.

class _Loader extends EngineLoader {
  final Map<String, Map<String, dynamic>> files;
  final Map<String, dynamic>? clues;

  _Loader(this.files, {this.clues});

  @override
  Future<EnginePackage> initialLoad() async => EnginePackage(
    profiles: ProfileData.fromJson({
      "profiles": [
        {
          "id": "nora",
          "name": "Nora",
          "sprites": ["nora.png"],
        },
      ],
    }),
    conversation: await loadConversation(Conversation.indexKey),
    clues: clues == null ? ClueCatalog.empty : ClueCatalog.fromJson(clues!),
  );

  @override
  Future<Conversation> loadConversation(String conversationId) async =>
      Conversation.fromJson(files[conversationId]!, key: conversationId);

  @override
  Future<List<String>> listConversationKeys() async => files.keys.toList();
}

/// Keeps every event it gets.
class _Recorder implements StoryObserver {
  final events = <StoryEvent>[];

  @override
  void onEvent(StoryEvent event) => events.add(event);
}

Map<String, dynamic> _conversation(List<Map<String, dynamic>> items, {Map<String, dynamic>? scene}) => {
  "conversation_id": "cvn",
  "scene": scene ?? {"mode": "VN"},
  "conversations": items,
};

Map<String, dynamic> _text(String text, {String? condition, List<Map<String, dynamic>>? effects}) => {
  "type": "TEXT",
  "text": text,
  "profile": "nora:0",
  "condition": ?condition,
  "effects": ?effects,
};

Map<String, dynamic> _ending(String id) => {
  "type": "ENDING",
  "ending_id": id,
  "title": id,
  "category": "GOOD",
  "summary": ".",
};

Map<String, dynamic> _choice(List<Map<String, dynamic>> options, {String? variable}) => {
  "type": "CHOICE",
  "text": "?",
  "variable": ?variable,
  "choices": options,
};

Map<String, dynamic> _add(String variable, num value) => {"variable": variable, "op": "add", "value": value};

Future<CoverageReport> _cover(
  Map<String, Map<String, dynamic>> files, {
  Map<String, dynamic>? clues,
  CoverageOptions options = const CoverageOptions(),
}) => RouteCoverage(_Loader(files, clues: clues), options).run();

CoverageEntry _entry(List<CoverageEntry> entries, String id) => entries.singleWhere((entry) => entry.id == id);

const _wrongNumber = "../../example/assets/story";

void main() {
  group('RealFsseEngine.fork', () {
    Map<String, Map<String, dynamic>> story() => {
      "index": _conversation([
        _text("Hi.", effects: [_add("trust", 1)]),
        _choice([
          {
            "text": "Stay",
            "effects": [_add("trust", 2)],
            "once": true,
          },
          {"text": "Go", "target": "out"},
        ], variable: "PICK"),
        _text("Stayed."),
        _ending("stay"),
      ]),
      "out": _conversation([_text("Out."), _ending("out")]),
    };

    test('plays on from the same point without touching the original', () async {
      final recorder = _Recorder();
      final observers = StoryObservers([recorder], random: Random(1), sessionId: "s");
      final storage = InMemoryStoryStorage();
      final engine = RealFsseEngine(_Loader(story()), storage: storage, observers: observers);
      await engine.start();
      await engine.next();
      final choice = await engine.next() as ChoiceItemType;
      await observers.flush();
      final before = recorder.events.length;

      final fork = engine.fork();
      expect(fork.dataMap, {"trust": 1});
      expect(fork.position, engine.position);
      final stayed = await fork.next(prevResult: ItemResult.choice("PICK", choice.availableChoices.first));
      expect((stayed as TextItemType).text, "Stayed.");
      expect(fork.dataMap["trust"], 3);
      expect(fork.chosenOnce, isNotEmpty);

      // The original still waits at the choice, with its own variables.
      expect(engine.dataMap, {"trust": 1});
      expect(engine.chosenOnce, isEmpty);
      final out = await engine.next(prevResult: ItemResult.choice("PICK", choice.availableChoices.last));
      expect((out as TextItemType).text, "Out.");

      // A fork tells no observer and saves nothing.
      await observers.flush();
      expect(recorder.events.length - before, greaterThan(0), reason: "the original still reports");
      final forkEvents = recorder.events.where((event) => event.playthrough != engine.playthroughId);
      expect(forkEvents, isEmpty);
      expect(fork.playthroughId, isNull);
    });

    test('a headless engine keeps no transcript, read lines or choice marks', () async {
      final engine = RealFsseEngine(_Loader(story()))..headless = true;
      await engine.start();
      await engine.next();
      final choice = await engine.next() as ChoiceItemType;
      await engine.next(prevResult: ItemResult.choice("PICK", choice.availableChoices.first));
      expect(engine.history, isEmpty);
      expect(engine.meta.seenItems, isEmpty);
      expect(engine.meta.chosenChoices, isEmpty);
      expect(engine.lastItemPreviouslySeen, isFalse);

      final fork = engine.fork();
      expect(fork.headless, isTrue);
      expect(fork.history, isEmpty);
      expect(fork.dataMap, engine.dataMap);
    });

    test('the tracer sees each item and the option taken', () async {
      final passes = <String>[];
      final engine = RealFsseEngine(_Loader(story()))
        ..headless = true
        ..tracer = (key, index, pass, option) =>
            passes.add("$key#$index ${pass.name}${option == null ? "" : " $option"}");
      await engine.start();
      await engine.next();
      final choice = await engine.next() as ChoiceItemType;
      await engine.next(prevResult: ItemResult.choice("PICK", choice.availableChoices.last));
      expect(passes, ["index#0 played", "index#1 played", "index#1 option 1", "out#0 played"]);
    });
  });

  group('ScriptedRolls', () {
    test('plays the script, then 0, and keeps what it drew', () {
      final rolls = ScriptedRolls([1, 5]);
      expect([rolls.nextInt(3), rolls.nextInt(3), rolls.nextInt(4)], [1, 2, 0]);
      expect(rolls.drawn, [(max: 3, value: 1), (max: 3, value: 2), (max: 4, value: 0)]);
      rolls.reset([2]);
      expect(rolls.nextInt(10), 2);
      expect(rolls.count, 1);
    });

    test('drives random() through the evaluator', () {
      final evaluator = ConditionEvaluator(ScriptedRolls([2]));
      expect(evaluator.value("random(1, 6)", {}), 3);
    });
  });

  group('ConditionEvaluator.usesOf', () {
    test('lists comparisons with a number, flipped to put the variable first', () {
      final uses = ConditionEvaluator.usesOf("trust >= 3 && 2 > fear || !met")!;
      expect([for (final use in uses) "$use"], ["trust >= 3", "fear < 2", "met"]);
      expect([for (final use in uses) use.required], [false, false, false]);
      expect(ConditionEvaluator.usesOf("a == -1 && b")!.map((use) => use.required), [true, true]);
    });
  });

  group('RouteCoverage', () {
    test('reaches every ending, clue and gallery item of Wrong Number, and each route replays', () async {
      final loader = FileEngineLoader.directory(_wrongNumber);
      final report = await RouteCoverage(loader, const CoverageOptions()).run();
      expect(report.search.finished, isTrue);
      expect(report.endings.map((entry) => entry.id), ["end_01_true", "end_02_good", "end_03_bad", "end_04_secret"]);
      expect(report.goals.every((entry) => entry.reached), isTrue);
      expect(report.clues, hasLength(3));
      expect(report.gallery, hasLength(5));
      expect(report.unreached, isEmpty);
      expect(report.stops, isEmpty);
      expect(report.strictFailures, isEmpty);
      for (final ending in report.endings) {
        final replay = await replayRoute(loader, ending.route!);
        expect(replay.endingId, ending.id);
      }
      for (final clue in report.clues) {
        expect((await replayRoute(loader, clue.route!)).clues, contains(clue.id));
      }
      for (final item in report.gallery) {
        expect((await replayRoute(loader, item.route!)).gallery, contains(item.id));
      }
    });

    test('the report survives JSON', () async {
      final report = await RouteCoverage(FileEngineLoader.directory(_wrongNumber), const CoverageOptions()).run();
      final again = CoverageReport.fromJson(jsonDecode(report.toJsonString()) as Map<String, dynamic>);
      expect(again.toJson(), report.toJson());
      expect(again.format(), report.format());
    });

    test('--quick stops once every goal is reached', () async {
      final report = await RouteCoverage(
        FileEngineLoader.directory(_wrongNumber),
        const CoverageOptions(quick: true),
      ).run();
      expect(report.search.stoppedEarly, isTrue);
      expect(report.goals.every((entry) => entry.reached), isTrue);
      expect(report.format(), contains("Stopped early"));
    });

    test('an ending behind a condition no route meets is unreachable, with where it is blocked', () async {
      final report = await _cover({
        "index": _conversation([
          _choice([
            {
              "text": "Kind",
              "effects": [_add("trust", 1)],
            },
            {"text": "Cold"},
          ]),
          _choice([
            {"text": "Tell all", "condition": "trust >= 5", "target": "secret"},
            {"text": "Leave", "target": "plain"},
          ]),
        ]),
        "secret": _conversation([_ending("secret")]),
        "plain": _conversation([_ending("plain")]),
      });
      expect(_entry(report.endings, "plain").reached, isTrue);
      final secret = _entry(report.endings, "secret");
      expect(secret.verdict, CoverageVerdict.unreachable);
      expect(secret.reasons, isEmpty);
      final blocker = secret.blockers.single;
      expect("${blocker.place}", "index#1");
      expect(blocker.condition, "trust >= 5");
      expect(blocker.seen["trust"], isNotNull);
      expect(report.unreached.map((entry) => "${entry.kind} ${entry.id}"), contains("conversation secret#0"));
      expect(report.strictFailures, contains("ending secret is unreachable"));
    });

    test('memory from a finished run opens an ending on the next run, within the run limit', () async {
      final files = {
        "index": _conversation([
          _choice([
            {"text": "Harbor", "target": "harbor"},
            {"text": "Back", "condition": "meta.ending.storm", "target": "back"},
          ]),
        ]),
        "harbor": _conversation([_ending("storm")]),
        "back": _conversation([_ending("back")]),
      };
      final report = await _cover(files);
      final back = _entry(report.endings, "back");
      expect(back.run, 2);
      expect(back.route!.runs, hasLength(2));
      expect((await replayRoute(_Loader(files), back.route!)).endingId, "back");

      final one = await _cover(files, options: const CoverageOptions(runs: 1));
      final limited = _entry(one.endings, "back");
      expect(limited.verdict, CoverageVerdict.undetermined);
      expect(limited.reasons.single, contains("run limit of 1"));
      expect(one.search.untriedMemory, isNotEmpty);
    });

    test('a small random() roll is tried at every value, a wide one is sampled', () async {
      Map<String, Map<String, dynamic>> roll(int max) => {
        "index": _conversation([
          _text(
            "Dice.",
            effects: [
              {"variable": "dice", "op": "set", "expr": "random(1, $max)"},
            ],
          ),
          {
            "type": "BRANCH",
            "branches": [
              {"condition": "dice == 2", "target": "two"},
            ],
            "fallback_target": "other",
          },
        ]),
        "two": _conversation([_ending("two")]),
        "other": _conversation([_ending("other")]),
      };
      final small = await _cover(roll(3));
      expect(_entry(small.endings, "two").reached, isTrue);
      expect(small.search.sampledRolls, isEmpty);

      final wide = await _cover(roll(1000));
      expect(wide.search.sampledRolls, isNotEmpty);
      final two = _entry(wide.endings, "two");
      expect(two.verdict, CoverageVerdict.undetermined);
      expect(two.reasons, contains("A random() roll was sampled."));
    });

    test('inputs are answered with the values the story checks, a wrong one, and blank', () async {
      final report = await _cover({
        "index": _conversation([
          {"type": "INPUT", "text": "PIN?", "variable": "PIN", "default_value": "0000"},
          {
            "type": "BRANCH",
            "branches": [
              {"condition": "PIN == '8642'", "target": "open"},
              {"condition": "PIN == '0000'", "target": "lazy"},
            ],
            "fallback_target": "shut",
          },
        ]),
        "open": _conversation([_ending("open")]),
        "lazy": _conversation([_ending("lazy")]),
        "shut": _conversation([_ending("shut")]),
      });
      expect(report.endings.every((entry) => entry.reached), isTrue);
      final open = _entry(report.endings, "open").route!.runs.single.steps.single;
      expect((open.kind, open.value), (RouteStepKind.input, "8642"));
      final lazy = _entry(report.endings, "lazy").route!.runs.single.steps.single;
      expect(lazy.blank, isTrue);
    });

    test('an input read in a way coverage can not list makes what follows undetermined', () async {
      final report = await _cover({
        "index": _conversation([
          _text(
            "Hint.",
            effects: [
              {"variable": "HINT", "op": "set", "value": "abc"},
            ],
          ),
          {"type": "INPUT", "text": "Name?", "variable": "NAME"},
          _choice([
            {"text": "Long", "condition": "NAME == HINT", "target": "long"},
            {"text": "Short", "target": "short"},
          ]),
        ]),
        "long": _conversation([_ending("long")]),
        "short": _conversation([_ending("short")]),
      });
      expect(_entry(report.endings, "short").reached, isTrue);
      final long = _entry(report.endings, "long");
      expect(long.verdict, CoverageVerdict.undetermined);
      expect(long.reasons.single, contains("whose answers the search can't list"));
      expect(report.search.unlistedInputs, ["index#1"]);
    });

    test('a custom step is given each outcome value and each sample, and its routes replay', () async {
      final files = {
        "index": _conversation([
          {
            "type": "CUSTOM",
            "custom": "lock_screen",
            "variable": "CODE",
            "outcomes": [
              {"value": "2019", "target": "open"},
              {"value": 7, "target": "seven"},
            ],
            "samples": ["0000"],
            "fallback": {"target": "locked"},
          },
        ]),
        "open": _conversation([
          {"type": "CUSTOM", "custom": "wave"},
          _ending("open"),
        ]),
        "seven": _conversation([_ending("seven")]),
        "locked": _conversation([_ending("locked")]),
      };
      final report = await _cover(files);
      expect(
        [for (final ending in report.endings) "${ending.id} ${ending.verdict.name}"],
        ["locked reached", "open reached", "seven reached"],
      );
      expect(report.unreached, isEmpty);
      expect(report.search.unlistedCustomSteps, isEmpty);
      expect(report.search.unsampledFallbacks, isEmpty);
      expect(
        _entry(report.endings, "open").route!.runs.single.steps.join(", "),
        'index#0 result "2019", open#0 finish',
      );
      final seven = CoverageRoute.fromJson(
        jsonDecode(jsonEncode(_entry(report.endings, "seven").route!.toJson())) as Map<String, dynamic>,
      );
      expect(seven.runs.single.steps.single.result, 7);
      for (final ending in report.endings) {
        expect((await replayRoute(_Loader(files), ending.route!)).endingId, ending.id);
      }
    });

    test(
      'a custom fallback with no sample, and a result read beyond what is declared, leave what follows undetermined',
      () async {
        final unsampled = await _cover({
          "index": _conversation([
            {
              "type": "CUSTOM",
              "custom": "lock_screen",
              "variable": "CODE",
              "outcomes": [
                {"value": "2019", "target": "open"},
              ],
              "fallback": {"target": "locked"},
            },
          ]),
          "open": _conversation([_ending("open")]),
          "locked": _conversation([_ending("locked")]),
        });
        final locked = _entry(unsampled.endings, "locked");
        expect(locked.verdict, CoverageVerdict.undetermined);
        expect(locked.reasons.single, contains("fallback of the custom step at index#0, which has no sample"));
        expect(_entry(unsampled.unreached, "index#0 fallback").verdict, CoverageVerdict.undetermined);
        expect(unsampled.search.unsampledFallbacks, ["index#0"]);

        final compared = await _cover({
          "index": _conversation([
            {
              "type": "CUSTOM",
              "custom": "dial",
              "variable": "TURNS",
              "outcomes": [
                {"value": 1},
              ],
              "samples": [2],
            },
            _choice([
              {"text": "Big", "condition": "TURNS > 5", "target": "big"},
              {"text": "Small", "target": "small"},
            ]),
          ]),
          "big": _conversation([_ending("big")]),
          "small": _conversation([_ending("small")]),
        });
        expect(_entry(compared.endings, "small").reached, isTrue);
        final big = _entry(compared.endings, "big");
        expect(big.verdict, CoverageVerdict.undetermined);
        expect(big.reasons.single, contains("custom step at index#0, whose results the search can't list"));
        expect(compared.search.unlistedCustomSteps, ["index#0"]);
      },
    );

    test('evidence questions are answered with each clue that answers, one that does not, and a timeout', () async {
      final report = await _cover(
        {
          "index": _conversation([
            _text(
              "Found.",
              effects: [
                {"variable": "clue_photo", "op": "set", "value": true},
                {"variable": "clue_note", "op": "set", "value": true},
                {"variable": "clue_receipt", "op": "set", "value": true},
              ],
            ),
            {
              "type": "CHOICE",
              "source": "clues",
              "text": "Proof?",
              "profile": "nora:0",
              "timeout_ms": 5000,
              "responses": [
                {"clue": "photo", "target": "right"},
              ],
              "fallback": {"target": "wrong"},
              "timeout": {"target": "late"},
            },
          ]),
          "right": _conversation([_ending("right")]),
          "wrong": _conversation([_ending("wrong")]),
          "late": _conversation([_ending("late")]),
        },
        clues: {
          "clues": [
            {"id": "photo", "title": "Photo"},
            {"id": "note", "title": "Note"},
            {"id": "receipt", "title": "Receipt"},
          ],
        },
      );
      expect(report.endings.every((entry) => entry.reached), isTrue);
      expect(report.clues.every((entry) => entry.reached), isTrue);
      final late = _entry(report.endings, "late").route!.runs.single.steps.single;
      expect(late.kind, RouteStepKind.timeout);
      // Note and receipt answer the same way, so only one of them is tried.
      expect(report.search.points, lessThan(8));
    });

    test('a call can be hung up after a line or declined', () async {
      final files = {
        "index": _conversation([
          _text("Before."),
          {"type": "JUMP", "target": "call"},
        ]),
        "call": _conversation(
          [_text("Hello?"), _text("Still there?"), _ending("talked")],
          scene: {"mode": "CALL", "ring": "ring.mp3", "hangup": "after"},
        ),
        "after": _conversation([_ending("hung")]),
      };
      final report = await _cover(files);
      expect(report.endings.every((entry) => entry.reached), isTrue, reason: report.format());
      final hung = _entry(report.endings, "hung").route!.runs.single.steps.single;
      expect(hung.kind, RouteStepKind.decline, reason: "declining is the first decision");
      expect(report.unreached, isEmpty);
      for (final ending in report.endings) {
        expect((await replayRoute(_Loader(files), ending.route!)).endingId, ending.id);
      }
    });

    test('a blocker follows a variable back to the option that never showed', () async {
      final report = await _cover({
        "index": _conversation([
          _choice([
            {"text": "Tell", "value": "tell", "condition": "trust >= 99"},
            {"text": "Skip", "value": "skip"},
          ], variable: "ASK"),
          {"type": "JUMP", "condition": "ASK == 'tell'", "target": "secret"},
          _ending("plain"),
        ]),
        "secret": _conversation([_ending("secret")]),
      });
      final blockers = _entry(report.endings, "secret").blockers.map((blocker) => "$blocker");
      expect(blockers, [
        "index#1 condition: ASK == 'tell' (seen ASK 'skip')",
        "index#0 option 0: trust >= 99 (seen trust unset)",
      ]);
    });

    test('a branch route an earlier route always takes first is reported as such', () async {
      final report = await _cover({
        "index": _conversation([
          _choice([
            {
              "text": "Confess",
              "effects": [
                {"variable": "confessed", "op": "set", "value": true},
              ],
            },
            {"text": "Keep quiet"},
          ]),
          {
            "type": "BRANCH",
            "branches": [
              {"condition": "confessed == true", "target": "first"},
              {"condition": "confessed == true", "target": "second"},
              {"condition": "confessed != true", "target": "third"},
            ],
            "fallback_target": "none",
          },
        ]),
        "first": _conversation([_ending("first")]),
        "second": _conversation([_ending("second")]),
        "third": _conversation([_ending("third")]),
        "none": _conversation([_ending("none")]),
      });
      final second = _entry(report.endings, "second").blockers.single;
      expect(second.shadowed, isTrue);
      expect("$second", "index#1 branch 1: confessed == true held, but a route above it was taken every time");
      final none = _entry(report.endings, "none").blockers.single;
      expect("$none", "index#1 fallback: a route above it was taken every time");
    });

    test('a route that stops without an ending is reported, and fails --strict', () async {
      final report = await _cover({
        "index": _conversation([
          _choice([
            {"text": "On", "target": "end"},
            {"text": "Off", "target": "nowhere"},
          ]),
        ]),
        "end": _conversation([_ending("end")]),
        "nowhere": _conversation([_text("And then nothing.")]),
      });
      expect(report.stops.single.conversation, "nowhere");
      expect(report.strictFailures, ["a route stops without an ending in 'nowhere'"]);
      expect(report.format(), contains("Stops without an ending (1)"));
    });

    test('the state cap leaves what is not reached undetermined', () async {
      final report = await RouteCoverage(
        FileEngineLoader.directory(_wrongNumber),
        const CoverageOptions(maxStates: 3),
      ).run();
      expect(report.search.finished, isFalse);
      expect(report.search.stateCapHit, 3);
      final missed = report.goals.where((entry) => !entry.reached);
      expect(missed, isNotEmpty);
      expect(missed.every((entry) => entry.verdict == CoverageVerdict.undetermined), isTrue);
    });

    test('at the state cap the report names what keeps points apart', () async {
      final report = await _cover({
        "index": _conversation([
          _text(
            "Count to the goal.",
            effects: [
              {"variable": "goal", "op": "set", "value": 50},
            ],
          ),
          {
            ..._choice([
              {
                "text": "Again",
                "effects": [_add("count", 1)],
                "target": "#loop",
              },
              {"text": "Stop", "condition": "count == goal", "target": "won"},
            ]),
            "id": "loop",
          },
        ]),
        "won": _conversation([_ending("won")]),
      }, options: const CoverageOptions(maxStates: 40));
      expect(report.search.stateCapHit, 40);
      expect(report.search.capHint.first, startsWith("count ("));
      expect(report.format(), contains("Most values at the cap, where points stay apart: count ("));
      expect(
        CoverageReport.fromJson(jsonDecode(report.toJsonString()) as Map<String, dynamic>).search.capHint,
        report.search.capHint,
      );

      final finished = await _cover({
        "index": _conversation([_ending("end")]),
      });
      expect(finished.search.capHint, isEmpty);
    });
  });

  group('cerita coverage', () {
    test('prints the report, JSON, route tests, and fails --strict on what is not reached', () async {
      final out = StringBuffer(), err = StringBuffer();
      expect(await runCli(["coverage", "--runs", "2", _wrongNumber], out: out, err: err), 0);
      expect(out.toString(), contains("Endings (4 of 4 reached)"));

      final json = StringBuffer();
      expect(await runCli(["coverage", "--json", "--quick", _wrongNumber], out: json, err: err), 0);
      final report = CoverageReport.fromJson(jsonDecode(json.toString()) as Map<String, dynamic>);
      expect(report.search.stoppedEarly, isTrue);

      final tests = routeTests(report, story: _wrongNumber);
      expect(tests, contains("import 'package:test/test.dart';"));
      expect(RegExp(r"^  test\(", multiLine: true).allMatches(tests), hasLength(12));
      expect(routeTests(report, story: _wrongNumber, flutter: true), contains("flutter_test"));

      final strict = StringBuffer();
      expect(await runCli(["coverage", "--strict", "--max-states=2", _wrongNumber], out: out, err: strict), 1);
      expect(strict.toString(), contains("strict: ending"));

      final usage = StringBuffer();
      expect(await runCli(["coverage", "--runs", "zero", _wrongNumber], out: usage), 64);
      expect(await runCli(["coverage", "--deep", _wrongNumber], out: usage), 64);
      expect(usage.toString(), contains("--runs must be a whole number"));
    });
  });
}
