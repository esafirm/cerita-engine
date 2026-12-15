import 'dart:convert';
import 'dart:io';

import 'package:cerita_tools/cerita_tools.dart';
import 'package:path/path.dart' as p;

import 'agent_bench/checks.dart';

/// The CE-12 agent benchmark (benchmark/agent/README.md).
///
/// ```text
/// dart run tool/agent_bench.dart prepare <task> <dir>   copies the story to <dir> and prints the task prompt
/// dart run tool/agent_bench.dart score <task> <dir>     lints <dir> and checks the task was done, as JSON
/// dart run tool/agent_bench.dart dump <dir>             prints the compiled story, for writing checks
/// ```
Future<void> main(List<String> args) async {
  final bench = p.join(p.dirname(p.dirname(Platform.script.toFilePath())), "benchmark", "agent");
  if (args.length == 3 && args[0] == "prepare") {
    final task = _task(bench, args[1]);
    _copy(Directory(p.join(bench, "story")), Directory(args[2]));
    stdout.write(File(task).readAsStringSync());
  } else if (args.length == 3 && args[0] == "score") {
    final result = await score(p.basenameWithoutExtension(_task(bench, args[1])), args[2]);
    stdout.writeln(const JsonEncoder.withIndent("  ").convert(result.toJson()));
    exitCode = result.passed ? 0 : 1;
  } else if (args.length == 2 && args[0] == "dump") {
    final compiled = compileStory(StoryProject.load(args[1], loadAssets: false));
    for (final MapEntry(:key, :value) in compiled.files.entries) {
      stdout.writeln("== $key\n$value");
    }
  } else {
    stderr.writeln("Usage: agent_bench.dart prepare <task> <dir> | score <task> <dir> | dump <dir>");
    exitCode = 64;
  }
}

/// The prompt file of [id]: `01` or `01_choice`.
String _task(String bench, String id) {
  final match = Directory(p.join(bench, "tasks"))
      .listSync()
      .whereType<File>()
      .where((file) => p.basename(file.path).startsWith(id) && file.path.endsWith(".md"))
      .toList();
  if (match.length != 1) throw ArgumentError("No single task matches '$id'");
  return match.single.path;
}

void _copy(Directory from, Directory to) {
  for (final entity in from.listSync(recursive: true)) {
    if (entity is! File) continue;
    final target = File(p.join(to.path, p.relative(entity.path, from: from.path)));
    target.parent.createSync(recursive: true);
    entity.copySync(target.path);
  }
}
