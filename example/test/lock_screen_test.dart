import 'dart:convert';

import 'package:cerita_example/lock_screen.dart';
import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The demo's `lock_screen` custom step (CE-11), with the step Wrong Number's Day 2 declares.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<CustomItemType> dayTwoStep() async {
    final json = jsonDecode(await rootBundle.loadString("assets/story/cvn_day2.json")) as Map<String, dynamic>;
    final raw = (json["conversations"] as List).cast<Map<String, dynamic>>().firstWhere(
      (item) => item["type"] == "CUSTOM",
    );
    return ItemType.fromJson(raw) as CustomItemType;
  }

  Future<List<Object?>> pump(WidgetTester tester) async {
    final finished = <Object?>[];
    final item = await tester.runAsync(dayTwoStep);
    final step = CustomStep(
      item: item!,
      mode: SceneMode.vn,
      paused: false,
      setup: StorySetup.assets(storage: InMemoryStoryStorage()),
      finish: ([result]) => finished.add(result),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: LockScreen(step: step)),
        ),
      ),
    );
    return finished;
  }

  testWidgets('Day 2 uses it, and the right code is one of its declared results', (tester) async {
    final item = (await tester.runAsync(dayTwoStep))!;
    expect(item.name, "lock_screen");
    expect(item.declaredResults, ["2019", "0000"]);
    expect(item.defaultResult, "2019");
  });

  testWidgets('it finishes with the code once every digit is in, as a string', (tester) async {
    final finished = await pump(tester);
    expect(find.text("Luna's diary", findRichText: true), findsOneWidget);
    Future<void> press(Finder key) async {
      await tester.tap(key);
      await tester.pump();
    }

    for (final digit in ["0", "5", "9"]) {
      await press(find.text(digit));
    }
    await press(find.byTooltip("Delete"));
    await press(find.text("3"));
    expect(finished, isEmpty);
    await tester.tap(find.text("0"));
    await tester.pump();
    expect(finished, ["0530"]);
    // More keys don't finish it again.
    await tester.tap(find.text("1"));
    expect(finished, ["0530"]);
  });

  testWidgets('every key has a name for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    await tester.tap(find.text("1"));
    await tester.pump();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    expect(find.bySemanticsLabel("1 of 4 digits"), findsOneWidget);
    handle.dispose();
  });
}
