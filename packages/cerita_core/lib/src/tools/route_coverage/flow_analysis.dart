import 'dart:collection';

import '../../data/clue.dart';
import '../../data/conversation.dart';
import '../../data/effect.dart';
import '../../data/items/custom.dart';
import '../../state/story_state.dart';
import '../../utils/condition_evaluator.dart';
import '../../utils/var_replacer.dart';

/// What a point can still tell apart about one variable (authoring tools §6.5): its exact value, or for a counter
/// only which side of each cut it is on. Two counter values between the same cuts are the same.
class Fact {
  /// Sorted cut points: a value `v` falls on the high side of cut `c` when `v >= c`. Null compares exactly.
  final List<int>? cuts;

  const Fact.exact() : cuts = null;

  Fact.cuts(Iterable<int> cuts) : cuts = (cuts.toSet().toList()..sort());

  bool get exact => cuts == null;

  Fact join(Fact other) => exact || other.exact ? const Fact.exact() : Fact.cuts([...cuts!, ...other.cuts!]);

  /// The cuts before an `add` of [delta]: `>= 10` after `add 3` is `>= 7` before it.
  Fact shift(int delta) => exact ? this : Fact.cuts(cuts!.map((cut) => cut - delta));

  /// The class [value] falls in, as text for a point's key.
  String classOf(Object? value) {
    if (exact || (value != null && value is! num)) return _exactly(value);
    final number = (value as num?) ?? 0; // Unset compares as 0 against numbers.
    var side = 0;
    for (final cut in cuts!) {
      if (number >= cut) side++;
    }
    return "$side";
  }

  static String _exactly(Object? value) => switch (value) {
    null => "-",
    String text => "'$text",
    bool flag => flag ? "T" : "F",
    _ => "#$value",
  };

  @override
  bool operator ==(Object other) =>
      other is Fact &&
      (exact
          ? other.exact
          : !other.exact &&
                cuts!.length == other.cuts!.length &&
                Iterable.generate(cuts!.length).every((i) => cuts![i] == other.cuts![i]));

  @override
  int get hashCode => exact ? -1 : Object.hashAll(cuts!);

  @override
  String toString() => exact ? "exact" : "cuts $cuts";
}

/// Variable name to what a point can tell apart about it. Besides story variables, a name can be:
/// `once:<conversation_key>#<index>#<option>` (a `once` option used), `tries:<conversation_key>#<index>` (an
/// evidence question's retries used) or `any:<node>` (whether any clue that doesn't answer that question is found).
typedef Facts = Map<String, Fact>;

/// What happened at an item, as a slot of [FlowAnalysis.site]. Options, routes and responses take [slotIndex] on.
abstract final class Slot {
  static const played = 0;
  static const arrived = 1;
  static const skipped = 2;
  static const branchFallback = 3;
  static const retry = 4;
  static const fallback = 5;
  static const timeout = 6;
  static const slotIndex = 16;

  /// Slots per item: the most options an item can have tracked is `slots - slotIndex`.
  static const slots = 256;
}

/// A way out of an item: what it applies and what must hold to take it.
class FlowEdge {
  /// Applied in order on the way.
  final List<Effect> effects;

  /// Variables the answer overwrites before [effects]: a choice's, an input's or an evidence question's variable.
  final Set<String> kills;

  /// Variables the overwritten value is read from: `{{NAME}}` in an option's `value` or an input's `default_value`.
  final Set<String> killReads;

  /// The node it leads to. Null ends the story there: an ending, or a target that doesn't exist.
  final int? to;

  /// Conditions that hold whenever the story takes it.
  final List<String> guards;

  /// The [Slot] of the item that taking it records, or -1.
  final int slot;

  const FlowEdge(
    this.to, {
    this.effects = const [],
    this.kills = const {},
    this.killReads = const {},
    this.guards = const [],
    this.slot = -1,
  });
}

/// One item of a conversation, or the end of one ([json] null).
class FlowNode {
  final int id;
  final String key;
  final int index;
  final Map<String, dynamic>? json;

  /// Taken without the item's effects: its condition was false, a `CHOICE` had nothing to show, or an evidence
  /// question had no clue to present.
  final List<FlowEdge> pre = [];

  /// Taken after the item's effects: the next item, a jump, an option, a route or an evidence outcome.
  final List<FlowEdge> post = [];

  /// What the item's own condition reads, when it decides a route, an effect or a reward.
  Facts conditionReads = {};

  /// What the item reads after its effects: option, route and evidence conditions.
  Facts postReads = {};

  /// The item's condition, when it decides a route, an effect or a reward, and the conditions read after its
  /// effects. Read into [conditionReads] and [postReads] once every effect is known.
  String? _condition;
  final List<String> _postConditions = [];

  /// The item's effects, applied before [post].
  List<Effect> effects = const [];

  /// Gallery items it awards when it plays.
  Set<String> unlocks = const {};

  /// A prompt the player answers: a `CHOICE`, an evidence question, an `INPUT` or a `CUSTOM` step.
  bool prompt = false;

  /// An evidence question whose variable the story reads in a way that tells apart clues without a response:
  /// each found clue is presented, not one.
  bool everyClue = false;

  /// An `INPUT` whose variable the story reads in a way its answers can't be shown to cover (PRD 10.3).
  bool unlistedInput = false;

  /// Strings the story compares an `INPUT`'s variable with.
  Set<String> inputLiterals = const {};

  /// A `CUSTOM` step whose variable the story reads in a way its declared results can't be shown to cover: compared
  /// with an undeclared value or another variable, or copied by an effect (PRD 10.6).
  bool unlistedCustom = false;

  FlowNode(this.id, this.key, this.index, this.json);

  String? get type => json?["type"] as String?;

  String? get condition => json?["condition"] as String?;

  String? get label => json?["id"] as String?;

  String get place => "$key#$index";

  @override
  String toString() => "$place ${type ?? "end"}";
}

/// The static pass route coverage runs before its search (authoring tools §6.5). For each item it works out what
/// the story can still tell apart from there, so the search can merge points whose futures can't differ (PRD D3).
class FlowAnalysis {
  final List<FlowNode> nodes = [];

  /// First node id of each conversation. Its end node is `base + length`.
  final Map<String, int> base = {};

  /// Item count of each conversation.
  final Map<String, int> lengths = {};

  final Map<(String, String), int> _labels = {};

  /// Variable names of every clue, in `clues.json` order.
  final List<String> clueVariables;

  /// Each `any:<node>` group's clue variables.
  final Map<String, Set<String>> anyGroups = {};

  /// What each node can still tell apart when the story arrives at it.
  final Map<int, Facts> into = {};

  /// What each node can still tell apart after its effects: for a prompt, while it waits for its answer.
  final Map<int, Facts> atPrompt = {};

  /// Lowest and highest value of each counter when the story arrives at a node, and after its effects.
  final Map<int, Map<String, (double, double)>> rangeIn = {}, rangePost = {};

  /// Nodes inside a loop of the graph.
  final Set<int> looped = {};

  /// Nodes that lead to each node.
  final Map<int, Set<int>> preds = {};

  /// Variables that can hold a number other than a whole one. They are always compared exactly.
  final Set<String> _fractional = {};

  /// Problems with the story found on the way, like a target that doesn't exist.
  final List<String> warnings = [];

  /// Every condition and `expr` of the story, with whether it decides a route, an effect or a reward.
  final List<String> _expressions = [];

  /// Variables an `expr` reads: it copies or computes from them.
  final Set<String> _exprReads = {};

  /// Interpolated `{{NAME}}` in option values and input default values, by the variable they are stored in.
  final Map<String, Set<String>> _interpolated = {};

  FlowAnalysis._(this.clueVariables);

  /// Analyses [conversations], whose clues are [clues].
  factory FlowAnalysis(List<Conversation> conversations, ClueCatalog clues) {
    final analysis = FlowAnalysis._([for (final clue in clues.clues) clue.variable]);
    analysis._load(conversations);
    analysis._build();
    analysis._findLoops();
    analysis._ranges();
    analysis._solve();
    return analysis;
  }

  /// The node at [index] of conversation [key], or its end node at its length. Null when there is none.
  int? nodeAt(String key, int index) {
    final first = base[key];
    if (first == null || index < 0 || index > lengths[key]!) return null;
    return first + index;
  }

  /// The node New game starts at.
  int get start => base[Conversation.indexKey]!;

  /// The code of [slot] at [node], for a reached-set of size `nodes.length * Slot.slots`.
  static int site(int node, int slot) => node * Slot.slots + slot;

  /// Memory the story reads somewhere: `meta.flag.*`, `meta.ending.*` and `persistent.*` names (PRD D4).
  late final Set<String> memoryRead = {
    for (final facts in [...into.values, ...atPrompt.values])
      for (final name in facts.keys)
        if (StoryState.isMeta(name) || StoryState.isPersistent(name)) name,
  };

  void _load(List<Conversation> conversations) {
    for (final conversation in conversations) {
      base[conversation.key] = nodes.length;
      lengths[conversation.key] = conversation.conversations.length;
      for (final (index, item) in conversation.conversations.indexed) {
        nodes.add(FlowNode(nodes.length, conversation.key, index, item.json));
        if (item.id case final label?) _labels[(conversation.key, label)] = index;
      }
      nodes.add(FlowNode(nodes.length, conversation.key, conversation.conversations.length, null));
    }
  }

  /// The node [target] leads to from conversation [from]: `conv`, `#label` or `conv#label`.
  int? resolve(String from, String target) {
    final hash = target.indexOf("#");
    final key = hash < 0 ? target : target.substring(0, hash);
    final conversation = key.isEmpty ? from : key;
    final first = base[conversation];
    if (first == null) {
      warnings.add("No conversation '$conversation' for target '$target' in '$from'");
      return null;
    }
    if (hash < 0) return first;
    final index = _labels[(conversation, target.substring(hash + 1))];
    if (index == null) warnings.add("No label for target '$target' in '$from'");
    return index == null ? null : first + index;
  }

  static List<Effect> _effects(Object? json) => Effect.listFromJson(json);

  static Set<String> _interpolatedIn(Object? value) =>
      value is String ? {for (final match in variablePattern.allMatches(value)) match[1]!} : const {};

  void _build() {
    final calls = <int>[];
    final returns = <FlowNode>[];
    for (final node in nodes) {
      final json = node.json;
      final next = node.id + 1;
      if (json == null) {
        returns.add(node); // A conversation that runs out goes back to its caller.
        continue;
      }
      final type = node.type;
      final condition = node.condition;
      final effects = node.effects = _effects(json["effects"]);
      _noteEffects(effects);
      final unlocks = node.unlocks = {
        if (type == "MEDIA" && json["unlock_id"] is String) json["unlock_id"] as String,
        if (type == "STAGE")
          for (final action in json["actions"] as List? ?? const [])
            if (action is Map && action["action"] == "cg" && action["unlock_id"] is String && action["image"] != null)
              action["unlock_id"] as String,
      };
      // A plain line's condition only picks which text shows, so it can't change a route.
      final plain =
          const {"TEXT", "NARRATION", "WAIT", "STAGE", "MEDIA"}.contains(type) && effects.isEmpty && unlocks.isEmpty;
      if (condition != null) {
        _expressions.add(condition);
        if (!plain) node._condition = condition;
        node.pre.add(FlowEdge(next, slot: Slot.skipped));
      }
      List<String> guard(String? extra) => [?extra];
      switch (type) {
        case "ENDING":
          break;
        case "JUMP" || "CALL":
          node.post.add(FlowEdge(_target(node, json["target"])));
          if (type == "CALL") calls.add(next);
        case "RETURN":
          returns.add(node);
        case "BRANCH":
          for (final (index, raw) in (json["branches"] as List? ?? const []).indexed) {
            final branch = raw as Map;
            final routeCondition = branch["condition"] as String?;
            if (routeCondition != null) {
              _expressions.add(routeCondition);
              node._postConditions.add(routeCondition);
            }
            node.post.add(
              FlowEdge(_target(node, branch["target"]), guards: guard(routeCondition), slot: Slot.slotIndex + index),
            );
          }
          final fallback = json["fallback_target"] as String?;
          node.post.add(FlowEdge(fallback == null ? next : _target(node, fallback), slot: Slot.branchFallback));
        case "CHOICE" when json["source"] == "clues":
          _evidence(node, json, next);
        case "CHOICE":
          node.prompt = true;
          final variable = json["variable"] as String?;
          // Nothing to show: the item is skipped, with its effects when a roll decided that.
          node.pre.add(FlowEdge(next));
          if (effects.isNotEmpty) node.pre.add(FlowEdge(next, effects: effects));
          for (final (index, raw) in (json["choices"] as List? ?? const []).indexed) {
            final option = raw as Map;
            final optionCondition = option["condition"] as String?;
            if (optionCondition != null) {
              _expressions.add(optionCondition);
              node._postConditions.add(optionCondition);
            }
            if (option["once"] == true) node.postReads["once:${node.place}#$index"] = const Fact.exact();
            final optionEffects = _effects(option["effects"]);
            _noteEffects(optionEffects);
            final value = option["value"];
            if (variable != null) {
              if (value is num && value is! int) _fractional.add(variable);
              _interpolated.putIfAbsent(variable, () => {}).addAll(_interpolatedIn(value));
            }
            node.post.add(
              FlowEdge(
                _target(node, option["target"]) ?? (option["target"] == null ? next : null),
                effects: optionEffects,
                kills: {?variable},
                killReads: _interpolatedIn(value),
                guards: guard(optionCondition),
                slot: Slot.slotIndex + index,
              ),
            );
          }
        case "INPUT":
          node.prompt = true;
          final variable = json["variable"] as String;
          final defaultValue = json["default_value"];
          final reads = {
            if (defaultValue is Map)
              for (final text in defaultValue.values) ..._interpolatedIn(text)
            else
              ..._interpolatedIn(defaultValue),
          };
          _interpolated.putIfAbsent(variable, () => {}).addAll(reads);
          node.post.add(FlowEdge(next, kills: {variable}, killReads: reads));
        case "CUSTOM":
          _custom(node, json, next);
        default:
          node.post.add(FlowEdge(next));
      }
    }
    // A RETURN, or a conversation that runs out, goes back to after any CALL: more than needed, never less.
    for (final node in returns) {
      for (final after in calls) {
        node.post.add(FlowEdge(after));
      }
    }
    for (final node in nodes) {
      for (final edge in [...node.pre, ...node.post]) {
        if (edge.to != null) preds.putIfAbsent(edge.to!, () => {}).add(node.id);
      }
      // Now that every effect is known, so is which counters can hold a fraction.
      if (node._condition case final condition?) node.conditionReads = _reads(condition);
      for (final condition in node._postConditions) {
        _join(node.postReads, _reads(condition));
      }
    }
    _readAnswers();
  }

  int? _target(FlowNode node, Object? target) => target is String ? resolve(node.key, target) : null;

  void _evidence(FlowNode node, Map<String, dynamic> json, int next) {
    node.prompt = true;
    final variable = json["variable"] as String?;
    final kills = {?variable};
    final responses = [for (final raw in json["responses"] as List? ?? const []) raw as Map];
    final answering = {for (final response in responses) "${Clue.variablePrefix}${response["clue"]}"};
    final group = "any:${node.id}";
    anyGroups[group] = {
      for (final clue in clueVariables)
        if (!answering.contains(clue)) clue,
    };
    node.postReads = {
      for (final clue in answering) clue: const Fact.exact(),
      group: const Fact.exact(),
      "tries:${node.place}": const Fact.exact(),
    };
    FlowEdge outcome(Map? json, int? fallbackTo, int slot, {Set<String> kills = const {}}) {
      final effects = _effects(json?["effects"]);
      _noteEffects(effects);
      final target = json?["target"];
      return FlowEdge(
        target is String ? _target(node, target) : fallbackTo,
        effects: effects,
        kills: kills,
        slot: slot,
      );
    }

    final fallback = json["fallback"] as Map?;
    // No clue found: the fallback plays without the question's effects.
    node.pre.add(outcome(fallback, next, Slot.fallback));
    for (final (index, response) in responses.indexed) {
      node.post.add(outcome(response, next, Slot.slotIndex + index, kills: kills));
    }
    // A retry without a target asks again, from the question's condition and effects on.
    node.post.add(outcome(json["retry"] as Map?, node.id, Slot.retry, kills: kills));
    node.post.add(outcome(fallback, next, Slot.fallback, kills: kills));
    if (json["timeout_ms"] != null) {
      final timeout = json["timeout"] as Map?;
      node.post.add(outcome(timeout ?? fallback, next, timeout == null ? Slot.fallback : Slot.timeout));
    }
  }

  /// One edge per outcome and one for the fallback, which a result matching no outcome takes. With no fallback
  /// such a result carries on after the step.
  void _custom(FlowNode node, Map<String, dynamic> json, int next) {
    node.prompt = true;
    final variable = json["variable"] as String?;
    final kills = {?variable};
    FlowEdge outcome(Map? json, int slot) {
      final effects = _effects(json?["effects"]);
      _noteEffects(effects);
      final target = json?["target"];
      return FlowEdge(target is String ? _target(node, target) : next, effects: effects, kills: kills, slot: slot);
    }

    final outcomes = [for (final raw in json["outcomes"] as List? ?? const []) raw as Map];
    for (final (index, raw) in outcomes.indexed) {
      node.post.add(outcome(raw, Slot.slotIndex + index));
    }
    node.post.add(outcome(json["fallback"] as Map?, Slot.fallback));
    if (variable != null &&
        [
          for (final raw in outcomes) raw["value"],
          ...json["samples"] as List? ?? const [],
        ].any((value) => value is num && value is! int)) {
      _fractional.add(variable);
    }
  }

  void _noteEffects(List<Effect> effects) {
    for (final effect in effects) {
      if (effect.expr case final expr?) {
        _expressions.add(expr);
        _exprReads.addAll(ConditionEvaluator.variablesOf(expr));
        if (effect.op != EffectOp.metaSet) _fractional.add(effect.variable);
      } else if (effect.value is num && effect.value is! int) {
        _fractional.add(effect.variable);
      }
    }
  }

  /// Marks the evidence questions, inputs and custom steps whose variable the story reads in ways the search can't
  /// list answers for, and collects the strings inputs are compared with (PRD 10.1, 10.3, 10.6).
  void _readAnswers() {
    final uses = <String, List<VariableUse>>{};
    final opaque = <String>{..._exprReads};
    for (final expression in _expressions) {
      final found = ConditionEvaluator.usesOf(expression);
      if (found == null) {
        opaque.addAll(ConditionEvaluator.variablesOf(expression));
        continue;
      }
      for (final use in found) {
        uses.putIfAbsent(use.variable, () => []).add(use);
      }
    }
    for (final reads in _interpolated.values) {
      opaque.addAll(reads);
    }
    for (final node in nodes) {
      final json = node.json;
      if (json == null || !node.prompt) continue;
      final variable = json["variable"] as String?;
      if (variable == null) continue;
      final found = uses[variable] ?? const [];
      if (node.type == "INPUT") {
        node.inputLiterals = {
          for (final use in found)
            if ((use.op == "==" || use.op == "!=") && use.literal is String) use.literal as String,
        };
        node.unlistedInput =
            opaque.contains(variable) ||
            found.any((use) => !use.asBoolean && !((use.op == "==" || use.op == "!=") && use.literal is String));
      } else if (node.type == "CUSTOM") {
        final declared = [
          for (final raw in json["outcomes"] as List? ?? const []) (raw as Map)["value"],
          ...json["samples"] as List? ?? const [],
        ];
        node.unlistedCustom =
            opaque.contains(variable) ||
            found.any(
              (use) =>
                  !use.asBoolean &&
                  !((use.op == "==" || use.op == "!=") &&
                      declared.any((value) => CustomItemType.sameResult(value, use.literal))),
            );
      } else if (json["source"] == "clues") {
        final others = {for (final clue in anyGroups["any:${node.id}"]!) clue.substring(Clue.variablePrefix.length)};
        node.everyClue =
            opaque.contains(variable) ||
            found.any(
              (use) =>
                  !use.asBoolean &&
                  !((use.op == "==" || use.op == "!=") && use.literal is String && !others.contains(use.literal)),
            );
        if (node.everyClue) {
          node.postReads.remove("any:${node.id}");
          for (final clue in clueVariables) {
            node.postReads[clue] = const Fact.exact();
          }
          anyGroups.remove("any:${node.id}");
        }
      }
    }
  }

  /// What [condition] reads: cuts for a whole-number variable compared only as `variable op number`, exact
  /// otherwise.
  Facts _reads(String condition) {
    final uses = ConditionEvaluator.usesOf(condition);
    if (uses == null) return {for (final name in ConditionEvaluator.variablesOf(condition)) name: const Fact.exact()};
    final cuts = <String, Set<int>?>{};
    for (final use in uses) {
      final literal = use.literal;
      final name = use.variable;
      if (!cuts.containsKey(name)) cuts[name] = {};
      final found = cuts[name];
      if (found == null) continue;
      if (use.op == null || literal is! int || _fractional.contains(name) || StoryState.isMeta(name)) {
        cuts[name] = null;
        continue;
      }
      switch (use.op) {
        case ">=" || "<":
          found.add(literal);
        case ">" || "<=":
          found.add(literal + 1);
        default:
          found.addAll([literal, literal + 1]);
      }
    }
    return {
      for (final MapEntry(:key, :value) in cuts.entries) key: value == null ? const Fact.exact() : Fact.cuts(value),
    };
  }

  static void _join(Facts into, Facts other) {
    other.forEach((name, fact) => into[name] = into[name]?.join(fact) ?? fact);
  }

  /// Tarjan's strongly connected parts, without recursion. A node is looped when its part has more than one node
  /// or it leads to itself.
  void _findLoops() {
    final index = List<int>.filled(nodes.length, -1);
    final low = List<int>.filled(nodes.length, 0);
    final onStack = List<bool>.filled(nodes.length, false);
    final stack = <int>[];
    var counter = 0;
    List<int> successors(int node) => [
      for (final edge in [...nodes[node].pre, ...nodes[node].post])
        if (edge.to != null) edge.to!,
    ];
    for (final root in Iterable<int>.generate(nodes.length)) {
      if (index[root] >= 0) continue;
      final work = <(int, List<int>, int)>[(root, successors(root), 0)];
      index[root] = low[root] = counter++;
      stack.add(root);
      onStack[root] = true;
      while (work.isNotEmpty) {
        final (node, next, at) = work.last;
        if (at < next.length) {
          work[work.length - 1] = (node, next, at + 1);
          final to = next[at];
          if (to == node) looped.add(node);
          if (index[to] < 0) {
            index[to] = low[to] = counter++;
            stack.add(to);
            onStack[to] = true;
            work.add((to, successors(to), 0));
          } else if (onStack[to] && index[to] < low[node]) {
            low[node] = index[to];
          }
          continue;
        }
        work.removeLast();
        if (work.isNotEmpty) {
          final parent = work.last.$1;
          if (low[node] < low[parent]) low[parent] = low[node];
        }
        if (low[node] == index[node]) {
          final part = <int>[];
          int member;
          do {
            member = stack.removeLast();
            onStack[member] = false;
            part.add(member);
          } while (member != node);
          if (part.length > 1) looped.addAll(part);
        }
      }
    }
  }

  static const _top = (double.negativeInfinity, double.infinity);

  /// A variable a range doesn't list: unset counts as 0, but a later run can start with any `persistent.*` value.
  static (double, double) _missing(String name) => StoryState.isPersistent(name) ? _top : (0.0, 0.0);

  /// Forward: the lowest and highest value each counter can have at each node, narrowed by the `variable op
  /// number` conditions on each edge. Widened after 6 changes at a node inside a loop.
  void _ranges() {
    rangeIn[start] = {};
    final changes = <(int, String), int>{};
    final work = Queue<int>()..add(start);
    final queued = {start};
    while (work.isNotEmpty) {
      final from = work.removeFirst();
      queued.remove(from);
      final node = nodes[from];
      final env = rangeIn[from]!;
      final post = rangePost[from] = _apply(node.effects, {...env});
      for (final (edge, source) in [for (final e in node.pre) (e, env), for (final e in node.post) (e, post)]) {
        final to = edge.to;
        if (to == null) continue;
        final out = {...source};
        if (!_refine(out, edge.guards)) continue;
        for (final name in edge.kills) {
          out[name] = _top;
        }
        _apply(edge.effects, out);
        final old = rangeIn[to];
        if (old == null) {
          rangeIn[to] = out;
          if (queued.add(to)) work.add(to);
          continue;
        }
        var changed = false;
        for (final name in {...old.keys, ...out.keys}) {
          final (oldLow, oldHigh) = old[name] ?? _missing(name);
          final (newLow, newHigh) = out[name] ?? _missing(name);
          var lowest = newLow < oldLow ? newLow : oldLow, highest = newHigh > oldHigh ? newHigh : oldHigh;
          if (lowest == oldLow && highest == oldHigh && old.containsKey(name)) continue;
          final count = changes[(to, name)] = (changes[(to, name)] ?? 0) + 1;
          if (count > 6 && looped.contains(to)) {
            if (lowest < oldLow) lowest = double.negativeInfinity;
            if (highest > oldHigh) highest = double.infinity;
          }
          old[name] = (lowest, highest);
          changed = true;
        }
        if (changed && queued.add(to)) work.add(to);
      }
    }
  }

  Map<String, (double, double)> _apply(List<Effect> effects, Map<String, (double, double)> env) {
    for (final effect in effects) {
      if (effect.op == EffectOp.metaSet) continue;
      final name = effect.variable;
      final value = effect.expr == null ? _numeric(effect.value) : null;
      final (low, high) = env[name] ?? _missing(name);
      env[name] = switch (effect.op) {
        EffectOp.add when value != null => (low + value, high + value),
        EffectOp.subtract when value != null => (low - value, high - value),
        EffectOp.set when value != null => (value.toDouble(), value.toDouble()),
        _ => _top,
      };
    }
    return env;
  }

  /// [value] as the engine adds it: a number, or text that reads as one.
  static num? _numeric(Object? value) => switch (value) {
    num number => number,
    String text => num.tryParse(text),
    _ => null,
  };

  /// Narrows [env] by the comparisons with a number that [guards] require. False when no value gets through.
  bool _refine(Map<String, (double, double)> env, List<String> guards) {
    for (final guard in guards) {
      for (final use in ConditionEvaluator.usesOf(guard) ?? const <VariableUse>[]) {
        final literal = use.literal;
        if (!use.required || literal is! num || use.op == null || use.op == "!=") continue;
        final name = use.variable;
        // Whole numbers only: `x > 2` is `x >= 3` only when x can't be 2.5.
        final whole = literal is int && !_fractional.contains(name);
        var (low, high) = env[name] ?? _missing(name);
        final k = literal.toDouble();
        switch (use.op) {
          case ">=":
            if (k > low) low = k;
          case ">":
            final bound = whole ? k + 1 : k;
            if (bound > low) low = bound;
          case "<=":
            if (k < high) high = k;
          case "<":
            final bound = whole ? k - 1 : k;
            if (bound < high) high = bound;
          case "==":
            if (k > low) low = k;
            if (k < high) high = k;
        }
        if (low > high) return false;
        env[name] = (low, high);
      }
    }
    return true;
  }

  /// Backward fixpoint over the graph. A counter whose cuts keep moving inside a loop, after 100 rounds, or that
  /// has more than 64 cuts, is compared exactly.
  void _solve() {
    final changes = <(int, String), int>{};
    final work = Queue<int>.of(Iterable.generate(nodes.length, (i) => nodes.length - 1 - i));
    final queued = List<bool>.filled(nodes.length, true);
    while (work.isNotEmpty) {
      final id = work.removeFirst();
      queued[id] = false;
      final node = nodes[id];
      final post = <String, Fact>{...node.postReads};
      for (final edge in node.post) {
        _join(post, _back(edge));
      }
      final bounded = _bound(id, post, rangePost[id], changes, prompt: true);
      atPrompt[id] = bounded;
      final facts = <String, Fact>{...node.conditionReads};
      _join(facts, _backEffects(node.effects, {...bounded}));
      for (final edge in node.pre) {
        _join(facts, _back(edge));
      }
      final result = _bound(id, facts, rangeIn[id], changes, prompt: false);
      final old = into[id];
      if (old == null || !_same(old, result)) {
        into[id] = result;
        for (final pred in preds[id] ?? const <int>{}) {
          if (!queued[pred]) {
            queued[pred] = true;
            work.add(pred);
          }
        }
      }
    }
  }

  /// What the story can tell apart before [edge], from what it can after.
  Facts _back(FlowEdge edge) {
    final after = <String, Fact>{...?into[edge.to]};
    _backEffects(edge.effects, after);
    for (final name in edge.kills) {
      if (after.remove(name) != null) {
        for (final read in edge.killReads) {
          after[read] = const Fact.exact();
        }
      }
    }
    return after;
  }

  Facts _backEffects(List<Effect> effects, Facts after) {
    for (final effect in effects.reversed) {
      final name = effect.variable;
      if (effect.op == EffectOp.metaSet) {
        after.remove("${StoryState.flagPrefix}$name");
        continue;
      }
      if (effect.expr case final expr?) {
        final live = after.containsKey(name);
        if (effect.op == EffectOp.set) {
          after.remove(name);
        } else if (live) {
          after[name] = const Fact.exact();
        }
        if (live) {
          for (final read in ConditionEvaluator.variablesOf(expr)) {
            after[read] = const Fact.exact();
          }
        }
        continue;
      }
      // Whether any clue of a group is found only stays the same when the effect sets a clue to true.
      for (final MapEntry(key: group, value: members) in anyGroups.entries) {
        if (!members.contains(name) || !after.containsKey(group)) continue;
        after.remove(group);
        if (!(effect.op == EffectOp.set && effect.value == true)) {
          for (final member in members) {
            after[member] = const Fact.exact();
          }
        }
      }
      final fact = after[name];
      if (fact == null) continue;
      final value = _numeric(effect.value);
      switch (effect.op) {
        case EffectOp.set:
          after.remove(name);
        case EffectOp.add || EffectOp.subtract when value is int:
          after[name] = fact.shift(effect.op == EffectOp.add ? value : -value);
        default:
          after[name] = const Fact.exact();
      }
    }
    return after;
  }

  /// Drops cuts no value in [range] can fall on either side of, and widens what keeps changing.
  Facts _bound(
    int id,
    Facts facts,
    Map<String, (double, double)>? range,
    Map<(int, String), int> changes, {
    required bool prompt,
  }) {
    final old = (prompt ? atPrompt[id] : into[id]) ?? const {};
    final result = <String, Fact>{};
    for (final MapEntry(key: name, value: fact) in facts.entries) {
      var bounded = fact;
      if (!fact.exact && range != null) {
        final (low, high) = range[name] ?? _missing(name);
        bounded = Fact.cuts(fact.cuts!.where((cut) => cut > low && cut <= high));
        if (bounded.cuts!.isEmpty) continue; // Every value it can have is the same.
      }
      if (!bounded.exact && bounded != old[name]) {
        final key = (prompt ? -1 - id : id, name);
        final count = changes[key] = (changes[key] ?? 0) + 1;
        if ((count > 100 && looped.contains(id)) || bounded.cuts!.length > 64) bounded = const Fact.exact();
      }
      result[name] = bounded;
    }
    return result;
  }

  static bool _same(Facts a, Facts b) =>
      a.length == b.length && a.entries.every((entry) => b[entry.key] == entry.value);

  /// Every node [from] can lead to, itself included.
  Set<int> reachableFrom(int from) {
    final seen = <int>{from};
    final work = [from];
    while (work.isNotEmpty) {
      final node = nodes[work.removeLast()];
      for (final edge in [...node.pre, ...node.post]) {
        if (edge.to != null && seen.add(edge.to!)) work.add(edge.to!);
      }
    }
    return seen;
  }
}
