/// The name in [candidates] closest to [name], for a "Did you mean" suggestion (authoring tools §1.5), or null when
/// none is close enough.
///
/// Close means at most a third of [name]'s length away (at least 1) in edits: a letter added, removed or changed,
/// or two neighbours swapped. A different case counts as one edit. The nearest wins, then the first in alphabetical
/// order. [name] itself is never suggested.
String? closestName(String name, Iterable<String> candidates) {
  final limit = name.length ~/ 3 < 1 ? 1 : name.length ~/ 3;
  String? best;
  var bestDistance = limit + 1;
  for (final candidate in candidates) {
    if (candidate == name) continue;
    final distance = name.toLowerCase() == candidate.toLowerCase() ? 1 : _distance(name, candidate, bestDistance);
    // bestDistance starts above the limit, so a candidate that beats or ties it is close enough.
    if (distance < bestDistance || (distance == bestDistance && best != null && candidate.compareTo(best) < 0)) {
      best = candidate;
      bestDistance = distance;
    }
  }
  return best;
}

/// The optimal string alignment distance between [a] and [b], or a value above [cap] once it can't be [cap] or less.
int _distance(String a, String b, int cap) {
  if ((a.length - b.length).abs() > cap) return cap + 1;
  var before = List<int>.filled(b.length + 1, 0);
  var previous = List<int>.generate(b.length + 1, (j) => j);
  var current = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    current[0] = i;
    var rowMin = current[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      var value = previous[j - 1] + cost;
      if (previous[j] + 1 < value) value = previous[j] + 1;
      if (current[j - 1] + 1 < value) value = current[j - 1] + 1;
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1) &&
          before[j - 2] + 1 < value) {
        value = before[j - 2] + 1;
      }
      current[j] = value;
      if (value < rowMin) rowMin = value;
    }
    if (rowMin > cap) return cap + 1;
    final spare = before;
    before = previous;
    previous = current;
    current = spare;
  }
  return previous[b.length];
}

/// [message] followed by "Did you mean 'x'?" for [suggestion], as its own sentence.
String withSuggestion(String message, String? suggestion) {
  if (suggestion == null) return message;
  final end = message.endsWith(".") || message.endsWith("?") || message.endsWith("!") ? " " : ". ";
  return "$message${end}Did you mean '$suggestion'?";
}
