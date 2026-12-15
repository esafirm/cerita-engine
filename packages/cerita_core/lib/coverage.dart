/// Route coverage (authoring tools §6): plays a story down every route and reports what no route reaches. Runs on
/// the Dart VM only, so it is kept out of `cerita_core.dart`, which also runs on the web.
library;

export 'src/tools/route_coverage/report.dart';
export 'src/tools/route_coverage/route.dart';
export 'src/tools/route_coverage/route_coverage.dart' show CoverageOptions, RouteCoverage;
export 'src/tools/route_coverage/route_tests.dart';
export 'src/tools/route_coverage/scripted_rolls.dart';
