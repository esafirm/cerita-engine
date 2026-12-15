import 'dart:collection';
import 'dart:typed_data';

import '../../data/clue.dart';
import '../../data/conversation.dart';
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
import '../../state/story_state.dart';
import '../../utils/condition_evaluator.dart';
import 'flow_analysis.dart';
import 'point_set.dart';
import 'report.dart';
import 'route.dart';
import 'scripted_rolls.dart';

/// Limits and choices for [RouteCoverage] (authoring tools §6.1).
class CoverageOptions {
  /// Most runs in a chain (PRD D4). Memory earned in the last run allowed starts no further run.
  final int runs;

  /// State cap. Reaching it makes what is left undetermined.
  final int maxStates;

  /// Most values tried for one `random()` roll. A wider roll is sampled at evenly spaced values.
  final int randomLimit;

  /// The language `default_value` and choice values are read in. Null is the story's source language.
  final String? locale;

  /// Stop once every ending, clue and story-awarded gallery item is reached (PRD 10.4).
  final bool quick;

  /// Items played between two decisions before the route counts as stuck.
  final int maxSteps;

  /// Told how the search is going every [progressEvery], for a command line.
  final void Function(String message)? progress;
  final Duration progressEvery;

  const CoverageOptions({
    this.runs = 3,
    this.maxStates = 5000000,
    this.randomLimit = 12,
    this.locale,
    this.quick = false,
    this.maxSteps = 5000,
    this.progress,
    this.progressEvery = const Duration(seconds: 10),
  });
}

/// Plays a story headlessly down every route a player can take, across more than one playthrough, and reports
/// what no route reaches (PRD CE-09, authoring tools §6).
///
/// ```dart
/// final report = await RouteCoverage(FileEngineLoader.directory("assets/story")).run();
/// expect(report.strictFailures, isEmpty);
/// ```
///
/// Uses wrapping 64-bit integers for its point hashes, so it runs on the Dart VM, not on the web.
class RouteCoverage {
  final EngineLoader loader;
  final CoverageOptions options;

  RouteCoverage(this.loader, [this.options = const CoverageOptions()]);

  Future<CoverageReport> run() async {
    final cached = _CachingLoader(loader);
    final package = await cached.initialLoad();
    final conversations = [for (final key in await cached.listConversationKeys()) await cached.loadConversation(key)];
    final analysis = FlowAnalysis(conversations, package.clues);
    return _Search(cached, options, analysis, package.clues.clues).run();
  }
}

/// Loads each story file once: the search starts thousands of engines.
class _CachingLoader extends EngineLoader {
  final EngineLoader inner;
  EnginePackage? _package;
  final Map<String, Conversation> _conversations = {};

  _CachingLoader(this.inner);

  @override
  Future<EnginePackage> initialLoad() async => _package ??= await inner.initialLoad();

  @override
  Future<Conversation> loadConversation(String conversationId) async =>
      _conversations[conversationId] ??= await inner.loadConversation(conversationId);

  @override
  Future<List<String>> listConversationKeys() => inner.listConversationKeys();
}

enum _Kind { start, prompt, hangUp, decline }

/// A decision the search has found: an engine paused there, and how the route got to it.
class _Point {
  /// Dropped once the point is explored.
  RealFsseEngine? engine;
  final ItemType? item;
  final _Kind kind;

  /// The prompt, or the line a hang-up follows.
  final int node;

  /// The point the route came from, the answer given there, and the rolls on the way.
  final _Point? parent;
  final RouteStep? step;
  final List<RouteStep> rolls;
  final _Run run;

  /// A later run's start: the memory it starts New game with.
  final GlobalMetaState? meta;

  _Point(
    this.engine,
    this.item,
    this.kind,
    this.node,
    this.run, {
    this.parent,
    this.step,
    this.rolls = const [],
    this.meta,
  });

  /// The decisions from the start of the run to here.
  List<RouteStep> steps() {
    final chain = <_Point>[];
    for (_Point? point = this; point != null; point = point.parent) {
      chain.add(point);
    }
    return [
      for (final point in chain.reversed) ...[?point.step, ...point.rolls],
    ];
  }
}

class _Run {
  /// From 1.
  final int number;
  final int depth;
  final String memory;

  /// The earlier runs of the chain that leads here.
  final List<RouteRun> prefix;

  final ListQueue<_Point> work = ListQueue();

  /// Points whose route delivered an item no route had delivered yet, explored first (PRD D2).
  final ListQueue<_Point> fresh = ListQueue();

  _Run(this.number, this.depth, this.memory, this.prefix);

  bool get busy => work.isNotEmpty || fresh.isNotEmpty;
}

/// An answer to try at a point.
class _Answer {
  final RouteStep? step;
  final ItemResult? result;
  final bool hangUp;
  final bool declined;

  const _Answer(this.step, {this.result, this.hangUp = false, this.declined = false});
}

/// What a point's key reads about one name, see [FlowAnalysis.atPrompt].
enum _Read { plain, once, any, tries, flag, ending, persistent }

/// What the search saw for one variable at a condition.
class _Seen {
  num? low, high;
  final Set<String> values = {};
  bool more = false;

  void add(Object? value) {
    if (value is num) {
      if (low == null || value < low!) low = value;
      if (high == null || value > high!) high = value;
    } else if (values.length < 6) {
      values.add(
        value == null
            ? "unset"
            : value is String
            ? "'$value'"
            : "$value",
      );
    } else {
      more = true;
    }
  }

  String describe(String name) {
    if (StoryState.isMeta(name)) {
      return values.contains("true") ? (values.contains("false") ? "sometimes" : "always") : "never";
    }
    final parts = [if (low != null) low == high ? "$low" : "$low..$high", ...values, if (more) "..."];
    return parts.join(", ");
  }
}

class _Search {
  final _CachingLoader loader;
  final CoverageOptions options;
  final FlowAnalysis flow;
  final List<Clue> clues;

  _Search(this.loader, this.options, this.flow, this.clues) : _reached = Uint8List(flow.nodes.length * Slot.slots);

  final _rolls = ScriptedRolls();
  late final _evaluator = ConditionEvaluator(_rolls);
  final _seen = PointSet();
  final _watch = Stopwatch();
  final List<_Run> _runs = [];

  /// The run each starting memory started, by its depth: a memory found again on a shorter chain starts again.
  final Map<String, int> _memoryDepth = {};

  /// Starting memory the run limit refused, until a shorter chain starts it.
  final Map<String, String> _untried = {};

  /// [Slot]s reached, by [FlowAnalysis.site].
  final Uint8List _reached;

  final Map<String, (int, CoverageRoute)> _endings = {};
  final Map<String, (int, CoverageRoute)> _clues = {};
  final Map<String, (int, CoverageRoute)> _gallery = {};
  final Map<String, CoverageStop> _stops = {};
  final Set<String> _sampled = {};
  final Set<int> _unlistedInputs = {};
  final Set<int> _noWrongAnswer = {};

  /// Custom steps whose results the story reads beyond what it declares, or with nothing to try (PRD 10.6).
  final Set<int> _unlistedCustom = {};

  /// Custom steps with a fallback and no sample, so no result tried plays the fallback (PRD 10.6).
  final Set<int> _unsampledFallbacks = {};

  /// What the search saw at each condition that stood in the way, by site and variable.
  final Map<int, Map<String, _Seen>> _observed = {};

  /// Branch routes whose condition held while a route above them was taken.
  final Set<int> _shadowed = {};

  late final Set<String> _endingIds = {
    for (final node in flow.nodes)
      if (node.type == "ENDING" && node.json!["ending_id"] is String) node.json!["ending_id"] as String,
  };
  late final Set<String> _galleryIds = {for (final node in flow.nodes) ...node.unlocks};

  /// Indexes of the clues no route has found yet on the first run.
  late final List<int> _unfound = [for (var i = 0; i < clues.length; i++) i];
  late final int _goals = _endingIds.length + clues.length + _galleryIds.length;

  late final List<String> _memoryFlags = _memoryNames(StoryState.flagPrefix);
  late final List<String> _memoryEndings = _memoryNames(StoryState.endingPrefix);
  late final List<String> _memoryPersistent = _memoryNames(StoryState.persistentPrefix);

  List<String> _memoryNames(String prefix) => [
    for (final name in flow.memoryRead)
      if (name.startsWith(prefix)) name.substring(prefix.length),
  ]..sort();

  /// Per node, what its key reads, sorted: at a prompt, and at a hang-up target.
  final Map<int, List<(_Read, String, String, Fact)>> _promptParts = {}, _targetParts = {};

  /// The play in progress: its engine, the point it started from, the answer given there.
  RealFsseEngine? _engine;
  _Point? _from;
  RouteStep? _answer;
  int _lastPlayed = -1;
  bool _novel = false;
  String? _lastHangUp;

  /// The memory of the play in progress, and a cheap mark to tell when it changes.
  String _memory = "";
  int _markFacts = 0, _markEndings = 0;
  List<Object?> _markPersistent = const [];
  bool _stopped = false;
  bool _capHit = false;

  /// The values seen for each name in the keys of a sample of new points, for the state cap hint (PRD §14).
  final Map<String, Set<String>> _variety = {};
  int _newPoints = 0;
  Duration? _allEndingsAt, _everythingAt;
  Duration _lastProgress = Duration.zero;

  Future<CoverageReport> run() async {
    _watch.start();
    _startRun(GlobalMetaState(), 1, const []);
    var turn = 0;
    while (!_stopped) {
      if (_seen.length >= options.maxStates) {
        _capHit = true;
        break;
      }
      final busy = _runs.where((run) => run.busy).toList();
      if (busy.isEmpty) break;
      final run = busy[turn++ % busy.length];
      final point = run.fresh.isNotEmpty ? run.fresh.removeLast() : run.work.removeLast();
      await _explore(point);
      if (options.progress != null && _watch.elapsed - _lastProgress >= options.progressEvery) {
        _lastProgress = _watch.elapsed;
        options.progress!(
          "${_seen.length} points, ${_runs.length} runs, ${_endings.length} of ${_endingIds.length} "
          "endings, ${_clues.length + _gallery.length} of ${clues.length + _galleryIds.length} clues and gallery "
          "items, ${_watch.elapsed.inSeconds}s",
        );
      }
    }
    _watch.stop();
    return _report();
  }

  void _startRun(GlobalMetaState meta, int depth, List<RouteRun> prefix) {
    final memory = _memoryOf(meta);
    final run = _Run(_runs.length + 1, depth, memory, prefix);
    _runs.add(run);
    _memoryDepth[memory] = depth;
    _untried.remove(memory);
    run.fresh.add(_Point(null, null, _Kind.start, flow.start, run, meta: meta.copy(withSeenItems: false)));
  }

  /// Memory a route has earned: starts a later run from it when it is new, or new on a shorter chain (PRD D4).
  void _offerRun(GlobalMetaState meta, String memory, String quitAfter) {
    final run = _from!.run;
    if (memory == run.memory) return;
    final depth = run.depth + 1;
    final known = _memoryDepth[memory];
    if (known != null && known <= depth) return;
    if (depth > options.runs) {
      if (known == null) _untried[memory] = memory;
      return;
    }
    _startRun(meta, depth, [...run.prefix, RouteRun(_stepsHere(), quitAfter: quitAfter)]);
  }

  // Memory -----------------------------------------------------------------------------------------------------

  String _memoryOf(GlobalMetaState meta) {
    final out = StringBuffer();
    for (final flag in _memoryFlags) {
      if (meta.rememberedFacts.contains(flag)) out.write("${StoryState.flagPrefix}$flag,");
    }
    for (final ending in _memoryEndings) {
      if (meta.unlockedEndingIds.contains(ending)) out.write("${StoryState.endingPrefix}$ending,");
    }
    for (final name in _memoryPersistent) {
      if (meta.persistent.containsKey(name)) out.write("${StoryState.persistentPrefix}$name=${meta.persistent[name]},");
    }
    final text = out.toString();
    return text.isEmpty ? text : text.substring(0, text.length - 1);
  }

  /// Marks [meta] as the play's memory.
  void _markMemory(GlobalMetaState meta) {
    _memory = _memoryOf(meta);
    _markFacts = meta.rememberedFacts.length;
    _markEndings = meta.unlockedEndingIds.length;
    _markPersistent = [for (final name in _memoryPersistent) meta.persistent[name]];
  }

  /// Whether memory the story reads may have changed since the last mark: facts and endings only grow.
  bool _memoryMoved(GlobalMetaState meta) {
    if (meta.rememberedFacts.length != _markFacts || meta.unlockedEndingIds.length != _markEndings) return true;
    for (var i = 0; i < _memoryPersistent.length; i++) {
      if (meta.persistent[_memoryPersistent[i]] != _markPersistent[i]) return true;
    }
    return false;
  }

  // Keys -------------------------------------------------------------------------------------------------------

  List<(_Read, String, String, Fact)> _partsOf(
    int node,
    Facts facts,
    Map<int, List<(_Read, String, String, Fact)>> cache,
  ) => cache[node] ??= [
    for (final name in facts.keys.toList()..sort())
      switch (name) {
        _ when name.startsWith("once:") => (_Read.once, name, name.substring(5), facts[name]!),
        _ when name.startsWith("any:") => (_Read.any, name, name, facts[name]!),
        _ when name.startsWith("tries:") => (_Read.tries, name, name.substring(6), facts[name]!),
        _ when name.startsWith(StoryState.flagPrefix) => (
          _Read.flag,
          name,
          name.substring(StoryState.flagPrefix.length),
          facts[name]!,
        ),
        _ when name.startsWith(StoryState.endingPrefix) => (
          _Read.ending,
          name,
          name.substring(StoryState.endingPrefix.length),
          facts[name]!,
        ),
        _ when name.startsWith(StoryState.persistentPrefix) => (
          _Read.persistent,
          name,
          name.substring(StoryState.persistentPrefix.length),
          facts[name]!,
        ),
        _ => (_Read.plain, name, name, facts[name]!),
      },
  ];

  /// The key of [engine]'s point at [node], with what [facts] keeps (PRD D3).
  String _keyOf(
    String prefix,
    int node,
    Facts facts,
    RealFsseEngine engine,
    Map<int, List<(_Read, String, String, Fact)>> cache,
  ) {
    final out = StringBuffer(prefix)..write(node);
    for (final frame in engine.callStack) {
      out
        ..write("<")
        ..write(frame.conversationKey)
        ..write(":")
        ..write(frame.dialogIndex);
    }
    final scene = engine.currentScene;
    if (scene != null && scene.mode == SceneMode.call && scene.hangUp != null) out.write("|hangup=${scene.hangUp}");
    final meta = engine.meta;
    for (final (read, name, short, fact) in _partsOf(node, facts, cache)) {
      out
        ..write("|")
        ..write(name)
        ..write("=");
      out.write(switch (read) {
        _Read.plain => fact.classOf(engine.dataMap[name]),
        _Read.once => engine.chosenOnce.contains(short) ? "T" : "F",
        _Read.any => flow.anyGroups[name]!.any((clue) => engine.dataMap[clue] == true) ? "T" : "F",
        _Read.tries => "${engine.evidenceTries[short] ?? 0}",
        _Read.flag => meta.rememberedFacts.contains(short) ? "T" : "F",
        _Read.ending => meta.unlockedEndingIds.contains(short) ? "T" : "F",
        _Read.persistent => fact.classOf(meta.persistent[short]),
      });
    }
    out
      ..write("|m=")
      ..write(_memory);
    return out.toString();
  }

  // Exploring --------------------------------------------------------------------------------------------------

  Future<void> _explore(_Point point) async {
    if (point.kind == _Kind.start) {
      final engine = RealFsseEngine(loader, evaluator: _evaluator)
        ..headless = true
        ..tracer = _trace
        ..locale = options.locale
        ..meta = point.meta!;
      await engine.start();
      point.engine = engine;
    }
    for (final answer in _answersAt(point)) {
      final scripts = <List<int>>[const []];
      while (scripts.isNotEmpty && !_stopped) {
        final script = scripts.removeLast();
        await _play(point, answer, script);
        // Each value of each new roll is played again from the same point, with the script extended (§6.3).
        final drawn = _rolls.drawn;
        for (var i = script.length; i < drawn.length; i++) {
          final before = [for (final roll in drawn.take(i)) roll.value];
          for (final value in _valuesOf(drawn[i].max, point)) {
            if (value != 0) scripts.add([...before, value]);
          }
        }
      }
    }
    point.engine = null;
  }

  /// The values tried for a roll that can take [max] values.
  List<int> _valuesOf(int max, _Point point) {
    if (max <= options.randomLimit) return [for (var value = 0; value < max; value++) value];
    final where = point.kind == _Kind.start ? "the start of run ${point.run.number}" : flow.nodes[point.node].place;
    _sampled.add("$max values after $where");
    final count = options.randomLimit;
    return {for (var i = 0; i < count; i++) (i * (max - 1) / (count - 1)).round()}.toList();
  }

  List<_Answer> _answersAt(_Point point) {
    final engine = point.engine!;
    final place = flow.nodes[point.node].place;
    switch (point.kind) {
      case _Kind.start:
        return const [_Answer(null)];
      case _Kind.hangUp:
        return [_Answer(RouteStep.hangUp(place), hangUp: true)];
      case _Kind.decline:
        return [_Answer(RouteStep.decline(place), hangUp: true, declined: true)];
      case _Kind.prompt:
    }
    final item = point.item!;
    switch (item) {
      case EvidenceItemType(:final responses, :final timeoutMs):
        final found = engine.foundClues;
        final answering = {for (final response in responses) response.clue};
        // Each answering clue found, and one other unless the story tells the others apart (PRD 10.1).
        final every = flow.nodes[point.node].everyClue;
        final presented = [
          ...found.where((clue) => answering.contains(clue.id)),
          if (every) ...found.where((clue) => !answering.contains(clue.id)),
          if (!every) ?found.where((clue) => !answering.contains(clue.id)).firstOrNull,
        ];
        return [
          for (final clue in presented)
            _Answer(RouteStep.present(place, clue.id), result: ItemResult.present(item, clue)),
          if (timeoutMs != null) _Answer(RouteStep.timeout(place), result: const ItemResult.evidenceTimeout()),
        ];
      case ChoiceItemType():
        return [
          for (final choice in item.availableChoices)
            _Answer(
              RouteStep.choice(place, choice.index, choice.text),
              result: ItemResult.choice(item.variable, choice),
            ),
        ];
      case InputItemType():
        return _inputAnswers(point.node, item, place);
      case CustomItemType():
        return _customAnswers(point.node, item, place);
      default:
        return const [];
    }
  }

  /// A blank answer, each string the story compares the variable with, and one more (PRD 10.3).
  List<_Answer> _inputAnswers(int node, InputItemType item, String place) {
    final literals = flow.nodes[node].inputLiterals;
    if (flow.nodes[node].unlistedInput) _unlistedInputs.add(node);
    final answers = <String, _Answer>{};
    if (item.accepts("")) {
      final blank = item.defaultValue ?? "";
      answers[blank] = _Answer(
        RouteStep.input(place, blank, blank: true),
        result: ItemResult.input(item.variable, blank, defaulted: true),
      );
    }
    for (final literal in literals.toList()..sort()) {
      if (literal != literal.trim() || !item.accepts(literal) || answers.containsKey(literal)) continue;
      answers[literal] = _Answer(RouteStep.input(place, literal), result: ItemResult.input(item.variable, literal));
    }
    final length = (item.minLength ?? 1) < 1 ? 1 : (item.minLength ?? 1);
    final candidates = [
      for (final letter in item.keyboard == InputKeyboard.digits ? "0123456789".split("") : ["x", "z", "q", "a"])
        letter * length,
      if (item.keyboard == InputKeyboard.digits) "1234567890".padRight(length, "0").substring(0, length),
    ];
    final wrong = candidates.where((text) => item.accepts(text) && !answers.containsKey(text)).firstOrNull;
    if (wrong == null) {
      _noWrongAnswer.add(node);
    } else {
      answers[wrong] = _Answer(RouteStep.input(place, wrong), result: ItemResult.input(item.variable, wrong));
    }
    return answers.values.toList();
  }

  /// Each outcome value and each sample, in story order, or no result for a step without a variable (PRD 10.6).
  List<_Answer> _customAnswers(int node, CustomItemType item, String place) {
    if (item.variable == null) return [_Answer(RouteStep.custom(place, null), result: const ItemResult.custom())];
    final results = <Object?>[];
    for (final value in item.declaredResults) {
      if (!CustomItemType.isResult(value) || results.any((kept) => CustomItemType.sameResult(kept, value))) continue;
      results.add(value);
    }
    if (flow.nodes[node].unlistedCustom || results.isEmpty) _unlistedCustom.add(node);
    if (item.fallback != null && !item.samples.any(CustomItemType.isResult)) _unsampledFallbacks.add(node);
    return [for (final value in results) _Answer(RouteStep.custom(place, value), result: ItemResult.custom(value))];
  }

  /// Plays [answer] at [point] on a copy of its engine, with [script] for the rolls, to the next decision.
  Future<void> _play(_Point point, _Answer answer, List<int> script) async {
    final engine = point.engine!.fork();
    _rolls.reset(script);
    _engine = engine;
    _from = point;
    _answer = answer.step;
    _lastPlayed = point.node;
    _novel = false;
    _lastHangUp = null;
    _markMemory(engine.meta);
    ItemResult? result = answer.result;
    try {
      if (answer.hangUp) await engine.hangUp(declined: answer.declined);
      for (var steps = 0; steps < options.maxSteps; steps++) {
        final item = await engine.nextOrPause(prevResult: result, stopAtScene: rings);
        result = null;
        _afterItem(engine);
        if (_stopped) return;
        if (item == null) {
          final key = engine.currentConversation!.key;
          _hangUpPoint(engine, flow.nodeAt(key, engine.dialogIndex)!, declined: true);
          continue;
        }
        if (item is EndingItemType) {
          if (_record(_endings, item.endingId)) {
            if (_endings.length == _endingIds.length) _allEndingsAt ??= _watch.elapsed;
            _checkGoals();
          }
          return;
        }
        if (item is ChoiceItemType || item is InputItemType || item is CustomItemType) {
          _decision(engine, item);
          return;
        }
        final scene = engine.currentScene;
        if (scene != null && scene.mode == SceneMode.call && scene.hangUp != null) {
          _hangUpPoint(engine, _lastPlayed, declined: false);
        }
      }
      _stop(engine.currentConversation?.key ?? "?", "${options.maxSteps} items without a decision or an ending");
    } on EndOfStoryException catch (error) {
      if (_memoryMoved(engine.meta)) {
        _markMemory(engine.meta);
        _offerRun(engine.meta, _memory, RouteRun.quitAtStop);
      }
      _stop(error.conversationKey, null);
    } on Exception catch (error) {
      _stop(engine.currentConversation?.key ?? "?", "$error");
    } on Error catch (error) {
      _stop(engine.currentConversation?.key ?? "?", "$error");
    }
  }

  void _stop(String conversation, String? error) {
    final key = "$conversation|$error";
    if (_stops.containsKey(key)) return;
    _stops[key] = CoverageStop(conversation, _routeHere(), error: error);
  }

  /// After each item the story delivers: clues found, and memory earned.
  void _afterItem(RealFsseEngine engine) {
    for (var i = _unfound.length - 1; i >= 0; i--) {
      final clue = clues[_unfound[i]];
      if (engine.dataMap[clue.variable] != true) continue;
      if (_record(_clues, clue.id)) _checkGoals();
      if (_from!.run.depth == 1) _unfound.removeAt(i);
    }
    if (_memoryMoved(engine.meta)) {
      _markMemory(engine.meta);
      _offerRun(engine.meta, _memory, flow.nodes[_lastPlayed].place);
    }
  }

  /// Keeps the route to [id] when it is the first, or on a shorter chain of runs than the one kept, since runs
  /// take turns and a later run can get somewhere first. Returns whether [id] is new.
  bool _record(Map<String, (int, CoverageRoute)> found, String id) {
    final depth = _from!.run.depth;
    final kept = found[id];
    if (kept != null && kept.$1 <= depth) return false;
    found[id] = (depth, _routeHere());
    return kept == null;
  }

  void _checkGoals() {
    if (_endings.length + _clues.length + _gallery.length < _goals) return;
    _everythingAt ??= _watch.elapsed;
    if (options.quick) _stopped = true;
  }

  /// Notes the value of each name in every 16th new point's key. A name with many values keeps points apart, and
  /// is what the state cap hint names.
  void _sampleKey(String key) {
    if (_newPoints++ % 16 != 0) return;
    for (final part in key.split("|").skip(1)) {
      final equals = part.indexOf("=");
      if (equals < 0) continue;
      final values = _variety.putIfAbsent(part.substring(0, equals), () => {});
      if (values.length < 10000) values.add(part.substring(equals + 1));
    }
  }

  /// The names with the most values seen, most first, when the state cap was hit (PRD §14).
  List<String> _capHint() {
    if (!_capHit) return const [];
    final names = [
      for (final MapEntry(:key, :value) in _variety.entries)
        if (key != "hangup" && value.length > 1) (key == "m" ? "cross-run memory" : key, value.length),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final (name, count) in names.take(5)) "$name ($count values)"];
  }

  void _decision(RealFsseEngine engine, ItemType item) {
    final node = _lastPlayed;
    final key = _keyOf("", node, flow.atPrompt[node] ?? const {}, engine, _promptParts);
    if (!_seen.visit(key, _from!.run.depth)) return;
    _sampleKey(key);
    if (item is ChoiceItemType && item is! EvidenceItemType) _observeOptions(node, item, engine);
    final point = _Point(
      engine,
      item,
      _Kind.prompt,
      node,
      _from!.run,
      parent: _from,
      step: _answer,
      rolls: _rollSteps(),
    );
    (_novel ? point.run.fresh : point.run.work).add(point);
  }

  /// A place the player could end the call: after a line of a call with a `hangup` target, or as it rings. Tried
  /// when the state at the hang-up target changed since the last one (PRD 10.1).
  void _hangUpPoint(RealFsseEngine engine, int node, {required bool declined}) {
    final target = flow.resolve(engine.currentConversation!.key, engine.currentScene!.hangUp!);
    if (target == null) return;
    final key = _keyOf("h", target, flow.into[target] ?? const {}, engine, _targetParts);
    if (key == _lastHangUp) return;
    _lastHangUp = key;
    if (!_seen.visit(key, _from!.run.depth)) return;
    _sampleKey(key);
    final point = _Point(
      engine.fork(),
      null,
      declined ? _Kind.decline : _Kind.hangUp,
      node,
      _from!.run,
      parent: _from,
      step: _answer,
      rolls: _rollSteps(),
    );
    (_novel ? point.run.fresh : point.run.work).add(point);
  }

  List<RouteStep> _rollSteps() => [for (final roll in _rolls.drawn) RouteStep.roll(roll.value, roll.max)];

  /// The decisions of the play in progress, from the start of its run.
  List<RouteStep> _stepsHere() => [..._from!.steps(), ?_answer, ..._rollSteps()];

  CoverageRoute _routeHere() => CoverageRoute([..._from!.run.prefix, RouteRun(_stepsHere())]);

  // Tracing ----------------------------------------------------------------------------------------------------

  void _trace(String key, int index, ItemPass pass, int? option) {
    final node = flow.base[key]! + index;
    final at = node * Slot.slots;
    _reached[at + Slot.arrived] = 1;
    switch (pass) {
      case ItemPass.skipped:
        _reached[at + Slot.skipped] = 1;
        if (_reached[at + Slot.played] == 0) {
          final flowNode = flow.nodes[node];
          _observe(at + Slot.played, flowNode.condition);
          // A CHOICE with nothing to show: what its options read.
          if (flowNode.type == "CHOICE" && flowNode.json!["source"] == null) {
            for (final (index, raw) in (flowNode.json!["choices"] as List? ?? const []).indexed) {
              _observe(at + Slot.slotIndex + index, (raw as Map)["condition"] as String?);
            }
          }
        }
      case ItemPass.played:
        _lastPlayed = node;
        if (_reached[at + Slot.played] == 0) {
          _reached[at + Slot.played] = 1;
          _novel = true;
        }
        for (final id in flow.nodes[node].unlocks) {
          if (_record(_gallery, id)) _checkGoals();
        }
      case ItemPass.branch:
        _reached[at + Slot.played] = 1;
        _reached[at + (option! < 0 ? Slot.branchFallback : Slot.slotIndex + option)] = 1;
        final branches = flow.nodes[node].json!["branches"] as List? ?? const [];
        for (final (route, raw) in branches.indexed) {
          final site = at + Slot.slotIndex + route;
          if (route == option || _reached[site] == 1) continue;
          final condition = (raw as Map)["condition"] as String?;
          _observe(site, condition);
          if (route > option && option >= 0 && !_shadowed.contains(site) && _holds(condition)) _shadowed.add(site);
        }
      case ItemPass.option || ItemPass.response:
        if (option! < Slot.slots - Slot.slotIndex) _reached[at + Slot.slotIndex + option] = 1;
      case ItemPass.retry:
        _reached[at + Slot.retry] = 1;
      case ItemPass.fallback:
        _reached[at + Slot.fallback] = 1;
      case ItemPass.timeout:
        _reached[at + Slot.timeout] = 1;
    }
  }

  /// Options a `CHOICE` doesn't show: what their conditions read.
  void _observeOptions(int node, ChoiceItemType item, RealFsseEngine engine) {
    final shown = {for (final choice in item.availableChoices) choice.index};
    final options = flow.nodes[node].json!["choices"] as List? ?? const [];
    for (final (index, raw) in options.indexed) {
      final site = FlowAnalysis.site(node, Slot.slotIndex + index);
      if (!shown.contains(index) && _reached[site] == 0) _observe(site, (raw as Map)["condition"] as String?);
    }
  }

  /// Whether [condition] holds in the play in progress. False when it can't be evaluated.
  bool _holds(String? condition) {
    final engine = _engine;
    if (engine == null) return false;
    try {
      return const ConditionEvaluator().evaluate(condition, engine.state);
    } on Object {
      return false;
    }
  }

  void _observe(int site, String? condition) {
    if (condition == null) return;
    final engine = _engine;
    if (engine == null) return;
    final seen = _observed.putIfAbsent(site, () => {});
    for (final name in ConditionEvaluator.variablesOf(condition)) {
      seen.putIfAbsent(name, _Seen.new).add(engine.state[name]);
    }
  }

  // Report -----------------------------------------------------------------------------------------------------

  bool _played(int node) => _reached[node * Slot.slots + Slot.played] == 1;

  bool _arrived(int node) => _reached[node * Slot.slots + Slot.arrived] == 1;

  bool _taken(int node, int slot) => _reached[FlowAnalysis.site(node, slot)] == 1;

  CoveragePlace _place(int node) {
    final flowNode = flow.nodes[node];
    return CoveragePlace(flowNode.key, flowNode.index, label: flowNode.label);
  }

  CoverageReport _report() {
    final finished = !_capHit && !_stopped;
    final everywhere = [
      if (_capHit) "The search stopped at the state cap of ${options.maxStates}.",
      if (_sampled.isNotEmpty) "A random() roll was sampled.",
      if (_untried.isNotEmpty) "The run limit of ${options.runs} left starting memory untried.",
    ];
    // What an input whose answers can't be listed leads to is undetermined, never unreachable (PRD 10.3).
    final afterUnlisted = {for (final input in _unlistedInputs) input: flow.reachableFrom(input)};
    // So is what a custom step's undeclared results or untried fallback lead to (PRD 10.6).
    final afterCustom = {for (final step in _unlistedCustom) step: flow.reachableFrom(step)};
    final afterFallback = {
      for (final step in _unsampledFallbacks)
        step: {
          step,
          for (final edge in flow.nodes[step].post)
            if (edge.slot == Slot.fallback && edge.to != null) ...flow.reachableFrom(edge.to!),
        },
    };

    (CoverageVerdict, List<String>) verdictOf(Iterable<int> nodes) {
      final reasons = [
        ...everywhere,
        for (final MapEntry(key: input, value: after) in afterUnlisted.entries)
          if (nodes.any(after.contains))
            "It can follow the input at ${flow.nodes[input].place}, whose answers the search can't list.",
        for (final MapEntry(key: step, value: after) in afterCustom.entries)
          if (nodes.any(after.contains))
            "It can follow the custom step at ${flow.nodes[step].place}, whose results the search can't list.",
        for (final MapEntry(key: step, value: after) in afterFallback.entries)
          if (!afterCustom.containsKey(step) && nodes.any(after.contains))
            "It can follow the fallback of the custom step at ${flow.nodes[step].place}, which has no sample to try.",
      ];
      return (reasons.isEmpty ? CoverageVerdict.unreachable : CoverageVerdict.undetermined, reasons);
    }

    CoverageEntry goal(String kind, String id, (int, CoverageRoute)? found, List<(int, int)> sources) {
      final place = sources.isEmpty ? null : _place(sources.first.$1);
      if (found != null) {
        return CoverageEntry(kind, id, CoverageVerdict.reached, run: found.$1, route: found.$2, place: place);
      }
      final (verdict, reasons) = verdictOf(sources.map((source) => source.$1));
      return CoverageEntry(kind, id, verdict, reasons: reasons, place: place, blockers: _blockers(sources));
    }

    // Where each ending, gallery item and clue is awarded: a node, and the slot that awards it there.
    final endingSources = <String, List<(int, int)>>{};
    final gallerySources = <String, List<(int, int)>>{};
    final clueSources = <String, List<(int, int)>>{};
    for (final node in flow.nodes) {
      if (node.type == "ENDING" && node.json!["ending_id"] is String) {
        endingSources.putIfAbsent(node.json!["ending_id"] as String, () => []).add((node.id, Slot.played));
      }
      for (final id in node.unlocks) {
        gallerySources.putIfAbsent(id, () => []).add((node.id, Slot.played));
      }
      for (final effect in node.effects) {
        if (effect.variable.startsWith(Clue.variablePrefix)) {
          clueSources.putIfAbsent(effect.variable, () => []).add((node.id, Slot.played));
        }
      }
      for (final edge in [...node.pre, ...node.post]) {
        for (final effect in edge.effects) {
          if (effect.variable.startsWith(Clue.variablePrefix)) {
            clueSources.putIfAbsent(effect.variable, () => []).add((node.id, edge.slot < 0 ? Slot.played : edge.slot));
          }
        }
      }
    }

    final unreached = _stopped ? <CoverageEntry>[] : _unreached(verdictOf);
    return CoverageReport(
      search: CoverageSearch(
        finished: finished,
        stoppedEarly: _stopped,
        stateCapHit: _capHit ? options.maxStates : null,
        capHint: _capHint(),
        points: _seen.length,
        runs: _runs.length,
        maxRuns: options.runs,
        startingMemory: [for (final run in _runs) "${run.depth}: {${run.memory}}"],
        untriedMemory: [for (final memory in _untried.keys) memory.isEmpty ? "no memory" : memory]..sort(),
        sampledRolls: _sampled.toList()..sort(),
        randomLimit: options.randomLimit,
        unlistedInputs: [for (final node in _unlistedInputs) flow.nodes[node].place]..sort(),
        unlistedCustomSteps: [for (final node in _unlistedCustom) flow.nodes[node].place]..sort(),
        unsampledFallbacks: [for (final node in _unsampledFallbacks) flow.nodes[node].place]..sort(),
        noWrongAnswer: [for (final node in _noWrongAnswer) flow.nodes[node].place]..sort(),
        locale: options.locale,
        warnings: flow.warnings.toSet().toList(),
        elapsed: _watch.elapsed,
        allEndingsAt: _allEndingsAt,
        everythingAt: _everythingAt,
      ),
      endings: [
        for (final id in _endingIds.toList()..sort()) goal("ending", id, _endings[id], endingSources[id] ?? []),
      ],
      clues: [for (final clue in clues) goal("clue", clue.id, _clues[clue.id], clueSources[clue.variable] ?? [])],
      gallery: [
        for (final id in _galleryIds.toList()..sort()) goal("gallery", id, _gallery[id], gallerySources[id] ?? []),
      ],
      unreached: unreached,
      stops: _stops.values.toList(),
    );
  }

  /// Conversations, labels, conditional choices and jumps, options, branch routes, evidence outcomes and custom
  /// step outcomes no route reached (PRD 10.2).
  List<CoverageEntry> _unreached((CoverageVerdict, List<String>) Function(Iterable<int>) verdictOf) {
    final result = <CoverageEntry>[];
    void add(String kind, int node, String part, int slot, {String? text}) {
      final (verdict, reasons) = verdictOf([node]);
      result.add(
        CoverageEntry(
          kind,
          "${flow.nodes[node].place} $part".trim(),
          verdict,
          reasons: reasons,
          place: _place(node),
          text: text,
          blockers: _blockers([(node, slot)]),
        ),
      );
    }

    final entered = {
      for (final node in flow.nodes)
        if (node.json != null && _arrived(node.id)) node.key,
    };
    for (final MapEntry(:key, value: first) in flow.base.entries) {
      if (flow.lengths[key]! > 0 && !entered.contains(key)) add("conversation", first, "", Slot.arrived);
    }
    for (final node in flow.nodes) {
      final json = node.json;
      if (json == null || !entered.contains(node.key)) continue;
      if (node.label != null && !_arrived(node.id)) add("label", node.id, "", Slot.arrived);
      final type = node.type;
      if (node.condition != null && _arrived(node.id) && !_played(node.id)) {
        if (type == "CHOICE") add("choice", node.id, "", Slot.played);
        if (type == "JUMP") add("jump", node.id, "", Slot.played);
      }
      if (!_played(node.id)) continue;
      switch (type) {
        case "BRANCH":
          for (final index in Iterable<int>.generate((json["branches"] as List? ?? const []).length)) {
            if (!_taken(node.id, Slot.slotIndex + index)) {
              add("branch", node.id, "branch $index", Slot.slotIndex + index);
            }
          }
          if (json["fallback_target"] != null && !_taken(node.id, Slot.branchFallback)) {
            add("branch", node.id, "fallback", Slot.branchFallback);
          }
        case "CHOICE" when json["source"] == "clues":
          for (final (index, raw) in (json["responses"] as List? ?? const []).indexed) {
            if (!_taken(node.id, Slot.slotIndex + index)) {
              add(
                "response",
                node.id,
                "response $index",
                Slot.slotIndex + index,
                text: (raw as Map)["clue"] as String?,
              );
            }
          }
          if ((json["retries"] as num? ?? 0) > 0 && !_taken(node.id, Slot.retry)) {
            add("retry", node.id, "retry", Slot.retry);
          }
          if (json["fallback"] != null && !_taken(node.id, Slot.fallback)) {
            add("fallback", node.id, "fallback", Slot.fallback);
          }
          if (json["timeout"] != null && json["timeout_ms"] != null && !_taken(node.id, Slot.timeout)) {
            add("timeout", node.id, "timeout", Slot.timeout);
          }
        case "CUSTOM":
          for (final (index, raw) in (json["outcomes"] as List? ?? const []).indexed) {
            if (!_taken(node.id, Slot.slotIndex + index)) {
              add("outcome", node.id, "outcome $index", Slot.slotIndex + index, text: "${(raw as Map)["value"]}");
            }
          }
          if (json["fallback"] != null && !_taken(node.id, Slot.fallback)) {
            add("fallback", node.id, "fallback", Slot.fallback);
          }
        case "CHOICE":
          for (final (index, raw) in (json["choices"] as List? ?? const []).indexed) {
            if (_taken(node.id, Slot.slotIndex + index)) continue;
            final text = (raw as Map)["text"];
            add(
              "option",
              node.id,
              "option $index",
              Slot.slotIndex + index,
              text: text is Map ? "${text.values.first}" : "$text",
            );
          }
      }
    }
    return result;
  }

  /// [slot] of [node] as the report names it.
  String _partOf(int node, int slot) {
    final flowNode = flow.nodes[node];
    return switch (slot) {
      Slot.played || Slot.skipped || Slot.arrived => "condition",
      Slot.branchFallback || Slot.fallback => "fallback",
      Slot.retry => "retry",
      Slot.timeout => "timeout",
      _ when flowNode.type == "BRANCH" => "branch ${slot - Slot.slotIndex}",
      _ when flowNode.json?["source"] == "clues" => "response ${slot - Slot.slotIndex}",
      _ when flowNode.type == "CUSTOM" => "outcome ${slot - Slot.slotIndex}",
      _ => "option ${slot - Slot.slotIndex}",
    };
  }

  /// The condition behind [slot] of [node]: the item's own, or an option's or a branch route's.
  String? _conditionOf(int node, int slot) {
    final json = flow.nodes[node].json;
    if (json == null) return null;
    if (slot == Slot.played || slot == Slot.skipped) return json["condition"] as String?;
    if (slot < Slot.slotIndex || json["source"] == "clues") return null;
    final raw = ((json["choices"] ?? json["branches"]) as List?)?.elementAtOrNull(slot - Slot.slotIndex);
    return raw is Map ? raw["condition"] as String? : null;
  }

  CoverageBlocker _blocker(int node, int slot) {
    final seen = _observed[FlowAnalysis.site(node, slot)] ?? const {};
    final site = FlowAnalysis.site(node, slot);
    final shadowed = _shadowed.contains(site) || (slot == Slot.branchFallback && _played(node));
    return CoverageBlocker(
      _place(node),
      _partOf(node, slot),
      condition: _conditionOf(node, slot),
      shadowed: shadowed,
      seen: {for (final MapEntry(:key, :value) in seen.entries) key: value.describe(key)},
    );
  }

  /// Where each variable is set: a node, and the [Slot] of the edge that sets it, or -1 for the item's own effects.
  late final Map<String, List<(int, int)>> _writers = () {
    final writers = <String, List<(int, int)>>{};
    for (final node in flow.nodes) {
      for (final effect in node.effects) {
        writers.putIfAbsent(effect.variable, () => []).add((node.id, -1));
      }
      for (final edge in [...node.pre, ...node.post]) {
        for (final variable in {...edge.kills, for (final effect in edge.effects) effect.variable}) {
          writers.putIfAbsent(variable, () => []).add((node.id, edge.slot));
        }
      }
    }
    return writers;
  }();

  /// The conditions that kept the search from [sources], each a node and the [Slot] there that awards the thing
  /// (PRD 10.2). Walks back over what no route played to the first places a route got to but went no further:
  /// an item whose condition never held, a `CHOICE` that never had an option to show, or an option, route or
  /// outcome never taken.
  List<CoverageBlocker> _blockers(Iterable<(int, int)> sources) {
    final found = <(int, int), CoverageBlocker>{};
    void add(int node, int slot) => found.putIfAbsent((node, slot), () => _blocker(node, slot));
    final visited = <int>{};
    final work = <int>[];
    void visit(int node) {
      if (visited.add(node)) work.add(node);
    }

    for (final (node, slot) in sources) {
      if (!_played(node)) {
        visit(node);
      } else if (slot != Slot.played && slot != Slot.arrived && !_taken(node, slot)) {
        add(node, slot);
      }
    }
    final followed = <String>{};
    var checked = 0;
    while (found.length < 5) {
      if (work.isEmpty) {
        // A condition that never held: follow what it reads back to where the value is set, through options,
        // routes and items no route took.
        if (checked >= found.length) break;
        final blocker = found.values.elementAt(checked++);
        final condition = blocker.condition;
        if (condition == null || blocker.shadowed) continue;
        for (final variable in ConditionEvaluator.variablesOf(condition)) {
          if (!followed.add(variable)) continue;
          for (final (writer, slot) in _writers[variable] ?? const <(int, int)>[]) {
            if (!_played(writer)) {
              visit(writer);
            } else if (slot >= 0 && !_taken(writer, slot)) {
              add(writer, slot);
            }
          }
        }
        continue;
      }
      final node = work.removeLast();
      final flowNode = flow.nodes[node];
      if (_arrived(node)) {
        // The story got here but never played it.
        if (flowNode.condition != null) {
          add(node, Slot.played);
        } else if (flowNode.type == "CHOICE") {
          for (final (index, raw) in (flowNode.json!["choices"] as List? ?? const []).indexed) {
            if ((raw as Map)["condition"] != null) add(node, Slot.slotIndex + index);
          }
        }
        continue;
      }
      for (final pred in flow.preds[node] ?? const <int>{}) {
        if (!_played(pred)) {
          visit(pred);
          continue;
        }
        for (final edge in [...flow.nodes[pred].pre, ...flow.nodes[pred].post]) {
          if (edge.to == node && edge.slot >= 0 && !_taken(pred, edge.slot)) add(pred, edge.slot);
        }
      }
    }
    return found.values.toList();
  }
}
