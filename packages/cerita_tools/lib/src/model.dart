import 'diagnostics.dart';

/// Text written per locale. With one locale it compiles to a plain string, otherwise to `{locale: text}` (CE-01).
class Localized {
  final SourceSpan span;
  final Map<String, String> values = {};
  final Map<String, SourceSpan> spans = {};

  /// A plain YAML value (a name in profiles.yaml): the same in every locale, so it stays a plain string and isn't
  /// checked for translations.
  bool isPlain = false;

  Localized(this.span);

  Localized.single(this.span, String locale, String text) {
    set(locale, text, span);
  }

  void set(String locale, String text, SourceSpan at) {
    values[locale] = text;
    spans[locale] = at;
  }

  /// The text in [locale], falling back to [fallback] (the source locale) and then to any text, like the engine.
  String? textFor(String locale, String fallback) => values[locale] ?? values[fallback] ?? values.values.firstOrNull;
}

/// The CE-01 voice convention (data schema §5.4): for `name.mp3` the player first tries `name.<locale>.mp3`,
/// then `name.mp3`.
String localeVariant(String file, String locale) {
  final dot = file.lastIndexOf(".");
  final slash = file.lastIndexOf("/");
  return dot > slash + 1 ? "${file.substring(0, dot)}.$locale${file.substring(dot)}" : "$file.$locale";
}

class ProfileRef {
  static const player = "player";

  final String speaker;
  final String? expression;
  final SourceSpan span;

  /// The speaker that starts a line, not a `by=` or a stage action. A mistyped statement keyword lands here.
  final bool startsLine;

  const ProfileRef(this.speaker, this.expression, this.span, {this.startsLine = false});

  bool get isPlayer => speaker == player;

  @override
  String toString() => expression == null ? speaker : "$speaker:$expression";
}

/// A `target`: `conv`, `#label` in the current conversation, or `conv#label` (data schema §5).
class TargetRef {
  final String key;
  final SourceSpan span;

  const TargetRef(this.key, this.span);

  /// The conversation this points at: [from] for a `#label`.
  String conversation(String from) {
    final hash = key.indexOf("#");
    final conversation = hash < 0 ? key : key.substring(0, hash);
    return conversation.isEmpty ? from : conversation;
  }

  String? get label {
    final hash = key.indexOf("#");
    return hash < 0 ? null : key.substring(hash + 1);
  }
}

class EffectNode {
  static const metaSet = "meta_set";

  final String variable;
  final String op;
  final Object? value;
  final bool hasValue;

  /// Expression the engine evaluates when the effect runs, in place of [value].
  final String? expr;
  final SourceSpan span;

  /// Written as `clue <id>`: [variable] is `clue_<id>`.
  final bool isClue;

  const EffectNode(
    this.variable,
    this.op,
    this.span, {
    this.value,
    this.hasValue = false,
    this.expr,
    this.isClue = false,
  });

  /// The clue a `clue <id>` line awards.
  String? get clue => isClue ? variable.substring(cluePrefix.length) : null;

  static const cluePrefix = "clue_";
}

/// Something with localized text fields and effects: an item or a choice option.
abstract class TextHolder {
  SourceSpan get span;

  /// Localized text per JSON field name (`text`, `caption`, `title`...). `tts` is toolkit-only.
  Map<String, Localized> get texts;

  List<EffectNode> get effects;
}

sealed class ItemNode implements TextHolder {
  @override
  final SourceSpan span;
  @override
  final Map<String, Localized> texts = {};
  @override
  final List<EffectNode> effects = [];
  String? condition;
  String? label;

  ItemNode(this.span);

  /// The engine `type` this item compiles to.
  String get type;
}

/// A spoken line or chat message (`TEXT`).
class LineItem extends ItemNode {
  final ProfileRef speaker;
  String? position;

  /// `[offstage]`: spoken by someone who isn't on the VN stage.
  bool offstage = false;
  int? typingMs;
  String? sfx;
  String? voice;
  String? delivery;

  LineItem(super.span, this.speaker);

  @override
  String get type => "TEXT";
}

class NarrationItem extends ItemNode {
  /// `null` for plain narration, `system` or `timestamp`.
  final String? style;
  String? sfx;

  NarrationItem(super.span, this.style);

  @override
  String get type => "NARRATION";
}

class MediaItem extends ItemNode {
  final String mediaType;
  final String uri;
  ProfileRef? by;
  String? unlock;
  int? typingMs;
  String? sfx;
  String? delivery;

  MediaItem(super.span, this.mediaType, this.uri);

  bool get isVoiceNote => mediaType == "AUDIO";

  @override
  String get type => "MEDIA";
}

class ChoiceItem extends ItemNode {
  final String? variable;
  ProfileRef? by;
  int? timeoutMs;

  /// Every option sends no reply (`silent`).
  bool silent = false;
  final List<OptionNode> options = [];

  ChoiceItem(super.span, this.variable);

  @override
  String get type => "CHOICE";
}

class OptionNode implements TextHolder {
  @override
  final SourceSpan span;
  @override
  final Map<String, Localized> texts = {};
  @override
  final List<EffectNode> effects = [];
  String? condition;
  bool isDefault = false;
  bool once = false;
  bool memoryMarker = false;

  /// Picking it sends no reply (`[silent]`).
  bool silent = false;
  Object? value;
  bool hasValue = false;
  TargetRef? target;

  /// Under an `evidence` question: the clue this response is for, or the outcome it is (`retry`, `fallback`,
  /// `timeout`). Null on choice options.
  String? clue;
  String? outcome;

  OptionNode(this.span);
}

/// An evidence question (`CHOICE` with `"source": "clues"`, CE-06). Its [options] are the responses, one per
/// clue, and the `retry`, `fallback` and `timeout` outcomes.
class EvidenceItem extends ChoiceItem {
  int? retries;

  EvidenceItem(super.span, super.variable);

  Iterable<OptionNode> get responses => options.where((option) => option.clue != null);

  OptionNode? outcome(String name) => options.where((option) => option.outcome == name).firstOrNull;
}

class InputItem extends ItemNode {
  final String variable;
  Localized? defaultValue;
  ProfileRef? by;

  /// `keyboard=digits`. Null for the default text keyboard.
  String? keyboard;
  int? minLength;
  int? maxLength;

  InputItem(super.span, this.variable);

  @override
  String get type => "INPUT";
}

/// A `custom` step the app draws with its own widget (`CUSTOM`, CE-11). [texts] holds its `text` and its labels by
/// name. Its outcomes are the `?` lines under it.
class CustomItem extends ItemNode {
  final String name;
  final String? variable;
  ProfileRef? by;

  /// Every `key=value` the statement doesn't use itself, as written.
  final Map<String, Object> params = {};
  final List<Object> samples = [];
  Object? defaultResult;
  final List<CustomOutcomeNode> outcomes = [];
  CustomOutcomeNode? fallback;

  CustomItem(super.span, this.name, this.variable);

  @override
  String get type => "CUSTOM";
}

/// A `? <value>` or `? [fallback]` line under `custom`. Its text is the `reply`.
class CustomOutcomeNode implements TextHolder {
  @override
  final SourceSpan span;
  @override
  final Map<String, Localized> texts = {};
  @override
  final List<EffectNode> effects = [];

  /// The result this outcome is for. Null for the fallback.
  final Object? value;
  TargetRef? target;

  CustomOutcomeNode(this.span, this.value);

  bool get isFallback => value == null;
}

class WaitItem extends ItemNode {
  final int durationMs;

  WaitItem(super.span, this.durationMs);

  @override
  String get type => "WAIT";
}

class BranchRoute {
  final String condition;
  final TargetRef target;
  final SourceSpan span;

  const BranchRoute(this.condition, this.target, this.span);
}

/// A `branch` router.
class BranchItem extends ItemNode {
  final List<BranchRoute> routes = [];
  TargetRef? fallback;

  BranchItem(super.span);

  @override
  String get type => "BRANCH";
}

/// `-> target` (`JUMP`) or `call target` (`CALL`).
class JumpItem extends ItemNode {
  final TargetRef target;
  final bool isCall;

  JumpItem(super.span, this.target, {this.isCall = false});

  @override
  String get type => isCall ? "CALL" : "JUMP";
}

class ReturnItem extends ItemNode {
  ReturnItem(super.span);

  @override
  String get type => "RETURN";
}

/// Effects with nothing shown: a `set` block, or effect lines at column 0.
class SetItem extends ItemNode {
  SetItem(super.span);

  @override
  String get type => "SET";
}

/// One stage action (data schema §4.12). [fields] are the JSON fields after `action`, in output order. A
/// [ProfileRef] value is resolved when compiling: to `<id>:<sprite>`, or to `<id>` when [idOnly]. A
/// [Localized] value (a `cg` title or caption) compiles like any localized field.
class StageAction {
  final String action;
  final SourceSpan span;
  final Map<String, Object?> fields = {};
  bool idOnly = false;

  StageAction(this.action, this.span);

  static const _instantActions = {"music", "ambience", "textbox", "page", "sound", "weather"};

  /// How long the action runs, counted like the engine (`StageAction.fromJson`): instant actions are 0, `shake` and
  /// `flash` default to 400, and other actions default to 0 with `transition: none` or 500 otherwise.
  int get durationMs {
    if (_instantActions.contains(action)) return 0;
    final explicit = fields["duration_ms"];
    if (explicit is int) return explicit;
    if (action == "shake" || action == "flash") return 400;
    if (fields["transition"] == "none") return 0;
    return 500;
  }

  /// How long the story waits for the action: a `cg_move` plays on under the lines after it.
  int get blockingMs => action == "cg_move" ? 0 : durationMs;
}

class StageItem extends ItemNode {
  int? waitMs;
  final List<StageAction> actions = [];

  StageItem(super.span);

  /// [waitMs], or the longest [StageAction.blockingMs].
  int get effectiveWaitMs =>
      waitMs ?? actions.fold(0, (longest, action) => action.blockingMs > longest ? action.blockingMs : longest);

  @override
  String get type => "STAGE";
}

class EndingItem extends ItemNode {
  static const categories = ["TRUE", "GOOD", "NORMAL", "BAD", "SECRET"];

  final String endingId;
  final String category;

  EndingItem(super.span, this.endingId, this.category);

  @override
  String get type => "ENDING";
}

class SceneNode {
  final SourceSpan span;
  final String mode;
  String? background;
  String? music;
  String? ambience;

  /// `ring=`: a `CALL` scene rings with this sound until the player answers.
  String? ring;

  /// `hangup=`: where a `CALL` scene goes when the player ends it. Without it the call can't be ended.
  TargetRef? hangUp;

  /// `stay=`: what the player's character thinks when they try to end a call that can't be ended.
  Localized? stay;
  String? textbox;
  String? channel;
  int? day;
  String? time;

  /// `status=`: the chat header status in place of the channel's.
  Localized? status;

  /// `status=none`: no status in the chat header for this scene.
  bool hideStatus = false;

  /// `owner=`: phone apps, whose phone.
  String? owner;

  SceneNode(this.span, this.mode);
}

class ConversationNode {
  static const indexKey = "index";

  final String key;
  final SourceSpan span;
  String? conversationId;
  Localized? chapter;
  Localized? title;
  bool checkpoint = false;
  SceneNode? scene;
  final List<ItemNode> items = [];

  ConversationNode(this.key, this.span);

  /// The JSON file this conversation compiles to.
  String get fileName => key == indexKey ? "index.json" : "cvn_$key.json";
}

class ScriptFile {
  final String path;
  final List<ConversationNode> conversations = [];

  ScriptFile(this.path);
}

/// Words that start a statement, so they can't be speaker names.
const statementKeywords = {
  "narration",
  "system",
  "timestamp",
  "media",
  "choice",
  "input",
  "wait",
  "branch",
  "ending",
  "call",
  "return",
  "set",
  "toggle",
  "remember",
  "stage",
  "clue",
  "evidence",
  "custom",
};

/// A phone app item (CE-14): `mail` (`MAIL`), `post` (`POST`), `comment` (`COMMENT`) or `note` (`NOTE`). [id] is
/// the mail, post or note id, and the post a comment is under.
class PhoneItem extends ItemNode {
  @override
  final String type;
  final String id;
  ProfileRef? by;
  String? image;
  String? unlock;
  String? sfx;
  int? likes;
  int? comments;

  PhoneItem(super.span, this.type, this.id);

  /// The JSON field [id] goes in: `mail`, `post` or `note`.
  String get idField => switch (type) {
    "MAIL" => "mail",
    "NOTE" => "note",
    _ => "post",
  };

  /// The statement keyword it was written with.
  String get keyword => type.toLowerCase();
}

/// `open mail|post|note|profile <id>` (`OPEN`, CE-14).
class OpenItem extends ItemNode {
  /// `mail`, `post`, `note` or `profile`.
  final String kind;
  final String target;

  OpenItem(super.span, this.kind, this.target);

  @override
  String get type => "OPEN";
}
