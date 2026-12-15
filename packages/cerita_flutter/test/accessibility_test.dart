import 'dart:convert';

import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Every control a screen reader can reach has a label, on each screen of the default UI.
/// See presentation modes §8.

Map<String, dynamic> _text(String text) => {"type": "TEXT", "text": text, "profile": "nora:0"};

final _vnStory = {
  "index": {
    "conversation_id": "cvn",
    "chapter": "Prologue",
    "checkpoint": true,
    "scene": {"mode": "VN"},
    "conversations": [
      _text("One"),
      {
        "type": "CHOICE",
        "text": "Pick",
        "variable": "pick",
        "choices": [
          {"text": "Left", "value": "left"},
          {"text": "Right", "value": "right"},
        ],
      },
      {"type": "JUMP", "target": "day1"},
    ],
  },
  // Not reached by the VN test, which doesn't play audio. The meta screens list what it holds.
  "day1": {
    "conversation_id": "day1",
    "chapter": "Day 1",
    "checkpoint": true,
    "scene": {"mode": "VN"},
    "conversations": [
      {"type": "MEDIA", "media_type": "IMAGE", "uri": "cg.png", "unlock_id": "cg_one", "title": "One"},
      {"type": "MEDIA", "media_type": "AUDIO", "uri": "vo.mp3", "unlock_id": "vo_one"},
      {"type": "ENDING", "ending_id": "end_one", "title": "The End"},
    ],
  },
};

final _chatStory = {
  "index": {
    "conversation_id": "cvn",
    "scene": {"mode": "CHAT", "channel_id": "thread_nora"},
    "conversations": [
      _text("you there?"),
      {"type": "MEDIA", "media_type": "IMAGE", "uri": "photo.png", "profile": "nora:0"},
      {"type": "MEDIA", "media_type": "AUDIO", "uri": "note.mp3", "profile": "nora:0"},
      {
        "type": "CHOICE",
        "text": "Reply",
        "variable": "reply",
        "choices": [
          {"text": "yes", "value": "yes"},
          {"text": "no", "value": "no"},
        ],
      },
    ],
  },
};

final _callStory = {
  "index": {
    "conversation_id": "cvn",
    "scene": {"mode": "CALL", "channel_id": "nora", "ring": "ring.mp3"},
    "conversations": [_text("Hello?")],
  },
};

void main() {
  setUp(mockAudioChannels);
  largeTextTests();

  StorySetup setupFor(Map<String, Map<String, dynamic>> story, {StoryStorage? storage}) => StorySetup(
    config: const LoaderConfig(),
    loader: FakeEngineLoader(story),
    storage: storage ?? InMemoryStoryStorage(),
    audio: SilentAudio.new,
  );

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _PixelBundle(),
        child: MaterialApp(home: home),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> expectLabeled(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  testWidgets('the VN stage, its choices, the menu and the backlog', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(home: StoryScreen(setup: setupFor(_vnStory))));
    await tester.pumpAndSettle();
    await expectLabeled(tester);
    // The stage reads as what a tap does, and nothing else.
    expect(tester.getSemantics(find.byType(VnStage)).label, "Next line");

    await tester.tap(find.byType(VnStage));
    await tester.pumpAndSettle();
    expect(find.text("Left"), findsOneWidget);
    await expectLabeled(tester);

    await tester.tap(find.byTooltip("Menu"));
    await tester.pumpAndSettle();
    await expectLabeled(tester);
    Navigator.of(tester.element(find.byType(VnStage))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip("Backlog"));
    await tester.pumpAndSettle();
    await expectLabeled(tester);
    handle.dispose();
  });

  testWidgets('a chat thread with media and replies', (tester) async {
    final handle = tester.ensureSemantics();
    final storage = InMemoryStoryStorage();
    await storage.saveSettings(const PlayerSettings(textMsPerChar: 0, chatPacing: 0));
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _PixelBundle(),
        child: MaterialApp(
          home: StoryScreen(setup: setupFor(_chatStory, storage: storage)),
        ),
      ),
    );
    for (var i = 0; i < 100 && find.text("yes").evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text("yes"), findsOneWidget);
    await expectLabeled(tester);
    handle.dispose();
  });

  testWidgets('a ringing call', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(home: StoryScreen(setup: setupFor(_callStory))));
    for (var i = 0; i < 20 && find.byType(CallView).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(seconds: 1));
    await expectLabeled(tester);
    handle.dispose();
  });

  group('meta screens', () {
    Future<StorySetup> played() async {
      final storage = InMemoryStoryStorage();
      await storage.saveMeta(GlobalMetaState(unlockedMediaIds: {"cg_one"}, unlockedEndingIds: {"end_one"}));
      return setupFor(_vnStory, storage: storage);
    }

    testWidgets('settings', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, SettingsScreen(settings: PlayerPrefs(InMemoryStoryStorage())));
      await expectLabeled(tester);
      handle.dispose();
    });

    testWidgets('gallery', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, GalleryScreen(setup: await played()));
      await expectLabeled(tester);
      handle.dispose();
    });

    testWidgets('endings', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, EndingsScreen(setup: await played()));
      await expectLabeled(tester);
      handle.dispose();
    });

    testWidgets('chapters', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, ChaptersScreen(setup: await played(), onSelect: (_) {}));
      await expectLabeled(tester);
      handle.dispose();
    });

    testWidgets('save slots', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, SaveSlotsScreen(setup: await played(), onLoad: (_) {}));
      await expectLabeled(tester);
      handle.dispose();
    });

    testWidgets('music room', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, MusicRoomScreen(setup: await played()));
      await expectLabeled(tester);
      handle.dispose();
    });
  });
}

/// Serves a 1×1 PNG for any asset.
class _PixelBundle extends CachingAssetBundle {
  static final _pixel = base64Decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==",
  );

  @override
  Future<ByteData> load(String key) async {
    if (key == "AssetManifest.bin") return const StandardMessageCodec().encodeMessage(<String, Object?>{})!;
    return ByteData.sublistView(_pixel);
  }
}

/// The system text size is the larger text option: Android goes up to 2x. These screens hold it on a small phone.
void largeTextTests() {
  Future<void> atLargeText(WidgetTester tester, Widget home, {Future<void> Function()? then}) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
    await then?.call();
  }

  StorySetup setupFor(Map<String, Map<String, dynamic>> story, {StoryStorage? storage}) => StorySetup(
    config: const LoaderConfig(),
    loader: FakeEngineLoader(story),
    storage: storage ?? InMemoryStoryStorage(),
    audio: SilentAudio.new,
  );

  testWidgets('large text: the VN stage, a choice and the menu', (tester) async {
    await atLargeText(tester, StoryScreen(setup: setupFor(_vnStory)));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(VnStage));
    await tester.pumpAndSettle();
    expect(find.text("Left"), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip("Menu"));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text: settings', (tester) async {
    await atLargeText(tester, SettingsScreen(settings: PlayerPrefs(InMemoryStoryStorage())));
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text: a ringing call', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(home: StoryScreen(setup: setupFor(_callStory))));
    for (var i = 0; i < 20 && find.byType(CallView).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('normal text keeps the call avatar at full size on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: StoryScreen(setup: setupFor(_callStory))));
    for (var i = 0; i < 20 && find.byType(CallView).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(seconds: 1));
    final avatar = find.ancestor(of: find.byType(StoryAvatar), matching: find.byType(FittedBox));
    expect(tester.getSize(avatar).height, greaterThanOrEqualTo(128));
  });

  testWidgets('large text: a chat thread with replies', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final storage = InMemoryStoryStorage();
    await storage.saveSettings(const PlayerSettings(textMsPerChar: 0, chatPacing: 0));
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _PixelBundle(),
        child: MaterialApp(
          home: StoryScreen(setup: setupFor(_chatStory, storage: storage)),
        ),
      ),
    );
    for (var i = 0; i < 100 && find.text("yes").evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text("yes"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
