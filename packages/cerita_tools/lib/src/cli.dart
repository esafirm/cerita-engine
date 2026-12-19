import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:cerita_core/cerita_core.dart' show withSuggestion;
import 'package:cerita_core/coverage.dart';
import 'package:cerita_core/io.dart' show coverageExitCode, coverageOptions, writeRouteTests;
import 'package:path/path.dart' as p;

import 'assets.dart';
import 'compiler.dart';
import 'core_lint.dart';
import 'diagnostics.dart';
import 'linter.dart';
import 'lookup.dart';
import 'project.dart';
import 'stats.dart';
import 'tts_manifest.dart';

/// Exit codes: success, problems found, and bad usage (sysexits `EX_USAGE`).
const exitOk = 0;
const exitProblems = 1;
const exitUsage = 64;

/// The `cerita_tools` command line (spec §3). Output goes to [out] and [err], so tests can capture it.
class CeritaCli {
  final StringSink out;
  final StringSink err;

  CeritaCli(this.out, this.err);

  Future<int> run(List<String> args) async {
    final runner = CommandRunner<int>("cerita_tools", "Compile, check and measure .cerita story scripts.")
      ..addCommand(_CompileCommand(this))
      ..addCommand(_LintCommand(this))
      ..addCommand(_StatsCommand(this))
      ..addCommand(_TtsManifestCommand(this))
      ..addCommand(_AssetsCommand(this))
      ..addCommand(_CoverageCommand(this))
      ..addCommand(_LookupCommand(this));
    try {
      return await runner.run(args) ?? exitOk;
    } on UsageException catch (e) {
      err.writeln(e);
      return exitUsage;
    }
  }
}

abstract class _StoryCommand extends Command<int> {
  final CeritaCli cli;

  _StoryCommand(this.cli);

  StringSink get out => cli.out;

  StringSink get err => cli.err;

  ArgResults get args => argResults!;

  String storyDir() {
    final rest = args.rest;
    if (rest.isEmpty) usageException("Missing the story folder");
    return rest.first;
  }

  StoryProject load(String root, {String? assets, bool loadAssets = true}) =>
      StoryProject.load(root, assetsOverride: assets, loadAssets: loadAssets);

  String display(String root, String file) => p.normalize(p.join(root, file));

  /// Prints [diagnostics] and a summary. Returns whether there were errors.
  bool report(String root, Diagnostics diagnostics, {bool summary = true}) {
    final sorted = diagnostics.sorted();
    var errors = 0, warnings = 0;
    for (final diagnostic in sorted) {
      err.writeln(diagnostic.format((file) => display(root, file)));
      if (diagnostic.severity == Severity.error) errors++;
      if (diagnostic.severity == Severity.warning) warnings++;
    }
    if (summary) {
      final total = errors + warnings;
      err.writeln(
        total == 0
            ? "No problems"
            : "$total ${total == 1 ? "problem" : "problems"} "
                  "($errors ${errors == 1 ? "error" : "errors"}, $warnings ${warnings == 1 ? "warning" : "warnings"})",
      );
    }
    return errors > 0;
  }
}

class _CompileCommand extends _StoryCommand {
  @override
  final name = "compile";
  @override
  final description = "Compile a story folder into the engine's JSON files.";
  @override
  String get invocation => "cerita_tools compile <story> [out]";

  _CompileCommand(super.cli) {
    argParser.addFlag("check", negatable: false, help: "Fail if the files in [out] don't match the scripts.");
  }

  @override
  int run() {
    final root = storyDir();
    final project = load(root, loadAssets: false);
    if (project.diagnostics.hasErrors && args.rest.length <= 1 && project.config.out == null) {
      report(root, project.diagnostics);
      return exitProblems;
    }
    final outDir = args.rest.length > 1
        ? args.rest[1]
        : (project.config.out == null ? null : p.join(root, project.config.out));
    if (outDir == null) usageException("Missing the output folder: pass [out] or set 'out' in cerita.yaml");

    final result = compileStory(project);
    if (!result.ok) {
      report(root, result.diagnostics);
      return exitProblems;
    }
    final dir = Directory(outDir);
    bool isManagedJson(String name) =>
        (name.startsWith("cvn_") && name.endsWith(".json")) || name == "channels.json" || name == "clues.json";
    final stale = dir.existsSync()
        ? (dir
              .listSync()
              .whereType<File>()
              .map((file) => p.basename(file.path))
              .where((name) => isManagedJson(name) && !result.files.containsKey(name))
              .toList()
            ..sort())
        : <String>[];

    if (args.flag("check")) {
      final problems = <String>[];
      for (final MapEntry(key: name, value: json) in result.files.entries) {
        final path = p.join(outDir, name);
        final file = File(path);
        if (!file.existsSync()) {
          problems.add("$path is missing");
        } else if (file.readAsStringSync() != json) {
          problems.add("$path doesn't match the scripts");
        }
      }
      for (final name in stale) {
        final what = name.startsWith("cvn_") ? "conversation" : "source";
        problems.add("${p.join(outDir, name)} has no $what in the scripts");
      }
      for (final problem in problems) {
        err.writeln("error: $problem");
      }
      if (problems.isNotEmpty) {
        err.writeln("Run `dart run cerita_tools compile $root $outDir` and commit the result");
        return exitProblems;
      }
      out.writeln("${result.files.length} files match the scripts");
      return exitOk;
    }

    dir.createSync(recursive: true);
    var written = 0;
    for (final MapEntry(key: name, value: json) in result.files.entries) {
      final file = File(p.join(outDir, name));
      if (file.existsSync() && file.readAsStringSync() == json) continue;
      file.writeAsStringSync(json);
      written++;
    }
    for (final name in stale) {
      err.writeln(
        "warning: ${p.join(outDir, name)} has no conversation in the scripts. Delete it if it's no longer used",
      );
    }
    out.writeln("Compiled ${result.files.length} files to $outDir ($written changed)");
    return exitOk;
  }
}

class _LintCommand extends _StoryCommand {
  @override
  final name = "lint";
  @override
  final description = "Check a story for broken links, unknown names, missing assets and translations.";
  @override
  String get invocation => "cerita_tools lint <story>";

  _LintCommand(super.cli) {
    argParser
      ..addFlag(
        "release",
        negatable: false,
        help: "Fail on warnings too, including missing translations and skipped asset checks.",
      )
      ..addOption("assets", help: "Asset folder with bg/, sprites/, media/ and music/. Overrides cerita.yaml.")
      ..addFlag("json", negatable: false, help: "Print the problems as JSON on stdout, with their check names.");
  }

  @override
  Future<int> run() async {
    final root = storyDir();
    final project = load(root, assets: args.option("assets"));
    final diagnostics = await lintStory(project, release: args.flag("release"));
    if (!args.flag("json")) return report(root, diagnostics) ? exitProblems : exitOk;
    final sorted = diagnostics.sorted();
    int count(Severity severity) => sorted.where((diagnostic) => diagnostic.severity == severity).length;
    out.write(
      encodeJson({
        "problems": [for (final diagnostic in sorted) diagnostic.toJson((file) => display(root, file))],
        "errors": count(Severity.error),
        "warnings": count(Severity.warning),
        "notes": count(Severity.note),
      }),
    );
    return count(Severity.error) > 0 ? exitProblems : exitOk;
  }
}

class _StatsCommand extends _StoryCommand {
  @override
  final name = "stats";
  @override
  final description = "Print words and estimated playtime per chapter, conversation and ending.";
  @override
  String get invocation => "cerita_tools stats <story>";

  _StatsCommand(super.cli) {
    argParser
      ..addOption("locale", help: "Locale to count words in. Default: the source locale.")
      ..addOption("wpm", help: "Reading speed in words per minute. Default: from cerita.yaml, else 200.")
      ..addFlag("json", negatable: false, help: "Print JSON.");
  }

  @override
  int run() {
    final root = storyDir();
    final project = load(root, loadAssets: false);
    if (project.diagnostics.hasErrors) {
      report(root, project.diagnostics);
      return exitProblems;
    }
    final locale = args.option("locale");
    if (locale != null && !project.config.locales.contains(locale)) {
      usageException("Unknown locale '$locale'. The story's locales are ${project.config.locales.join(", ")}");
    }
    final rawWpm = args.option("wpm");
    final wpm = rawWpm == null ? null : num.tryParse(rawWpm);
    if (rawWpm != null && (wpm == null || wpm <= 0)) usageException("--wpm must be a positive number");
    final stats = storyStats(project, locale: locale, wpm: wpm);
    out.write(args.flag("json") ? encodeJson(stats.toJson()) : stats.format());
    return exitOk;
  }
}

class _TtsManifestCommand extends _StoryCommand {
  @override
  final name = "tts-manifest";
  @override
  final description = "Write every voiced line and voice note as JSON for the voice pipeline.";
  @override
  String get invocation => "cerita_tools tts-manifest <story>";

  _TtsManifestCommand(super.cli) {
    argParser.addOption("out", help: "File to write. Default: stdout.");
  }

  @override
  int run() {
    final root = storyDir();
    final project = load(root, loadAssets: false);
    if (project.diagnostics.hasErrors) {
      report(root, project.diagnostics);
      return exitProblems;
    }
    final warnings = Diagnostics();
    final manifest = buildTtsManifest(project, warnings);
    final json = encodeJson(manifest);
    report(root, warnings, summary: false);
    final target = args.option("out");
    if (target == null) {
      out.write(json);
    } else {
      final file = File(target);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(json);
      final count = (manifest["lines"] as List).length;
      err.writeln("Wrote $count lines to $target");
    }
    return exitOk;
  }
}

class _AssetsCommand extends _StoryCommand {
  @override
  final name = "assets";
  @override
  final description = "List the files the story references that don't exist yet, by kind.";
  @override
  String get invocation => "cerita_tools assets <story>";

  _AssetsCommand(super.cli) {
    argParser
      ..addOption("assets", help: "Asset folder with bg/, sprites/, media/ and music/. Overrides cerita.yaml.")
      ..addFlag("json", negatable: false, help: "Print {kind: [path, ...]} as JSON.");
  }

  @override
  int run() {
    final root = storyDir();
    final project = load(root, assets: args.option("assets"));
    if (project.diagnostics.hasErrors) {
      report(root, project.diagnostics);
      return exitProblems;
    }
    final missing = missingAssets(project);
    if (missing == null) {
      err.writeln("error: ${project.assetsError ?? "No asset folder: set 'assets' in cerita.yaml or pass --assets"}");
      return exitProblems;
    }
    final grouped = <String, List<AssetRef>>{};
    for (final ref in missing) {
      grouped.putIfAbsent(ref.kind, () => []).add(ref);
    }
    final byKind = {for (final kind in assetKinds) kind: ?grouped[kind]};
    if (args.flag("json")) {
      out.write(
        encodeJson({
          for (final MapEntry(key: kind, value: refs) in byKind.entries) kind: [for (final ref in refs) ref.path],
        }),
      );
      return exitOk;
    }
    if (byKind.isEmpty) {
      out.writeln("Nothing missing");
      return exitOk;
    }
    for (final MapEntry(key: kind, value: refs) in byKind.entries) {
      out.writeln("$kind (${refs.length})");
      for (final ref in refs) {
        out.writeln("  ${ref.path.padRight(40)} ${display(root, ref.span.file)}:${ref.span.line}");
      }
    }
    out.writeln("${missing.length} missing");
    return exitOk;
  }
}

class _LookupCommand extends _StoryCommand {
  @override
  final name = "lookup";
  @override
  final description = "Show where a conversation, label, speaker, variable or clue is defined and what uses it.";
  @override
  String get invocation => "cerita_tools lookup <story> <name> | --list <kind>";

  _LookupCommand(super.cli) {
    argParser
      ..addOption(
        "list",
        help: "List every name of one kind. conversations is the story map.",
        allowed: [for (final kind in NameKind.values) kind.plural],
      )
      ..addFlag("json", negatable: false, help: "Print JSON.");
  }

  @override
  int run() {
    final root = storyDir();
    final list = args.option("list");
    final query = args.rest.length > 1 ? args.rest[1] : null;
    if ((list == null) == (query == null)) usageException("Give a name to look up, or --list <kind>");
    if (args.rest.length > 2) usageException("Look up one name at a time");
    // Lookup answers from what parsed, so it works while a script has errors.
    final project = load(root, loadAssets: false);
    final index = StoryIndex(project);
    final locales = project.config.locales;
    String show(String file) => display(root, file);
    final json = args.flag("json");

    if (list != null) {
      final kind = NameKind.values.firstWhere((kind) => kind.plural == list);
      final entries = index.all(kind);
      out.write(
        json
            ? encodeJson({
                "list": list,
                "results": [for (final entry in entries) entry.toJson(show)],
              })
            : formatList(kind, entries, show, locales),
      );
      return exitOk;
    }

    final results = index.lookup(query!);
    final suggestion = results.isEmpty ? index.suggest(query) : null;
    if (json) {
      out.write(
        encodeJson({
          "query": query,
          "results": [for (final entry in results) entry.toJson(show)],
          "suggestion": ?suggestion,
        }),
      );
    } else {
      out.write(results.map((entry) => formatEntry(entry, show, locales)).join("\n"));
    }
    if (results.isNotEmpty) return exitOk;
    final kind = query.contains("#")
        ? "label"
        : query.contains(":")
        ? "expression"
        : "conversation, speaker, variable or clue";
    err.writeln(withSuggestion("No $kind named '$query'", suggestion));
    return exitProblems;
  }
}

class _CoverageCommand extends _StoryCommand {
  @override
  final name = "coverage";
  @override
  final description = "Play every route of a story and report what no route reaches (route coverage).";
  @override
  String get invocation => "cerita_tools coverage <story>";

  _CoverageCommand(super.cli) {
    argParser
      ..addOption(
        "runs",
        help: "Most runs in a chain. Memory earned in the last run starts no further run.",
        defaultsTo: "3",
      )
      ..addOption("max-states", help: "State cap. Reaching it makes what is left undetermined.", defaultsTo: "5000000")
      ..addOption(
        "random-limit",
        help: "Most values tried for one random() roll. A wider roll is sampled.",
        defaultsTo: "12",
      )
      ..addOption(
        "locale",
        help: "The language default values and choice values are read in. Default: the source locale.",
      )
      ..addFlag(
        "quick",
        negatable: false,
        help: "Stop once every ending, clue and story-awarded gallery item is reached.",
      )
      ..addFlag(
        "strict",
        negatable: false,
        help: "Exit with 1 on anything not reached, or a route that stops without an ending.",
      )
      ..addFlag("json", negatable: false, help: "Print the report as JSON.")
      ..addOption(
        "routes",
        help: "Write a route test for each item reached to this folder. Needs 'out' in cerita.yaml.",
      );
  }

  @override
  Future<int> run() async {
    final root = storyDir();
    final project = load(root, loadAssets: false);
    final locale = args.option("locale");
    if (locale != null && !project.config.locales.contains(locale)) {
      usageException("Unknown locale '$locale'. The story's locales are ${project.config.locales.join(", ")}");
    }
    final routes = args.option("routes");
    if (routes != null && project.config.out == null) {
      usageException("--routes needs 'out' in cerita.yaml: route tests replay the compiled story from there");
    }
    final CoverageOptions options;
    try {
      options = coverageOptions(
        {
          for (final flag in ["runs", "max-states", "random-limit", "locale"]) "--$flag": args.option(flag),
        },
        {
          for (final flag in ["quick"])
            if (args.flag(flag)) "--$flag",
        },
        progress: err.writeln,
      );
    } on FormatException catch (error) {
      usageException(error.message);
    }
    final compiled = compileStory(project);
    if (!compiled.ok) {
      report(root, compiled.diagnostics);
      return exitProblems;
    }
    final result = await RouteCoverage(CompiledStoryLoader.fromCompiled(compiled.files), options).run();
    out.write(
      args.flag("json") ? result.toJsonString() : result.format(locate: (place) => locate(root, project, place)),
    );
    if (routes != null) {
      final file = writeRouteTests(result, routes, story: p.normalize(p.join(root, project.config.out!)));
      err.writeln("Wrote ${result.goals.where((entry) => entry.reached).length} route tests to ${file.path}.");
    }
    return coverageExitCode(result, strict: args.flag("strict"), err: err);
  }

  /// The script line of a coverage place: its item, else its conversation, else the place as the engine names it.
  String locate(String root, StoryProject project, CoveragePlace place) {
    final conversation = project.conversationsByKey[place.key];
    if (conversation == null) return "$place";
    final span = place.index < conversation.items.length ? conversation.items[place.index].span : conversation.span;
    return "${display(root, span.file)}:${span.line}";
  }
}
