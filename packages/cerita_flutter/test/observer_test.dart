import 'dart:convert';

import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// What the UI adds to the story observer (backlog CE-10, presentation modes §9).

class _Recorder implements StoryObserver {
  final events = <StoryEvent>[];

  @override
  void onEvent(StoryEvent event) => events.add(event);

  Iterable<StoryEvent> of(StoryEventType type) => events.where((event) => event.type == type);
}

Map<String, dynamic> _line(String text) => {"type": "TEXT", "text": text, "profile": "nora"};

final _story = {
  "index": {
    "conversation_id": "index",
    "chapter": "Day 1",
    "scene": {"mode": "VN"},
    "conversations": [
      _line("Hi."),
      {
        "type": "CHOICE",
        "text": "Coffee?",
        "timeout_ms": 60000,
        "choices": [
          {"text": "Yes"},
          {"text": "No"},
        ],
      },
      _line("Okay."),
      {"type": "INPUT", "text": "Your name?", "variable": "NAME", "default_value": "Kamu"},
      _line("Bye."),
      {"type": "ENDING", "ending_id": "bye", "title": "Bye", "category": "GOOD", "summary": "."},
    ],
  },
};

({StoryController controller, _Recorder recorder, StoryObservers observers}) _controller(
  Map<String, Map<String, dynamic>> files,
) {
  final recorder = _Recorder();
  final observers = StoryObservers([recorder]);
  final storage = InMemoryStoryStorage();
  final controller = StoryController(
    loader: FakeEngineLoader(files),
    storage: storage,
    config: const LoaderConfig(),
    settings: PlayerPrefs(storage),
    audio: SilentAudio(),
    observers: observers,
  );
  return (controller: controller, recorder: recorder, observers: observers);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockAudioChannels);

  test('answers carry their time on screen without the time behind a sheet, and player events are sent', () async {
    final (:controller, :recorder, :observers) = _controller(_story);
    await controller.start();
    controller.toggleAuto();
    controller.toggleSkip(); // Skip stops at once: "Hi." was never read.
    await controller.advance();
    expect(controller.phase, StoryPhase.choice);

    controller.holdStory(true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    controller.holdStory(false);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final item = controller.current as ChoiceItemType;
    await controller.choose(item.choices.first);
    await controller.quickSave();
    await controller.saveTo(2);
    await controller.advance();
    expect(controller.phase, StoryPhase.input);
    await controller.submitInput("   ");
    controller.setInBackground(true);
    controller.setInBackground(false);
    controller.dispose();
    await observers.flush();

    expect(recorder.events.first.type, StoryEventType.playthroughStarted);
    expect(recorder.of(StoryEventType.settings).single.data, {
      "text_ms_per_char": 40,
      "auto_delay_ms": 1200,
      "skip_unread": false,
      "chat_pacing": 1.0,
    });
    final modes = [
      for (final event in recorder.events)
        if (event.type == StoryEventType.auto || event.type == StoryEventType.skip) "${event.name} ${event.data}",
    ];
    expect(modes, [
      "auto {on: true, by: player}",
      "auto {on: false, by: player}",
      "skip {on: true, by: player}",
      "skip {on: false, by: story, reason: unread}",
    ]);

    final choice = recorder.of(StoryEventType.choiceMade).single;
    final seconds = choice.data["seconds"] as double;
    expect(seconds, inInclusiveRange(0.1, 0.35), reason: "the 400 ms behind a sheet don't count");
    expect(choice.data["timed_out"], isFalse);

    expect(
      [for (final event in recorder.of(StoryEventType.saved)) event.data],
      [
        {"slot": "quick"},
        {"slot": "manual", "slot_id": 2},
      ],
    );
    final input = recorder.of(StoryEventType.inputAnswered).single;
    expect(input.data["result"], "default");
    expect(input.data["timed_out"], isNull);

    final pauses = recorder.of(StoryEventType.sessionPaused);
    expect([for (final event in pauses) event.data["reason"]], ["background", "closed"]);
    expect(recorder.of(StoryEventType.sessionPaused).last.at?.conversation, "index");
    expect(recorder.of(StoryEventType.sessionResumed).single.data["away_seconds"], isA<double>());
    for (final event in recorder.events) {
      expect(jsonEncode(event.toJson()), isNot(contains("Kamu")));
    }
  });

  test('a timed choice the countdown picks says so', () async {
    final (:controller, :recorder, :observers) = _controller(_story);
    await controller.start();
    await controller.advance();
    final item = controller.current as ChoiceItemType;
    await controller.choose(item.timeoutChoice!, timedOut: true);
    controller.dispose();
    await observers.flush();
    expect(recorder.of(StoryEventType.choiceMade).single.data["timed_out"], isTrue);
  });

  test('declining a call is a hang-up, not a developer change', () async {
    final (:controller, :recorder, :observers) = _controller({
      "index": {
        "conversation_id": "cvn",
        "scene": {"mode": "CALL", "channel_id": "nora", "ring": "ring.mp3", "hangup": "after"},
        "conversations": [_line("Hello?")],
      },
      "after": {
        "conversation_id": "after",
        "scene": {"mode": "VN"},
        "conversations": [
          {"type": "NARRATION", "text": "You hung up."},
        ],
      },
    });
    await controller.start();
    expect(controller.callState, CallState.ringing);
    controller.endCall();
    await Future<void>.delayed(StoryController.hangUpDelay + const Duration(milliseconds: 200));
    expect(controller.current?.getText(), "You hung up.");
    controller.dispose();
    await observers.flush();
    final hungUp = recorder.of(StoryEventType.callHungUp).single;
    expect(hungUp.data, {"call": "index", "declined": true});
    expect(recorder.of(StoryEventType.developerChange), isEmpty);
    expect(recorder.events.every((event) => !event.modified), isTrue);
  });

  testWidgets('the admin sheet copies and clears the playtest log', (tester) async {
    final storage = InMemoryStoryStorage();
    final setup = StorySetup(
      config: const LoaderConfig(),
      loader: FakeEngineLoader(_story),
      storage: storage,
      playtestLog: true,
    );
    expect(setup.observers, isNotNull);
    await setup.playtestLog!.onEvent(
      StoryEvent(
        type: StoryEventType.choiceMade,
        kind: StoryEventKind.action,
        time: DateTime.utc(2026, 12, 13),
        seq: 1,
        session: "s",
        playthrough: "p",
        at: const StoryPosition("index", 1),
      ),
    );
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == "Clipboard.setData") copied = (call.arguments as Map)["text"] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdminSheet(setup: setup)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("1 events on this device."), findsOneWidget);
    expect(find.text("Share"), findsNothing);

    await tester.tap(find.text("Copy"));
    await tester.pumpAndSettle();
    final lines = const LineSplitter().convert(copied!);
    expect((jsonDecode(lines.first) as Map)["last_position_is"], "last_observed");
    expect(lines, hasLength(2));

    await tester.tap(find.text("Clear"));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, "Clear"));
    await tester.pumpAndSettle();
    expect(await setup.playtestLog!.length, 0);
    expect(await storage.loadPlaytestLog(), isNull);
  });
}
