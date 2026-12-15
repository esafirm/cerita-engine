import 'dart:convert';

import 'report.dart';

/// A Dart test file with one route test per ending, clue and gallery item [report] reached (PRD 10.5). Each test
/// replays the route with `replayRoute` from the JSON story at [story] and checks it gets there.
///
/// [story] is written into the file as it is, so give a path the tests can open from where they run, usually
/// relative to the package root. [flutter] imports `flutter_test` instead of `test`.
String routeTests(CoverageReport report, {required String story, bool flutter = false}) {
  final out = StringBuffer()
    ..writeln("// Written by route coverage (--routes). Each test replays a route it found. Run coverage again")
    ..writeln("// with --routes to write them again after a story change.")
    ..writeln()
    ..writeln("import 'dart:convert';")
    ..writeln()
    ..writeln("import 'package:cerita_core/coverage.dart';")
    ..writeln("import 'package:cerita_core/io.dart';")
    ..writeln(flutter ? "import 'package:flutter_test/flutter_test.dart';" : "import 'package:test/test.dart';")
    ..writeln()
    ..writeln("const _story = ${_literal(story)};")
    ..writeln("const String? _locale = ${report.search.locale == null ? "null" : _literal(report.search.locale!)};")
    ..writeln()
    ..writeln("Future<RouteReplay> _replay(String route) =>")
    ..writeln(
      "    replayRoute(FileEngineLoader.directory(_story), CoverageRoute.fromJson(jsonDecode(route)), locale: _locale);",
    )
    ..writeln()
    ..writeln("void main() {");
  for (final entry in report.goals) {
    final route = entry.route;
    if (!entry.reached || route == null) continue;
    final check = switch (entry.kind) {
      "ending" => "expect(replay.endingId, ${_literal(entry.id)});",
      "clue" => "expect(replay.clues, contains(${_literal(entry.id)}));",
      _ => "expect(replay.gallery, contains(${_literal(entry.id)}));",
    };
    out
      ..writeln("  test(${_literal("route to ${entry.kind} ${entry.id}")}, () async {")
      ..writeln("    final replay = await _replay(${_routeLiteral(jsonEncode(route.toJson()))});")
      ..writeln("    $check")
      ..writeln("  });");
  }
  out.writeln("}");
  return out.toString();
}

String _literal(String text) => jsonEncode(text).replaceAll(r"$", r"\$");

/// A raw string on its own lines, so a route reads as JSON. Falls back to an escaped string when the route has `'''`.
String _routeLiteral(String json) => json.contains("'''") ? _literal(json) : "r'''\n$json\n'''";
