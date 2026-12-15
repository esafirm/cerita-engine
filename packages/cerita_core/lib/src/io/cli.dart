import 'dart:io';

import '../tools/route_coverage/report.dart';
import '../tools/route_coverage/route_coverage.dart';
import '../tools/route_coverage/route_tests.dart';
import '../tools/story_graph.dart';
import '../tools/story_linter.dart';
import 'file_engine_loader.dart';

const _usage = '''
Usage: cerita <command> [options] <story folder>

Commands:
  lint [--strict] [--custom=<names>]
                   Checks the story. Exits with 1 on errors, or on warnings too with --strict.
                   --custom=lock_screen,map names the custom steps the app registers. Repeatable.
  graph            Prints the story as a Mermaid flowchart.
  coverage         Plays every route and reports what no route reaches. Options:
                     --runs <n>          Most runs in a chain. Default 3.
                     --max-states <n>    State cap. Default 5000000.
                     --random-limit <n>  Most values tried for one random() roll. Default 12.
                     --locale <code>     Language of default values and choice values. Default: the source language.
                     --quick             Stops once every ending, clue and gallery item is reached.
                     --strict            Exits with 1 on anything not reached, or a route that stops without an ending.
                     --json              Prints the report as JSON.
                     --routes <dir>      Writes a route test for each item reached to <dir>.
''';

const _commands = {
  "lint": {"--strict", "--custom"},
  "graph": <String>{},
  "coverage": {"--runs", "--max-states", "--random-limit", "--locale", "--quick", "--strict", "--json", "--routes"},
};

/// Flags that take a value, as `--runs 2` or `--runs=2`.
const _valued = {"--runs", "--max-states", "--random-limit", "--locale", "--routes"};

/// Runs the `cerita` command line tool and returns its exit code.
Future<int> runCli(List<String> args, {required StringSink out, StringSink? err}) async {
  final errors = err ?? out;
  final flags = <String>{};
  final options = <String, String>{};
  final positional = <String>[];
  final customSteps = <String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith("--")) {
      positional.add(arg);
      continue;
    }
    final equals = arg.indexOf("=");
    final name = equals < 0 ? arg : arg.substring(0, equals);
    if (name == "--custom" && equals >= 0) {
      customSteps.addAll(arg.substring(equals + 1).split(",").map((name) => name.trim()));
      flags.add(name);
    } else if (_valued.contains(name)) {
      if (equals >= 0) {
        options[name] = arg.substring(equals + 1);
      } else if (i + 1 < args.length) {
        options[name] = args[++i];
      } else {
        errors.writeln("$name needs a value.");
        errors.write(_usage);
        return 64;
      }
    } else {
      flags.add(arg);
    }
  }
  final allowed = positional.isEmpty ? null : _commands[positional.first];
  if (positional.length != 2 || allowed == null) {
    errors.write(_usage);
    return 64;
  }
  customSteps.remove("");
  final unknown = [...flags, ...options.keys].where((flag) => !allowed.contains(flag)).toList();
  if (unknown.isNotEmpty && positional.first == "coverage") {
    errors.writeln("Unknown option ${unknown.first} for coverage.");
    errors.write(_usage);
    return 64;
  }
  final loader = FileEngineLoader.directory(positional[1]);

  switch (positional.first) {
    case "graph":
      final conversations = [
        for (final key in await loader.listConversationKeys()) await loader.loadConversation(key),
      ];
      out.write(StoryGraph(conversations).toMermaid());
      return 0;
    case "coverage":
      final CoverageOptions coverage;
      try {
        coverage = coverageOptions(options, flags, progress: errors.writeln);
      } on FormatException catch (error) {
        errors.writeln(error.message);
        return 64;
      }
      final report = await RouteCoverage(loader, coverage).run();
      out.write(flags.contains("--json") ? report.toJsonString() : report.format());
      if (options["--routes"] case final dir?) {
        final file = writeRouteTests(report, dir, story: positional[1]);
        errors.writeln("Wrote ${report.goals.where((entry) => entry.reached).length} route tests to ${file.path}.");
      }
      return coverageExitCode(report, strict: flags.contains("--strict"), err: errors);
    default:
      final issues = await StoryLinter(
        loader,
        config: loader.config,
        assetExists: await loader.assetChecker(),
        customSteps: customSteps,
        customStepsHint: "Name it with --custom",
      ).lint();
      issues.forEach(out.writeln);
      final errorCount = issues.where((issue) => issue.isError).length;
      final warningCount = issues.length - errorCount;
      out.writeln(issues.isEmpty ? "No issues found." : "$errorCount error(s), $warningCount warning(s).");
      return errorCount > 0 || (flags.contains("--strict") && warningCount > 0) ? 1 : 0;
  }
}

/// [CoverageOptions] from command line [options] (flag to value, like `--runs` to `2`) and [flags] (like
/// `--quick`). Throws [FormatException] on a value that isn't a positive whole number.
CoverageOptions coverageOptions(Map<String, String?> options, Set<String> flags, {void Function(String)? progress}) {
  int count(String flag, int fallback) {
    final raw = options[flag];
    if (raw == null) return fallback;
    final value = int.tryParse(raw);
    if (value == null || value < 1) throw FormatException("$flag must be a whole number above 0, not '$raw'.");
    return value;
  }

  const defaults = CoverageOptions();
  return CoverageOptions(
    runs: count("--runs", defaults.runs),
    maxStates: count("--max-states", defaults.maxStates),
    randomLimit: count("--random-limit", defaults.randomLimit),
    locale: options["--locale"],
    quick: flags.contains("--quick"),
    progress: progress,
  );
}

/// 1 when [strict] and the report has something PRD D6 fails on, listed on [err]. Else 0.
int coverageExitCode(CoverageReport report, {required bool strict, required StringSink err}) {
  if (!strict) return 0;
  final failures = report.strictFailures;
  for (final failure in failures) {
    err.writeln("strict: $failure");
  }
  return failures.isEmpty ? 0 : 1;
}

/// Writes [routeTests] for [report] to `coverage_routes_test.dart` in [dir] and returns the file. Imports
/// `flutter_test` when the `pubspec.yaml` in the working folder depends on it. [story] is the JSON story folder the
/// tests replay, as they will open it.
File writeRouteTests(CoverageReport report, String dir, {required String story}) {
  final pubspec = File("pubspec.yaml");
  final flutter = pubspec.existsSync() && pubspec.readAsStringSync().contains("flutter_test:");
  final file = File("$dir/coverage_routes_test.dart");
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(routeTests(report, story: story, flutter: flutter));
  return file;
}
