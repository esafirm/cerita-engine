import 'package:cerita_core/src/data/effect.dart';
import 'package:cerita_core/src/data/items/profile_info.dart';
import 'package:cerita_core/src/l10n/localized_text.dart';

import 'base.dart';

/// A `CUSTOM` step: the app draws it with the widget it registered under [name], the engine stores the result
/// in [variable] and plays the matching outcome. Everything but the widget is story data, so tools can read the
/// step without running it. See `specs/data-schema.md` section 4.13.
class CustomItemType extends ItemType {
  static const type = "CUSTOM";

  /// The registered name (the `custom` field).
  final String name;

  /// Shown with the step. Empty when the step has none.
  final String text;

  /// Named texts for the widget, in the item's language.
  final Map<String, String> labels;

  /// Settings for the widget, as written.
  final Map<String, dynamic> params;

  /// Receives the result. Null: the step finishes with no result.
  final String? variable;

  final ProfileInfo? profile;
  final List<CustomResponse> outcomes;

  /// Plays for a result that matches no outcome.
  final CustomOutcome? fallback;

  /// Results the widget can give that match no outcome, for the tools.
  final List<Object?> samples;

  /// The result the admin unlocker gives. Null when the story names none.
  final Object? defaultResult;

  CustomItemType.fromJson(super.json, {Localizer localizer = const Localizer()})
    : name = json["custom"] as String? ?? (throw FormatException("A CUSTOM item needs 'custom'", json)),
      text = localizer.json(json["text"]) ?? "",
      labels = {
        for (final MapEntry(:key, :value) in (json["labels"] as Map? ?? const {}).entries)
          key as String: ?localizer.json(value),
      },
      params = Map<String, dynamic>.from(json["params"] as Map? ?? const {}),
      variable = json["variable"] as String?,
      profile = ProfileInfo.parse(json["profile"]),
      outcomes = [
        for (final raw in json["outcomes"] as List<dynamic>? ?? const [])
          CustomResponse.fromJson(Map<String, dynamic>.from(raw as Map)),
      ],
      fallback = json["fallback"] is Map
          ? CustomOutcome.fromJson(Map<String, dynamic>.from(json["fallback"] as Map))
          : null,
      samples = List<Object?>.from(json["samples"] as List? ?? const []),
      defaultResult = json["default_result"];

  /// Whether [value] can be a result: a string, a boolean, an int or a finite double.
  static bool isResult(Object? value) =>
      value is String || value is bool || value is int || (value is double && value.isFinite);

  /// Results match by value and kind: `"1"` isn't `1` and `true` isn't `1`, but `1` is `1.0`.
  static bool sameResult(Object? a, Object? b) => switch ((a, b)) {
    (num a, num b) => a == b,
    (String a, String b) => a == b,
    (bool a, bool b) => a == b,
    _ => false,
  };

  /// The first outcome whose value matches [result].
  CustomResponse? outcomeFor(Object? result) =>
      outcomes.where((outcome) => sameResult(outcome.value, result)).firstOrNull;

  /// What plays for [result]: its outcome, else [fallback], else null.
  CustomOutcome? played(Object? result) => outcomeFor(result) ?? fallback;

  /// Whether [result] is the right kind for this step: a result when it has a [variable], else null.
  bool accepts(Object? result) => variable == null ? result == null : isResult(result);

  /// The outcome values, then the samples, in story order. Read from story data only, so route coverage can try
  /// a step without its widget.
  List<Object?> get declaredResults => [for (final outcome in outcomes) outcome.value, ...samples];

  @override
  CustomItemType localized(Localizer localizer) => CustomItemType.fromJson(json, localizer: localizer);

  @override
  String? getText() => text.isEmpty ? null : text;

  @override
  String getType() => type;

  @override
  ProfileInfo? getProfileInfo() => profile;
}

/// What plays after a result: its [effects], an optional [reply] as the player's line, then its [target]. No
/// target carries on after the step.
class CustomOutcome {
  final List<Effect> effects;
  final String? target;

  /// The player's line in every language. Null sends nothing.
  final LocalizedText? reply;

  const CustomOutcome({this.effects = const [], this.target, this.reply});

  factory CustomOutcome.fromJson(Map<String, dynamic> json) => CustomOutcome(
    effects: Effect.listFromJson(json["effects"]),
    target: json["target"] as String?,
    reply: LocalizedText.fromJson(json["reply"]),
  );
}

/// The outcome for one declared [value].
class CustomResponse extends CustomOutcome {
  final Object? value;

  const CustomResponse(this.value, {super.effects, super.target, super.reply});

  factory CustomResponse.fromJson(Map<String, dynamic> json) => CustomResponse(
    json.containsKey("value") ? json["value"] : (throw FormatException("A custom outcome needs a 'value'", json)),
    effects: Effect.listFromJson(json["effects"]),
    target: json["target"] as String?,
    reply: LocalizedText.fromJson(json["reply"]),
  );
}
