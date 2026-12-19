import 'package:cerita_core/cerita_core.dart';
import 'package:test/test.dart';

class _Loader extends EngineLoader {
  final Map<String, Map<String, dynamic>> files;

  _Loader(this.files);

  @override
  Future<EnginePackage> initialLoad() async => EnginePackage(
    profiles: ProfileData.fromJson({
      "profiles": [
        {
          "id": "bima",
          "name": "Bima",
          "sprites": ["bima_0.png"],
        },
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

Map<String, dynamic> _conversation(List<Map<String, dynamic>> items) => {
  "conversation_id": "cvn",
  "conversations": items,
};

Map<String, dynamic> _text(String text, {String? id, String? condition}) => {
  "type": "TEXT",
  "id": ?id,
  "text": text,
  "profile": "bima:0",
  "condition": ?condition,
};

Future<List<LintIssue>> _lint(Map<String, Map<String, dynamic>> files) => StoryLinter(_Loader(files)).lint();

void main() {
  group('closestName', () {
    test('suggests a name a third of its length away or closer', () {
      expect(closestName("d3_boot", ["d3_boat", "d4_pier"]), "d3_boat");
      expect(closestName("irritate", ["neutral", "irritated", "panicked"]), "irritated");
      // Two neighbours swapped is one edit.
      expect(closestName("chioce", ["choice", "custom"]), "choice");
      expect(closestName("Trust", ["trust"]), "trust");
    });

    test('suggests nothing far off, and never the name itself', () {
      expect(closestName("ask", ["leave", "pier"]), isNull);
      expect(closestName("boat", ["boat"]), isNull);
      expect(closestName("ab", ["xy"]), isNull);
      expect(closestName("x", const <String>[]), isNull);
    });

    test('takes the nearest, then the first in alphabetical order', () {
      expect(closestName("trust_bma", ["trust_bima", "trust_bia"]), "trust_bia");
      expect(closestName("cat", ["cut", "bat"]), "bat");
    });

    test('a suggestion is its own sentence', () {
      expect(withSuggestion("Target 'x' doesn't exist", "y"), "Target 'x' doesn't exist. Did you mean 'y'?");
      expect(withSuggestion("Use e.g. 1s.", "y"), "Use e.g. 1s. Did you mean 'y'?");
      expect(withSuggestion("Plain", null), "Plain");
    });
  });

  group('StoryLinter suggestions', () {
    test('a mistyped target names the closest conversation, keeping a label it has', () async {
      final issues = await _lint({
        "index": _conversation([
          {"type": "JUMP", "target": "d3_boot", "condition": "x"},
          {"type": "JUMP", "target": "d3_boot#ask", "condition": "x"},
          {"type": "JUMP", "target": "d3_boot#nope", "condition": "x"},
          {"type": "JUMP", "target": "faraway"},
        ]),
        "d3_boat": _conversation([_text("Hi", id: "ask")]),
      });
      final targets = issues.where((issue) => issue.check == LintChecks.target).toList();
      expect([for (final issue in targets) issue.suggestion], ["d3_boat", "d3_boat#ask", null, null]);
      expect(targets.first.message, "Target 'd3_boot' doesn't exist. Did you mean 'd3_boat'?");
    });

    test('a mistyped label names the closest label of that conversation, as written', () async {
      final issues = await _lint({
        "index": _conversation([
          {"type": "JUMP", "target": "#aks", "condition": "x"},
          {"type": "JUMP", "target": "d3_boat#aks"},
          _text("Hi", id: "ask"),
        ]),
        "d3_boat": _conversation([_text("Hi", id: "ask")]),
      });
      expect(
        [for (final issue in issues.where((issue) => issue.check == LintChecks.target)) issue.suggestion],
        ["#ask", "d3_boat#ask"],
      );
    });

    test('a variable read but never set names the closest variable that is set', () async {
      final issues = await _lint({
        "index": _conversation([
          {
            "type": "SET",
            "effects": [
              {"variable": "trust_bima", "op": "add", "value": 1},
              {"variable": "saw_boat", "op": "meta_set"},
            ],
          },
          _text("Hi", condition: "trust_bma > 1 && meta.flag.saw_bot && nothing_close"),
          {"type": "ENDING", "ending_id": "end_true", "category": "TRUE", "title": "The end"},
        ]),
      });
      final unset = {
        for (final issue in issues)
          if (issue.check == LintChecks.unsetVariable) issue.message.split("'")[1]: issue.suggestion,
      };
      expect(unset, {"trust_bma": "trust_bima", "meta.flag.saw_bot": "meta.flag.saw_boat", "nothing_close": null});
    });

    test('every issue names a known check', () async {
      final issues = await _lint({
        "index": _conversation([
          _text("{shaek}", condition: "lost"),
          {"type": "JUMP", "target": "nowhere"},
          _text("dead"),
          {"type": "TEXT", "id": "a", "text": "x", "profile": "nobody:0"},
          {"type": "TEXT", "id": "a", "text": "x", "profile": "bima:0"},
        ]),
        "lonely": _conversation([_text("nobody comes")]),
      });
      expect(issues, isNotEmpty);
      for (final issue in issues) {
        expect(LintChecks.all, contains(issue.check), reason: issue.message);
      }
      expect(
        {for (final issue in issues) issue.check},
        containsAll([
          LintChecks.textTag,
          LintChecks.unsetVariable,
          LintChecks.target,
          LintChecks.unreachableItem,
          LintChecks.character,
          LintChecks.label,
          LintChecks.unreachableConversation,
        ]),
      );
    });
  });
}
