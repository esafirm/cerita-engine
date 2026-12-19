import 'package:cerita_core/cerita_core.dart';
import 'package:test/test.dart';

/// Phone apps (backlog CE-14). See `specs/data-schema.md` section 4.14 and presentation modes §1.3.

class _Loader extends EngineLoader {
  final Map<String, Map<String, dynamic>> files;

  _Loader(this.files);

  @override
  Future<EnginePackage> initialLoad() async => EnginePackage(
    profiles: ProfileData.fromJson({
      "profiles": [
        {"id": "bima", "name": "Bima"},
        {"id": "sekar", "name": "Sekar"},
        {"id": "pod", "name": "Suara Pesisir", "handle": "@pod"},
      ],
    }),
    conversation: await loadConversation(Conversation.indexKey),
  );

  @override
  Future<Conversation> loadConversation(String conversationId) async =>
      Conversation.fromJson(files[conversationId]!, key: conversationId);

  @override
  Future<List<String>> listConversationKeys() async => files.keys.toList();
}

const _end = {"type": "ENDING", "ending_id": "end", "category": "NORMAL", "title": "End"};

Map<String, dynamic> _mail(String id, {String subject = "Hi"}) => {
  "type": "MAIL",
  "mail": id,
  "profile": "bima",
  "subject": {"id": "Halo $subject", "en": subject},
  "text": {"id": "Isi", "en": "Body"},
};

Map<String, dynamic> _entry(String mode, Map<String, dynamic>? item, {String? owner, String? reply}) => {
  "conversation_key": "c",
  "mode": mode,
  "owner": ?owner,
  "item": ?item,
  "player_text": ?reply,
};

PhoneApp _app(List<Map<String, dynamic>> entries, SceneMode mode, {String? owner, String locale = "en"}) {
  final localizer = Localizer(locale: locale, sourceLocale: "id");
  return PhoneApp.of(
    (mode: mode, owner: owner),
    [for (final json in entries) TranscriptEntry.fromJson(json)],
    itemOf: (entry) => entry.itemIn(localizer),
    replyOf: (entry) => localizer.maybe(entry.playerText),
  )!;
}

Future<List<String>> _lint(Map<String, Map<String, dynamic>> files) async => [
  for (final issue in await StoryLinter(_Loader(files)).lint())
    if (issue.check == LintChecks.phoneApp || issue.check == LintChecks.character) issue.message,
];

void main() {
  group("items", () {
    test("a mail reads every field in the active language", () {
      final mail = ItemType.fromJson({
        ..._mail("fwd"),
        "to": {"id": "saya", "en": "me"},
        "time": "21:40",
        "image": "a.webp",
        "unlock_id": "a",
      }, localizer: const Localizer(locale: "en", sourceLocale: "id"));
      expect(mail, isA<MailItemType>());
      mail as MailItemType;
      expect((mail.mailId, mail.subject, mail.text, mail.to, mail.time), ("fwd", "Hi", "Body", "me", "21:40"));
      expect(mail.getProfileInfo()?.id, "bima");
      expect(mail.galleryItem()?.unlockId, "a");
    });

    test("a mail's header and a photo title fill in variables", () {
      final json = interpolateItemJson(
        {
          "type": "MAIL",
          "subject": {"en": "Re: {{NAME}}"},
          "from": "{{NAME}}",
          "to": "{{NAME}}",
          "cc": "{{NAME}}",
          "image_title": "{{NAME}}'s photo",
        },
        {"NAME": "Raka"},
      );
      expect(
        [json["subject"]["en"], json["from"], json["to"], json["cc"], json["image_title"]],
        ["Re: Raka", "Raka", "Raka", "Raka", "Raka's photo"],
      );
    });

    test("OPEN names one thing to open", () {
      final open = ItemType.fromJson({"type": "OPEN", "profile": "pod"}) as OpenItemType;
      expect((open.kind, open.target), (PhoneTarget.profile, "pod"));
      expect(() => ItemType.fromJson({"type": "OPEN"}), throwsFormatException);
    });

    test("a scene keeps its owner, and a transcript entry its phone", () {
      final scene = Scene.fromJson({"mode": "NOTES", "owner": "sekar"});
      expect((scene.mode.isApp, scene.owner), (true, "sekar"));
      expect(Scene.fromJson(scene.toJson()), scene);
      final entry = TranscriptEntry.fromJson(_entry("NOTES", null, owner: "sekar", reply: "x"));
      expect(TranscriptEntry.fromJson(entry.toJson()).owner, "sekar");
    });
  });

  group("PhoneApp", () {
    test("a mail stays unread until the story opens it, across scenes", () {
      final app = _app([
        _entry("MAIL", _mail("a")),
        _entry("VN", {"type": "NARRATION", "text": "Later"}),
        _entry("MAIL", _mail("b", subject: "Second")),
        _entry("MAIL", {"type": "OPEN", "mail": "a"}),
      ], SceneMode.mail);
      expect([for (final thread in app.list) (thread.id, thread.read)], [("b", false), ("a", true)]);
      expect(app.opened, "a");
      expect((app.byId("b")!.head as MailItemType).subject, "Second");
    });

    test("the owner's reply goes to the opened mail", () {
      final app = _app([
        _entry("MAIL", _mail("a")),
        _entry("MAIL", {"type": "OPEN", "mail": "a"}),
        _entry("MAIL", null, reply: "Thanks"),
      ], SceneMode.mail);
      expect([for (final part in app.byId("a")!.parts) part.reply], ["Thanks"]);
    });

    test("with no mail opened, the reply answers the newest one", () {
      final app = _app([
        _entry("MAIL", _mail("a")),
        _entry("MAIL", _mail("b")),
        _entry("MAIL", null, reply: "Thanks"),
      ], SceneMode.mail);
      expect([for (final part in app.byId("b")!.parts) part.reply], ["Thanks"]);
      expect(app.byId("a")!.parts, isEmpty);
    });

    test("comments and replies go under their post, and a profile opens", () {
      final app = _app([
        _entry("FEED", {"type": "POST", "post": "p1", "profile": "pod", "text": "First", "likes": 3}),
        _entry("FEED", {"type": "POST", "post": "p2", "profile": "pod", "text": "Second"}),
        _entry("FEED", {"type": "COMMENT", "post": "p1", "profile": "sekar", "text": "Nice"}),
        _entry("FEED", null, reply: "Me too"),
        _entry("FEED", {"type": "OPEN", "profile": "pod"}),
      ], SceneMode.feed);
      expect([for (final part in app.byId("p1")!.parts) part.item?.getText()], ["Nice"]);
      // No post was opened, so the reply is a comment under the newest one.
      expect([for (final part in app.byId("p2")!.parts) part.reply], ["Me too"]);
      expect((app.opened, app.profile), (null, "pod"));
      expect([for (final post in app.postsBy("pod")) post.id], ["p2", "p1"]);
    });

    test("a note collects its entries and opens with them", () {
      final app = _app(
        [
          _entry("NOTES", {
            "type": "NOTE",
            "note": "n",
            "title": {"id": "Judul", "en": "Title"},
            "time": "Monday",
            "text": "One",
          }, owner: "sekar"),
          _entry("NOTES", {"type": "NOTE", "note": "n", "text": "Two"}, owner: "sekar"),
          _entry("NOTES", null, owner: "sekar", reply: "Three"),
        ],
        SceneMode.notes,
        owner: "sekar",
        locale: "id",
      );
      final note = app.byId("n")!;
      expect((app.opened, note.title, note.time), ("n", "Judul", "Monday"));
      expect([for (final entry in note.entries) entry.getText()], ["One", "Two"]);
      expect(note.parts.last.reply, "Three");
    });

    test("each phone has its own apps", () {
      final entries = [
        _entry("NOTES", {"type": "NOTE", "note": "mine", "title": "Mine", "text": "x"}),
        _entry("NOTES", {"type": "NOTE", "note": "hers", "title": "Hers", "text": "y"}, owner: "sekar"),
      ];
      expect([for (final note in _app(entries, SceneMode.notes).list) note.id], ["mine"]);
      expect([for (final note in _app(entries, SceneMode.notes, owner: "sekar").list) note.id], ["hers"]);
      expect(
        PhoneApp.fromHistory(
          [for (final json in entries) TranscriptEntry.fromJson(json)],
          itemOf: (entry) => entry.itemType,
          replyOf: (_) => null,
        ).map((app) => app.key),
        [(mode: SceneMode.notes, owner: null), (mode: SceneMode.notes, owner: "sekar")],
      );
    });
  });

  group("engine", () {
    test("an app scene lands on its owner's phone and a post's photo joins the Gallery", () async {
      final files = {
        Conversation.indexKey: {
          "conversation_id": "cvn",
          "scene": {"mode": "FEED", "owner": "sekar"},
          "conversations": [
            {
              "type": "POST",
              "post": "p",
              "profile": "pod",
              "text": "Soon",
              "image": "teaser.webp",
              "unlock_id": "teaser",
            },
            {"type": "OPEN", "post": "p"},
            _end,
          ],
        },
      };
      final engine = RealFsseEngine(_Loader(files));
      await engine.start();
      await engine.next();
      await engine.next();
      expect(
        [for (final entry in engine.history) (entry.mode, entry.owner)],
        [(SceneMode.feed, "sekar"), (SceneMode.feed, "sekar")],
      );
      expect(engine.meta.unlockedMediaIds, contains("teaser"));
      final catalog = StoryCatalog([await _Loader(files).loadConversation(Conversation.indexKey)]);
      expect([for (final entry in catalog.media) entry.item.unlockId], ["teaser"]);
    });
  });

  group("lint", () {
    Map<String, Map<String, dynamic>> story(String mode, List<Map<String, dynamic>> items, {String? owner}) => {
      Conversation.indexKey: {
        "conversation_id": "cvn",
        "scene": {"mode": mode, "owner": ?owner},
        "conversations": [...items, _end],
      },
    };

    test("a clean inbox has no problems", () async {
      expect(
        await _lint(
          story("MAIL", [
            _mail("a"),
            {"type": "OPEN", "mail": "a"},
          ]),
        ),
        isEmpty,
      );
    });

    test("the story can open the player's own profile", () async {
      expect(
        await _lint(
          story("FEED", [
            {"type": "OPEN", "profile": "player"},
          ]),
        ),
        isEmpty,
      );
    });

    test("items outside their app, names that don't exist and a mail without a sender", () async {
      expect(
        await _lint(
          story("MAIL", [
            _mail("a"),
            _mail("a"),
            {"type": "MAIL", "mail": "b", "subject": "S", "text": "T"},
            {"type": "OPEN", "mail": "c"},
            {"type": "POST", "post": "p", "profile": "pod", "text": "x"},
            {"type": "OPEN", "profile": "podd"},
          ], owner: "sekr"),
        ),
        [
          "Unknown character 'sekr' as the scene's owner. Did you mean 'sekar'?",
          "MAIL id 'a' is used twice. The first one is at index#0",
          "A mail needs a sender: by=<speaker> or a from text",
          "No mail has id 'c'. Did you mean 'a'?",
          "A post only goes in a FEED scene, not in a MAIL scene",
          "Opening a post or profile only goes in a FEED scene, not in a MAIL scene",
          "Unknown character 'podd'. Did you mean 'pod'?",
        ],
      );
    });

    test("an owner is only for app scenes, and a note's first entry wants a title", () async {
      expect(await _lint(story("CHAT", const [], owner: "sekar")), [
        "Only a phone app scene (MAIL, FEED or NOTES) takes an owner",
      ]);
      expect(
        await _lint(
          story("NOTES", [
            {"type": "NOTE", "note": "n", "text": "x"},
          ]),
        ),
        ["The first entry of note 'n' has no title, so the notes list shows none"],
      );
    });
  });
}
