import 'dart:convert';

import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Phone apps (CE-14): the inbox, the feed and notes, and the Phone entry in the menu. See presentation modes §1.3
/// and §1.4.

final _profiles = [
  {"id": "nora", "name": "Nora", "handle": "@nora", "bio": "Writes things down"},
  {"id": "miki", "name": "Miki"},
];

final _story = {
  "index": {
    "conversation_id": "cvn",
    "scene": {"mode": "MAIL", "time": "21:40"},
    "conversations": [
      {"type": "MAIL", "mail": "old", "profile": "miki", "subject": "Lunch", "text": "Noon?"},
      {
        "type": "MAIL",
        "mail": "fwd",
        "profile": "nora",
        "to": "me",
        "cc": "Miki",
        "subject": "Fwd: the file",
        "text": "Read this before Monday.",
        "time": "21:38",
      },
      {"type": "OPEN", "mail": "fwd"},
      {"type": "NARRATION", "text": "I read it twice."},
      {
        "type": "CHOICE",
        "text": "Reply",
        "choices": [
          {"text": "On it", "target": "feed"},
        ],
      },
    ],
  },
  "feed": {
    "conversation_id": "feed",
    "scene": {"mode": "FEED"},
    "conversations": [
      {
        "type": "POST",
        "post": "p",
        "profile": "nora",
        "text": "Coming soon.",
        "image": "teaser.png",
        "likes": 1284,
        "comments": 96,
        "time": "3 days ago",
      },
      {"type": "COMMENT", "post": "p", "profile": "miki", "text": "Can't wait"},
      {"type": "OPEN", "post": "p"},
      {"type": "JUMP", "target": "notes"},
    ],
  },
  "notes": {
    "conversation_id": "notes",
    "scene": {"mode": "NOTES", "owner": "nora"},
    "conversations": [
      {"type": "NOTE", "note": "n", "title": "Leads", "time": "Three weeks ago", "text": "14 stakes. No sign."},
      {"type": "NOTE", "note": "n", "text": "Who signed it?"},
      {"type": "NOTE", "note": "n", "text": "The permit came out in 2019. When was the survey? " * 30},
      {"type": "NARRATION", "text": "I kept reading."},
      {"type": "ENDING", "ending_id": "end", "category": "NORMAL", "title": "End"},
    ],
  },
};

void main() {
  setUp(mockAudioChannels);

  StorySetup setup() {
    final storage = InMemoryStoryStorage()..saveSettings(const PlayerSettings(textMsPerChar: 0, chatPacing: 0));
    return StorySetup(
      config: const LoaderConfig(),
      loader: FakeEngineLoader(_story, profiles: _profiles),
      storage: storage,
      audio: SilentAudio.new,
    );
  }

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
  }

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _PixelBundle(),
        child: MaterialApp(home: StoryScreen(setup: setup())),
      ),
    );
    await pumpUntil(tester, find.text("I read it twice."));
  }

  testWidgets('the inbox opens the mail the story opens, and a line waits for a tap over it', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    expect(find.byType(PhoneAppView), findsOneWidget);
    expect(find.text("Fwd: the file"), findsOneWidget);
    expect(find.text("to me · cc Miki"), findsOneWidget);
    expect(find.text("Read this before Monday."), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    // The line waits, so nothing moves on by itself.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text("Reply"), findsNothing);
    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("On it"));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    // Back to the list: the other mail is still unread.
    await tester.tap(find.byTooltip("Back"));
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp("Unread")), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the reply, the feed, a profile and someone else\'s notes', (tester) async {
    await start(tester);
    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("On it"));
    await tester.tap(find.text("On it"));
    await pumpUntil(tester, find.text("Can't wait"));
    expect(find.text("1,284 likes"), findsOneWidget);
    expect(find.text("96 comments"), findsOneWidget);
    expect(find.text("Can't wait"), findsOneWidget);

    await tester.tap(find.text("Nora").first);
    await tester.pump();
    expect(find.text("Writes things down"), findsOneWidget);

    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("Who signed it?"));
    expect(find.text("Nora's phone"), findsOneWidget);
    expect(find.text("Leads"), findsOneWidget);
    expect(find.text("Three weeks ago"), findsOneWidget);
  });

  testWidgets('the Phone menu reopens every app read-only, with the reply', (tester) async {
    await start(tester);
    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("On it"));
    await tester.tap(find.text("On it"));
    await pumpUntil(tester, find.text("Can't wait"));

    await tester.tap(find.byTooltip("Menu"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Phone"));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneScreen), findsOneWidget);
    expect(find.text("Mail"), findsOneWidget);
    expect(find.text("Feed"), findsOneWidget);

    await tester.tap(find.text("Mail"));
    await tester.pumpAndSettle();
    // The list first, then the mail with the player's reply.
    expect(find.text("Lunch"), findsOneWidget);
    await tester.tap(find.text("Fwd: the file"));
    await tester.pumpAndSettle();
    expect(find.text("Re: Fwd: the file"), findsOneWidget);
    expect(find.text("On it"), findsOneWidget);
    expect(find.text("Tap to continue"), findsNothing);
  });

  testWidgets('a note opened from the list starts at its title', (tester) async {
    await start(tester);
    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("On it"));
    await tester.tap(find.text("On it"));
    await pumpUntil(tester, find.text("Can't wait"));
    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("I kept reading."));
    await tester.pump(const Duration(seconds: 1));

    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.ancestor(of: find.textContaining("The permit came out"), matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(position().maxScrollExtent, greaterThan(0));
    await tester.tap(find.byTooltip("Back"));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text("Leads"));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(position().pixels, 0);
  });

  testWidgets('large text: every app on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip("Back"));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("On it"));
    await tester.tap(find.text("On it"));
    await pumpUntil(tester, find.text("Can't wait"));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text("Tap to continue"));
    await pumpUntil(tester, find.text("Who signed it?"));
    expect(tester.takeException(), isNull);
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
