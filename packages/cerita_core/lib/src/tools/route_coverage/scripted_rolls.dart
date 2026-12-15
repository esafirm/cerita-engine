import 'dart:math';

/// A source of `random()` rolls that plays a script, for route coverage and its route replays (authoring tools
/// §6.3). Give it to the engine as `ConditionEvaluator(rolls)`.
///
/// Each roll takes the next value of the [script]. A roll past the script gets `0`, the lowest value of its range.
/// [drawn] records every roll since the last [reset], so the caller sees how many came and how wide each was.
class ScriptedRolls implements Random {
  List<int> _script = const [];
  final List<({int max, int value})> _drawn = [];

  ScriptedRolls([List<int> script = const []]) : _script = script;

  /// The values the next rolls take, each from `0` to its range minus one.
  List<int> get script => _script;

  /// The rolls since the last [reset], in order: the number of values each could take, and the one it took.
  List<({int max, int value})> get drawn => List.unmodifiable(_drawn);

  /// Number of rolls since the last [reset].
  int get count => _drawn.length;

  /// Starts again with [script] and forgets what was drawn.
  void reset([List<int> script = const []]) {
    _script = script;
    _drawn.clear();
  }

  @override
  int nextInt(int max) {
    final index = _drawn.length;
    final value = index < _script.length ? _script[index] % max : 0;
    _drawn.add((max: max, value: value));
    return value;
  }

  /// Not used by `random()`, which only draws whole numbers.
  @override
  double nextDouble() => 0;

  /// Not used by `random()`, which only draws whole numbers.
  @override
  bool nextBool() => false;
}
