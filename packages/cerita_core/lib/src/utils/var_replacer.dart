import 'text_markup.dart';

final variablePattern = RegExp(r"{{([a-zA-Z0-9_.]+)}}");

extension VariableReplacer on String {
  /// Replaces `{{VAR}}` placeholders with their values. With [escapeTags], text tags in the values are
  /// escaped, so a typed name like `{b}` is shown as written.
  String replaceWithVars(Map<String, dynamic> dataMap, {bool escapeTags = false}) {
    if (!contains("{{")) return this;
    return replaceAllMapped(variablePattern, (match) {
      final varName = match.group(1);
      final data = dataMap[varName];
      if (data == null) {
        throw Exception("Variable $varName not exist in data map");
      }
      return escapeTags ? TextMarkup.escape(data.toString()) : data.toString();
    });
  }
}

/// Interpolates the user-facing string fields of a raw item JSON, in every language of a localized field.
/// Logic fields (`condition`, `variable`, `target`, `uri`, `effects`) are left untouched.
/// Values in `text`, which can have text tags, are inserted with their tags escaped.
Map<String, dynamic> interpolateItemJson(Map<String, dynamic> json, Map<String, dynamic> dataMap) {
  const textKeys = {
    "text", "caption", "transcript", "title", "summary", "notification_text", "default_value", //
    "subject", "from", "to", "cc", "image_title",
  };

  String fill(String key, String text) => text.replaceWithVars(dataMap, escapeTags: key == "text");

  dynamic replace(String key, dynamic value) => switch (value) {
    String text when textKeys.contains(key) => fill(key, text),
    Map locales when textKeys.contains(key) => locales.map(
      (locale, text) => MapEntry(locale, text is String ? fill(key, text) : text),
    ),
    _ => value,
  };

  final result = json.map((key, value) => MapEntry(key, replace(key, value)));
  final choices = json["choices"];
  if (choices is List) {
    result["choices"] = choices.map((raw) {
      final choice = Map<String, dynamic>.from(raw as Map);
      return choice.map((key, value) {
        if (key == "value" && value is String) return MapEntry(key, value.replaceWithVars(dataMap));
        return MapEntry(key, replace(key, value));
      });
    }).toList();
  }
  // A CUSTOM step's labels take {{VAR}} like its text. Its params never do, and its replies are filled when
  // it is answered, so they can quote the result.
  if (json["type"] == "CUSTOM" && json["labels"] is Map) {
    result["labels"] = (json["labels"] as Map).map((key, value) => MapEntry(key, replace("text", value)));
  }
  return result;
}
