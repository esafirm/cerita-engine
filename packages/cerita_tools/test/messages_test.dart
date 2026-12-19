import 'package:cerita_core/cerita_core.dart' show LintChecks;
import 'package:cerita_tools/cerita_tools.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Every check lint can report, with an example and the exact message it gives (spec §3.1, CE-12 10.1). Each
/// message was reviewed against the rules: it names what is wrong, gives the usual fix in script syntax, and a name
/// that doesn't exist gets the closest one. A new check needs an example here, so its messages get the same review.
class _Example {
  final String check;
  final String name;
  final StoryProject Function() project;
  final String message;

  _Example(this.check, this.name, this.project, this.message);
}

const _bilingual = "source_locale: id\nlocales: [id, en]\n";
const _clues = "clues:\n  boat:\n    title: Boat\n";
const _channels = "nora_chat:\n  name: Nora\n  members: [nora]\n";

/// A story whose `index` is [body], with a sound ending after it so only the problem shown is reported.
StoryProject _index(String body, {String config = "source_locale: en\n", String? clues, String? channels}) =>
    story({"a.cerita": "@conversation index\n$body"}, config: config, clues: clues, channels: channels);

/// Checks that scripts can't produce: the compiler only writes JSON that loads, and the parser takes no `choice`
/// without options. cerita_core's own tests cover them.
const _engineOnly = {LintChecks.load, LintChecks.choice};

final _examples = [
  // Script checks.
  _Example(
    ScriptChecks.syntax,
    "an attribute the statement doesn't take, with the closest it does",
    () => _index("input NAME defualt=Raka\n  en: Name?\n"),
    "a.cerita:2: error: input has no attribute 'defualt'. Did you mean 'default'?",
  ),
  _Example(
    LintChecks.character,
    "a mistyped keyword, read as a speaker",
    () => _index("chioce\n  en: Go?\n"),
    "a.cerita:2: error: Unknown character or statement 'chioce'. Did you mean 'choice'?",
  ),
  _Example(
    ScriptChecks.syntax,
    "text on the speaker's line",
    () => _index("nora Hello there\n  en: Hi\n"),
    "a.cerita:2: error: Unexpected 'Hello there' after the speaker. Text goes on its own line under it, e.g. '  en: …'",
  ),
  _Example(
    ScriptChecks.syntax,
    "a modifier the statement doesn't take",
    () => _index("nora [ofstage]\n  en: Hi\n"),
    "a.cerita:2: error: nora's line has no modifier '[ofstage]'. Did you mean '[offstage]'?",
  ),
  _Example(
    ScriptChecks.syntax,
    "an unknown stage action",
    () => _index("stage\n  shwo nora\n"),
    "a.cerita:3: error: Unknown stage action 'shwo'. Did you mean 'show'?",
  ),
  _Example(
    ScriptChecks.config,
    "an unknown setting",
    () => story({"a.cerita": "@conversation index\n"}, config: "source_locale: en\nlocale: [en]\n"),
    "cerita.yaml:2: error: Unknown setting 'locale'. Did you mean 'locales'?",
  ),
  _Example(
    ScriptChecks.yaml,
    "an unknown profile field",
    () => StoryProject.fromSources(
      config: "source_locale: en\n",
      profiles: "nora:\n  name: Nora\n  expresions: {}\n",
      scripts: {"a.cerita": "@conversation index\n"},
    ),
    "profiles.yaml:3: error: Unknown profile field 'expresions'. Did you mean 'expressions'?",
  ),
  _Example(
    LintChecks.character,
    "an unknown expression",
    () => _index("nora:smiel\n  en: Hi\n"),
    "a.cerita:2: error: Unknown expression 'smiel' for 'nora'. Known: open, smile. Did you mean 'smile'?",
  ),
  _Example(
    LintChecks.character,
    "an unknown speaker",
    () => _index("nroa\n  en: Hi\n"),
    "a.cerita:2: error: Unknown character 'nroa'. Characters are declared in profiles.yaml. Did you mean 'nora'?",
  ),
  _Example(
    ScriptChecks.unusedCast,
    "an expression no script uses",
    () => _index("nora\n  en: Hi\n"),
    "profiles.yaml:5: warning: Expression 'nora:smile' is never used",
  ),
  _Example(
    ScriptChecks.translation,
    "an input's default (the baseline's one failure)",
    () => _index("input NAME default=Raka\n  id: Siapa?\n  en: Who?\n", config: _bilingual),
    "a.cerita:2: warning: The input's default has no 'en' text. Add default.en=…",
  ),
  _Example(
    ScriptChecks.translation,
    "an option, named by its source text",
    () => _index("choice\n  id: Ke mana?\n  en: Where?\n? Ke kafe\n", config: _bilingual),
    "a.cerita:5: warning: Option 'Ke kafe' has no 'en' text. Add it after a |: ? Ke kafe | …",
  ),
  _Example(
    ScriptChecks.translation,
    "a line",
    () => _index("nora\n  id: Halo\n", config: _bilingual),
    "a.cerita:3: warning: Nora's line has no 'en' text. Add 'en: …' under it",
  ),
  _Example(
    ScriptChecks.structure,
    "no index conversation",
    () => story({"a.cerita": "@conversation day1\n"}),
    "error: No 'index' conversation. The story starts at '@conversation index'",
  ),
  _Example(
    ScriptChecks.silentVariable,
    "`silent` read as a variable",
    () => _index("choice silent\n  en: Go?\n? Yes\nnarration [if silent]\n  en: Hm\n"),
    "a.cerita:2: error: `silent` is a keyword here, so this choice stores no variable, but the story reads 'silent'. "
        "Name the variable differently, e.g. choice PICK silent",
  ),
  _Example(
    ScriptChecks.assetFolder,
    "asset checks skipped",
    () => _index("nora\n  en: Hi\n"),
    "note: Asset checks skipped: set 'assets' in cerita.yaml or pass --assets",
  ),

  // Story checks, in script words.
  _Example(
    LintChecks.asset,
    "a missing file",
    () => story({"a.cerita": "@conversation index\n@scene VN bg=gone.png\n"}, assets: {}),
    "a.cerita:2: error: Missing background file 'bg/gone.png'",
  ),
  _Example(
    LintChecks.target,
    "a mistyped target (PRD 10.3)",
    () => _index("-> d3_boot\n@conversation d3_boat\nending end TRUE\n  en: End\n"),
    "a.cerita:2: error: Target 'd3_boot' doesn't exist. Did you mean 'd3_boat'?",
  ),
  _Example(
    LintChecks.target,
    "a mistyped label",
    () => _index("-> #aks\nending end TRUE label=ask\n  en: End\n"),
    "a.cerita:2: error: Target '#aks' has no statement with label=aks. Did you mean '#ask'?",
  ),
  _Example(
    LintChecks.label,
    "two statements with one label",
    () => _index("narration label=a\n  en: A\nnarration label=a\n  en: B\n"),
    "a.cerita:4: error: Duplicate label=a: another statement in this conversation has it. Rename one",
  ),
  _Example(
    LintChecks.condition,
    "a condition that doesn't parse",
    () => _index("+trust\nnarration [if trust >= ]\n  en: Hm\n"),
    "a.cerita:3: error: Bad expression: Unexpected end of 'trust >='",
  ),
  _Example(
    LintChecks.textTag,
    "an unknown text tag",
    () => _index("narration\n  en: {shaek}Boo\n"),
    "a.cerita:2: warning: Unknown text tag '{shaek}'. Did you mean '{shake}'?",
  ),
  _Example(
    LintChecks.unsetVariable,
    "a mistyped variable",
    () => _index("+trust\nnarration [if trsut > 1 || trust > 2]\n  en: Hm\n"),
    "a.cerita:3: warning: Variable 'trsut' is read but never set. Did you mean 'trust'?",
  ),
  _Example(
    LintChecks.unreadVariable,
    "a variable nothing reads",
    () => _index("set unused 1\n"),
    "a.cerita:2: warning: Variable 'unused' is set but never read",
  ),
  _Example(
    LintChecks.memory,
    "a memory variable set directly",
    () => _index("set meta.flag.seen true\n"),
    "a.cerita:2: error: 'meta.flag.seen' is read-only. Remember a fact with remember <name>",
  ),
  _Example(
    LintChecks.ending,
    "a mistyped ending id",
    () => _index("narration [if meta.ending.end_tru]\n  en: Again\nending end_true TRUE\n  en: End\n"),
    "a.cerita:2: warning: No ending has the id 'end_tru' (read as 'meta.ending.end_tru'). Did you mean 'end_true'?",
  ),
  _Example(
    LintChecks.chatThread,
    "a chat without a thread",
    () => story({"a.cerita": "@conversation index\n@scene CHAT\nnora\n  en: Hi\n"}),
    "a.cerita:2: error: @scene CHAT needs channel=, a thread id from channels.yaml",
  ),
  _Example(
    LintChecks.clue,
    "a mistyped clue",
    () => _index("evidence\n  en: Show me\n? boot\n? [fallback]\n", clues: _clues),
    "a.cerita:4: error: Clue 'boot' isn't declared in clues.yaml. Did you mean 'boat'?",
  ),
  _Example(
    LintChecks.clue,
    "a clue in a story without clues.yaml",
    () => _index("clue boat\n"),
    "a.cerita:2: error: Clue 'boat' isn't declared: add it to clues.yaml",
  ),
  _Example(
    LintChecks.evidence,
    "an evidence question without answers",
    () => _index("evidence\n  en: Show me\n? [fallback]\n", clues: _clues),
    "a.cerita:2: error: An evidence question needs at least one '? <clue>' answer",
  ),
  _Example(
    LintChecks.customStep,
    "a mistyped custom step",
    () => story({
      "a.cerita": "@conversation index\ncustom lock_scren\n  en: Unlock\n",
    }, config: "source_locale: en\ncustom_steps: [lock_screen]\n"),
    "a.cerita:2: error: Custom step 'lock_scren' isn't registered. List it in custom_steps in cerita.yaml. "
        "Did you mean 'lock_screen'?",
  ),
  _Example(
    LintChecks.doubleReply,
    "a reply sent twice, named by its option",
    () => _index(
      "@scene CHAT channel=nora_chat\nchoice\n  en: Say?\n? Hi there\nplayer\n  en: Hi there\n",
      channels: _channels,
    ),
    "a.cerita:5: warning: Option 'Hi there' is sent as the player's message and a player line follows it, so the "
        "message shows twice. Mark the option [silent]",
  ),
  _Example(
    LintChecks.unreachableItem,
    "items after a jump",
    () => _index("-> next\nnarration\n  en: Lost\n@conversation next\nending end TRUE\n  en: End\n"),
    "a.cerita:3: warning: Never reached: it follows a ->, return or branch with a fallback. Give it a label= to jump "
        "to, or remove it",
  ),
  _Example(
    LintChecks.unreachableConversation,
    "a conversation nothing leads to",
    () => _index("ending end TRUE\n  en: End\n@conversation lonely\nending lone TRUE\n  en: End\n"),
    "a.cerita:4: warning: No target leads to this conversation",
  ),
  _Example(
    LintChecks.storyStops,
    "a story that runs out of statements",
    () => _index("narration\n  en: And then?\n"),
    "a.cerita:2: warning: The story can stop here: no ending, ->, return or branch fallback after this statement",
  ),
  _Example(
    LintChecks.phoneApp,
    "opening a mistyped mail",
    () => story({
      "a.cerita":
          "@conversation index\n@scene MAIL\nmail forward by=nora\n  subject en: Fwd\n  en: Read this\n"
          "open mail froward\nending done GOOD\n  en: Done\n",
    }),
    "a.cerita:6: error: No mail has id 'froward'. Did you mean 'forward'?",
  ),
];

void main() {
  for (final example in _examples) {
    test('${example.check}: ${example.name}', () async {
      final diagnostics = (await lintStory(example.project())).sorted();
      final found = diagnostics.where((diagnostic) => diagnostic.format() == example.message).toList();
      expect(found, hasLength(1), reason: diagnostics.map((diagnostic) => diagnostic.format()).join("\n"));
      expect(found.single.check, example.check);
      // The suggestion is the name the message closes with.
      final suggested = RegExp(r"Did you mean '(.*)'\?$").firstMatch(example.message)?.group(1);
      expect(found.single.suggestion, suggested);
    });
  }

  test('every check has an example, apart from those scripts cannot produce', () {
    final covered = {for (final example in _examples) example.check};
    expect(covered.union(_engineOnly), {...LintChecks.all, ...ScriptChecks.all});
  });

  test('every problem lint reports names a known check', () async {
    for (final example in _examples) {
      for (final diagnostic in (await lintStory(example.project())).items) {
        expect({...LintChecks.all, ...ScriptChecks.all}, contains(diagnostic.check), reason: diagnostic.format());
      }
    }
    for (final diagnostic in (await lintStory(loadWrongNumber())).items) {
      expect({...LintChecks.all, ...ScriptChecks.all}, contains(diagnostic.check), reason: diagnostic.format());
    }
  });
}
