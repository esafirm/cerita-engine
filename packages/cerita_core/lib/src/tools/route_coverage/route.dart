import 'dart:convert';

import '../../data/item_result.dart';
import '../../data/items/base.dart';
import '../../data/items/choice.dart';
import '../../data/items/custom.dart';
import '../../data/items/ending.dart';
import '../../data/items/evidence.dart';
import '../../data/items/input.dart';
import '../../data/scene.dart';
import '../../fsse_engine.dart';
import '../../state/meta_state.dart';
import '../../utils/condition_evaluator.dart';
import 'scripted_rolls.dart';

/// What a [RouteStep] does.
enum RouteStepKind {
  /// Picks the option [RouteStep.option] of the `CHOICE` at [RouteStep.at].
  choice,

  /// Presents the clue [RouteStep.value] to the evidence question at [RouteStep.at].
  present,

  /// Lets the evidence question at [RouteStep.at] time out.
  timeout,

  /// Sends [RouteStep.value] to the `INPUT` at [RouteStep.at], or leaves it blank with [RouteStep.blank].
  input,

  /// Gives the result [RouteStep.result] to the `CUSTOM` step at [RouteStep.at], or none to a step without a
  /// variable.
  custom,

  /// Ends the call after the line at [RouteStep.at].
  hangUp,

  /// Declines the call that rings at [RouteStep.at], before its first line.
  decline,

  /// A `random()` roll takes the value [RouteStep.roll], from `0` to [RouteStep.of] minus one, counted from the
  /// lowest value of its range.
  roll,
}

/// One decision of a [CoverageRoute] (PRD 10.2).
class RouteStep {
  final RouteStepKind kind;

  /// Where it is taken: `<conversation_key>#<index>` of the prompt, of the line a hang-up follows, or of the first
  /// item of a declined call. Null for a roll.
  final String? at;

  /// The option index of a [RouteStepKind.choice].
  final int? option;

  /// The option's text or value, the presented clue's id, or the input's answer.
  final String? value;

  /// An input left blank, so its `default_value` is the answer.
  final bool blank;

  /// The result of a [RouteStepKind.custom]: a string, number or boolean, or null for no result.
  final Object? result;

  final int? roll;
  final int? of;

  const RouteStep._(this.kind,
      {this.at, this.option, this.value, this.blank = false, this.roll, this.of, this.result});

  const RouteStep.choice(String at, int option, String text)
      : this._(RouteStepKind.choice, at: at, option: option, value: text);

  const RouteStep.present(String at, String clue) : this._(RouteStepKind.present, at: at, value: clue);

  const RouteStep.timeout(String at) : this._(RouteStepKind.timeout, at: at);

  const RouteStep.input(String at, String answer, {bool blank = false})
      : this._(RouteStepKind.input, at: at, value: answer, blank: blank);

  const RouteStep.custom(String at, Object? result) : this._(RouteStepKind.custom, at: at, result: result);

  const RouteStep.hangUp(String after) : this._(RouteStepKind.hangUp, at: after);

  const RouteStep.decline(String at) : this._(RouteStepKind.decline, at: at);

  const RouteStep.roll(int roll, int of) : this._(RouteStepKind.roll, roll: roll, of: of);

  factory RouteStep.fromJson(Map<String, dynamic> json) => RouteStep._(
        RouteStepKind.values.byName(json["kind"] as String),
        at: json["at"] as String?,
        option: json["option"] as int?,
        value: json["value"] as String?,
        blank: json["blank"] as bool? ?? false,
        roll: json["roll"] as int?,
        of: json["of"] as int?,
        result: json["result"],
      );

  Map<String, dynamic> toJson() => {
        "kind": kind.name,
        "at": ?at,
        "option": ?option,
        "value": ?value,
        if (blank) "blank": true,
        "roll": ?roll,
        "of": ?of,
        "result": ?result,
      };

  @override
  String toString() => switch (kind) {
        RouteStepKind.choice => "$at option $option \"$value\"",
        RouteStepKind.present => "$at present $value",
        RouteStepKind.timeout => "$at time out",
        RouteStepKind.input => blank ? "$at leave blank (\"$value\")" : "$at type \"$value\"",
        RouteStepKind.custom => result == null ? "$at finish" : "$at result ${jsonEncode(result)}",
        RouteStepKind.hangUp => "hang up after $at",
        RouteStepKind.decline => "decline the call at $at",
        RouteStepKind.roll => "roll ${roll! + 1} of $of",
      };
}

/// One playthrough of a [CoverageRoute], from New game.
class RouteRun {
  final List<RouteStep> steps;

  /// Where the player quits to start the next run, with the memory earned by then: after the item at
  /// `<conversation_key>#<index>` is delivered, or with [quitAtStop] when the story runs out. Null for the last run.
  final String? quitAfter;

  static const quitAtStop = "<stop>";

  const RouteRun(this.steps, {this.quitAfter});

  factory RouteRun.fromJson(Map<String, dynamic> json) => RouteRun(
        [for (final step in json["steps"] as List) RouteStep.fromJson(Map<String, dynamic>.from(step as Map))],
        quitAfter: json["quit_after"] as String?,
      );

  Map<String, dynamic> toJson() => {
        "steps": [for (final step in steps) step.toJson()],
        "quit_after": ?quitAfter,
      };
}

/// The decisions of every run on the way to something coverage reached, earlier runs first (PRD 10.2). Plays back
/// with [replayRoute].
class CoverageRoute {
  final List<RouteRun> runs;

  const CoverageRoute(this.runs);

  factory CoverageRoute.fromJson(Map<String, dynamic> json) =>
      CoverageRoute([for (final run in json["runs"] as List) RouteRun.fromJson(Map<String, dynamic>.from(run as Map))]);

  Map<String, dynamic> toJson() => {
        "runs": [for (final run in runs) run.toJson()],
      };

  /// One line per decision, each run headed by its number.
  List<String> describe() => [
        for (final (index, run) in runs.indexed) ...[
          "run ${index + 1}:${run.steps.isEmpty ? " no decisions" : ""}",
          for (final step in run.steps) "  $step",
          if (run.quitAfter case final quit?)
            quit == RouteRun.quitAtStop ? "  New game when the story stops" : "  New game after $quit",
        ],
      ];
}

/// Where a [replayRoute] got to.
class RouteReplay {
  /// The ending the last run reached. Null when it stopped first.
  final String? endingId;

  /// The conversation that ran out of items, when the story stopped without an ending.
  final String? stoppedIn;

  /// The prompt the last run paused at, `<conversation_key>#<index>`, when its decisions ran out before an ending.
  /// A route to a clue or gallery item ends like this.
  final String? pausedAt;

  /// The engine of the last run, where it ended: its variables, clues and meta-state.
  final RealFsseEngine engine;

  const RouteReplay(this.engine, {this.endingId, this.stoppedIn, this.pausedAt});

  /// Ids of the clues found in the last run.
  Set<String> get clues => {for (final clue in engine.foundClues) clue.id};

  /// Gallery items unlocked by any run of the route.
  Set<String> get gallery => engine.meta.unlockedMediaIds;
}

/// Plays [route] headlessly from New game and returns where it ends (PRD 10.5): at an ending, where the story
/// stops, or at the first prompt after the last run's decisions, so a route coverage found can
/// become a route test. Each later run starts a New game with the meta-state the run before it had when it quit.
/// Pass the [locale] the coverage report names. Starts from [meta] when given, else from an empty meta-state.
///
/// Throws [StateError] when the story doesn't follow the route, for example after a story change.
Future<RouteReplay> replayRoute(EngineLoader loader, CoverageRoute route, {String? locale, GlobalMetaState? meta}) async {
  var memory = meta ?? GlobalMetaState();
  for (final (number, run) in route.runs.indexed) {
    final last = number == route.runs.length - 1;
    final rolls = ScriptedRolls([
      for (final step in run.steps)
        if (step.kind == RouteStepKind.roll) step.roll!,
    ]);
    final engine = RealFsseEngine(loader, evaluator: ConditionEvaluator(rolls))
      ..headless = true
      ..locale = locale
      ..meta = memory;
    await engine.start();
    final steps = [
      for (final step in run.steps)
        if (step.kind != RouteStepKind.roll) step,
    ];
    var next = 0;
    RouteStep? take(RouteStepKind kind, String at) {
      if (next >= steps.length) return null;
      final step = steps[next];
      if (step.kind != kind || step.at != at) return null;
      next++;
      return step;
    }

    Never fail(String why) => throw StateError("Run ${number + 1} of the route doesn't replay: $why");

    ItemResult? result;
    String? ending, stopped;
    for (var count = 0;; count++) {
      if (count > 100000) fail("too many items");
      final ItemType? item;
      try {
        item = await engine.nextOrPause(prevResult: result, stopAtScene: rings);
      } on EndOfStoryException catch (error) {
        stopped = error.conversationKey;
        if (!last && run.quitAfter == RouteRun.quitAtStop && next == steps.length) break;
        if (last) break;
        fail("the story stopped in '${error.conversationKey}'");
      }
      result = null;
      if (item == null) {
        final first = "${engine.currentConversation!.key}#${engine.dialogIndex}";
        if (take(RouteStepKind.decline, first) != null) await engine.hangUp(declined: true);
        continue;
      }
      final position = engine.position!;
      final at = "${position.conversation}#${position.index}";
      if (!last && next == steps.length && run.quitAfter == at) break;
      if (item is EndingItemType) {
        if (!last) fail("it reached ${item.endingId} before the quit point ${run.quitAfter}");
        ending = item.endingId;
        break;
      }
      if (last && next == steps.length && (item is EvidenceItemType || item is ChoiceItemType || item is InputItemType || item is CustomItemType)) {
        return RouteReplay(engine, pausedAt: at);
      }
      if (item is EvidenceItemType) {
        final present = take(RouteStepKind.present, at);
        if (present != null) {
          final clue = engine.clues.byId(present.value!) ?? fail("no clue '${present.value}'");
          result = ItemResult.present(item, clue);
        } else if (take(RouteStepKind.timeout, at) != null) {
          result = const ItemResult.evidenceTimeout();
        } else {
          fail("no answer for the evidence question at $at");
        }
      } else if (item is ChoiceItemType) {
        final step = take(RouteStepKind.choice, at) ?? fail("no answer for the choice at $at");
        final choice = item.availableChoices.where((choice) => choice.index == step.option).firstOrNull ??
            fail("option ${step.option} isn't available at $at");
        result = ItemResult.choice(item.variable, choice);
      } else if (item is InputItemType) {
        final step = take(RouteStepKind.input, at) ?? fail("no answer for the input at $at");
        result = step.blank
            ? ItemResult.input(item.variable, item.defaultValue ?? "", defaulted: true)
            : ItemResult.input(item.variable, step.value!);
      } else if (item is CustomItemType) {
        final step = take(RouteStepKind.custom, at) ?? fail("no result for the custom step at $at");
        result = ItemResult.custom(step.result);
      } else if (take(RouteStepKind.hangUp, at) != null) {
        await engine.hangUp();
      }
    }
    if (last) return RouteReplay(engine, endingId: ending, stoppedIn: stopped);
    memory = engine.meta.copy(withSeenItems: false);
  }
  throw StateError("The route has no runs");
}

/// Whether the story pauses as [scene] starts, so the call can be declined before its first line: a ringing call
/// with a `hangup` target (PRD 10.1).
bool rings(Scene scene) => scene.mode == SceneMode.call && scene.ring != null && scene.hangUp != null;
