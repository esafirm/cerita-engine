@Tags(["seawall"])
@Timeout(Duration(minutes: 45))
library;

import 'dart:convert';
import 'dart:io';

import 'package:cerita_core/coverage.dart';
import 'package:cerita_core/io.dart';
import 'package:test/test.dart';

/// Route coverage on Seawall against PRD CE-09 §5. Takes about half an hour, so it is skipped unless asked for:
/// `dart test -t seawall --run-skipped`.

const _seawall = "../../samples/last_seen/assets/story";

/// The secret ending's first option, at `d6h_sekar#24`.
const _secretChoice = "d6h_sekar#24";
const _secretEnding = "end_10_off_the_record";

void _log(CoverageReport report, String name) {
  final s = report.search;
  print(
    "$name: ${s.points} points, ${s.runs} runs, ${s.elapsed}, endings at ${s.allEndingsAt}, "
    "everything at ${s.everythingAt}",
  );
}

void main() {
  test('--quick finds every ending in under 2 minutes and everything in under 3, and the routes replay', () async {
    final loader = FileEngineLoader.directory(_seawall);
    final report = await RouteCoverage(loader, const CoverageOptions(quick: true)).run();
    _log(report, "quick");
    expect(report.search.stoppedEarly, isTrue);
    expect(report.endings, hasLength(10));
    expect(report.goals.every((entry) => entry.reached), isTrue);
    expect(report.search.allEndingsAt, lessThan(const Duration(minutes: 2)));
    expect(report.search.elapsed, lessThan(const Duration(minutes: 3)));
    expect(_entry(report, _secretEnding).run, greaterThan(1), reason: "the secret ending needs memory");
    for (final ending in report.endings) {
      expect((await replayRoute(loader, ending.route!)).endingId, ending.id);
    }
  });

  test('the full search finishes in under 30 minutes and reaches everything', () async {
    final report = await RouteCoverage(FileEngineLoader.directory(_seawall), const CoverageOptions()).run();
    _log(report, "full");
    expect(report.search.finished, isTrue);
    expect(report.search.untriedMemory, isEmpty);
    expect(report.goals.where((entry) => !entry.reached).map((entry) => entry.id), isEmpty);
    expect(report.search.elapsed, lessThan(const Duration(minutes: 30)));
  });

  test('a secret ending blocked by an impossible condition is unreachable', () async {
    final copy = Directory.systemTemp.createTempSync("seawall_blocked");
    addTearDown(() => copy.deleteSync(recursive: true));
    for (final file in Directory(_seawall).listSync().whereType<File>().where((file) => file.path.endsWith(".json"))) {
      file.copySync("${copy.path}/${file.uri.pathSegments.last}");
    }
    final sekar = File("${copy.path}/cvn_d6h_sekar.json");
    final json = jsonDecode(sekar.readAsStringSync()) as Map<String, dynamic>;
    (((json["conversations"] as List)[24] as Map)["choices"] as List)[0]["condition"] = "trust_bima >= 99";
    sekar.writeAsStringSync(jsonEncode(json));

    final report = await RouteCoverage(FileEngineLoader.directory(copy.path), const CoverageOptions()).run();
    _log(report, "blocked");
    expect(report.search.finished, isTrue);
    final secret = _entry(report, _secretEnding);
    expect(secret.verdict, CoverageVerdict.unreachable);
    expect(secret.blockers.map((blocker) => "${blocker.place}"), contains(_secretChoice));
    expect(report.endings.where((entry) => entry.reached), hasLength(9));
  });
}

CoverageEntry _entry(CoverageReport report, String id) => report.endings.singleWhere((entry) => entry.id == id);
