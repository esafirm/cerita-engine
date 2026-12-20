import 'dart:convert';

import 'package:cerita_core/cerita_core.dart' as core;

import 'cast.dart';
import 'diagnostics.dart';
import 'model.dart';
import 'project.dart';

/// Serves compiled story files from memory, the way the Flutter asset loader serves them from the bundle.
class CompiledStoryLoader extends core.EngineLoader {
  /// File name to decoded JSON.
  final Map<String, Object?> files;

  CompiledStoryLoader(this.files);

  /// Decodes the output of `compileStory`.
  factory CompiledStoryLoader.fromCompiled(Map<String, String> compiled) =>
      CompiledStoryLoader({for (final MapEntry(:key, :value) in compiled.entries) key: jsonDecode(value)});

  Map<String, dynamic> _json(String name) {
    final json = files[name];
    if (json == null) throw StateError("No $name");
    return Map<String, dynamic>.from(json as Map);
  }

  @override
  Future<core.EnginePackage> initialLoad() async => core.EnginePackage(
    conversation: await loadConversation(core.Conversation.indexKey),
    profiles: core.ProfileData.fromJson(_json("profiles.json")),
    channels: files.containsKey("channels.json") ? core.Channel.listFromJson(_json("channels.json")) : const [],
    clues: files.containsKey("clues.json") ? core.ClueCatalog.fromJson(_json("clues.json")) : core.ClueCatalog.empty,
  );

  @override
  Future<core.Conversation> loadConversation(String conversationId) async {
    final key = conversationId.startsWith("cvn_") ? conversationId.substring(4) : conversationId;
    final name = key == core.Conversation.indexKey ? "index.json" : "cvn_$key.json";
    return core.Conversation.fromJson(_json(name), key: key);
  }

  @override
  Future<List<String>> listConversationKeys() async => [
    core.Conversation.indexKey,
    for (final name in files.keys.toList()..sort())
      if (name.startsWith("cvn_") && name.endsWith(".json")) name.substring(4, name.length - 5),
  ];
}

/// Fields that hold localized text (CE-01, data schema §5.1).
const _localizedFields = {
  "chapter", "title", "text", "caption", "transcript", "default_value", "notification_text", "summary", "name", //
  "bio", "status", "stay", "description",
};

final _quotedPattern = RegExp(r"'([^']+)'");

/// [json] with every localized text object replaced by its text in [locale], falling back to [source], the way
/// the engine shows it. Lets tools inspect a multi-language story one language at a time.
Object? flattenLocale(Object? json, String locale, String source) {
  if (json is List) return [for (final item in json) flattenLocale(item, locale, source)];
  if (json is! Map) return json;
  return <String, dynamic>{
    for (final MapEntry(:key, :value) in json.entries)
      key as String: _localizedFields.contains(key) && value is Map
          ? (value[locale] ?? value[source] ?? value.values.firstOrNull)
          : flattenLocale(value, locale, source),
  };
}

/// Runs cerita_core's `StoryLinter` (authoring tools spec §1) on the compiled story and maps
/// each issue back to the script line its item came from.
Future<Diagnostics> lintCompiled(StoryProject project, Map<String, String> compiled) async {
  final decoded = {for (final MapEntry(:key, :value) in compiled.entries) key: jsonDecode(value)};
  final files = project.assetFiles;
  final diagnostics = Diagnostics();
  final loader = CompiledStoryLoader(decoded);
  final linter = core.StoryLinter(
    loader,
    config: const core.LoaderConfig(
      storyDir: ".",
      musicDir: "music",
      spritesDir: "sprites",
      bgDir: "bg",
      mediaDir: "media",
    ),
    assetExists: files == null ? null : (path) => _assetExists(project, files, path),
    customSteps: project.config.customSteps,
    customStepsHint: "List it in custom_steps in cerita.yaml",
  );
  for (final issue in await linter.lint()) {
    final span = _locate(project, issue);
    final message = scriptMessage(project, issue);
    issue.isError
        ? diagnostics.error(span, issue.check, message, suggestion: issue.suggestion)
        : diagnostics.warning(span, issue.check, message, suggestion: issue.suggestion);
  }
  return diagnostics;
}

/// A core issue's message as a script author writes the story (spec §3.1): cerita_core names JSON fields and item
/// types, and the script spells some of them differently. Without its suggestion, which [Diagnostics] adds back.
String scriptMessage(StoryProject project, core.LintIssue issue) {
  var message = issue.message;
  // What is left may end with the period before the suggestion, and adding the suggestion back keeps it.
  if (issue.suggestion case final suggestion?) {
    message = message.substring(0, message.length - "Did you mean '$suggestion'?".length).trimRight();
  }
  message = switch (issue.check) {
    core.LintChecks.chatThread when message.startsWith("CHAT scene") =>
      "@scene CHAT needs channel=, a thread id from ${ChannelDef.fileName}",
    core.LintChecks.label => message.replaceFirstMapped(
      RegExp(r"^Duplicate id '(.*)'$"),
      (match) => "Duplicate label=${match[1]}: another statement in this conversation has it. Rename one",
    ),
    core.LintChecks.target => message.replaceFirstMapped(
      RegExp(r" has no item with id '([^']*)'"),
      (match) => " has no statement with label=${match[1]}",
    ),
    core.LintChecks.memory || core.LintChecks.unsetVariable =>
      message
          .replaceFirst("Remember facts with the meta_set op", "Remember a fact with remember <name>")
          .replaceFirst("never remembered with meta_set", "never remembered with a remember line"),
    core.LintChecks.ending => message.replaceFirst("No ENDING has ending_id", "No ending has the id"),
    core.LintChecks.unreachableItem =>
      "Never reached: it follows a ->, return or branch with a fallback. Give it a label= to jump to, or remove it",
    core.LintChecks.storyStops =>
      "The story can stop here: no ending, ->, return or branch fallback after this statement",
    core.LintChecks.doubleReply => _nameOption(
      project,
      issue,
      message.replaceFirst("Mark the option silent", "Mark the option [silent]"),
    ),
    core.LintChecks.customStep =>
      message.replaceAll("default_result ", "default=").replaceFirst("takes no samples", "takes no sample="),
    core.LintChecks.evidence when message == "Evidence question without responses" =>
      "An evidence question needs at least one '? <clue>' answer",
    _ => message,
  };
  // Script authors write clues.yaml / channels.yaml, which compile to .json.
  return message.replaceAll("clues.json", ClueFile.fileName).replaceAll("channels.json", ChannelDef.fileName);
}

/// "Option 2 ..." as "Option 'Ke kafe' ...", by the option's source text.
String _nameOption(StoryProject project, core.LintIssue issue, String message) {
  final index = issue.itemIndex;
  final items = project.conversationsByKey[issue.conversationKey]?.items;
  final item = index == null ? null : items?.elementAtOrNull(index);
  if (item is! ChoiceItem) return message;
  if (issue.path case ["choices", final int at, ...] when at < item.options.length) {
    final text = item.options[at].texts["text"];
    final source = text?.values[project.config.sourceLocale] ?? text?.values.values.firstOrNull;
    if (source != null) return message.replaceFirst(RegExp(r"^Option \d+"), "Option '$source'");
  }
  return message;
}

/// Whether [path] (relative to the asset folder, or under `asset_prefix`) exists. The core linter also tries the
/// per-locale files of voice clips and voice notes (CE-01, data schema §7.4).
bool _assetExists(StoryProject project, Set<String> files, String path) {
  final rawPrefix = project.config.assetPrefix;
  final prefix = rawPrefix.endsWith("/") ? rawPrefix : "$rawPrefix/";
  return files.contains(path.startsWith(prefix) ? path.substring(prefix.length) : path);
}

/// The script line of a core issue: the item it's about, the scene for scene-level issues, or the profile for
/// `profiles.json` issues.
SourceSpan? _locate(StoryProject project, core.LintIssue issue) {
  final key = issue.conversationKey;
  if (issue.fileName == "clues.json") return _locateClue(project.clues, issue.message);
  if (issue.fileName == "channels.json") return _locateChannel(project.channels, issue.message);
  if (key == null) return _locateProfile(project.cast, issue.message);
  final conversation = project.conversationsByKey[key];
  if (conversation == null) return null;
  final index = issue.itemIndex;
  if (index != null && index < conversation.items.length) {
    final item = conversation.items[index];
    return _locatePart(item, issue.path) ?? item.span;
  }
  if (issue.path.firstOrNull == "scene") return conversation.scene?.span ?? conversation.span;
  final aboutScene =
      issue.message.contains(" file '") || issue.message.contains("CHAT") || issue.message.contains("thread");
  return aboutScene ? conversation.scene?.span ?? conversation.span : conversation.span;
}

/// The `channels.yaml` entry a `channels.json` issue names, by its thread id or avatar file.
SourceSpan _locateChannel(List<ChannelDef>? channels, String message) {
  final named = _quotedPattern.firstMatch(message)?.group(1);
  for (final channel in channels ?? const <ChannelDef>[]) {
    if (channel.id == named) return channel.span;
    if (channel.avatar != null && named != null && (named == channel.avatar || named.endsWith("/${channel.avatar}"))) {
      return channel.avatarSpan ?? channel.span;
    }
  }
  return const SourceSpan(ChannelDef.fileName, 1);
}

/// The `clues.yaml` entry a `clues.json` issue names, by its clue id or image file.
SourceSpan _locateClue(ClueFile? clues, String message) {
  final named = _quotedPattern.firstMatch(message)?.group(1);
  for (final clue in clues?.clues ?? const <ClueDef>[]) {
    if (clue.id == named) return clue.span;
    if (clue.image != null && named != null && named.endsWith("/${clue.image}")) return clue.imageSpan ?? clue.span;
  }
  return const SourceSpan(ClueFile.fileName, 1);
}

SourceSpan _locateProfile(Cast cast, String message) {
  final named = _quotedPattern.firstMatch(message)?.group(1);
  final file = named?.split("/").last;
  for (final profile in cast.profiles.values) {
    for (var i = 0; i < profile.sprites.length; i++) {
      final sprite = profile.sprites[i];
      if (sprite == file || (named != null && (named == sprite || named.endsWith("/$sprite")))) {
        return profile.spriteSpans[i];
      }
    }
    // Frames (CE-13), and frames keyed by a sprite the profile lacks, are found at their expression.
    for (final MapEntry(key: sprite, value: frames) in profile.frames.entries) {
      if (file == sprite || frames.files.contains(file) || frames.motion == file) return profile.frameSpans[sprite]!;
    }
    if (file != null && profile.avatar?.split("/").last == file) return profile.avatarSpan ?? profile.span;
    if (file != null && profile.motion == file) return profile.motionSpan ?? profile.span;
  }
  return const SourceSpan(Cast.fileName, 1);
}

/// The line of the part of [item] an issue names (`LintIssue.path`): an option, a branch route or its fallback, an
/// effect or a stage action. The compiler writes them in script order, so JSON indexes match. Null for the item.
SourceSpan? _locatePart(ItemNode item, List<Object> path) {
  SourceSpan? effect(List<EffectNode> effects, List<Object> rest) => switch (rest) {
    ["effects", final int at, ...] when at < effects.length => effects[at].span,
    _ => null,
  };
  return switch ((item, path)) {
    (final EvidenceItem evidence, ["responses", final int at, ...final rest]) when at < evidence.responses.length =>
      _locateAnswer(evidence.responses.elementAt(at), rest),
    (final EvidenceItem evidence, [final String name, ...final rest]) when evidence.outcome(name) != null =>
      _locateAnswer(evidence.outcome(name)!, rest),
    (ChoiceItem(:final options), ["choices", final int at, "target", ...]) when at < options.length =>
      options[at].target?.span ?? options[at].span,
    (ChoiceItem(:final options), ["choices", final int at, ...final rest]) when at < options.length =>
      effect(options[at].effects, rest) ?? options[at].span,
    (CustomItem(:final outcomes), ["outcomes", final int at, ...final rest]) when at < outcomes.length =>
      _locateOutcome(outcomes[at], rest),
    (CustomItem(:final fallback?), ["fallback", ...final rest]) => _locateOutcome(fallback, rest),
    (CustomItem(), ["labels", final String name, ...]) => item.texts[name]?.span,
    (BranchItem(:final routes), ["branches", final int at, ...]) when at < routes.length => routes[at].span,
    (BranchItem(:final fallback?), ["fallback_target", ...]) => fallback.span,
    (StageItem(:final actions), ["actions", final int at, ...]) when at < actions.length => actions[at].span,
    (_, ["effects", ...]) => effect(item.effects, path),
    _ => null,
  };
}

/// A custom step's outcome or fallback: its target line, an effect line, its reply, or its `?` line.
SourceSpan _locateOutcome(CustomOutcomeNode outcome, List<Object> rest) => switch (rest) {
  ["target", ...] => outcome.target?.span ?? outcome.span,
  ["effects", final int at, ...] when at < outcome.effects.length => outcome.effects[at].span,
  ["reply", ...] => outcome.texts["reply"]?.span ?? outcome.span,
  _ => outcome.span,
};

/// An evidence response or outcome: its target line, an effect line, or its `?` line.
SourceSpan _locateAnswer(OptionNode answer, List<Object> rest) => switch (rest) {
  ["target", ...] => answer.target?.span ?? answer.span,
  ["effects", final int at, ...] when at < answer.effects.length => answer.effects[at].span,
  _ => answer.span,
};
