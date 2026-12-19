import 'dart:convert';
import 'dart:io';

import 'package:cerita_tools/cerita_tools.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

Future<(int, String, String)> _run(List<String> args) async {
  final out = StringBuffer(), err = StringBuffer();
  final code = await CeritaCli(out, err).run(args);
  return (code, out.toString(), err.toString());
}

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync("cerita_tools_test"));
  tearDown(() => temp.deleteSync(recursive: true));

  test('compile writes the files and --check verifies them', () async {
    final out = p.join(temp.path, "story");
    final (code, stdout, _) = await _run(["compile", wrongNumberDir, out]);
    expect(code, exitOk);
    expect(stdout, contains("Compiled 12 files"));
    expect(
      File(p.join(out, "cvn_day1.json")).readAsStringSync(),
      compileStory(loadWrongNumber()).files["cvn_day1.json"],
    );

    expect((await _run(["compile", "--check", wrongNumberDir, out])).$1, exitOk);

    File(p.join(out, "cvn_day2.json")).writeAsStringSync("{}");
    File(p.join(out, "cvn_old.json")).writeAsStringSync("{}");
    final (checkCode, _, stderr) = await _run(["compile", "--check", wrongNumberDir, out]);
    expect(checkCode, exitProblems);
    expect(stderr, contains("cvn_day2.json doesn't match the scripts"));
    expect(stderr, contains("cvn_old.json has no conversation in the scripts"));
  });

  test('compile reports errors and writes nothing', () async {
    final story = _writeStory(temp, "@conversation index\nbob\n  en: Hi\n");
    final out = p.join(temp.path, "out");
    final (code, _, stderr) = await _run(["compile", story, out]);
    expect(code, exitProblems);
    expect(stderr, contains("${p.join(story, "a.cerita")}:2: error: Unknown character 'bob'"));
    expect(Directory(out).existsSync(), isFalse);
  });

  test('lint prints file:line problems and fails on errors', () async {
    final story = _writeStory(temp, "@conversation index\n-> nowhere\n");
    final (code, _, stderr) = await _run(["lint", story]);
    expect(code, exitProblems);
    expect(
      stderr.split("\n"),
      containsAll([
        "${p.join(story, "a.cerita")}:2: error: Target 'nowhere' doesn't exist",
        "1 problem (1 error, 0 warnings)",
      ]),
    );
    expect((await _run(["lint", wrongNumberDir])).$1, exitOk);
  });

  test('lint --json prints every problem with its check and suggestion, with the same exit code', () async {
    final story = _writeStory(temp, "@conversation index\nset x 1\n-> #ned\nnarration label=end\n  en: The end\n");
    final (code, stdout, stderr) = await _run(["lint", story, "--json"]);
    expect(code, exitProblems);
    expect(stderr, isEmpty);
    final json = jsonDecode(stdout) as Map<String, dynamic>;
    expect(json["errors"], 1);
    expect(json["warnings"], 1);
    expect(json["notes"], 1);
    expect(json["problems"], [
      {
        "severity": "note",
        "check": "asset-folder",
        "message": "Asset checks skipped: set 'assets' in cerita.yaml or pass --assets",
      },
      {
        "file": p.join(story, "a.cerita"),
        "line": 2,
        "severity": "warning",
        "check": "unread-variable",
        "message": "Variable 'x' is set but never read",
      },
      {
        "file": p.join(story, "a.cerita"),
        "line": 3,
        "severity": "error",
        "check": "target",
        "message": "Target '#ned' has no statement with label=ned. Did you mean '#end'?",
        "suggestion": "#end",
      },
    ]);

    // --release counts the warning as an error, as in text.
    final release = jsonDecode((await _run(["lint", story, "--json", "--release"])).$2) as Map<String, dynamic>;
    expect([release["errors"], release["warnings"]], [3, 0]);
    final (cleanCode, cleanOut, _) = await _run(["lint", wrongNumberDir, "--json"]);
    expect(cleanCode, exitOk);
    expect((jsonDecode(cleanOut) as Map)["errors"], 0);
  });

  test('lookup prints a name with its uses, lists a kind, and suggests a name it lacks', () async {
    final story = _writeStory(temp, '''
@conversation index
choice PICK
  en: Where?
? Pier
  +trust
  -> pier#ask
? Home [if trust > 0]
  -> pier
@conversation pier
narration label=ask
  en: The pier at {{PICK}}
''');
    final where = p.join(story, "a.cerita");
    final (code, stdout, _) = await _run(["lookup", story, "pier"]);
    expect(code, exitOk);
    expect(stdout.split("\n"), [
      "conversation pier  $where:9",
      "  labels      ask :10",
      "  leads to    nothing",
      "  used by (2)",
      "    $where:6  option  pier#ask",
      "    $where:8  option  pier",
      "",
    ]);

    final (_, variable, _) = await _run(["lookup", story, "trust", "--json"]);
    final result = ((jsonDecode(variable) as Map)["results"] as List).single as Map;
    expect(result["kind"], "variable");
    expect([for (final use in result["uses"] as List) "${use["line"]} ${use["role"]}"], ["5 set", "7 read"]);

    final (_, label, _) = await _run(["lookup", story, "#ask"]);
    expect(label, startsWith("label pier#ask  $where:10"));
    final (_, list, _) = await _run(["lookup", story, "--list", "conversations"]);
    expect(list.split("\n"), ["index  $where:1  -> pier", "pier   $where:9", "2 conversations", ""]);

    final (missing, _, stderr) = await _run(["lookup", story, "peir"]);
    expect(missing, exitProblems);
    expect(stderr, "No conversation, speaker, variable or clue named 'peir'. Did you mean 'pier'?\n");
    expect((await _run(["lookup", story])).$1, exitUsage);
    expect((await _run(["lookup", story, "pier", "--list", "labels"])).$1, exitUsage);
  });

  test('stats --json prints the report as JSON', () async {
    final (code, stdout, _) = await _run(["stats", "--json", wrongNumberDir]);
    expect(code, exitOk);
    final json = jsonDecode(stdout) as Map<String, dynamic>;
    expect(json["locale"], "en");
    expect(json["endings"], hasLength(4));
    expect((await _run(["stats", "--locale", "fr", wrongNumberDir])).$1, exitUsage);
  });

  test('tts-manifest and assets write their reports', () async {
    final file = p.join(temp.path, "manifest.json");
    expect((await _run(["tts-manifest", wrongNumberDir, "--out", file])).$1, exitOk);
    expect((jsonDecode(File(file).readAsStringSync())["lines"] as List), hasLength(7));

    final (code, stdout, _) = await _run(["assets", "--json", wrongNumberDir]);
    expect(code, exitOk);
    expect(jsonDecode(stdout), isEmpty);
  });

  test('coverage names script lines and fails --strict on what is not reached', () async {
    final (code, stdout, _) = await _run(["coverage", wrongNumberDir]);
    expect(code, exitOk);
    expect(stdout, contains("Endings (4 of 4 reached)"));
    expect(stdout, contains("scripts/01_prologue.cerita:20 leave blank"));

    final (jsonCode, json, _) = await _run(["coverage", "--json", "--quick", wrongNumberDir]);
    expect(jsonCode, exitOk);
    expect((jsonDecode(json) as Map)["search"]["stopped_early"], isTrue);

    final (strictCode, _, stderr) = await _run(["coverage", "--strict", "--max-states", "2", wrongNumberDir]);
    expect(strictCode, exitProblems);
    expect(stderr, contains("strict: ending"));

    expect((await _run(["coverage", "--runs", "0", wrongNumberDir])).$1, exitUsage);
    expect((await _run(["coverage", "--locale", "fr", wrongNumberDir])).$1, exitUsage);
    // The fixture has no 'out' folder for route tests to replay.
    expect((await _run(["coverage", "--routes", temp.path, wrongNumberDir])).$1, exitUsage);
  });

  test('usage errors exit with 64', () async {
    expect((await _run(["lint"])).$1, exitUsage);
    expect((await _run(["nope"])).$1, exitUsage);
  });
}

/// Writes a one-script story into [dir] and returns its folder.
String _writeStory(Directory dir, String script) {
  final story = p.join(dir.path, "src");
  Directory(story).createSync();
  File(p.join(story, "cerita.yaml")).writeAsStringSync("source_locale: en\n");
  File(p.join(story, "profiles.yaml")).writeAsStringSync("{}");
  File(p.join(story, "a.cerita")).writeAsStringSync(script);
  return story;
}
