import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../tool/agent_bench/checks.dart';

/// The CE-12 benchmark must be fair: each reference solution passes its task and the untouched story fails it.
void main() {
  const bench = "benchmark/agent";
  final tasks = Directory(p.join(bench, "tasks")).listSync().map((f) => p.basenameWithoutExtension(f.path)).toList()
    ..sort();
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync("agent_bench"));
  tearDown(() => temp.deleteSync(recursive: true));

  void copy(String from) {
    for (final file in Directory(from).listSync(recursive: true).whereType<File>()) {
      final target = File(p.join(temp.path, p.relative(file.path, from: from)));
      target.parent.createSync(recursive: true);
      file.copySync(target.path);
    }
  }

  test("there are ten tasks", () => expect(tasks, hasLength(10)));

  test("the base story is lint clean", () async {
    copy(p.join(bench, "story"));
    expect((await score(tasks.first, temp.path)).problems, isEmpty);
  });

  for (final task in tasks) {
    test("$task: the base story fails", () async {
      copy(p.join(bench, "story"));
      final result = await score(task, temp.path);
      expect(result.done, isFalse, reason: "${result.checks}");
    });

    test("$task: the solution passes", () async {
      copy(p.join(bench, "story"));
      copy(p.join(bench, "solutions", task.substring(0, 2)));
      final result = await score(task, temp.path);
      expect(result.problems, isEmpty);
      expect(result.checks, isNot(containsValue(false)));
      expect(result.passed, isTrue);
    });
  }
}
