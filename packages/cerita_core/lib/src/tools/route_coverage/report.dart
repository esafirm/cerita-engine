import 'dart:convert';

import 'route.dart';

/// What route coverage says about one item (PRD D5).
enum CoverageVerdict {
  /// A route reaches it.
  reached,

  /// The search finished, nothing was sampled and no starting memory was left untried, and no route reaches it.
  unreachable,

  /// Neither reached nor shown unreachable: see [CoverageEntry.reasons].
  undetermined,
}

/// An item of the story: `<conversation_key>#<index>`, with its label when it has one.
class CoveragePlace {
  final String key;
  final int index;
  final String? label;

  const CoveragePlace(this.key, this.index, {this.label});

  factory CoveragePlace.fromJson(Map<String, dynamic> json) =>
      CoveragePlace(json["conversation"] as String, json["index"] as int, label: json["label"] as String?);

  /// The form routes use: `<conversation_key>#<index>`.
  String get id => "$key#$index";

  Map<String, dynamic> toJson() => {"conversation": key, "index": index, "label": ?label};

  @override
  String toString() => label == null ? id : "$id ($label)";
}

/// A condition that stood in the way, with what the search saw there for what it reads (PRD 10.2).
class CoverageBlocker {
  final CoveragePlace place;

  /// What at [place]: `condition`, `option 2`, `branch 1`, ...
  final String part;
  final String? condition;

  /// Each variable the condition reads, and the values the search saw for it there: `0..12` for numbers, the
  /// values of strings and booleans, `never` for memory no run had by then. Empty when the search never got there.
  final Map<String, String> seen;

  /// A branch route or fallback a route above it always took first: its condition held, or for the fallback
  /// some route's did, but an earlier route was taken each time.
  final bool shadowed;

  /// The search never got to [place] with the condition to read.
  bool get neverAsked => seen.isEmpty;

  const CoverageBlocker(this.place, this.part, {this.condition, this.seen = const {}, this.shadowed = false});

  factory CoverageBlocker.fromJson(Map<String, dynamic> json) => CoverageBlocker(
    CoveragePlace.fromJson(Map<String, dynamic>.from(json["place"] as Map)),
    json["part"] as String,
    condition: json["condition"] as String?,
    seen: Map<String, String>.from(json["seen"] as Map? ?? const {}),
    shadowed: json["shadowed"] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    "place": place.toJson(),
    "part": part,
    "condition": ?condition,
    "seen": seen,
    if (shadowed) "shadowed": true,
  };

  @override
  String toString() {
    final where = "$place $part";
    const above = "a route above it was taken every time";
    if (condition == null) return shadowed ? "$where: $above" : where;
    if (shadowed) return "$where: $condition held, but $above";
    final values = seen.isEmpty ? "never asked" : "seen ${seen.entries.map((e) => "${e.key} ${e.value}").join(", ")}";
    return "$where: $condition ($values)";
  }
}

/// One thing coverage looks for, and what it found (PRD 10.2): an ending, a clue, a gallery item, or a part of
/// the story no route reached.
class CoverageEntry {
  /// `ending`, `clue`, `gallery`, or for what no route reached: `conversation`, `label`, `choice`, `option`,
  /// `branch`, `jump`, `response`, `retry`, `fallback` or `timeout`.
  final String kind;

  /// The ending, clue or gallery item id, or the place and part for the others.
  final String id;
  final CoverageVerdict verdict;

  /// Why it is undetermined.
  final List<String> reasons;

  /// The item it is about, or for an ending, clue or gallery item, where the story awards it.
  final CoveragePlace? place;

  /// The run it was first reached on, from 1.
  final int? run;

  /// A route to it, when reached.
  final CoverageRoute? route;

  /// The option text, for an option.
  final String? text;

  /// The conditions that stood in the way, when not reached.
  final List<CoverageBlocker> blockers;

  const CoverageEntry(
    this.kind,
    this.id,
    this.verdict, {
    this.reasons = const [],
    this.place,
    this.run,
    this.route,
    this.text,
    this.blockers = const [],
  });

  factory CoverageEntry.fromJson(Map<String, dynamic> json) => CoverageEntry(
    json["kind"] as String,
    json["id"] as String,
    CoverageVerdict.values.byName(json["verdict"] as String),
    reasons: List<String>.from(json["reasons"] as List? ?? const []),
    place: json["place"] == null ? null : CoveragePlace.fromJson(Map<String, dynamic>.from(json["place"] as Map)),
    run: json["run"] as int?,
    route: json["route"] == null ? null : CoverageRoute.fromJson(Map<String, dynamic>.from(json["route"] as Map)),
    text: json["text"] as String?,
    blockers: [
      for (final blocker in json["blockers"] as List? ?? const [])
        CoverageBlocker.fromJson(Map<String, dynamic>.from(blocker as Map)),
    ],
  );

  bool get reached => verdict == CoverageVerdict.reached;

  Map<String, dynamic> toJson() => {
    "kind": kind,
    "id": id,
    "verdict": verdict.name,
    if (reasons.isNotEmpty) "reasons": reasons,
    "place": ?place?.toJson(),
    "run": ?run,
    "text": ?text,
    "route": ?route?.toJson(),
    if (blockers.isNotEmpty) "blockers": [for (final blocker in blockers) blocker.toJson()],
  };
}

/// A route that runs out of items without an ending (PRD 10.2), or stops on an engine error.
class CoverageStop {
  /// The conversation that ran out, or where the error happened.
  final String conversation;

  /// The engine's error, when it wasn't the story running out.
  final String? error;
  final CoverageRoute route;

  const CoverageStop(this.conversation, this.route, {this.error});

  factory CoverageStop.fromJson(Map<String, dynamic> json) => CoverageStop(
    json["conversation"] as String,
    CoverageRoute.fromJson(Map<String, dynamic>.from(json["route"] as Map)),
    error: json["error"] as String?,
  );

  Map<String, dynamic> toJson() => {"conversation": conversation, "error": ?error, "route": route.toJson()};
}

/// How the search went (PRD 10.2 "Search").
class CoverageSearch {
  /// The search explored every point it found, with no limit hit and no early stop.
  final bool finished;

  /// `--quick` stopped it once every ending, clue and gallery item was reached.
  final bool stoppedEarly;

  /// The state cap that stopped it, when it did.
  final int? stateCapHit;

  /// When the cap stopped it: the names with the most values seen in a sample of points, most first, as
  /// `<name> (<n> values)`. They keep points apart, so they are where merging could do better (PRD §14).
  final List<String> capHint;

  /// Merged decision points explored.
  final int points;

  /// Runs started, the first included.
  final int runs;

  /// Most runs in a chain.
  final int maxRuns;

  /// The memory each run started from, as `<run in its chain>: {<memory>}`, in the order the runs started.
  final List<String> startingMemory;

  /// Starting memory the run limit kept from starting a run, each as the remembered facts, endings and
  /// `persistent.*` values the story reads.
  final List<String> untriedMemory;

  /// `random()` rolls wider than [randomLimit], each as `<values> values at <place>`.
  final List<String> sampledRolls;
  final int randomLimit;

  /// Inputs whose answers can't be shown to cover how the story reads them (PRD 10.3).
  final List<String> unlistedInputs;

  /// Inputs no wrong answer could be made for (PRD 10.3).
  final List<String> noWrongAnswer;

  /// Custom steps whose results the story reads beyond the values it declares, or that declare none (PRD 10.6).
  final List<String> unlistedCustomSteps;

  /// Custom steps with a fallback and no sample to reach it (PRD 10.6).
  final List<String> unsampledFallbacks;

  /// The language `default_value` and choice values were read in. Null is the story's source language.
  final String? locale;

  /// Problems with the story found by the static pass, like targets that don't exist.
  final List<String> warnings;

  final Duration elapsed;

  /// When every ending was first reached, and when every ending, clue and gallery item was.
  final Duration? allEndingsAt;
  final Duration? everythingAt;

  const CoverageSearch({
    required this.finished,
    required this.stoppedEarly,
    required this.points,
    required this.runs,
    required this.maxRuns,
    required this.randomLimit,
    required this.elapsed,
    this.stateCapHit,
    this.capHint = const [],
    this.startingMemory = const [],
    this.untriedMemory = const [],
    this.sampledRolls = const [],
    this.unlistedInputs = const [],
    this.noWrongAnswer = const [],
    this.unlistedCustomSteps = const [],
    this.unsampledFallbacks = const [],
    this.locale,
    this.warnings = const [],
    this.allEndingsAt,
    this.everythingAt,
  });

  factory CoverageSearch.fromJson(Map<String, dynamic> json) {
    Duration? ms(Object? value) => value == null ? null : Duration(milliseconds: value as int);
    List<String> strings(String key) => List<String>.from(json[key] as List? ?? const []);
    return CoverageSearch(
      finished: json["finished"] as bool,
      stoppedEarly: json["stopped_early"] as bool,
      stateCapHit: json["state_cap_hit"] as int?,
      capHint: strings("cap_hint"),
      points: json["points"] as int,
      runs: json["runs"] as int,
      maxRuns: json["max_runs"] as int,
      startingMemory: strings("starting_memory"),
      untriedMemory: strings("untried_memory"),
      sampledRolls: strings("sampled_rolls"),
      randomLimit: json["random_limit"] as int,
      unlistedInputs: strings("unlisted_inputs"),
      noWrongAnswer: strings("no_wrong_answer"),
      unlistedCustomSteps: strings("unlisted_custom_steps"),
      unsampledFallbacks: strings("unsampled_fallbacks"),
      locale: json["locale"] as String?,
      warnings: strings("warnings"),
      elapsed: ms(json["elapsed_ms"])!,
      allEndingsAt: ms(json["all_endings_ms"]),
      everythingAt: ms(json["everything_ms"]),
    );
  }

  /// Caveats every report carries (PRD D7, 10.1).
  static const caveats = [
    "Verdicts are for forward play from New game. Rollback and checkpoint starts aren't explored.",
    "App gates, like a purchase gate, weren't applied.",
  ];

  Map<String, dynamic> toJson() => {
    "finished": finished,
    "stopped_early": stoppedEarly,
    "state_cap_hit": ?stateCapHit,
    if (capHint.isNotEmpty) "cap_hint": capHint,
    "points": points,
    "runs": runs,
    "max_runs": maxRuns,
    "starting_memory": startingMemory,
    "untried_memory": untriedMemory,
    "sampled_rolls": sampledRolls,
    "random_limit": randomLimit,
    "unlisted_inputs": unlistedInputs,
    "no_wrong_answer": noWrongAnswer,
    "unlisted_custom_steps": unlistedCustomSteps,
    "unsampled_fallbacks": unsampledFallbacks,
    "locale": ?locale,
    "warnings": warnings,
    "elapsed_ms": elapsed.inMilliseconds,
    "all_endings_ms": ?allEndingsAt?.inMilliseconds,
    "everything_ms": ?everythingAt?.inMilliseconds,
    "caveats": caveats,
  };
}

/// What route coverage found (PRD 10.2): a verdict for each ending, clue and story-awarded gallery item, what no
/// route reached, and routes that stop without an ending.
class CoverageReport {
  final CoverageSearch search;
  final List<CoverageEntry> endings;
  final List<CoverageEntry> clues;
  final List<CoverageEntry> gallery;

  /// Conversations, labels, conditional choices, options, branch routes, conditional jumps and evidence outcomes no
  /// route reached. Empty when `--quick` stopped the search early.
  final List<CoverageEntry> unreached;

  /// Routes that stop without an ending. Not looked for when `--quick` stopped the search early.
  final List<CoverageStop> stops;

  const CoverageReport({
    required this.search,
    this.endings = const [],
    this.clues = const [],
    this.gallery = const [],
    this.unreached = const [],
    this.stops = const [],
  });

  factory CoverageReport.fromJson(Map<String, dynamic> json) {
    List<CoverageEntry> entries(String key) => [
      for (final entry in json[key] as List? ?? const [])
        CoverageEntry.fromJson(Map<String, dynamic>.from(entry as Map)),
    ];
    return CoverageReport(
      search: CoverageSearch.fromJson(Map<String, dynamic>.from(json["search"] as Map)),
      endings: entries("endings"),
      clues: entries("clues"),
      gallery: entries("gallery"),
      unreached: entries("unreached"),
      stops: [
        for (final stop in json["stops"] as List? ?? const [])
          CoverageStop.fromJson(Map<String, dynamic>.from(stop as Map)),
      ],
    );
  }

  /// Endings, clues and gallery items.
  Iterable<CoverageEntry> get goals => [...endings, ...clues, ...gallery];

  /// What `--strict` fails on (PRD D6): an ending, clue or gallery item not reached, or a route that stops without
  /// an ending.
  List<String> get strictFailures => [
    for (final entry in goals)
      if (!entry.reached) "${entry.kind} ${entry.id} is ${entry.verdict.name}",
    for (final stop in stops)
      stop.error == null
          ? "a route stops without an ending in '${stop.conversation}'"
          : "a route stops on an error in '${stop.conversation}'",
  ];

  Map<String, dynamic> toJson() => {
    "search": search.toJson(),
    "endings": [for (final entry in endings) entry.toJson()],
    "clues": [for (final entry in clues) entry.toJson()],
    "gallery": [for (final entry in gallery) entry.toJson()],
    "unreached": [for (final entry in unreached) entry.toJson()],
    "stops": [for (final stop in stops) stop.toJson()],
  };

  String toJsonString() => "${const JsonEncoder.withIndent("  ").convert(toJson())}\n";

  /// The report as text. [locate] names a place in the author's terms, like a script line. Endings show their
  /// route, clues and gallery items only their run, unless [routes].
  String format({String Function(CoveragePlace place)? locate, bool routes = false}) {
    final out = StringBuffer();
    String at(CoveragePlace? place) => place == null ? "" : " at ${locate?.call(place) ?? place}";
    String step(String line) {
      if (locate == null) return line;
      return line.replaceAllMapped(RegExp(r"([A-Za-z0-9_]+)#(\d+)"), (match) {
        final place = CoveragePlace(match[1]!, int.parse(match[2]!));
        return locate(place);
      });
    }

    final s = search;
    final seconds = (s.elapsed.inMilliseconds / 1000).toStringAsFixed(1);
    final state = s.stoppedEarly
        ? "stopped early (--quick): every ending, clue and gallery item was reached"
        : s.finished
        ? "finished"
        : "cut short at the state cap of ${s.stateCapHit}";
    // A memory found again on a shorter chain starts one more run, so there can be more runs than memories.
    final memories = {for (final memory in s.startingMemory) memory.substring(memory.indexOf(": ") + 2)}.length;
    out.writeln(
      "Search: $state. ${s.points} points, ${s.runs} ${s.runs == 1 ? "run" : "runs"} from "
      "$memories starting ${memories == 1 ? "memory" : "memories"}, ${seconds}s.",
    );
    if (s.capHint.isNotEmpty) {
      out.writeln("Most values at the cap, where points stay apart: ${s.capHint.join(", ")}.");
    }
    out.writeln("Locale: ${s.locale ?? "the story's source language"}.");
    if (s.allEndingsAt != null) {
      out.writeln("Every ending reached at ${(s.allEndingsAt!.inMilliseconds / 1000).toStringAsFixed(1)}s.");
    }
    if (s.everythingAt != null) {
      out.writeln(
        "Every ending, clue and gallery item reached at "
        "${(s.everythingAt!.inMilliseconds / 1000).toStringAsFixed(1)}s.",
      );
    }
    if (s.untriedMemory.isNotEmpty) {
      out.writeln("Starting memory left untried by the limit of ${s.maxRuns} runs: ${s.untriedMemory.length}.");
      for (final memory in s.untriedMemory.take(10)) {
        out.writeln("  {$memory}");
      }
    }
    for (final roll in s.sampledRolls) {
      out.writeln("Sampled a random() roll of $roll at ${s.randomLimit} evenly spaced values.");
    }
    for (final input in s.unlistedInputs) {
      out.writeln("The story reads the answer to ${step(input)} in a way the search can't list answers for.");
    }
    for (final input in s.noWrongAnswer) {
      out.writeln("No wrong answer could be made for ${step(input)}.");
    }
    for (final custom in s.unlistedCustomSteps) {
      out.writeln(
        "The story reads the result of the custom step at ${step(custom)} in a way its declared results don't cover.",
      );
    }
    for (final custom in s.unsampledFallbacks) {
      out.writeln("The custom step at ${step(custom)} has a fallback and no sample to reach it.");
    }
    for (final warning in s.warnings) {
      out.writeln("Warning: $warning");
    }
    for (final caveat in CoverageSearch.caveats) {
      out.writeln(caveat);
    }

    void section(String title, List<CoverageEntry> entries, {required bool showRoute}) {
      if (entries.isEmpty) return;
      final reached = entries.where((entry) => entry.reached).length;
      out.writeln();
      out.writeln("$title ($reached of ${entries.length} reached)");
      for (final entry in entries) {
        final verdict = entry.reached ? "reached on run ${entry.run}" : entry.verdict.name;
        out.writeln("  ${entry.id}: $verdict${entry.reached ? "" : at(entry.place)}");
        for (final reason in entry.reasons) {
          out.writeln("    $reason");
        }
        for (final blocker in entry.blockers) {
          out.writeln("    blocked at ${step(blocker.toString())}");
        }
        if (entry.route != null && (showRoute || routes)) {
          for (final line in entry.route!.describe()) {
            out.writeln("    ${step(line)}");
          }
        }
      }
    }

    section("Endings", endings, showRoute: true);
    section("Clues", clues, showRoute: false);
    section("Gallery", gallery, showRoute: false);
    if (s.stoppedEarly) {
      out.writeln();
      out.writeln("Stopped early, so options, branch routes and stops weren't checked. Run without --quick for them.");
    } else {
      if (unreached.isNotEmpty) {
        out.writeln();
        out.writeln("Not reached (${unreached.length})");
        for (final entry in unreached) {
          final text = entry.text == null ? "" : " \"${entry.text}\"";
          out.writeln("  ${entry.kind} ${step(entry.id)}$text: ${entry.verdict.name}");
          for (final reason in entry.reasons) {
            out.writeln("    $reason");
          }
          for (final blocker in entry.blockers) {
            out.writeln("    blocked at ${step(blocker.toString())}");
          }
        }
      }
      if (stops.isNotEmpty) {
        out.writeln();
        out.writeln("Stops without an ending (${stops.length})");
        for (final stop in stops) {
          out.writeln("  in ${stop.conversation}${stop.error == null ? "" : ": ${stop.error}"}");
          for (final line in stop.route.describe()) {
            out.writeln("    ${step(line)}");
          }
        }
      }
    }
    return out.toString();
  }
}
