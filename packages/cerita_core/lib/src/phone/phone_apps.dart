import '../data/items/base.dart';
import '../data/items/phone.dart';
import '../data/scene.dart';
import '../state/transcript.dart';

/// One app on one phone: [SceneMode.mail], [SceneMode.feed] or [SceneMode.notes], on [owner]'s phone (null for the
/// player's).
typedef PhoneAppKey = ({SceneMode mode, String? owner});

/// A follow-up shown under a mail, post or note: a comment, a note entry, or the phone owner's reply.
class PhonePart {
  final TranscriptEntry entry;

  /// The comment or note entry. Null for a reply.
  final PhoneItemType? item;

  /// The reply's text. Null for an item.
  final String? reply;

  const PhonePart.item(this.entry, PhoneItemType this.item) : reply = null;

  const PhonePart.reply(this.entry, String this.reply) : item = null;

  bool get isReply => item == null;
}

/// A mail, a post or a note, with what followed it.
class PhoneThread {
  final String id;

  /// The mail, the post, or the note's first entry.
  final PhoneItemType head;

  /// Replies to a mail, comments under a post, a note's later entries and replies.
  final List<PhonePart> parts = [];

  /// Mails: whether the story opened it.
  bool read;

  /// The transcript index of its last change, which orders the list: newest first.
  int changed;

  /// Notes: the latest title any entry gave it.
  String? title;

  PhoneThread(this.id, this.head, {required this.changed, this.read = true}) : title = _title(head);

  static String? _title(PhoneItemType item) => item is NoteItemType ? item.title : null;

  /// When it was last changed, as the app shows it: a note's latest entry's date, else the head's time.
  String? get time {
    for (final part in parts.reversed) {
      if (part.item?.time case final time?) return time;
    }
    return head.time;
  }

  /// Every note entry in order, the first one included.
  Iterable<PhoneItemType> get entries => [head, for (final part in parts) ?part.item];
}

/// What one app shows, rebuilt from the transcript (presentation modes §1.3).
class PhoneApp {
  final PhoneAppKey key;

  /// Mails, posts or notes in delivery order. See [list] for the order the app shows.
  final List<PhoneThread> threads;

  /// The mail, post or note the story opened last, or null for the list.
  final String? opened;

  /// Feed: the account whose profile the story opened last, when no post was opened after it.
  final String? profile;

  const PhoneApp(this.key, this.threads, {this.opened, this.profile});

  SceneMode get mode => key.mode;

  String? get owner => key.owner;

  /// The list the app shows: newest change first.
  List<PhoneThread> get list => [...threads]..sort((a, b) => b.changed.compareTo(a.changed));

  PhoneThread? byId(String? id) => id == null ? null : threads.where((thread) => thread.id == id).lastOrNull;

  /// Feed: an account's posts, newest first.
  List<PhoneThread> postsBy(String profileId) => [
    for (final thread in list)
      if (thread.head.getProfileInfo()?.id == profileId) thread,
  ];

  /// Builds every app the [history] used, in the order the story first opened them. [itemOf] gives an entry's item
  /// in the active language and [replyOf] a player reply's text, as the UI shows them.
  static List<PhoneApp> fromHistory(
    Iterable<TranscriptEntry> history, {
    required ItemType? Function(TranscriptEntry entry) itemOf,
    required String? Function(TranscriptEntry entry) replyOf,
  }) {
    final builders = <PhoneAppKey, _Builder>{};
    var index = 0;
    for (final entry in history) {
      final i = index++;
      if (!entry.mode.isApp) continue;
      final builder = builders.putIfAbsent((mode: entry.mode, owner: entry.owner), _Builder.new);
      if (entry.isPlayer) {
        final reply = replyOf(entry);
        if (reply != null && reply.isNotEmpty) builder.reply(entry, reply, i);
      } else {
        builder.add(entry, itemOf(entry), i);
      }
    }
    return [for (final MapEntry(:key, value: builder) in builders.entries) builder.build(key)];
  }

  /// The app [key] as [history] leaves it, or null when the story hasn't opened it.
  static PhoneApp? of(
    PhoneAppKey key,
    Iterable<TranscriptEntry> history, {
    required ItemType? Function(TranscriptEntry entry) itemOf,
    required String? Function(TranscriptEntry entry) replyOf,
  }) => fromHistory(
    history.where((entry) => entry.mode == key.mode && entry.owner == key.owner),
    itemOf: itemOf,
    replyOf: replyOf,
  ).firstOrNull;
}

class _Builder {
  final Map<String, PhoneThread> _threads = {};
  String? _opened;
  String? _profile;

  void add(TranscriptEntry entry, ItemType? item, int index) {
    switch (item) {
      case MailItemType(:final mailId):
        _put(PhoneThread(mailId, item, changed: index, read: false));
      case PostItemType(:final postId):
        _put(PhoneThread(postId, item, changed: index));
      case CommentItemType(:final postId):
        _threads[postId]?.parts.add(PhonePart.item(entry, item));
      case NoteItemType(:final noteId):
        final note = _threads[noteId];
        if (note == null) {
          _put(PhoneThread(noteId, item, changed: index));
        } else {
          note
            ..parts.add(PhonePart.item(entry, item))
            ..changed = index
            ..title = item.title ?? note.title;
        }
        _opened = noteId;
      case OpenItemType(:final kind, :final target):
        if (kind == PhoneTarget.profile) {
          _profile = target;
          _opened = null;
        } else {
          _opened = target;
          _profile = null;
          _threads[target]?.read = true;
        }
      default:
        break;
    }
  }

  /// The owner's reply goes to the opened item: a mail's reply, a comment, a note entry. With nothing opened, it
  /// goes to the newest mail, post or note.
  void reply(TranscriptEntry entry, String text, int index) {
    final thread = _threads[_opened] ?? _threads.values.lastOrNull;
    if (thread == null) return;
    thread.parts.add(PhonePart.reply(entry, text));
    if (entry.mode != SceneMode.feed) thread.changed = index;
  }

  void _put(PhoneThread thread) {
    _threads.remove(thread.id);
    _threads[thread.id] = thread;
  }

  PhoneApp build(PhoneAppKey key) => PhoneApp(
    key,
    _threads.values.toList(),
    opened: _threads.containsKey(_opened) ? _opened : null,
    profile: _profile,
  );
}
