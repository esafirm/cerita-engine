import 'package:cerita_flutter/cerita_flutter.dart';

/// Where funnel events go: Firebase Analytics in the app, a list in tests.
abstract interface class FunnelSink {
  Future<void> log(String name, Map<String, Object> parameters);
}

/// Sends Seawall's funnel to a [FunnelSink]: playthroughs started, chapters started, the paid-day gate reached and
/// endings reached (CE-10 primary metric, Last Seen spec §7). Parameters are ids, numbers and the source-language
/// chapter name only, never what the player typed (CE-10 D3). Events of a playthrough the developer panel changed
/// aren't sent, since a jump isn't a route.
class FunnelObserver implements StoryObserver {
  final FunnelSink sink;

  const FunnelObserver(this.sink);

  @override
  Future<void> onEvent(StoryEvent event) async {
    final parameters = parametersOf(event);
    if (parameters == null) return;
    await sink.log(event.name, parameters);
  }

  /// The parameters [event] is sent with, or null when it isn't part of the funnel.
  static Map<String, Object>? parametersOf(StoryEvent event) {
    if (event.modified) return null;
    final data = event.data;
    final replay = event.kind == StoryEventKind.replay ? 1 : 0;
    final parameters = switch (event.type) {
      StoryEventType.playthroughStarted => {"how": ?data["how"]},
      StoryEventType.chapterStarted => {"chapter": ?event.chapter, "replay": replay},
      StoryEventType.gateReached => {"closed": ?data["closed"], "during": ?data["during"]},
      StoryEventType.endingReached => {
        "ending": ?data["ending"],
        "first": data["first"] == true ? 1 : 0,
        "replay": replay,
      },
      _ => null,
    };
    if (parameters == null) return null;
    return {...parameters, "locale": ?event.locale};
  }
}
