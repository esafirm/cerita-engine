import 'dart:convert';

import 'package:cerita_tools/cerita_tools.dart';

/// The outcome of one benchmark run: lint problems plus the task's own checks.
class BenchResult {
  final String task;

  /// Lint errors and warnings, formatted. Notes do not count.
  final List<String> problems;

  /// Check name to whether it held. Empty when the story did not compile.
  final Map<String, bool> checks;

  const BenchResult(this.task, this.problems, this.checks);

  bool get lintClean => problems.isEmpty;
  bool get done => checks.isNotEmpty && checks.values.every((ok) => ok);
  bool get passed => lintClean && done;

  Map<String, Object?> toJson() => {
    "task": task,
    "passed": passed,
    "lint_clean": lintClean,
    "done": done,
    "problems": problems,
    "checks": checks,
  };
}

/// Lints the story in [dir] and checks that [task] (`01_choice`, ...) was done.
Future<BenchResult> score(String task, String dir) async {
  final project = StoryProject.load(dir, loadAssets: false);
  final lint = await lintStory(project);
  final problems = [
    for (final d in lint.sorted())
      if (d.severity != Severity.note) d.format(),
  ];
  final compiled = compileStory(project);
  if (!compiled.ok) return BenchResult(task, problems, const {});
  final story = _Story(compiled.files);
  final check = _checks[task.substring(0, 2)];
  if (check == null) throw ArgumentError("No checks for task '$task'");
  return BenchResult(task, problems, check(story));
}

typedef _Json = Map<String, dynamic>;

/// The compiled story, read back for the checks.
class _Story {
  final Map<String, _Json> files;

  _Story(Map<String, String> raw) : files = {for (final e in raw.entries) e.key: jsonDecode(e.value) as _Json};

  /// The scene with conversation key [key], `index` for the first one.
  _Json? scene(String key) => files[key == "index" ? "index.json" : "cvn_$key.json"];

  List<_Json> items(String key) => [...?(scene(key)?["conversations"] as List?)?.cast<_Json>()];

  /// Every item of every scene.
  Iterable<_Json> get all => files.keys
      .where((f) => f == "index.json" || f.startsWith("cvn_"))
      .expand((f) => (files[f]!["conversations"] as List).cast<_Json>());

  Iterable<_Json> ofType(String type) => all.where((item) => item["type"] == type);

  /// Every choice option in the story.
  Iterable<_Json> get options => ofType("CHOICE").expand((c) => (c["choices"] as List? ?? const []).cast<_Json>());

  /// Every jump target in [key]: options, jumps, branches and responses.
  Set<String> targets(String key) => {for (final item in items(key)) ..._targetsOf(item)};

  List<_Json> channels() => [...?(files["channels.json"]?["channels"] as List?)?.cast<_Json>()];
}

Iterable<String> _targetsOf(Object? node) sync* {
  if (node is Map) {
    for (final MapEntry(:key, :value) in node.entries) {
      if ((key == "target" || key == "fallback_target") && value is String) yield value;
      yield* _targetsOf(value);
    }
  } else if (node is List) {
    for (final value in node) {
      yield* _targetsOf(value);
    }
  }
}

List<_Json> _list(Object? value) => [...?(value as List?)?.cast<_Json>()];

/// Whether [text], spaces dropped and double quotes made single, matches [pattern].
bool _has(Object? text, String pattern) =>
    text is String && RegExp(pattern).hasMatch(text.replaceAll(" ", "").replaceAll('"', "'"));

/// Sari is profile 5a1001, Bayu 5a1002. "5a1001:1" is Sari worried.
final Map<String, Map<String, bool> Function(_Story)> _checks = {
  "01": (s) {
    final where = s.ofType("CHOICE").where((c) => c["variable"] == "WHERE").firstOrNull;
    final choices = _list(where?["choices"]);
    return {
      "choice WHERE exists": where != null,
      "WHERE has three options": choices.length >= 3,
      "an option needs trust_sari >= 3": choices.any((o) => _has(o["condition"], r"trust_sari(>=3|>2)\b")),
    };
  },
  "02": (s) {
    final proof = s.ofType("CHOICE").where((c) => c["source"] == "clues").firstOrNull;
    final ticket = _list(proof?["responses"]).where((r) => r["clue"] == "ferry_ticket").firstOrNull;
    return {
      "evidence PROOF exists": proof?["variable"] == "PROOF",
      "one retry": proof?["retries"] == 1,
      "ferry_ticket goes to #caught": _has(ticket?["target"], r"#caught$"),
      "an item is labelled caught": s.all.any((item) => item["id"] == "caught"),
    };
  },
  "03": (s) {
    final call = s.scene("d1_call")?["scene"] as _Json?;
    return {
      "scene d1_call is a call": call?["mode"] == "CALL",
      "it rings with sfx_ring.mp3": call?["ring"] == "sfx_ring.mp3",
      "hanging up goes to the Alone ending": _has(call?["hangup"], r"^endings#alone$"),
      "Bayu's chat leads to the call": s.targets("d1_chat").contains("d1_call"),
    };
  },
  "04": (s) {
    final lock = s.ofType("CUSTOM").where((c) => c["custom"] == "lock_screen").firstOrNull;
    final open = _list(lock?["outcomes"]).where((o) => o["value"] == "1708").firstOrNull;
    final hint = (lock?["labels"] as _Json?)?["hint"] as _Json?;
    return {
      "lock_screen PHONE_CODE exists": lock?["variable"] == "PHONE_CODE",
      "four digits": (lock?["params"] as _Json?)?["digits"] == 4,
      "1708 sets phone_open": _list(open?["effects"]).any((e) => e["variable"] == "phone_open" && e["op"] == "set"),
      "0000 is a sample": (lock?["samples"] as List?)?.contains("0000") ?? false,
      "1708 is the default": lock?["default_result"] == "1708",
      "hint label in both locales": hint?["id"] != null && hint?["en"] != null,
      "a line depends on phone_open": s.all.any((item) => _has(item["condition"], "phone_open")),
    };
  },
  "05": (s) {
    final group = s.channels().where((c) => c["id"] == "thread_group").firstOrNull;
    final scene = s.scene("d2_group")?["scene"] as _Json?;
    return {
      "channel thread_group exists": group != null,
      "it has Sari and Bayu": {...?(group?["members"] as List?)}.containsAll(["5a1001", "5a1002"]),
      "d2_group is a chat in it": scene?["mode"] == "CHAT" && scene?["channel_id"] == "thread_group",
      "it unlocks photo_pier": s.items("d2_group").any((i) => i["type"] == "MEDIA" && i["unlock_id"] == "photo_pier"),
      "it ends at the Home ending": s.targets("d2_group").contains("endings#home"),
      "Bayu's chat leads to it": s.targets("d1_chat").contains("d2_group"),
    };
  },
  "06": (s) {
    final input = s.ofType("INPUT").where((i) => i["variable"] == "NAME").firstOrNull;
    return {
      "input NAME exists": input != null,
      "defaults to Raka": (input?["default_value"] as _Json?)?["id"] == "Raka",
      "at most 12 characters": input?["max_length"] == 12,
      "a line checks for Bayu": s.all.any((i) => _has(i["condition"], "NAME") && _has(i["condition"], "'Bayu'")),
    };
  },
  "07": (s) {
    final reply = s.ofType("CHOICE").where((c) => c["variable"] == "REPLY").firstOrNull;
    final choices = _list(reply?["choices"]);
    final fallback = reply?["default_choice"];
    return {
      "choice REPLY exists": reply != null,
      "8 seconds to answer": reply?["timeout_ms"] == 8000,
      "the default is a silent option":
          fallback is int && fallback < choices.length && choices[fallback]["silent"] == true,
    };
  },
  "08": (s) {
    final remembers = s.all.any(
      (i) => _list(i["effects"]).any((e) => e["variable"] == "saw_home" && e["op"] == "meta_set"),
    );
    final option = s.options.where((o) => o["memory_marker"] == true).firstOrNull;
    return {
      "the Home ending remembers saw_home": remembers,
      "a memory marked option exists": option != null,
      "it needs saw_home": _has(option?["condition"], "saw_home"),
      "it goes to Bayu's chat": option?["target"] == "d1_chat",
    };
  },
  "09": (s) {
    final items = s.items("index");
    final actions = [
      for (final (i, item) in items.indexed)
        if (item["type"] == "STAGE")
          for (final action in _list(item["actions"])) (i, action),
    ];
    _Json? find(bool Function(_Json a) test) => actions.where((e) => test(e.$2)).firstOrNull?.$2;
    int at(bool Function(_Json a) test) => actions.where((e) => test(e.$2)).firstOrNull?.$1 ?? -1;
    final background = find((a) => a["action"] == "background" && a["image"] == "bg_pier_night.webp");
    final music = find((a) => a["action"] == "music" && a["file"] == "bgm_tide.mp3");
    final rain = at((a) => a["action"] == "weather" && a["name"] == "rain");
    final clear = actions.where((e) => e.$1 > rain && e.$2["action"] == "weather" && e.$2["name"] == null);
    final question = items.indexWhere((i) => i["type"] == "CHOICE" && i["variable"] == "HELP");
    return {
      "night pier background fades in 1.5s": background?["transition"] == "fade" && background?["duration_ms"] == 1500,
      "Sari shows worried on the left":
          find((a) => a["action"] == "show" && a["profile"] == "5a1001:1" && a["position"] == "left") != null,
      "bgm_tide.mp3 fades in 2s": music?["fade_ms"] == 2000,
      "rain starts": rain >= 0,
      "rain stops before the question": clear.any((e) => e.$1 < question),
    };
  },
  "10": (s) {
    final lost = s.ofType("ENDING").where((e) => e["ending_id"] == "end_03_lost").firstOrNull;
    final branch = s.items("d1_chat").where((i) => i["type"] == "BRANCH").lastOrNull;
    final first = _list(branch?["branches"]).firstOrNull;
    return {
      "ending end_03_lost exists": lost != null,
      "it is a bad ending": lost?["category"] == "BAD",
      "it has a summary": lost?["summary"] != null,
      "the first route is trust_sari < 0": _has(first?["condition"], r"trust_sari(<0|<=-1)\b"),
    };
  },
};
