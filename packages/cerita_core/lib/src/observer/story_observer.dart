import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;
import 'dart:math';

/// What happened, see `specs/engine-and-state.md` §11.3. [name] is the wire name and never changes.
enum StoryEventType {
  playthroughStarted("playthrough_started"),
  positionRestored("position_restored"),
  chapterStarted("chapter_started"),
  choiceMade("choice_made"),
  evidenceAnswered("evidence_answered"),
  inputAnswered("input_answered"),

  /// Reserved for custom steps (CE-11). Not sent yet.
  customStepAnswered("custom_step_answered"),
  clueFound("clue_found"),
  galleryUnlocked("gallery_unlocked"),
  checkpointUnlocked("checkpoint_unlocked"),
  endingReached("ending_reached"),
  gateReached("gate_reached"),
  callHungUp("call_hung_up"),
  developerChange("developer_change"),
  skip("skip"),
  auto("auto"),
  saved("saved"),
  sessionPaused("session_paused"),
  sessionResumed("session_resumed"),
  settings("settings");

  final String name;

  const StoryEventType(this.name);
}

/// How an event relates to the playthrough (PRD CE-10 D4).
enum StoryEventKind {
  /// The player did it now.
  action,

  /// A load, rollback or reopened gate put the playthrough back.
  restore,

  /// Part of a Chapter replay.
  replay,
}

/// An item of the story: [index] in [conversation], and its `id` as [label] when it has one.
class StoryPosition {
  final String conversation;
  final int index;
  final String? label;

  const StoryPosition(this.conversation, this.index, {this.label});

  Map<String, Object?> toJson() => {"conversation": conversation, "index": index, if (label != null) "label": label};

  @override
  bool operator ==(Object other) =>
      other is StoryPosition && other.conversation == conversation && other.index == index && other.label == label;

  @override
  int get hashCode => Object.hash(conversation, index, label);

  @override
  String toString() => "$conversation#$index${label == null ? "" : " ($label)"}";
}

/// One thing that happened in a playthrough. Every event carries the envelope (engine §11.2) and its own [data],
/// which holds only JSON values: strings, numbers, booleans, null, and maps or lists of them.
class StoryEvent {
  final StoryEventType type;
  final StoryEventKind kind;
  final DateTime time;

  /// Counts the session's events from 1.
  final int seq;
  final String session;

  /// Null only for a gate that blocked an entry.
  final String? playthrough;

  /// The developer panel changed this playthrough.
  final bool modified;
  final String? locale;

  /// The current chapter in the story's source language.
  final String? chapter;

  /// The item the event is about, else the last item delivered. Null only for a gate that blocked an entry.
  final StoryPosition? at;

  /// The event's own fields.
  final Map<String, Object?> data;

  /// Events this observer's queue dropped before this one.
  final int dropped;

  const StoryEvent({
    required this.type,
    required this.kind,
    required this.time,
    required this.seq,
    required this.session,
    this.playthrough,
    this.modified = false,
    this.locale,
    this.chapter,
    this.at,
    this.data = const {},
    this.dropped = 0,
  });

  String get name => type.name;

  StoryEvent withDropped(int dropped) => StoryEvent(
    type: type,
    kind: kind,
    time: time,
    seq: seq,
    session: session,
    playthrough: playthrough,
    modified: modified,
    locale: locale,
    chapter: chapter,
    at: at,
    data: data,
    dropped: dropped,
  );

  Map<String, Object?> toJson() => {
    "event": type.name,
    "kind": kind.name,
    "time": time.toUtc().toIso8601String(),
    "seq": seq,
    "session": session,
    "playthrough": playthrough,
    "modified": modified,
    "locale": locale,
    "chapter": chapter,
    "at": at?.toJson(),
    if (dropped > 0) "dropped": dropped,
    ...data,
  };

  @override
  String toString() => "StoryEvent(${toJson()})";
}

/// Receives story events. It can't change the story. Return a [Future] for slow work: the next event waits for
/// it, the story doesn't.
abstract interface class StoryObserver {
  FutureOr<void> onEvent(StoryEvent event);
}

/// The observers of one app session, each with its own bounded queue (engine §11.4), and the session id.
class StoryObservers {
  final int queueSize;
  final Random _random;
  final List<_ObserverQueue> _queues;

  /// One per app run.
  late final String sessionId;
  int _seq = 0;

  StoryObservers(Iterable<StoryObserver> observers, {this.queueSize = 500, Random? random, String? sessionId})
    : _random = random ?? Random.secure(),
      _queues = [] {
    assert(queueSize > 0);
    _queues.addAll([for (final observer in observers) _ObserverQueue(observer, queueSize)]);
    this.sessionId = sessionId ?? newId();
  }

  bool get isEmpty => _queues.isEmpty;

  /// 32 hex digits.
  String newId() => [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, "0")].join();

  /// The next [StoryEvent.seq].
  int nextSeq() => ++_seq;

  /// Queues [event] for every observer. Never waits.
  void add(StoryEvent event) {
    for (final queue in _queues) {
      queue.add(event);
    }
  }

  /// Completes once every queue is empty.
  Future<void> flush() => Future.wait([for (final queue in _queues) queue.idle]);
}

class _ObserverQueue {
  final StoryObserver observer;
  final int size;
  final ListQueue<StoryEvent> _events = ListQueue();
  int _dropped = 0;
  bool _draining = false;
  Completer<void>? _idle;

  _ObserverQueue(this.observer, this.size);

  Future<void> get idle {
    if (!_draining && _events.isEmpty) return Future.value();
    return (_idle ??= Completer()).future;
  }

  void add(StoryEvent event) {
    _events.add(event);
    while (_events.length > size) {
      _events.removeFirst();
      _dropped++;
    }
    if (_draining) return;
    _draining = true;
    Timer.run(_drain);
  }

  Future<void> _drain() async {
    while (_events.isNotEmpty) {
      var event = _events.removeFirst();
      if (_dropped > 0) {
        event = event.withDropped(_dropped);
        _dropped = 0;
      }
      try {
        final result = observer.onEvent(event);
        if (result is Future) await result;
      } catch (error, stack) {
        developer.log("Observer failed on ${event.name}", name: "StoryObserver", error: error, stackTrace: stack);
      }
    }
    _draining = false;
    final idle = _idle;
    _idle = null;
    idle?.complete();
  }
}
