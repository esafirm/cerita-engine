import 'package:cerita_core/cerita_core.dart' as core;

import 'cast.dart';
import 'compiler.dart';
import 'config.dart';
import 'core_lint.dart';
import 'diagnostics.dart';
import 'model.dart';
import 'parser.dart';
import 'project.dart';

/// Checks a story (spec §3.1) in two layers, and reports every problem with its script file and line:
///
/// 1. Script checks: syntax, names that only exist in the scripts and YAML files (speakers, expressions),
///    missing translations and duplicate conversations.
/// 2. Everything that can be checked on engine JSON: cerita_core's `StoryLinter` runs on the compiled story
///    (authoring tools spec §1), so the engine and the toolkit share one set of story checks.
///
/// With [release], every warning is an error (PRD D2).
Future<Diagnostics> lintStory(StoryProject project, {bool release = false}) async {
  final script = Diagnostics()..addAll(project.diagnostics);
  final linter = _ScriptLinter(project, script, release);
  linter.run();

  // A partial compile, so JSON problems are reported next to script errors instead of after they are fixed.
  final compiled = compileStory(project, partial: true);
  script.addAll(compiled.diagnostics);
  if (compiled.files.isNotEmpty && linter.hasIndex) script.addAll(await lintCompiled(project, compiled.files));

  if (!release) return script;
  final strict = Diagnostics();
  for (final diagnostic in script.items) {
    strict.add(
      diagnostic.severity == Severity.warning
          ? Diagnostic(
              Severity.error,
              diagnostic.message,
              diagnostic.span,
              check: diagnostic.check,
              suggestion: diagnostic.suggestion,
            )
          : diagnostic,
    );
  }
  return strict;
}

class _ScriptLinter {
  final StoryProject project;
  final Diagnostics diagnostics;
  final bool release;
  bool hasIndex = false;

  _ScriptLinter(this.project, this.diagnostics, this.release);

  StoryConfig get config => project.config;

  void run() {
    _conversations();
    _unusedCast();
    _assetFolder();
    _translations();
    _withoutClues();
    _silentVariable();
  }

  /// `silent` on a `choice` line is a keyword, so `choice silent` is a silent choice without a variable. A script
  /// written before the keyword may have meant a variable named `silent`: reported when the story reads one.
  void _silentVariable() {
    final choices = [
      for (final conversation in project.conversations)
        for (final item in conversation.items)
          if (item is ChoiceItem && item is! EvidenceItem && item.silent && item.variable == null) item,
    ];
    if (choices.isEmpty) return;

    bool reads(String? expression) =>
        expression != null && core.ConditionEvaluator.variablesOf(expression).contains("silent");
    bool readsIn(TextHolder holder) =>
        holder.effects.any((effect) => reads(effect.expr)) ||
        holder.texts.values.any((text) => text.values.values.any((value) => value.contains("{{silent}}")));
    final read = project.conversations.any(
      (conversation) => conversation.items.any(
        (item) =>
            reads(item.condition) ||
            readsIn(item) ||
            (item is BranchItem && item.routes.any((route) => reads(route.condition))) ||
            (item is ChoiceItem && item.options.any((option) => reads(option.condition) || readsIn(option))),
      ),
    );
    if (!read) return;
    for (final choice in choices) {
      diagnostics.error(
        choice.span,
        ScriptChecks.silentVariable,
        "`silent` is a keyword here, so this choice stores no variable, but the story reads 'silent'. "
        "Name the variable differently, e.g. choice PICK silent",
      );
    }
  }

  void _conversations() {
    final keys = <String>{};
    for (final conversation in project.conversations) {
      keys.add(conversation.key);
    }
    hasIndex = keys.contains(ConversationNode.indexKey);
    if (project.conversations.isNotEmpty && !hasIndex) {
      diagnostics.error(
        null,
        ScriptChecks.structure,
        "No 'index' conversation. The story starts at '@conversation index'",
      );
    }
    // Duplicate keys are reported by compileStory, which can't write two files with one name.
  }

  /// Characters and expressions declared in profiles.yaml that no script uses. These names only exist in the
  /// toolkit, so the JSON linter can't see them.
  void _unusedCast() {
    final used = <String, Set<int>>{};
    void use(ProfileRef? ref, {bool idOnly = false}) {
      if (ref == null || ref.isPlayer) return;
      final profile = project.cast[ref.speaker];
      final indexes = used.putIfAbsent(ref.speaker, () => {});
      final index = idOnly ? null : profile?.spriteIndex(ref.expression);
      if (index != null) indexes.add(index);
    }

    for (final channel in project.channels ?? const []) {
      for (final member in channel.members) {
        used.putIfAbsent(member, () => {});
      }
      if (channel.owner case final owner?) used.putIfAbsent(owner, () => {});
    }
    for (final conversation in project.conversations) {
      if (conversation.scene?.owner case final owner?) used.putIfAbsent(owner, () => {});
      for (final item in conversation.items) {
        switch (item) {
          case LineItem():
            use(item.speaker);
          case MediaItem():
            use(item.by);
          case ChoiceItem():
            use(item.by);
          case InputItem():
            use(item.by);
          case CustomItem():
            use(item.by);
          case PhoneItem():
            use(item.by, idOnly: true);
          case OpenItem(kind: "profile", :final target):
            used.putIfAbsent(target, () => {});
          case StageItem():
            for (final action in item.actions) {
              final profile = action.fields["profile"];
              if (profile is ProfileRef) use(profile, idOnly: action.idOnly);
            }
          default:
            break;
        }
      }
    }
    for (final profile in project.cast.profiles.values) {
      final indexes = used[profile.key];
      if (indexes == null) {
        diagnostics.warning(profile.span, ScriptChecks.unusedCast, "Character '${profile.key}' is never used");
        continue;
      }
      for (var i = 0; i < profile.expressions.length; i++) {
        if (!indexes.contains(i)) {
          diagnostics.warning(
            profile.spriteSpans[i],
            ScriptChecks.unusedCast,
            "Expression '${profile.key}:${profile.expressions[i]}' is never used",
          );
        }
      }
    }
  }

  /// Clue checks run on the compiled story, against `clues.json`. Without `clues.yaml` there is none, and the core
  /// linter treats `clue_` variables as ordinary ones, so a `clue` line is reported here. Evidence responses are
  /// still checked by the core linter.
  void _withoutClues() {
    if (project.clues != null) return;
    void undeclared(String clue, SourceSpan span) =>
        diagnostics.error(span, core.LintChecks.clue, "Clue '$clue' isn't declared: add it to ${ClueFile.fileName}");
    void effects(List<EffectNode> effects) {
      for (final effect in effects) {
        if (effect.clue case final clue?) undeclared(clue, effect.span);
      }
    }

    for (final conversation in project.conversations) {
      for (final item in conversation.items) {
        effects(item.effects);
        if (item is CustomItem) {
          for (final outcome in [...item.outcomes, ?item.fallback]) {
            effects(outcome.effects);
          }
        }
        if (item is! ChoiceItem) continue;
        for (final option in item.options) {
          effects(option.effects);
        }
      }
    }
  }

  void _assetFolder() {
    if (project.assetFiles != null) return;
    final reason = project.assetsError;
    if (reason != null) {
      diagnostics.error(const SourceSpan(StoryConfig.fileName, 1), ScriptChecks.assetFolder, reason);
    } else if (release) {
      diagnostics.error(
        null,
        ScriptChecks.assetFolder,
        "Release checks need the asset folder: set 'assets' in cerita.yaml or pass --assets",
      );
    } else {
      diagnostics.note(
        null,
        ScriptChecks.assetFolder,
        "Asset checks skipped: set 'assets' in cerita.yaml or pass --assets",
      );
    }
  }

  /// Missing translations. Each message names the text (the line, an option by its source text, an attribute) and
  /// how to add it where it is written (spec §3.1, CE-12 10.1).
  void _translations() {
    if (!config.isMultiLocale) return;

    /// [what] is the text, as a sentence's subject. [fix] says how to add [locale]'s text.
    void check(Localized? text, String what, String Function(String locale) fix) {
      if (text == null || text.isPlain) return;
      for (final locale in config.locales) {
        if (!text.values.containsKey(locale)) {
          diagnostics.warning(
            text.span,
            ScriptChecks.translation,
            "${_capitalize(what)} has no '$locale' text. Add ${fix(locale)}",
          );
        }
      }
    }

    /// Text written as an attribute: `chapter="..." chapter.en="..."`.
    void attribute(Localized? text, String what, String key) => check(text, what, (locale) => "$key.$locale=…");

    /// Text in a YAML file, a plain string or a `{locale: text}` map.
    void yaml(Localized? text, String what) => check(text, what, (locale) => "$locale: to it");

    void fields(TextHolder holder, String what) {
      holder.texts.forEach((field, text) {
        if (field == "tts") return;
        final (main, _) = ScriptParser.fieldsOf(holder);
        final written = field == "notification_text" ? "notification" : field;
        final isMain = written == main;
        // Under a custom step, a field that isn't its main text is a label.
        final subject = isMain
            ? _mainText(holder, what)
            : holder is CustomItem
            ? _of(what, "label '$field'")
            : _of(what, written);
        check(text, subject, (locale) => isMain ? "'$locale: …' under it" : "'$written $locale: …' under it");
      });
    }

    for (final profile in project.cast.profiles.values) {
      yaml(profile.name, "${profile.key}'s name in ${Cast.fileName}");
      yaml(profile.bio, "${profile.key}'s bio in ${Cast.fileName}");
    }
    for (final channel in project.channels ?? const []) {
      yaml(channel.name, "the name of thread '${channel.id}' in ${ChannelDef.fileName}");
      yaml(channel.status, "the status of thread '${channel.id}' in ${ChannelDef.fileName}");
    }
    for (final clue in project.clues?.clues ?? const <ClueDef>[]) {
      yaml(clue.title, "the title of clue '${clue.id}' in ${ClueFile.fileName}");
      yaml(clue.description, "the description of clue '${clue.id}' in ${ClueFile.fileName}");
      yaml(clue.chapter, "the chapter of clue '${clue.id}' in ${ClueFile.fileName}");
    }
    for (final conversation in project.conversations) {
      attribute(conversation.chapter, "@conversation's chapter", "chapter");
      attribute(conversation.title, "@conversation's title", "title");
      attribute(conversation.scene?.stay, "@scene's stay", "stay");
      attribute(conversation.scene?.status, "@scene's status", "status");
      for (final item in conversation.items) {
        final what = _describe(item);
        fields(item, what);
        if (item is InputItem) attribute(item.defaultValue, "the input's default", "default");
        if (item is ChoiceItem && item is! EvidenceItem) {
          for (final option in item.options) {
            final text = option.texts["text"];
            final source = text?.values[config.sourceLocale] ?? text?.values.values.firstOrNull ?? "";
            // An option's text is written after `?`, split by `|`, or on lines under it like a line's.
            final onLines = text != null && text.spans.values.any((span) => span.line != option.span.line);
            check(
              text,
              "option '$source'",
              (locale) => onLines ? "'$locale: …' under it" : "it after a |: ? $source | …",
            );
          }
        }
        if (item is CustomItem) {
          for (final outcome in [...item.outcomes, ?item.fallback]) {
            final name = outcome.isFallback ? "the [fallback]" : "outcome ${_shown(outcome.value)}";
            check(outcome.texts["reply"], _of(name, "reply"), (locale) => "'$locale: …' under it");
          }
        }
        if (item is StageItem) {
          for (final action in item.actions) {
            action.fields.forEach((key, value) {
              if (value is Localized) attribute(value, _of("stage ${action.action}", key), key);
            });
          }
        }
      }
    }
  }

  /// The main text of [holder], for a message: "the line", "the choice's prompt".
  static String _mainText(TextHolder holder, String what) => switch (holder) {
    ChoiceItem() || InputItem() => _of(what, "prompt"),
    CustomItem() => _of(what, "text"),
    MediaItem(isVoiceNote: true) => _of(what, "transcript"),
    MediaItem() => _of(what, "caption"),
    WaitItem() => _of(what, "notification"),
    EndingItem() => _of(what, "title"),
    _ => what,
  };

  static String _capitalize(String text) => text.isEmpty ? text : "${text[0].toUpperCase()}${text.substring(1)}";

  static String _shown(Object? value) => value is String ? '"$value"' : "$value";
}

/// "nora's bio", or "the title of the ending 'end'" when [thing] ends in a quote.
String _of(String thing, String part) => thing.endsWith("'") ? "the $part of $thing" : "$thing's $part";

/// [item] as a message names it: "the line", "nora's line", "the evidence question".
String _describe(ItemNode item) => switch (item) {
  LineItem(:final speaker) => speaker.isPlayer ? "the player's line" : "${speaker.speaker}'s line",
  NarrationItem(:final style) => "the ${style ?? "narration"}",
  EvidenceItem() => "the evidence question",
  ChoiceItem() => "the choice",
  InputItem() => "the input",
  CustomItem(:final name) => "the custom step '$name'",
  MediaItem(:final mediaType) => "the media $mediaType",
  WaitItem() => "the wait",
  EndingItem(:final endingId) => "the ending '$endingId'",
  PhoneItem(:final keyword, :final id) => "the $keyword '$id'",
  _ => "the ${item.type.toLowerCase()}",
};
