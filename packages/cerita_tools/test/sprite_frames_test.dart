import 'dart:convert';

import 'package:cerita_core/cerita_core.dart' as core;
import 'package:cerita_tools/cerita_tools.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Blink and talk frames on an expression (CE-13).
void main() {
  motionTests();
  const script = {"a.cerita": "@conversation index\n@scene VN\nnora\n  en: Hi\nnora:smile\n  en: Ha\n"};
  const cast =
      "nora:\n"
      "  name: Nora\n"
      "  expressions:\n"
      "    open:\n"
      "      sprite: nora_open.png\n"
      "      blink: [nora_open_blink1.png, nora_open_blink2.png]\n"
      "      talk: nora_open_talk.png\n"
      "    smile: nora_smile.png\n";

  test('an expression map compiles to the sprite and its frames', () {
    final result = compileStory(story(script, profiles: cast));
    expect(result.diagnostics.items, isEmpty);
    final json = jsonDecode(result.files["profiles.json"]!) as Map<String, dynamic>;
    final nora = (json["profiles"] as List).single as Map<String, dynamic>;
    expect(nora["sprites"], ["nora_open.png", "nora_smile.png"]);
    expect(nora["frames"], {
      "nora_open.png": {
        "blink": ["nora_open_blink1.png", "nora_open_blink2.png"],
        "talk": ["nora_open_talk.png"],
      },
    });
    final profile = core.ProfileData.fromJson(json).byId("nora")!;
    expect(profile.framesOf("nora_open.png")?.blink, ["nora_open_blink1.png", "nora_open_blink2.png"]);
    expect(profile.framesOf("nora_smile.png"), isNull);
  });

  test('a story without frames compiles without a frames field', () {
    final result = compileStory(story(script));
    final json = jsonDecode(result.files["profiles.json"]!) as Map<String, dynamic>;
    expect(((json["profiles"] as List).single as Map<String, dynamic>).containsKey("frames"), isFalse);
  });

  test('bad expression maps are errors', () {
    const bad =
        "nora:\n"
        "  name: Nora\n"
        "  expressions:\n"
        "    open:\n"
        "      blink: nora_open_blink.png\n"
        "    smile:\n"
        "      sprite: nora_smile.png\n"
        "      mouth: nora_smile_talk.png\n"
        "      talk: []\n";
    final result = compileStory(story(script, profiles: bad));
    expect(result.diagnostics.sorted().map((d) => d.format()), [
      "profiles.yaml:5: error: Expression 'open' has no sprite",
      "profiles.yaml:8: error: Unknown expression field 'mouth': an expression takes 'sprite', 'blink', 'talk' and 'motion'",
      "profiles.yaml:9: error: 'talk' must name a frame file, or list frame files",
    ]);
  });

  test('frames are sprites in the asset list, and a missing one is reported at its expression', () async {
    final project = story(
      script,
      profiles: cast,
      assets: {"sprites/nora_open.png", "sprites/nora_smile.png", "sprites/nora_open_blink1.png"},
    );
    final frames = collectAssetRefs(project).where((ref) => ref.path.contains("_blink") || ref.path.contains("_talk"));
    expect(
      [for (final ref in frames) "${ref.kind} ${ref.path} ${ref.span.line}"],
      [
        "sprite sprites/nora_open_blink1.png 4",
        "sprite sprites/nora_open_blink2.png 4",
        "sprite sprites/nora_open_talk.png 4",
      ],
    );

    final issues = (await lintStory(project)).sorted().map((d) => d.format()).where((d) => d.contains("frame"));
    expect(issues, [
      "profiles.yaml:4: error: Missing sprite frame file 'sprites/nora_open_blink2.png'",
      "profiles.yaml:4: error: Missing sprite frame file 'sprites/nora_open_talk.png'",
    ]);
  });
}

void motionTests() {
  const script = {"a.cerita": "@conversation index\n@scene VN\nnora\n  en: Hi\nbob\n  en: Yo\n"};
  const bob = "bob:\n  name: Bob\n  expressions:\n    open: bob_open.png\n";

  test('a motion map reaches profiles.json and the asset list', () {
    final project = story(
      script,
      profiles: "nora:\n  name: Nora\n  motion: nora_motion.png\n  expressions:\n    open: nora_open.png\n$bob",
    );
    final result = compileStory(project);
    expect(result.diagnostics.items, isEmpty);
    final json = jsonDecode(result.files["profiles.json"]!) as Map<String, dynamic>;
    final profiles = core.ProfileData.fromJson(json);
    expect(profiles.byId("nora")?.motion, "nora_motion.png");
    expect(profiles.byId("bob")?.motion, isNull);
    expect(((json["profiles"] as List)[1] as Map).containsKey("motion"), isFalse);
    expect(
      [
        for (final ref in collectAssetRefs(project))
          if (ref.path.contains("motion")) "${ref.kind} ${ref.path} ${ref.span.line}",
      ],
      ["sprite sprites/nora_motion.png 3"],
    );
  });

  test('a missing motion map is reported at its line', () async {
    final project = story(
      script,
      profiles: "nora:\n  name: Nora\n  motion: nora_motion.png\n  expressions:\n    open: nora_open.png\n$bob",
      assets: {"sprites/nora_open.png", "sprites/bob_open.png"},
    );
    final issues = (await lintStory(project)).sorted().map((d) => d.format()).where((d) => d.contains("motion"));
    expect(issues, ["profiles.yaml:3: error: Missing motion map file 'sprites/nora_motion.png'"]);
  });

  test('motion must name a file', () {
    final result = compileStory(
      story(script, profiles: "nora:\n  name: Nora\n  motion: true\n  expressions:\n    open: nora_open.png\n$bob"),
    );
    expect(result.diagnostics.sorted().map((d) => d.format()), [
      "profiles.yaml:3: error: 'motion' must name a motion map file",
    ]);
  });

  /// Nora's smile is a pose of its own, with its own map. Her other expressions take the profile's.
  const posed =
      "nora:\n"
      "  name: Nora\n"
      "  motion: nora_motion.png\n"
      "  expressions:\n"
      "    open: nora_open.png\n"
      "    smile:\n"
      "      sprite: nora_smile.png\n"
      "      motion: nora_smile_motion.png\n"
      "$bob";

  test('an expression can have its own motion map', () {
    final project = story(script, profiles: posed);
    final result = compileStory(project);
    expect(result.diagnostics.items, isEmpty);
    final json = jsonDecode(result.files["profiles.json"]!) as Map<String, dynamic>;
    expect((json["profiles"] as List).first["frames"], {
      "nora_smile.png": {"motion": "nora_smile_motion.png"},
    });
    final nora = core.ProfileData.fromJson(json).byId("nora")!;
    expect(nora.motionOf("nora_open.png"), "nora_motion.png");
    expect(nora.motionOf("nora_smile.png"), "nora_smile_motion.png");
    expect(
      [
        for (final ref in collectAssetRefs(project))
          if (ref.path.contains("motion")) "${ref.kind} ${ref.path} ${ref.span.line}",
      ],
      ["sprite sprites/nora_smile_motion.png 6", "sprite sprites/nora_motion.png 3"],
    );
  });

  test("a missing expression's motion map is reported at the expression, and a bad one at its line", () async {
    final missing = story(
      script,
      profiles: posed,
      assets: {"sprites/nora_open.png", "sprites/nora_smile.png", "sprites/nora_motion.png", "sprites/bob_open.png"},
    );
    final issues = (await lintStory(missing)).sorted().map((d) => d.format()).where((d) => d.contains("motion"));
    expect(issues, ["profiles.yaml:6: error: Missing motion map file 'sprites/nora_smile_motion.png'"]);

    final bad = compileStory(story(script, profiles: posed.replaceFirst("nora_smile_motion.png", "[a, b]")));
    expect(bad.diagnostics.sorted().map((d) => d.format()), [
      "profiles.yaml:8: error: 'motion' must name a motion map file",
    ]);
  });
}
