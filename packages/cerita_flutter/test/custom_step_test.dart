import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Custom steps in the default UI (backlog CE-11, presentation modes §10).

Map<String, dynamic> _pad({String? variable = "CODE"}) => {
      "type": "CUSTOM",
      "custom": "pad",
      "text": "Enter the {b}code{/b}",
      "labels": {"hint": "Our year"},
      "variable": ?variable,
      "params": {"digits": 4},
      if (variable != null) ...{
        "outcomes": [
          {"value": "2019", "reply": "It's 2019", "target": "#right"},
        ],
        "fallback": {"target": "#wrong"},
      },
    };

Map<String, dynamic> _story(Map<String, dynamic> step, {String mode = "VN"}) => {
      "conversation_id": "cvn",
      "scene": {"mode": mode, if (mode == "CHAT") "channel_id": "dm", if (mode == "CALL") "channel_id": "nora"},
      "conversations": [
        {"type": "TEXT", "text": "Before", "profile": "nora"},
        step,
        {"type": "TEXT", "text": "After", "profile": "nora"},
        {"type": "ENDING", "ending_id": "after", "title": "After", "category": "GOOD", "summary": "."},
        {"type": "TEXT", "id": "right", "text": "Right", "profile": "nora"},
        {"type": "ENDING", "ending_id": "right", "title": "Right", "category": "GOOD", "summary": "."},
        {"type": "TEXT", "id": "wrong", "text": "Wrong", "profile": "nora"},
        {"type": "ENDING", "ending_id": "wrong", "title": "Wrong", "category": "BAD", "summary": "."},
      ],
    };

/// A tiny widget for the `pad` step: a key per result it can give, plus the labels and params it got.
class _Pad extends StatelessWidget {
  final CustomStep step;

  const _Pad(this.step);

  @override
  Widget build(BuildContext context) => Card(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("hint: ${step.item.labels["hint"]} digits: ${step.item.params["digits"]} mode: ${step.mode.name}"),
            Text(step.paused ? "paused" : "running"),
            for (final code in ["2019", "1111"])
              TextButton(onPressed: () => step.finish(code), child: Text("Key $code")),
            TextButton(onPressed: () => step.finish(), child: const Text("Done")),
          ],
        ),
      );
}

class _Recorder implements StoryObserver {
  final events = <StoryEvent>[];

  @override
  void onEvent(StoryEvent event) => events.add(event);
}

void main() {
  setUp(mockAudioChannels);

  Future<StoryController> pumpStory(
    WidgetTester tester,
    Map<String, dynamic> index, {
    Map<String, CustomStepBuilder>? customSteps,
    List<StoryObserver> observers = const [],
  }) async {
    final storage = InMemoryStoryStorage();
    await storage.saveSettings(const PlayerSettings(textMsPerChar: 0));
    final setup = StorySetup(
      config: const LoaderConfig(),
      loader: FakeEngineLoader({"index": index}),
      storage: storage,
      audio: SilentAudio.new,
      observers: observers,
      customSteps: customSteps ?? {"pad": (context, step) => _Pad(step)},
    );
    await tester.pumpWidget(MaterialApp(home: StoryScreen(setup: setup)));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    final StoryController controller;
    if (find.byType(VnStage).evaluate().isNotEmpty) {
      controller = tester.widget<VnStage>(find.byType(VnStage).last).controller;
    } else if (find.byType(ChatView).evaluate().isNotEmpty) {
      controller = tester.widget<ChatView>(find.byType(ChatView).last).controller;
    } else {
      controller = tester.widget<CallView>(find.byType(CallView).last).controller;
    }
    // Past "Before" to the step.
    for (var i = 0; i < 10 && controller.phase != StoryPhase.custom; i++) {
      await controller.advance();
      await tester.pump(const Duration(milliseconds: 300));
    }
    return controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  for (final mode in ["VN", "CHAT", "CALL"]) {
    testWidgets('$mode: the widget shows with its text, and a finish plays the outcome', (tester) async {
      final controller = await pumpStory(tester, _story(_pad(), mode: mode));
      expect(controller.phase, StoryPhase.custom);
      expect(find.text("hint: Our year digits: 4 mode: ${mode.toLowerCase()}"), findsOneWidget);
      expect(find.text("Enter the code", findRichText: true), findsOneWidget, reason: "text above, tags applied");
      expect(controller.canAdvance, isFalse);

      await tester.tap(find.text("Key 2019"));
      await settle(tester);
      expect(controller.engine.dataMap["CODE"], "2019");
      expect(controller.history.where((entry) => entry.isPlayer).map((entry) => "${entry.playerText}"), ["It's 2019"]);
      expect(find.byType(_Pad), findsNothing);
    });
  }

  testWidgets('only the first finish counts, and a wrong kind is reported and keeps the step up', (tester) async {
    final controller = await pumpStory(tester, _story(_pad()));
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previous);

    await tester.tap(find.text("Done"));
    await tester.pump();
    expect(errors.single.exception, isArgumentError);
    expect(controller.phase, StoryPhase.custom);

    final item = controller.current as CustomItemType;
    await controller.finishCustom(item, "1111");
    await controller.finishCustom(item, "2019");
    await settle(tester);
    expect(controller.engine.dataMap["CODE"], "1111");
    expect(controller.current?.getText(), isNot("Right"));
  });

  testWidgets('a step without a variable finishes with no result', (tester) async {
    final controller = await pumpStory(tester, _story(_pad(variable: null)));
    await tester.tap(find.text("Done"));
    await settle(tester);
    expect(controller.current?.getText(), "After");
  });

  testWidgets('an unregistered step shows a notice and reports it', (tester) async {
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previous);
    final controller = await pumpStory(tester, _story(_pad()), customSteps: const {});
    expect(find.text("Custom step 'pad' isn't registered"), findsOneWidget);
    expect(controller.phase, StoryPhase.custom);
    expect(errors.map((error) => "${error.exception}"), ["Bad state: Custom step 'pad' isn't registered"]);
  });

  testWidgets('the widget is paused while the story is held', (tester) async {
    final controller = await pumpStory(tester, _story(_pad()));
    expect(find.text("running"), findsOneWidget);
    controller.holdStory(true);
    await tester.pump();
    expect(find.text("paused"), findsOneWidget);
    controller.holdStory(false);
    await tester.pump();
    expect(find.text("running"), findsOneWidget);
  });

  test('the answer clock times the step, auto stops at it, and the observer hears what played', () async {
    final recorder = _Recorder();
    final observers = StoryObservers([recorder]);
    final storage = InMemoryStoryStorage();
    final controller = StoryController(
      loader: FakeEngineLoader({"index": _story(_pad())}),
      storage: storage,
      config: const LoaderConfig(),
      settings: PlayerPrefs(storage),
      audio: SilentAudio(),
      observers: observers,
    );
    await controller.start();
    controller.toggleAuto();
    for (var i = 0; i < 10 && controller.phase != StoryPhase.custom; i++) {
      await controller.advance();
    }
    expect(controller.phase, StoryPhase.custom);
    expect(controller.autoMode, isFalse, reason: "auto stops at the step");
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await controller.finishCustom(controller.current as CustomItemType, "1111");
    await observers.flush();

    final auto = recorder.events.lastWhere((event) => event.type == StoryEventType.auto);
    expect(auto.data, containsPair("reason", "choice"));
    final answered = recorder.events.lastWhere((event) => event.type == StoryEventType.customStepAnswered);
    expect(answered.data["step"], "pad");
    expect(answered.data["played"], "fallback");
    expect(answered.data["seconds"], greaterThanOrEqualTo(0.1));
    expect(answered.data["timed_out"], isNull);
    expect("${answered.toJson()}", isNot(contains("1111")));
  });

  testWidgets('a rollback shows the step again with a fresh widget', (tester) async {
    final controller = await pumpStory(tester, _story(_pad(variable: null)));
    final first = controller.customSerial;
    await tester.tap(find.text("Done"));
    await settle(tester);
    expect(controller.current?.getText(), "After");
    controller.rollback();
    await settle(tester);
    expect(controller.phase, StoryPhase.custom);
    expect(controller.customSerial, greaterThan(first));
    expect(find.byType(_Pad), findsOneWidget);
  });
}
