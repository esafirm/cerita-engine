import 'package:cerita_core/cerita_core.dart' as core;

import 'cast.dart';
import 'diagnostics.dart';
import 'model.dart';
import 'project.dart';

/// The kinds of name `lookup` knows (spec §3.5), in the order a plain name is reported.
enum NameKind {
  conversation,
  label,
  speaker,
  expression,
  variable,
  clue,

  /// Phone app items (CE-14).
  mail,
  post,
  note;

  /// The `--list` word for this kind.
  String get plural => "${name}s";
}

/// One place a name is used: a target, a line, a set or a read.
class NameUse {
  final SourceSpan span;

  /// What the use is: `jump`, `option`, `line`, `set`, `read`, `award`... (spec §3.5).
  final String role;

  /// For a target, as written: `d3_pier#ask`.
  final String? target;

  const NameUse(this.span, this.role, {this.target});

  Map<String, Object> toJson(String Function(String file) display) => {
    "file": display(span.file),
    "line": span.line,
    "role": role,
    "target": ?target,
  };
}

/// A name, where it is defined and every use of it.
class NameEntry {
  final NameKind kind;
  final String name;

  /// Where it is defined. Null for a variable, which isn't declared.
  final SourceSpan? span;
  final List<NameUse> uses = [];

  /// The details of its kind, as JSON: a conversation's chapter, a speaker's expressions.
  final Map<String, Object?> details = {};

  NameEntry(this.kind, this.name, this.span);

  Map<String, Object?> toJson(String Function(String file) display) => {
    "kind": kind.name,
    "name": name,
    if (span case final span?) "file": display(span.file),
    if (span case final span?) "line": span.line,
    for (final MapEntry(:key, :value) in details.entries) key: _detailJson(value, display),
    "uses": [for (final use in uses) use.toJson(display)],
  };

  static Object? _detailJson(Object? value, String Function(String file) display) => switch (value) {
    Localized() => {...value.values},
    SourceSpan() => {"file": display(value.file), "line": value.line},
    List() => [for (final item in value) _detailJson(item, display)],
    Map() => {for (final MapEntry(:key, :value) in value.entries) key: _detailJson(value, display)},
    _ => value,
  };
}

/// Every conversation, label, speaker, expression, variable and clue of a story, with where each is defined and
/// used, from the scripts as lint reads them (spec §3.5, CE-12 10.4).
class StoryIndex {
  final StoryProject project;
  final Map<NameKind, Map<String, NameEntry>> _entries = {for (final kind in NameKind.values) kind: {}};

  StoryIndex(this.project) {
    _build();
  }

  /// The names of [kind], in script order (variables in the order they first appear).
  List<NameEntry> all(NameKind kind) => _entries[kind]!.values.toList();

  /// Every entry [query] names: `d3_pier`, `#ask`, `d3_pier#ask`, `bima:irritated`, `clue_boat`.
  List<NameEntry> lookup(String query) {
    if (query.contains("#")) {
      final labels = all(NameKind.label);
      return query.startsWith("#")
          ? [
              for (final label in labels)
                if (label.name.endsWith(query)) label,
            ]
          : [?_entries[NameKind.label]![query]];
    }
    if (query.contains(":")) return [?_entries[NameKind.expression]![query]];
    final clue = query.startsWith(EffectNode.cluePrefix) && project.clues != null
        ? query.substring(EffectNode.cluePrefix.length)
        : query;
    return [
      for (final kind in const [NameKind.conversation, NameKind.speaker, NameKind.variable]) ?_entries[kind]![query],
      ?_entries[NameKind.clue]![clue],
      for (final kind in const [NameKind.mail, NameKind.post, NameKind.note]) ?_entries[kind]![query],
    ];
  }

  /// The closest name to [query] of the kinds it could be, for a name that isn't found.
  String? suggest(String query) {
    if (query.contains("#")) {
      final labels = all(NameKind.label).map((entry) => entry.name);
      return core.closestName(
        query,
        query.startsWith("#") ? labels.map((name) => name.substring(name.indexOf("#"))) : labels,
      );
    }
    if (query.contains(":")) return core.closestName(query, _entries[NameKind.expression]!.keys);
    return core.closestName(query, [
      for (final kind in const [
        NameKind.conversation,
        NameKind.speaker,
        NameKind.variable,
        NameKind.clue,
        NameKind.mail,
        NameKind.post,
        NameKind.note,
      ])
        ..._entries[kind]!.keys,
    ]);
  }

  NameEntry _entry(NameKind kind, String name, [SourceSpan? span]) =>
      _entries[kind]!.putIfAbsent(name, () => NameEntry(kind, name, span));

  void _build() {
    final cast = project.cast;
    for (final profile in cast.profiles.values) {
      final speaker = _entry(NameKind.speaker, profile.key, profile.span);
      speaker.details["display_name"] = profile.name;
      speaker.details["expressions"] = [
        for (var i = 0; i < profile.expressions.length; i++)
          {"name": profile.expressions[i], "at": profile.spriteSpans[i]},
      ];
      for (var i = 0; i < profile.expressions.length; i++) {
        _entry(NameKind.expression, "${profile.key}:${profile.expressions[i]}", profile.spriteSpans[i]);
      }
    }
    for (final channel in project.channels ?? const <ChannelDef>[]) {
      for (var i = 0; i < channel.members.length; i++) {
        _speakerUse(channel.members[i], null, channel.memberSpans[i], "member", idOnly: true);
      }
      if (channel.owner case final owner?) {
        _speakerUse(owner, null, channel.ownerSpan ?? channel.span, "owner", idOnly: true);
      }
    }
    for (final clue in project.clues?.clues ?? const <ClueDef>[]) {
      _entry(NameKind.clue, clue.id, clue.span).details["title"] = clue.title;
    }

    // Definitions first, so a target to a conversation later in the scripts finds it.
    for (final conversation in project.conversations) {
      if (_entries[NameKind.conversation]!.containsKey(conversation.key)) continue;
      final entry = _entry(NameKind.conversation, conversation.key, conversation.span);
      entry.details
        ..["chapter"] = conversation.chapter
        ..["title"] = conversation.title
        ..["scene"] = conversation.scene?.mode
        ..["checkpoint"] = conversation.checkpoint ? true : null;
      final labels = <Map<String, Object?>>[];
      for (final item in conversation.items) {
        if (item case PhoneItem(type: != "COMMENT")) _phoneDefinition(item);
        final label = item.label;
        if (label == null) continue;
        _entry(NameKind.label, "${conversation.key}#$label", item.span);
        labels.add({"name": label, "at": item.span});
      }
      entry.details["labels"] = labels;
      entry.details["leads_to"] = <String>[];
    }
    for (final conversation in project.conversations) {
      _conversationUses(conversation);
    }
    for (final entry in all(NameKind.conversation)) {
      entry.details.removeWhere((key, value) => value == null);
    }
  }

  void _conversationUses(ConversationNode conversation) {
    final from = conversation.key;
    final leadsTo = _entries[NameKind.conversation]![from]?.details["leads_to"] as List<String>?;
    void target(TargetRef? ref, String role) {
      if (ref == null) return;
      final key = ref.conversation(from);
      final use = NameUse(ref.span, role, target: ref.key);
      _entries[NameKind.conversation]![key]?.uses.add(use);
      if (ref.label case final label?) _entries[NameKind.label]!["$key#$label"]?.uses.add(use);
      if (key != from && leadsTo != null && !leadsTo.contains(key)) leadsTo.add(key);
    }

    target(conversation.scene?.hangUp, "hangup");
    if (conversation.scene case SceneNode(:final owner?, :final span)) {
      _speakerUse(owner, null, span, "owner", idOnly: true);
    }
    for (final item in conversation.items) {
      _read(item.condition, item.span);
      _effects(item.effects);
      _texts(item);
      switch (item) {
        case LineItem(:final speaker):
          _speakerUse(speaker.speaker, speaker.expression, speaker.span, "line");
        case MediaItem(:final by):
          _by(by);
        case PhoneItem(:final by, :final id, :final type):
          _by(by);
          if (type == "COMMENT") _entries[NameKind.post]![id]?.uses.add(NameUse(item.span, "comment"));
        case OpenItem(:final kind, :final target):
          if (kind == "profile") {
            _speakerUse(target, null, item.span, "open", idOnly: true);
          } else {
            _entries[_kindOf(kind.toUpperCase())]![target]?.uses.add(NameUse(item.span, "open"));
          }
        case JumpItem(target: final ref, :final isCall):
          target(ref, isCall ? "call" : "jump");
        case BranchItem(:final routes, :final fallback):
          for (final route in routes) {
            _read(route.condition, route.span);
            target(route.target, "branch");
          }
          target(fallback, "branch");
        case EvidenceItem():
          _by(item.by);
          _set(item.variable, item.span);
          for (final option in item.options) {
            if (option.clue case final clue?) _clueUse(clue, option.span, "answer");
            _effects(option.effects);
            target(option.target, "answer");
          }
        case ChoiceItem():
          _by(item.by);
          _set(item.variable, item.span);
          for (final option in item.options) {
            _read(option.condition, option.span);
            _effects(option.effects);
            _texts(option);
            target(option.target, "option");
          }
        case InputItem():
          _by(item.by);
          _set(item.variable, item.span);
          _text(item.defaultValue, item.span);
        case CustomItem():
          _by(item.by);
          _set(item.variable, item.span);
          for (final outcome in [...item.outcomes, ?item.fallback]) {
            _effects(outcome.effects);
            _texts(outcome);
            target(outcome.target, "outcome");
          }
        case StageItem(:final actions):
          for (final action in actions) {
            if (action.fields["profile"] case final ProfileRef ref) {
              _speakerUse(ref.speaker, ref.expression, ref.span, action.action, idOnly: action.idOnly);
            }
            for (final text in action.fields.values.whereType<Localized>()) {
              _text(text, action.span);
            }
          }
        default:
          break;
      }
    }
  }

  static NameKind _kindOf(String type) => switch (type) {
    "MAIL" => NameKind.mail,
    "NOTE" => NameKind.note,
    _ => NameKind.post,
  };

  /// The first `mail`, `post` or `note` with an id defines it. A later note entry is a use.
  void _phoneDefinition(PhoneItem item) {
    final kind = _kindOf(item.type);
    final known = _entries[kind]!.containsKey(item.id);
    final entry = _entry(kind, item.id, item.span);
    if (known) {
      entry.uses.add(NameUse(item.span, "entry"));
      return;
    }
    entry.details["subject"] = item.texts["subject"];
    entry.details["title"] = item.texts["title"];
    if (item.by case final by?) entry.details["by"] = by.speaker;
    entry.details.removeWhere((key, value) => value == null);
  }

  void _by(ProfileRef? ref) {
    if (ref != null) _speakerUse(ref.speaker, ref.expression, ref.span, "by");
  }

  /// A use of [speaker], and of [expression], or of its first expression when none is written, as lint counts it.
  void _speakerUse(String speaker, String? expression, SourceSpan span, String role, {bool idOnly = false}) {
    final use = NameUse(span, role);
    _entries[NameKind.speaker]![speaker]?.uses.add(use);
    if (idOnly) return;
    final profile = project.cast[speaker];
    final index = profile?.spriteIndex(expression);
    if (profile == null || index == null || index >= profile.expressions.length) return;
    _entries[NameKind.expression]!["$speaker:${profile.expressions[index]}"]?.uses.add(use);
  }

  void _set(String? variable, SourceSpan span) {
    if (variable != null) _variableUse(variable, span, "set");
  }

  void _read(String? expression, SourceSpan span) {
    if (expression == null || expression.trim().isEmpty) return;
    for (final variable in core.ConditionEvaluator.variablesOf(expression)) {
      _variableUse(variable, span, "read");
    }
  }

  void _effects(List<EffectNode> effects) {
    for (final effect in effects) {
      if (effect.clue case final clue?) {
        _clueUse(clue, effect.span, "award");
        continue;
      }
      // A remembered fact is read back as meta.flag.<name>.
      final variable = effect.op == EffectNode.metaSet ? "meta.flag.${effect.variable}" : effect.variable;
      _variableUse(variable, effect.span, "set");
      _read(effect.expr, effect.span);
    }
  }

  void _texts(TextHolder holder) {
    for (final text in holder.texts.values) {
      _text(text, holder.span);
    }
  }

  /// `{{VAR}}` in [text] reads VAR.
  void _text(Localized? text, SourceSpan fallback) {
    if (text == null) return;
    final seen = <String>{};
    for (final MapEntry(key: locale, value: value) in text.values.entries) {
      for (final match in core.variablePattern.allMatches(value)) {
        if (seen.add(match.group(1)!)) _variableUse(match.group(1)!, text.spans[locale] ?? fallback, "read");
      }
    }
  }

  void _variableUse(String variable, SourceSpan span, String role) {
    // In a story with clues, clue_<id> is the clue.
    if (project.clues != null && variable.startsWith(EffectNode.cluePrefix)) {
      _clueUse(variable.substring(EffectNode.cluePrefix.length), span, role == "set" ? "award" : role);
      return;
    }
    _entry(NameKind.variable, variable).uses.add(NameUse(span, role));
  }

  void _clueUse(String clue, SourceSpan span, String role) =>
      _entries[NameKind.clue]![clue]?.uses.add(NameUse(span, role));
}

/// [entry] as `lookup` prints it: the kind, name and definition, its details, then every use.
String formatEntry(NameEntry entry, String Function(String file) display, List<String> locales) {
  final out = StringBuffer();
  String at(SourceSpan span) => "${display(span.file)}:${span.line}";
  String text(Object? value) =>
      value is Localized ? [for (final locale in locales) ?value.values[locale]].join(" | ") : "$value";
  void row(String label, String value) => out.writeln("  ${label.padRight(11)} $value");

  out.writeln([entry.kind.name, entry.name, if (entry.span case final span?) " ${at(span)}"].join(" "));
  for (final MapEntry(:key, :value) in entry.details.entries) {
    if (value == null) continue;
    switch (key) {
      case "labels" || "expressions":
        final list = value as List;
        // In the file the name is defined in, a line number is enough.
        String place(SourceSpan span) => span.file == entry.span?.file ? ":${span.line}" : at(span);
        row(
          key,
          list.isEmpty ? "none" : list.map((item) => "${(item as Map)["name"]} ${place(item["at"])}").join(", "),
        );
      case "leads_to":
        final list = value as List;
        row("leads to", list.isEmpty ? "nothing" : list.join(", "));
      case "display_name":
        row("name", text(value));
      default:
        row(key, text(value));
    }
  }
  if (entry.uses.isEmpty) {
    out.writeln("  ${(entry.kind == NameKind.variable ? "uses" : "used by").padRight(11)} nothing");
    return out.toString();
  }
  out.writeln("  ${entry.kind == NameKind.variable ? "uses" : "used by"} (${entry.uses.length})");
  final width = entry.uses.map((use) => at(use.span).length).fold(0, (a, b) => a > b ? a : b);
  for (final use in entry.uses) {
    out.writeln(
      "    ${at(use.span).padRight(width)}  ${use.role.padRight(7)}${use.target == null ? "" : " ${use.target}"}"
          .trimRight(),
    );
  }
  return out.toString();
}

/// Every name of [kind] on one line each, as `lookup --list` prints it. For conversations it is the story map.
String formatList(NameKind kind, List<NameEntry> entries, String Function(String file) display, List<String> locales) {
  final out = StringBuffer();
  String at(SourceSpan? span) => span == null ? "" : "${display(span.file)}:${span.line}";
  String text(Object? value) => value is Localized ? (value.values[locales.first] ?? value.values.values.first) : "";
  int count(NameEntry entry, String role) => entry.uses.where((use) => use.role == role).length;
  final width = entries.map((entry) => entry.name.length).fold(0, (a, b) => a > b ? a : b);
  for (final entry in entries) {
    final details = entry.details;
    final columns = switch (kind) {
      NameKind.conversation => [
        at(entry.span),
        [text(details["chapter"]), text(details["title"])].where((part) => part.isNotEmpty).join(" / "),
        if ((details["leads_to"] as List).isNotEmpty) "-> ${(details["leads_to"] as List).join(", ")}",
      ],
      NameKind.label ||
      NameKind.expression => [at(entry.span), "${entry.uses.length} ${entry.uses.length == 1 ? "use" : "uses"}"],
      NameKind.speaker => [
        at(entry.span),
        text(details["display_name"]),
        [for (final expression in details["expressions"] as List) (expression as Map)["name"]].join(", "),
      ],
      NameKind.variable => ["set ${count(entry, "set")}, read ${count(entry, "read")}"],
      NameKind.clue => [at(entry.span), text(details["title"]), "awarded ${count(entry, "award")}"],
      NameKind.mail || NameKind.post || NameKind.note => [
        at(entry.span),
        text(details["subject"] ?? details["title"]),
        "${entry.uses.length} ${entry.uses.length == 1 ? "use" : "uses"}",
      ],
    };
    out.writeln([entry.name.padRight(width), ...columns.where((column) => column.isNotEmpty)].join("  ").trimRight());
  }
  out.writeln("${entries.length} ${kind.plural}");
  return out.toString();
}
