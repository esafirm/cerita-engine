import '../l10n/localized_text.dart';

/// Global meta-state shared across playthroughs: gallery, endings, checkpoints and read lines.
class GlobalMetaState {
  final Set<String> unlockedMediaIds;
  final Set<String> unlockedEndingIds;

  /// Checkpoint snapshots keyed by conversation key.
  final Map<String, Checkpoint> unlockedCheckpoints;

  /// `<conversation_key>#<index>` of every line ever delivered. Powers VN "Skip".
  final Set<String> seenItems;

  /// `<conversation_key>#<index>#<choice_index>` of every choice ever picked.
  final Set<String> chosenChoices;

  /// `persistent.*` variables, stored without the prefix.
  final Map<String, dynamic> persistent;

  /// Facts remembered with the `meta_set` effect op, read as `meta.flag.<name>`.
  final Set<String> rememberedFacts;

  /// Music files the stage has played. Powers the music room.
  final Set<String> heardMusic;

  GlobalMetaState({
    Set<String>? unlockedMediaIds,
    Set<String>? unlockedEndingIds,
    Map<String, Checkpoint>? unlockedCheckpoints,
    Set<String>? seenItems,
    Set<String>? chosenChoices,
    Map<String, dynamic>? persistent,
    Set<String>? rememberedFacts,
    Set<String>? heardMusic,
  })  : unlockedMediaIds = unlockedMediaIds ?? {},
        unlockedEndingIds = unlockedEndingIds ?? {},
        unlockedCheckpoints = unlockedCheckpoints ?? {},
        seenItems = seenItems ?? {},
        chosenChoices = chosenChoices ?? {},
        persistent = persistent ?? {},
        rememberedFacts = rememberedFacts ?? {},
        heardMusic = heardMusic ?? {};

  /// A copy whose sets and maps can change without touching this one. [seenItems] is left empty with
  /// [withSeenItems] false, for headless runs that never read it.
  GlobalMetaState copy({bool withSeenItems = true}) => GlobalMetaState(
        unlockedMediaIds: {...unlockedMediaIds},
        unlockedEndingIds: {...unlockedEndingIds},
        unlockedCheckpoints: {...unlockedCheckpoints},
        seenItems: withSeenItems ? {...seenItems} : {},
        chosenChoices: {...chosenChoices},
        persistent: {...persistent},
        rememberedFacts: {...rememberedFacts},
        heardMusic: {...heardMusic},
      );

  factory GlobalMetaState.fromJson(Map<String, dynamic> json) {
    Set<String> stringSet(String key) => (json[key] as List<dynamic>? ?? const []).map((e) => e.toString()).toSet();
    final checkpoints = Map<String, dynamic>.from(json["unlocked_checkpoints"] as Map? ?? const {});
    return GlobalMetaState(
      unlockedMediaIds: stringSet("unlocked_media_ids"),
      unlockedEndingIds: stringSet("unlocked_ending_ids"),
      seenItems: stringSet("seen_items"),
      chosenChoices: stringSet("chosen_choices"),
      persistent: Map<String, dynamic>.from(json["persistent"] as Map? ?? const {}),
      rememberedFacts: stringSet("remembered_facts"),
      heardMusic: stringSet("heard_music"),
      unlockedCheckpoints: checkpoints.map(
        (key, value) => MapEntry(key, Checkpoint.fromJson(Map<String, dynamic>.from(value as Map))),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        "unlocked_media_ids": unlockedMediaIds.toList(),
        "unlocked_ending_ids": unlockedEndingIds.toList(),
        "seen_items": seenItems.toList(),
        "chosen_choices": chosenChoices.toList(),
        "persistent": persistent,
        "remembered_facts": rememberedFacts.toList(),
        "heard_music": heardMusic.toList(),
        "unlocked_checkpoints": unlockedCheckpoints.map((key, value) => MapEntry(key, value.toJson())),
      };
}

/// Variable snapshot taken when entering a conversation marked `"checkpoint": true`.
class Checkpoint {
  final String conversationKey;
  final LocalizedText? chapter;
  final LocalizedText? title;
  final int? day;
  final Map<String, dynamic> dataMap;
  final DateTime unlockedAt;

  const Checkpoint({
    required this.conversationKey,
    required this.dataMap,
    required this.unlockedAt,
    this.chapter,
    this.title,
    this.day,
  });

  factory Checkpoint.fromJson(Map<String, dynamic> json) {
    return Checkpoint(
      conversationKey: json["conversation_key"] as String,
      chapter: LocalizedText.fromJson(json["chapter"]),
      title: LocalizedText.fromJson(json["title"]),
      day: json["day"] as int?,
      dataMap: Map<String, dynamic>.from(json["data_map"] as Map),
      unlockedAt: DateTime.parse(json["unlocked_at"] as String),
    );
  }

  Map<String, dynamic> toJson() => {
        "conversation_key": conversationKey,
        if (chapter != null) "chapter": chapter!.toJson(),
        if (title != null) "title": title!.toJson(),
        if (day != null) "day": day,
        "data_map": dataMap,
        "unlocked_at": unlockedAt.toIso8601String(),
      };
}
