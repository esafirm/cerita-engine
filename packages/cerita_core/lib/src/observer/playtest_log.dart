import 'dart:convert';

import '../state/story_storage.dart';
import 'story_observer.dart';

/// The built-in observer for playtests (presentation modes §9.3): keeps events as lines of JSON in the story's
/// [storage], and exports them as text. Events are written when the session pauses, so an app killed before that
/// loses the events since the last write. Past [maxBytes] the oldest events are dropped and counted.
class PlaytestLog implements StoryObserver {
  static const version = 1;

  final StoryStorage storage;
  final int maxBytes;

  final List<String> _lines = [];
  int _bytes = 0;
  int _dropped = 0;
  Future<void>? _loaded;

  PlaytestLog(this.storage, {this.maxBytes = 256 * 1024});

  @override
  Future<void> onEvent(StoryEvent event) async {
    await _load();
    _append(jsonEncode(event.toJson()));
    if (event.type == StoryEventType.sessionPaused) await _write();
  }

  /// How many events the log holds.
  Future<int> get length async {
    await _load();
    return _lines.length;
  }

  /// Writes the log to storage now.
  Future<void> save() async {
    await _load();
    await _write();
  }

  /// The log as text: a summary line, then one event per line, oldest first. The summary names the last
  /// position: where the session paused, or the position of the most recent event when it never paused after it.
  Future<String> export() async {
    await _load();
    final last = _lines.isEmpty ? null : jsonDecode(_lines.last) as Map<String, dynamic>;
    final summary = {
      "playtest_log": version,
      "events": _lines.length,
      "dropped": _dropped,
      "last_position": last?["at"],
      "last_position_is": last == null
          ? null
          : last["event"] == StoryEventType.sessionPaused.name
          ? "session_paused"
          : "last_observed",
    };
    return [jsonEncode(summary), ..._lines].join("\n");
  }

  /// Empties the log, in memory and in storage.
  Future<void> clear() async {
    await _load();
    _lines.clear();
    _bytes = 0;
    _dropped = 0;
    await storage.savePlaytestLog(null);
  }

  Future<void> _load() => _loaded ??= () async {
    final stored = await storage.loadPlaytestLog();
    if (stored == null || stored.isEmpty) return;
    final lines = const LineSplitter().convert(stored);
    if (lines.isEmpty) return;
    try {
      final header = jsonDecode(lines.first) as Map<String, dynamic>;
      _dropped += (header["dropped"] as num?)?.toInt() ?? 0;
    } catch (_) {
      // A damaged header loses only its count.
    }
    for (final line in lines.skip(1)) {
      if (line.isNotEmpty) _append(line);
    }
  }();

  void _append(String line) {
    _lines.add(line);
    _bytes += _size(line);
    while (_bytes > maxBytes && _lines.length > 1) {
      _bytes -= _size(_lines.removeAt(0));
      _dropped++;
    }
  }

  static int _size(String line) => utf8.encode(line).length + 1;

  Future<void> _write() => storage.savePlaytestLog(
    [
      jsonEncode({"playtest_log": version, "dropped": _dropped}),
      ..._lines,
    ].join("\n"),
  );
}
