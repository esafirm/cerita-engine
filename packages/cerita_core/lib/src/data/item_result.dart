import '../l10n/localized_text.dart';
import '../utils/text_markup.dart';
import 'clue.dart';
import 'effect.dart';
import 'items/choice.dart';
import 'items/evidence.dart';

/// The player's answer to an INPUT, CHOICE or CUSTOM item, passed to `FsseEngine.next`.
class ItemResult {
  final String? variable;
  final dynamic value;
  final List<Effect> effects;
  final String? target;

  /// Text shown as the player's outgoing message (chat transcript / backlog), without text tags.
  final String? text;

  /// [Choice.index] of the picked choice.
  final int? choiceIndex;

  /// [text] in every language, for a localized choice. The transcript keeps it so history can be shown in
  /// another language later.
  final LocalizedText? localizedText;

  /// The `id` of the clue presented to an evidence question. The engine picks the outcome.
  final String? presentedClue;

  /// An evidence question's countdown ran out. The engine plays its timeout outcome.
  final bool evidenceTimedOut;

  /// Seconds from the step appearing to this answer, not counting time in the background or behind a sheet. Set
  /// by the UI for the story observer, null in headless runs.
  final double? seconds;

  /// For a step with `timeout_ms`: whether its countdown ran out. Null for other steps and in headless runs.
  final bool? timedOut;

  /// An INPUT left blank, so its `default_value` is the answer. Only the observer reads it.
  final bool defaulted;

  /// The answer to a CUSTOM step, its result in [value]. The engine picks the outcome.
  final bool custom;

  const ItemResult({
    this.variable,
    this.value,
    this.effects = const [],
    this.target,
    this.text,
    this.choiceIndex,
    this.localizedText,
    this.presentedClue,
    this.evidenceTimedOut = false,
    this.seconds,
    this.timedOut,
    this.defaulted = false,
    this.custom = false,
  });

  const ItemResult.input(this.variable, String this.value, {this.defaulted = false})
      : effects = const [],
        target = null,
        text = value,
        choiceIndex = null,
        localizedText = null,
        presentedClue = null,
        evidenceTimedOut = false,
        seconds = null,
        timedOut = null,
        custom = false;

  /// A [Choice.silent] option has no [text], so nothing is sent as the player's reply.
  ItemResult.choice(this.variable, Choice choice)
      : value = choice.value ?? TextMarkup.plain(choice.text),
        effects = choice.effects,
        target = choice.target,
        text = choice.silent ? null : TextMarkup.plain(choice.text),
        choiceIndex = choice.index,
        localizedText = choice.silent ? null : choice.localizedText?.map(TextMarkup.plain),
        presentedClue = null,
        evidenceTimedOut = false,
        seconds = null,
        timedOut = null,
        defaulted = false,
        custom = false;

  /// Presents [clue] to the evidence [question]. Its `variable` receives the clue `id`, and the transcript
  /// keeps the clue's title in every language.
  ItemResult.present(EvidenceItemType question, Clue clue)
      : variable = question.variable,
        value = clue.id,
        effects = const [],
        target = null,
        text = clue.title.toString(),
        choiceIndex = null,
        localizedText = clue.title,
        presentedClue = clue.id,
        evidenceTimedOut = false,
        seconds = null,
        timedOut = null,
        defaulted = false,
        custom = false;

  /// The countdown of an evidence question ran out.
  const ItemResult.evidenceTimeout()
      : variable = null,
        value = null,
        effects = const [],
        target = null,
        text = null,
        choiceIndex = null,
        localizedText = null,
        presentedClue = null,
        evidenceTimedOut = true,
        seconds = null,
        timedOut = null,
        defaulted = false,
        custom = false;

  /// A CUSTOM step finished with [result]: a string, number or boolean, or null for a step without a `variable`.
  const ItemResult.custom([Object? result])
      : variable = null,
        value = result,
        effects = const [],
        target = null,
        text = null,
        choiceIndex = null,
        localizedText = null,
        presentedClue = null,
        evidenceTimedOut = false,
        seconds = null,
        timedOut = null,
        defaulted = false,
        custom = true;

  /// A copy with the UI's measurements for the story observer.
  ItemResult withTiming({double? seconds, bool? timedOut}) => ItemResult(
        variable: variable,
        value: value,
        effects: effects,
        target: target,
        text: text,
        choiceIndex: choiceIndex,
        localizedText: localizedText,
        presentedClue: presentedClue,
        evidenceTimedOut: evidenceTimedOut,
        seconds: seconds,
        timedOut: timedOut,
        defaulted: defaulted,
        custom: custom,
      );
}
