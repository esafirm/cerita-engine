import 'dart:convert';

import 'package:cerita_tools/cerita_tools.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Custom steps in scripts (backlog CE-11, spec §2.2).

const _bilingual = "source_locale: id\nlocales: [id, en]\ncustom_steps: [lock_screen]\n";

/// The example from spec §2.2.
const _lock = '''
@conversation index
custom lock_screen PASSCODE digits=4 default="2019" sample="0000" label=napkin
  id: Masukkan kode
  en: Enter the code
  hint id: Tahun kita
  hint en: Our year
? "2019"
  set knows_passcode true
  -> #unlocked
? [fallback]
  id: Aku nggak tahu.
  en: I don't know.
  -> #locked_out
narration label=unlocked [if knows_passcode]
  id: Terbuka.
  en: Open.
ending locked_out BAD label=locked_out
  id: Terkunci
  en: Locked out
''';

/// The compiled items of [script], or the errors.
Object _compile(String script, {String config = _bilingual}) {
  final result = compileStory(story({"a.cerita": script}, config: config));
  final errors = result.diagnostics.sorted().where((d) => d.severity == Severity.error).map((d) => d.format());
  if (errors.isNotEmpty) return errors.toList();
  final json = jsonDecode(result.files["index.json"]!) as Map<String, dynamic>;
  return json["conversations"] as List;
}

Object _step(String header, {String body = "", String config = "source_locale: en\n"}) {
  final compiled = _compile("@conversation index\n$header\n$body", config: config);
  return compiled is List<String> ? compiled : (compiled as List).first;
}

void main() {
  test('the spec example compiles to a CUSTOM item', () {
    final items = _compile(_lock) as List;
    expect(items.first, {
      "type": "CUSTOM",
      "id": "napkin",
      "custom": "lock_screen",
      "text": {"id": "Masukkan kode", "en": "Enter the code"},
      "labels": {
        "hint": {"id": "Tahun kita", "en": "Our year"},
      },
      "variable": "PASSCODE",
      "params": {"digits": 4},
      "outcomes": [
        {
          "value": "2019",
          "effects": [
            {"variable": "knows_passcode", "op": "set", "value": true},
          ],
          "target": "#unlocked",
        },
      ],
      "fallback": {
        "reply": {"id": "Aku nggak tahu.", "en": "I don't know."},
        "target": "#locked_out",
      },
      "samples": ["0000"],
      "default_result": "2019",
    });
  });

  test('quoted values stay strings, unquoted ones are numbers or booleans', () {
    final json =
        _step(
              'custom dial CODE size=3 speed=1.5 hard=true mode=easy title="7" sample="0530" sample=530 sample=false default=530',
              body: "? \"1\"\n? 1.5\n? true\n? word\n",
            )
            as Map;
    expect(json["params"], {"size": 3, "speed": 1.5, "hard": true, "mode": "easy", "title": "7"});
    expect(json["samples"], ["0530", 530, false]);
    expect(json["default_result"], 530);
    expect([for (final outcome in json["outcomes"] as List) outcome["value"]], ["1", 1.5, true, "word"]);
  });

  test('a step without a variable or text', () {
    expect(_step("custom slide_to_unlock by=nora [if ready]"), {
      "type": "CUSTOM",
      "condition": "ready",
      "custom": "slide_to_unlock",
      "profile": "nora:0",
    });
  });

  test('script errors', () {
    expect(_step("custom"), ["a.cerita:2: error: custom needs a name, e.g. custom lock_screen"]);
    expect(_step("custom lock-screen"), ["a.cerita:2: error: Invalid custom step name 'lock-screen'"]);
    expect(_step("custom pad CODE digits.en=4 sample=1"), [
      "a.cerita:2: error: A custom param takes no locale: write digits= without .en",
    ]);
    expect(_step("custom pad default=1"), [
      "a.cerita:2: error: custom without a variable takes no default= or sample=. Add a variable after the name to keep a result",
    ]);
    expect(_step("custom pad", body: "? 1\n"), [
      "a.cerita:3: error: A custom step without a variable has no outcomes: it finishes with no result",
    ]);
    expect(_step("custom pad CODE", body: "? 1\n? 1.0\n"), [
      "a.cerita:4: error: A custom step has only one outcome for 1.0",
    ]);
    expect(_step("custom pad CODE", body: "? [fallback]\n? [fallback]\n"), [
      "a.cerita:4: error: A custom step has only one [fallback]",
    ]);
    expect(_step("custom pad CODE", body: "? 1 [default]\n"), [
      "a.cerita:3: error: A custom outcome is a value or [fallback], with no modifiers",
    ]);
    expect(_step("custom pad CODE", body: "? 1\n  value 2\n"), [
      "a.cerita:4: error: value doesn't go under a custom outcome: the result is stored",
    ]);
    expect(_step("custom pad CODE", body: "? 1\n  -> #a\n  -> #b\n"), [
      "a.cerita:5: error: An outcome has only one target",
    ]);
    expect(_step("custom pad CODE default=1 default=2 sample=3"), [
      "a.cerita:2: error: Duplicate attribute 'default' on custom",
    ]);
    expect(_step("custom pad CODE", body: "  tts en: no\n"), [
      "a.cerita:3: error: tts text only goes under spoken lines and voice notes, not under custom",
    ]);
  });

  test('labels and replies are checked for translations', () async {
    final diagnostics = await lintStory(
      story({
        "a.cerita": '''
@conversation index
custom lock_screen PASSCODE sample=1
  id: Kode
  en: Code
  hint id: Tahun
? 2
  id: Dua
  -> #end
? [fallback]
  -> #end
ending end GOOD label=end
  id: Selesai
  en: The end
''',
      }, config: _bilingual),
    );
    final warnings = [
      for (final d in diagnostics.sorted())
        if (d.check == ScriptChecks.translation) d.format(),
    ];
    expect(warnings, [
      "a.cerita:5: warning: The label 'hint' of the custom step 'lock_screen' has no 'en' text. Add 'hint en: …' under it",
      "a.cerita:7: warning: Outcome 2's reply has no 'en' text. Add 'en: …' under it",
    ]);
  });

  test('names are checked against custom_steps, and core issues point at the outcome', () async {
    Future<List<String>> lint(String config) async => [
      for (final d in (await lintStory(
        story({"a.cerita": _lock.replaceFirst('? "2019"', '? "2019"\n  clue nope')}, config: config),
      )).sorted())
        if (d.severity == Severity.error) d.format(),
    ];
    expect(await lint(_bilingual), ["a.cerita:8: error: Clue 'nope' isn't declared: add it to clues.yaml"]);
    expect(await lint("source_locale: id\nlocales: [id, en]\n"), [
      "a.cerita:2: error: Custom step 'lock_screen' isn't registered. List it in custom_steps in cerita.yaml",
      "a.cerita:8: error: Clue 'nope' isn't declared: add it to clues.yaml",
    ]);
    expect(
      story({}, config: "custom_steps: lock_screen\n").diagnostics.items.map((d) => d.message),
      contains("'custom_steps' must be a list, e.g. [lock_screen]"),
    );
  });

  test('a core issue in an outcome points at its line', () async {
    final diagnostics = await lintStory(
      story({
        "a.cerita": '''
@conversation index
custom lock_screen PASSCODE
? "1"
  -> #nowhere
? 1
''',
      }, config: "source_locale: en\ncustom_steps: [lock_screen]\n"),
    );
    expect(
      [
        for (final d in diagnostics.sorted())
          if (d.severity == Severity.error) d.format(),
      ],
      ["a.cerita:4: error: Target '#nowhere' has no statement with label=nowhere"],
    );
  });

  test('stats time a step like a choice and follow its outcomes', () {
    final project = story({"a.cerita": _lock}, config: _bilingual);
    final stats = storyStats(project, locale: "en");
    expect(stats.endings.map((ending) => ending.id), contains("locked_out"));
  });
}
