import 'package:cerita_core/cerita_core.dart' as core;
import 'package:cerita_tools/cerita_tools.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

const _clues = "clues:\n  boat:\n    title: Boat\n";
const _channels = "nora_chat:\n  name: Nora\n  members: [nora]\n";

const _script = '''
@conversation index
@scene VN
nora
  en: Hi
nora:smile [if meta.flag.saw_boat]
  en: Again
clue boat
remember saw_boat
input NAME
  en: Name?
evidence PRESENTED
  en: Show me
? boat
  -> #after
? [fallback]
  -> #after
narration label=after [if clue_boat]
  en: {{NAME}} found it
stage
  show nora:open
  hide nora
-> chat
@conversation chat
@scene CHAT channel=nora_chat
nora
  en: Bye
''';

String _uses(NameEntry entry) => [for (final use in entry.uses) "${use.span.line} ${use.role}"].join(", ");

void main() {
  final index = StoryIndex(story({"a.cerita": _script}, clues: _clues, channels: _channels));

  test('a speaker is used by lines, stage actions and channels, an expression by its lines', () {
    expect(_uses(index.lookup("nora").single), "3 member, 3 line, 5 line, 20 show, 21 hide, 25 line");
    // A line without an expression uses the first one, as lint counts it. `hide` names no expression.
    expect(_uses(index.lookup("nora:open").single), "3 line, 20 show, 25 line");
    expect(_uses(index.lookup("nora:smile").single), "5 line");
  });

  test('a variable tells setting from reading, a fact is meta.flag.<name> and a clue is clue_<id>', () {
    expect(_uses(index.lookup("NAME").single), "9 set, 18 read");
    expect(_uses(index.lookup("meta.flag.saw_boat").single), "5 read, 8 set");
    final clue = index.lookup("clue_boat").single;
    expect(clue.kind, NameKind.clue);
    expect(_uses(clue), "7 award, 13 answer, 17 read");
    expect(index.lookup("boat").single, same(clue));
  });

  test('a label is looked up with or without its conversation', () {
    final label = index.lookup("#after").single;
    expect(label.name, "index#after");
    expect(_uses(label), "14 answer, 16 answer");
    expect(index.lookup("index#after").single, same(label));
    expect(index.lookup("chat#after"), isEmpty);
  });

  test('a conversation names its labels and where it leads', () {
    final conversation = index.lookup("index").single;
    expect(conversation.details["leads_to"], ["chat"]);
    expect([for (final label in conversation.details["labels"] as List) (label as Map)["name"]], ["after"]);
    expect(_uses(index.lookup("chat").single), "22 jump");
  });

  test('a name that is missing gets the closest of the kinds it could be', () {
    expect(index.lookup("nroa"), isEmpty);
    expect(index.suggest("nroa"), "nora");
    expect(index.suggest("#atfer"), "#after");
    expect(index.suggest("nora:smiel"), "nora:smile");
    expect(index.suggest("zzz"), isNull);
  });

  group('Seawall', () {
    final project = StoryProject.load(p.join("..", "..", "samples", "last_seen", "story"));
    final index = StoryIndex(project);

    test('every target the engine follows is a use of its conversation and label', () async {
      final loader = CompiledStoryLoader.fromCompiled(compileStory(project).files);
      final byConversation = <String, int>{}, byLabel = <String, int>{};
      for (final key in await loader.listConversationKeys()) {
        for (final link in core.StoryLink.of(await loader.loadConversation(key))) {
          byConversation.update(link.targetKey, (count) => count + 1, ifAbsent: () => 1);
          if (link.targetLabel case final label?) {
            byLabel.update("${link.targetKey}#$label", (count) => count + 1, ifAbsent: () => 1);
          }
        }
      }
      expect(byConversation, isNotEmpty);
      expect(
        {for (final entry in index.all(NameKind.conversation)) entry.name: entry.uses.length},
        {for (final entry in index.all(NameKind.conversation)) entry.name: byConversation[entry.name] ?? 0},
      );
      expect(
        {for (final entry in index.all(NameKind.label)) entry.name: entry.uses.length},
        {for (final entry in index.all(NameKind.label)) entry.name: byLabel[entry.name] ?? 0},
      );
      // Every conversation and every label a target names is defined.
      expect(
        byConversation.keys.toSet().difference({for (final entry in index.all(NameKind.conversation)) entry.name}),
        isEmpty,
      );
      expect(byLabel.keys.toSet().difference({for (final entry in index.all(NameKind.label)) entry.name}), isEmpty);
    });

    test('every speaker reference in the compiled story is a use of that speaker', () async {
      final loader = CompiledStoryLoader.fromCompiled(compileStory(project).files);
      final keyOf = {for (final profile in project.cast.profiles.values) profile.id: profile.key};
      final references = <String, int>{};
      void count(String? id) {
        if (id == null || id == core.ProfileInfo.playerId) return;
        references.update(keyOf[id]!, (count) => count + 1, ifAbsent: () => 1);
      }

      for (final key in await loader.listConversationKeys()) {
        final conversation = await loader.loadConversation(key);
        count(conversation.scene.owner);
        for (final item in conversation.conversations) {
          count(item.getProfileInfo()?.id);
          if (item is! core.StageItemType) continue;
          for (final action in item.actions) {
            switch (action) {
              case core.ShowAction(:final profile):
                count(profile.id);
              case core.HideAction(:final profileId):
                count(profileId);
              case core.MoveAction(:final profileId):
                count(profileId);
              default:
                break;
            }
          }
        }
      }
      for (final channel in project.channels ?? const <ChannelDef>[]) {
        [...channel.members, ?channel.owner].map((key) => project.cast[key]!.id).forEach(count);
      }
      expect(
        {for (final entry in index.all(NameKind.speaker)) entry.name: entry.uses.length},
        {for (final entry in index.all(NameKind.speaker)) entry.name: references[entry.name] ?? 0},
      );
    });

    test('every variable is set somewhere, apart from those the engine sets itself', () {
      final unset = [
        for (final entry in index.all(NameKind.variable))
          if (!entry.uses.any((use) => use.role == "set")) entry.name,
      ];
      // Seawall lints clean, so a variable read but never set is one the engine or the memory sets.
      expect(unset.where((name) => !name.startsWith("meta.") && name != "NAME"), isEmpty);
      expect(index.all(NameKind.variable).length, greaterThan(20));
      expect(index.all(NameKind.clue), isNotEmpty);
      expect(index.all(NameKind.clue).every((clue) => clue.uses.any((use) => use.role == "award")), isTrue);
    });
  });
}
