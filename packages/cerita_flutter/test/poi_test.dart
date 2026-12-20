import 'dart:math';
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:cerita_flutter/src/vn/sprite_warp.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

PoiActor _actor(String id, SpritePosition position, [String sprite = "x.png"]) =>
    PoiActor(id: id, sprite: sprite, position: position);

StageItemType _direction(List<Map<String, dynamic>> actions) =>
    StageItemType.fromJson({"type": "STAGE", "actions": actions});

/// Where the sprite of [id] is drawn: its height, its bottom edge and its center x.
Rect _slot(WidgetTester tester, String id) =>
    tester.getRect(find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(OverflowBox)));

Alignment _alignmentOf(WidgetTester tester, String id) =>
    tester
            .widget<AnimatedAlign>(find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(AnimatedAlign)))
            .alignment
        as Alignment;

List<String> _paintOrder(WidgetTester tester) => [
  for (final slot in tester.widgetList<Positioned>(find.byType(Positioned)))
    if (slot.key case ValueKey<String>(:final value)) value,
];

Future<void> _portrait(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(400, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

void main() {
  frameTests();
  idleTests();
  testWidgets('a moved character keeps its widget and slides to the new slot', (tester) async {
    await tester.pumpWidget(_wrap(Poi(actors: [_actor("nora", SpritePosition.left)])));
    final element = tester.element(find.byKey(const ValueKey("nora")));
    final left = _slot(tester, "nora").center.dx;

    await tester.pumpWidget(
      _wrap(
        Poi(
          actors: [_actor("nora", SpritePosition.right)],
          direction: _direction([
            {"action": "move", "profile": "nora", "position": "right", "duration_ms": 600},
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.element(find.byKey(const ValueKey("nora"))), same(element));
    expect(_slot(tester, "nora").center.dx, closeTo(800 - left, 0.01), reason: "the mirrored slot");
    final align = find.descendant(of: find.byKey(const ValueKey("nora")), matching: find.byType(AnimatedAlign));
    expect(tester.widget<AnimatedAlign>(align).duration, const Duration(milliseconds: 600));
  });

  testWidgets('without heights every sprite stands on the bottom edge at one size', (tester) async {
    await _portrait(tester);
    await tester.pumpWidget(
      _wrap(Poi(actors: [_actor("nora", SpritePosition.left), _actor("miki", SpritePosition.right)])),
    );
    await tester.pumpAndSettle();
    for (final id in ["nora", "miki"]) {
      expect(_slot(tester, id).bottom, 800);
      expect(_slot(tester, id).height, closeTo(800 * Poi.heightShare(2, narrow: true), 0.01));
    }
  });

  testWidgets('heads come out in proportion to height, and every cut stays below the edge', (tester) async {
    await _portrait(tester);
    // Nora is 180: her head is 30, a quarter of her sprite, so the sprite is 120 long, from 180 down to 60. Miki is
    // 150: 25, also a quarter of hers with some space above the hair, so 100 long, from 160 down to 60.
    await tester.pumpWidget(
      _wrap(
        const Poi(
          actors: [
            PoiActor(
              id: "nora",
              sprite: "x.png",
              position: SpritePosition.left,
              height: 180,
              head: SpriteHead(top: 0, chin: 0.25),
            ),
            PoiActor(
              id: "miki",
              sprite: "x.png",
              position: SpritePosition.right,
              height: 150,
              head: SpriteHead(top: 0.1, chin: 0.35),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final nora = _slot(tester, "nora");
    final miki = _slot(tester, "miki");
    final scale = 800 * Poi.heightShare(2, narrow: true) / (180 - 60);
    expect(nora.height, closeTo(120 * scale, 0.01));
    expect(miki.height, closeTo(100 * scale, 0.01));
    expect(nora.bottom, closeTo(800, 0.01), reason: "the highest cut sits on the edge");
    expect(miki.bottom, closeTo(800, 0.01));
    expect(800 - nora.top, closeTo(800 * Poi.heightShare(2, narrow: true), 0.01), reason: "the highest head");
    // Heads on screen, 30 and 25: as tall as they are.
    expect(nora.height * 0.25 / (miki.height * 0.25), closeTo(180 / 150, 0.001));
    // The tops of their hair, at 180 and 150.
    expect(miki.top + miki.height * 0.1 - nora.top, closeTo(30 * scale, 0.01));
  });

  testWidgets('a head-to-toe sprite stands next to a cut one with its feet off the stage', (tester) async {
    await _portrait(tester);
    await tester.pumpWidget(
      _wrap(
        const Poi(
          actors: [
            PoiActor(id: "nora", sprite: "x.png", position: SpritePosition.left, height: 180),
            PoiActor(
              id: "miki",
              sprite: "x.png",
              position: SpritePosition.right,
              height: 150,
              head: SpriteHead(top: 0.1, chin: 0.35),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scale = 800 * Poi.heightShare(2, narrow: true) / (180 - 60);
    expect(_slot(tester, "nora").height, closeTo(180 * scale, 0.01));
    expect(_slot(tester, "nora").bottom, closeTo(800 + 60 * scale, 0.01));
  });

  testWidgets('the story stage gives each character its height and head', (tester) async {
    mockAudioChannels();
    final setup = StorySetup(
      config: const LoaderConfig(),
      loader: FakeEngineLoader(
        {
          "index": {
            "conversation_id": "cvn",
            "scene": {"mode": "VN"},
            "conversations": [
              {
                "type": "STAGE",
                "actions": [
                  {"action": "show", "profile": "nora:0", "position": "left"},
                ],
              },
              {"type": "TEXT", "text": "Hi", "profile": "nora:0"},
            ],
          },
        },
        profiles: [
          {
            "id": "nora",
            "name": "Nora",
            "sprites": ["nora.png"],
            "height": 170,
            "head": {"top": 0.1, "chin": 0.2},
          },
        ],
      ),
      storage: InMemoryStoryStorage(),
      audio: SilentAudio.new,
    );
    await tester.pumpWidget(MaterialApp(home: StoryScreen(setup: setup)));
    await tester.pumpAndSettle();
    final actor = tester.widget<Poi>(find.byType(Poi)).actors.single;
    expect(actor.height, 170);
    expect(actor.head?.top, 0.1);
    expect(actor.head?.chin, 0.2);
  });

  testWidgets('with the whole cast measured, a character keeps their size whoever is on stage', (tester) async {
    await _portrait(tester);
    const cast = PoiCast(tallest: 180);
    const miki = PoiActor(id: "miki", sprite: "x.png", position: SpritePosition.center, height: 150);
    await tester.pumpWidget(_wrap(const Poi(actors: [miki], cast: cast)));
    await tester.pumpAndSettle();
    expect(_slot(tester, "miki").height, closeTo(800 * Poi.heightShare(1, narrow: true) * 150 / 180, 0.01));
  });

  testWidgets('on a portrait stage a crowd barely shrinks, spreads evenly and keeps a fixed paint order', (
    tester,
  ) async {
    await _portrait(tester);
    await tester.pumpWidget(_wrap(Poi(actors: [_actor("nora", SpritePosition.center)])));
    await tester.pumpAndSettle();
    expect(_slot(tester, "nora").center.dx, 200, reason: "a lone character stands in the middle");
    final alone = _slot(tester, "nora").height;

    // The Last Seen scene: Raka left, Dinda far right, Yusuf center.
    final actors = [
      _actor("raka", SpritePosition.left),
      _actor("dinda", SpritePosition.farRight),
      _actor("yusuf", SpritePosition.center),
    ];
    await tester.pumpWidget(_wrap(Poi(actors: actors, speakerId: "raka")));
    await tester.pumpAndSettle();
    expect(_slot(tester, "raka").height, greaterThan(alone * 0.75), reason: "not shrunk into dolls");
    final gap = 400 * Poi.spacing(3);
    expect(_slot(tester, "raka").center.dx, closeTo(200 - gap, 0.01));
    expect(_slot(tester, "yusuf").center.dx, closeTo(200, 0.01));
    expect(_slot(tester, "dinda").center.dx, closeTo(200 + gap, 0.01));
    expect(_paintOrder(tester), ["raka", "dinda", "yusuf"]);

    await tester.pumpWidget(_wrap(Poi(actors: actors, speakerId: "yusuf")));
    expect(_paintOrder(tester), ["raka", "dinda", "yusuf"], reason: "the speaker doesn't jump to the front");
  });

  testWidgets('on a portrait stage the size eases when a character enters or leaves', (tester) async {
    await _portrait(tester);
    final one = 800 * Poi.heightShare(1, narrow: true);
    final three = 800 * Poi.heightShare(3, narrow: true);
    await tester.pumpWidget(_wrap(Poi(actors: [_actor("nora", SpritePosition.center)])));
    await tester.pumpAndSettle();
    expect(_slot(tester, "nora").height, closeTo(one, 0.01));

    final actors = [
      _actor("nora", SpritePosition.center),
      _actor("miki", SpritePosition.right),
      _actor("rin", SpritePosition.left),
    ];
    await tester.pumpWidget(_wrap(Poi(actors: actors)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_slot(tester, "nora").height, inExclusiveRange(three, one), reason: "shrinks over the sprite transition");
    await tester.pumpAndSettle();
    expect(_slot(tester, "nora").height, closeTo(three, 0.01));

    await tester.pumpWidget(_wrap(const Poi()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_slot(tester, "nora").height, closeTo(three, 0.01), reason: "the last ones leaving don't change size");
  });

  testWidgets('a landscape stage keeps the slots apart and every slot at least half on screen', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Poi(
          actors: [
            _actor("raka", SpritePosition.farLeft),
            _actor("bima", SpritePosition.left),
            _actor("yusuf", SpritePosition.center),
            _actor("hendra", SpritePosition.right),
            _actor("dinda", SpritePosition.farRight),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final xs = [
      for (final id in ["raka", "bima", "yusuf", "hendra", "dinda"]) _slot(tester, id).center.dx,
    ];
    expect(xs, orderedEquals([...xs]..sort()));
    expect(xs.first, greaterThan(0));
    expect(xs.last, lessThan(800));
    expect(xs[2], 400);
    expect(_alignmentOf(tester, "yusuf").x, 0);
  });

  testWidgets('a new expression waits for its image, so the old one never fades out over an empty slot', (
    tester,
  ) async {
    final bundle = _SlowBundle();
    Widget stage(String sprite) => DefaultAssetBundle(
      bundle: bundle,
      child: _wrap(Poi(actors: [_actor("nora", SpritePosition.center, sprite)], speakerId: "nora")),
    );
    List<String> shown() => [
      for (final image in tester.widgetList<Image>(find.byType(Image)))
        if (image.image case AssetImage(:final assetName)) assetName,
    ];

    await tester.pumpWidget(stage("a.png"));
    await tester.runAsync(() async => bundle.release("a.png"));
    await tester.pumpAndSettle();
    expect(shown(), ["a.png"]);

    await tester.pumpWidget(stage("b.png"));
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), ["a.png"], reason: "b.png isn't loaded yet");

    await tester.runAsync(() async {
      bundle.release("b.png");
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(shown(), ["b.png"]);
  });

  testWidgets('an expression change disposes what its cross-fade creates', (tester) async {
    var live = 0;
    void track(ObjectEvent event) {
      if (event.object is! CurvedAnimation) return;
      if (event is ObjectCreated) live++;
      if (event is ObjectDisposed) live--;
    }

    FlutterMemoryAllocations.instance.addListener(track);
    addTearDown(() => FlutterMemoryAllocations.instance.removeListener(track));

    await tester.pumpWidget(_wrap(Poi(actors: [_actor("nora", SpritePosition.center, "a.png")], speakerId: "nora")));
    await tester.pumpWidget(_wrap(Poi(actors: [_actor("nora", SpritePosition.center, "b.png")], speakerId: "nora")));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(_wrap(Poi(actors: [_actor("nora", SpritePosition.center, "b.png")], speakerId: "miki")));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    expect(live, 0);
  });

  testWidgets('a hidden character plays its exit transition, or leaves at once when instant', (tester) async {
    await tester.pumpWidget(_wrap(Poi(actors: [_actor("nora", SpritePosition.center)])));
    await tester.pumpWidget(
      _wrap(
        Poi(
          direction: _direction([
            {"action": "hide", "profile": "nora", "transition": "slide_left", "duration_ms": 800},
          ]),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey("nora")), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey("nora")), findsNothing);

    await tester.pumpWidget(_wrap(Poi(actors: [_actor("miki", SpritePosition.center)])));
    await tester.pumpWidget(_wrap(const Poi(instant: true)));
    expect(find.byKey(const ValueKey("miki")), findsNothing);
  });

  testWidgets('weather, shake, flash and zoom render', (tester) async {
    await tester.pumpWidget(_wrap(const Poi()));
    await tester.pumpWidget(
      _wrap(
        Poi(
          weather: "rain",
          zoom: 1.3,
          zoomFocus: SpritePosition.left,
          direction: _direction([
            {"action": "shake", "intensity": 8},
            {"action": "flash", "color": "#FF0000"},
            {"action": "weather", "name": "rain"},
            {"action": "zoom", "scale": 1.3, "focus": "left"},
          ]),
        ),
      ),
    );
    expect(find.byType(WeatherLayer), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color.r == 1 && w.color.a > 0), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion the stage holds still: no shake, a soft flash, still weather, a cut camera', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final bundle = _SlowBundle();
    Widget wrap(Poi poi) => DefaultAssetBundle(bundle: bundle, child: _wrap(poi));

    await tester.pumpWidget(wrap(const Poi()));
    await tester.pumpWidget(
      wrap(
        Poi(
          weather: "snow",
          cg: "cg.png",
          cgZoom: 1.5,
          cgFocus: CgFocus.right,
          direction: _direction([
            {"action": "shake", "intensity": 8},
            {"action": "flash", "color": "#FF0000"},
            {"action": "cg", "image": "cg.png", "focus": "left"},
            {"action": "cg_move", "zoom": 1.5, "focus": "right", "duration_ms": 4000},
          ]),
        ),
      ),
    );
    // Flutter already cuts animation times to a twentieth with reduced motion, so the flash is over in 20 ms.
    await tester.pump(const Duration(milliseconds: 5));
    final shake = find.descendant(of: find.byType(Poi), matching: find.byType(Transform)).first;
    expect(tester.widget<Transform>(shake).transform.getTranslation().x, 0);
    final flash = tester.widget<ColoredBox>(
      find.byWidgetPredicate((w) => w is ColoredBox && w.color.r == 1 && w.color.a > 0),
    );
    expect(flash.color.a, lessThanOrEqualTo(0.3));
    final camera = tester.widget<Transform>(
      find.descendant(of: find.byType(CgLayer), matching: find.byType(Transform)).first,
    );
    expect((camera.transform.getMaxScaleOnAxis(), camera.alignment), (1.5, Alignment.centerRight));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: "the weather doesn't fall");
  });

  testWidgets('a CG covers the stage and its camera pans on under the lines that follow', (tester) async {
    Transform camera() =>
        tester.widget<Transform>(find.descendant(of: find.byType(CgLayer), matching: find.byType(Transform)).first);
    double zoom() => camera().transform.getMaxScaleOnAxis();
    // The image never loads: only the camera is under test.
    final bundle = _SlowBundle();
    Widget wrap(Poi poi) => DefaultAssetBundle(bundle: bundle, child: _wrap(poi));

    await tester.pumpWidget(wrap(const Poi()));
    await tester.pumpWidget(
      wrap(
        Poi(
          cg: "cg.png",
          cgZoom: 1.5,
          cgFocus: CgFocus.right,
          direction: _direction([
            {"action": "cg", "image": "cg.png", "focus": "left", "duration_ms": 500},
            {"action": "cg_move", "zoom": 1.5, "focus": "right", "duration_ms": 4000},
          ]),
        ),
      ),
    );
    expect(find.descendant(of: find.byType(CgLayer), matching: find.byType(Image)), findsOneWidget);
    expect(zoom(), 1, reason: "the move starts from the framing the cg action gave");
    expect(camera().alignment, Alignment.centerLeft);

    await tester.pump(const Duration(seconds: 2));
    // The next line: the direction is gone, the move carries on.
    await tester.pumpWidget(wrap(const Poi(cg: "cg.png", cgZoom: 1.5, cgFocus: CgFocus.right)));
    expect(zoom(), allOf(greaterThan(1), lessThan(1.5)));

    await tester.pump(const Duration(seconds: 3));
    expect(zoom(), 1.5);
    expect(camera().alignment, Alignment.centerRight);

    await tester.pumpWidget(
      wrap(
        Poi(
          direction: _direction([
            {"action": "cg", "image": null, "transition": "fade_black", "duration_ms": 400},
          ]),
        ),
      ),
    );
    expect(zoom(), 1.5, reason: "a leaving CG keeps its camera");
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(CgLayer), matching: find.byType(Image)), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

/// Serves a 1×1 PNG for any asset, each only once [release] lets it through.
class _SlowBundle extends CachingAssetBundle {
  static final _pixel = base64Decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==",
  );
  final _waiting = <String, Completer<void>>{};

  void release(String key) => (_waiting[key] ??= Completer()).complete();

  @override
  Future<ByteData> load(String key) async {
    if (key == "AssetManifest.bin") return const StandardMessageCodec().encodeMessage(<String, Object?>{})!;
    await (_waiting[key] ??= Completer()).future;
    return ByteData.sublistView(_pixel);
  }
}

/// Blink and talk frames (CE-13).
void frameTests() {
  const frames = SpriteFrames(blink: ["nora_b1.png", "nora_b2.png"], talk: ["nora_t1.png", "nora_t2.png"]);
  PoiActor nora({SpriteFrames? with_ = frames}) =>
      PoiActor(id: "nora", sprite: "nora.png", position: SpritePosition.center, frames: with_);
  List<String> shown(WidgetTester tester) => [
    for (final layer in tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)))
      if (layer.opacity == 1 && layer.child is Image) ((layer.child as Image).image as AssetImage).assetName,
  ];

  testWidgets('a character with blink frames blinks now and then, frames forward and back', (tester) async {
    await tester.pumpWidget(_wrap(Poi(actors: [nora()])));
    final seen = <String>[];
    final changes = <int>[];
    // Two to six seconds between blinks: 13 seconds holds at least two.
    for (var i = 0; i < 13000 ~/ 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      final eyes = shown(tester).where((asset) => asset.contains("_b")).join(",");
      if (seen.isEmpty || seen.last != eyes) {
        seen.add(eyes);
        changes.add(i * 10);
      }
    }
    expect(seen.first, "", reason: "the eyes start open");
    expect(changes[2] - changes[1], 50);
    expect(changes[4] - changes[2], 150);
    expect(seen.join(" "), contains("nora_b1.png nora_b2.png nora_b1.png "));
    final blinks = [
      for (var i = 1; i < seen.length; i++)
        if (seen[i - 1].isEmpty && seen[i] == "nora_b1.png") i,
    ];
    expect(blinks.length, greaterThanOrEqualTo(2));
    expect(shown(tester).where((asset) => asset.contains("_t")), isEmpty, reason: "nobody talks");
  });

  testWidgets('the talking character flaps through the talk frames in order and back, then closes', (tester) async {
    String mouth() => shown(tester).where((asset) => asset.contains("_t")).join();
    await tester.pumpWidget(_wrap(Poi(actors: [nora()], talkingId: "nora")));
    await tester.pump();
    final first = find.image(const AssetImage("nora_t1.png"));
    final image = tester.widget<Image>(first);
    await tester.pump(const Duration(milliseconds: 35));
    expect(
      tester
          .widget<FadeTransition>(find.ancestor(of: first, matching: find.byType(FadeTransition)).first)
          .opacity
          .value,
      closeTo(0.5, 0.01),
    );
    final mouths = [mouth()];
    for (var i = 0; i < 90 && mouths.length < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (mouths.last != mouth()) mouths.add(mouth());
      expect(tester.widget<Image>(first), same(image));
    }
    expect(mouths, ["nora_t1.png", "nora_t2.png", "nora_t1.png", "", "nora_t1.png", "nora_t2.png"]);

    await tester.pumpWidget(_wrap(Poi(actors: [nora()], talkingId: "miki")));
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown(tester).where((asset) => asset.contains("_t")), isEmpty);
  });

  testWidgets('skipped lines and characters without frames stay still', (tester) async {
    await tester.pumpWidget(_wrap(Poi(actors: [nora()], talkingId: "nora", instant: true)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown(tester), isEmpty);
    expect(find.byType(Image), findsNWidgets(5));

    await tester.pumpWidget(_wrap(Poi(actors: [nora(with_: null)], talkingId: "nora")));
    await tester.pump(const Duration(seconds: 10));
    expect(find.byType(Image), findsOneWidget);
    expect(find.image(const AssetImage("nora.png")), findsOneWidget);
  });

  testWidgets('an expression change takes its own frames', (tester) async {
    const smile = SpriteFrames(talk: ["smile_t.png"]);
    await tester.pumpWidget(_wrap(Poi(actors: [nora()], talkingId: "nora")));
    await tester.pumpWidget(
      _wrap(
        Poi(
          actors: [PoiActor(id: "nora", sprite: "smile.png", position: SpritePosition.center, frames: smile)],
          talkingId: "nora",
        ),
      ),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    final mouths = <String>{};
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      mouths.addAll(shown(tester).where((asset) => asset.contains("_t")));
    }
    expect(mouths, {"smile_t.png"});
  });
}

/// Breathing and swaying while standing (CE-13).
/// Serves the motion map made in [idleTests] for every `_motion.png`, and no other asset.
class _MapBundle extends CachingAssetBundle {
  final ByteData png;
  _MapBundle(this.png);

  @override
  Future<ByteData> load(String key) async => key.endsWith("_motion.png") ? png : throw FlutterError("No asset $key");
}

void idleTests() {
  /// A motion map on the mesh's grid: a still head, then hair over the shoulders, then cloth to the bottom.
  Future<AssetBundle> bundle(WidgetTester tester) async => (await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(const Rect.fromLTWH(0, 0, 25, 12), Paint()..color = const Color(0xFF000000))
      ..drawRect(const Rect.fromLTWH(0, 12, 25, 13), Paint()..color = const Color(0xFFFF00FF))
      ..drawRect(const Rect.fromLTWH(0, 25, 25, 24), Paint()..color = const Color(0xFF00FF00));
    final image = await recorder.endRecording().toImage(MotionMap.columns, MotionMap.rows);
    final bundle = _MapBundle((await image.toByteData(format: ui.ImageByteFormat.png))!);
    // Read outside the test's fake clock, where the stage can't read it.
    await MotionMap.load(bundle, "miki_motion.png");
    await MotionMap.load(bundle, "smile_motion.png");
    return bundle;
  }))!;

  PoiActor miki({bool motion = true, SpriteFrames? frames}) => PoiActor(
    id: "miki",
    sprite: "miki.png",
    position: SpritePosition.center,
    frames: frames,
    motion: motion ? "miki_motion.png" : null,
  );

  /// How far the head, the hair and the cloth in the middle of the sprite have moved, every 250 ms for 8 seconds.
  Future<List<({Offset head, Offset hair, Offset cloth})>> watch(WidgetTester tester) async => [
    for (var i = 0; i < 32; i++)
      await tester.pump(const Duration(milliseconds: 250)).then((_) {
        final warped = tester.widgetList<WarpedImage>(find.byType(WarpedImage)).firstOrNull;
        Offset at(int row) => warped?.map.shift(warped.pose.value, MotionMap.columns ~/ 2, row) ?? Offset.zero;
        return (head: at(5), hair: at(18), cloth: at(40));
      }),
  ];

  double spread(Iterable<double> values) => values.reduce(max) - values.reduce(min);

  /// Shows [actors] on a stage that reads its motion maps from [assets]. A map read outside the fake clock tells
  /// the stage on the real one, so this lets the real one turn. Twice, since a new pose is only shown, and asks for
  /// its map, once its sprite has loaded.
  Future<void> show(WidgetTester tester, AssetBundle assets, List<PoiActor> actors) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: assets,
        child: _wrap(Poi(actors: actors)),
      ),
    );
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
  }

  testWidgets('hair and cloth drift and the shoulders rise where the map says, and the head stays still', (
    tester,
  ) async {
    await _portrait(tester);
    final assets = await bundle(tester);
    await show(tester, assets, [miki()]);
    final seen = await watch(tester);
    expect(find.byType(WarpedImage), findsOneWidget);
    expect(
      spread([
        for (final s in seen) ...[s.head.dx, s.head.dy],
      ]),
      0,
    );
    expect(spread([for (final s in seen) s.hair.dx]), greaterThan(0.01), reason: "hair drifts about 2% of the height");
    expect(spread([for (final s in seen) s.hair.dy]), greaterThan(0.004), reason: "a breath is about 0.8%");
    expect([for (final s in seen) s.hair.dy], everyElement(lessThanOrEqualTo(0)), reason: "the shoulders rise");
    expect(spread([for (final s in seen) s.cloth.dx]), greaterThan(0.005));
    expect(spread([for (final s in seen) s.cloth.dy]), 0);
  });

  testWidgets('the sprite and its frames bend alike', (tester) async {
    await _portrait(tester);
    final assets = await bundle(tester);
    final frames = const SpriteFrames(blink: ["blink.png"], talk: ["talk.png"]);
    await show(tester, assets, [miki(frames: frames)]);
    final warped = tester.widgetList<WarpedImage>(find.byType(WarpedImage)).toList();
    expect(warped, hasLength(3));
    expect(warped.map((w) => w.pose).toSet(), hasLength(1));
  });

  testWidgets('characters stand still without a map, with an unreadable one, and with reduced motion', (tester) async {
    await _portrait(tester);
    final assets = await bundle(tester);
    await show(tester, assets, [miki(motion: false)]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(WarpedImage), findsNothing);

    expect(await tester.runAsync(() => MotionMap.load(assets, "broken.png")), isNull);
    await show(tester, assets, [
      PoiActor(id: "miki", sprite: "miki.png", position: SpritePosition.center, motion: "broken.png"),
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(WarpedImage), findsNothing);

    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await show(tester, assets, [miki()]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(WarpedImage), findsNothing);
  });

  /// The sprite and the map of each bent image on stage.
  Map<String, MotionMap> bent(WidgetTester tester) => {
    for (final warped in tester.widgetList<WarpedImage>(find.byType(WarpedImage)))
      switch (warped.image) {
        AssetImage(:final assetName) || ResizeImage(imageProvider: AssetImage(:final assetName)) => assetName,
        _ => "?",
      }: warped.map,
  };

  testWidgets('each pose bends by its own map, and an outgoing one keeps its map while it fades', (tester) async {
    await _portrait(tester);
    final assets = await bundle(tester);
    await show(tester, assets, [miki()]);
    final open = bent(tester)["miki.png"];
    expect(open, isNotNull);

    final smile = PoiActor(
      id: "miki",
      sprite: "smile.png",
      position: SpritePosition.center,
      motion: "smile_motion.png",
    );
    await show(tester, assets, [smile]);
    final fading = bent(tester);
    expect(fading.keys, unorderedEquals(["miki.png", "smile.png"]), reason: "mid cross-fade");
    expect(fading["miki.png"], same(open));
    expect(fading["smile.png"], isNot(same(open)));

    await tester.pump(const Duration(seconds: 2));
    expect(bent(tester).keys, ["smile.png"]);
  });

  testWidgets('the clock stops while the pose on stage has no map, so the stage settles', (tester) async {
    await _portrait(tester);
    final assets = await bundle(tester);
    await show(tester, assets, [miki()]);
    await show(tester, assets, [PoiActor(id: "miki", sprite: "frown.png", position: SpritePosition.center)]);
    await tester.pumpAndSettle();
    expect(bent(tester), isEmpty);

    await show(tester, assets, [miki()]);
    await tester.pump(const Duration(seconds: 1));
    expect(bent(tester).keys, ["miki.png"], reason: "and starts again with a pose that has one");
  });
}
