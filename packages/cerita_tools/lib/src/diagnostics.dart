import 'package:cerita_core/cerita_core.dart' show withSuggestion;

/// A position in a story source file. [file] is relative to the story folder, with `/` separators.
class SourceSpan implements Comparable<SourceSpan> {
  final String file;
  final int line;

  const SourceSpan(this.file, this.line);

  @override
  int compareTo(SourceSpan other) {
    final byFile = file.compareTo(other.file);
    return byFile != 0 ? byFile : line.compareTo(other.line);
  }

  @override
  bool operator ==(Object other) => other is SourceSpan && other.file == file && other.line == line;

  @override
  int get hashCode => Object.hash(file, line);

  @override
  String toString() => "$file:$line";
}

enum Severity { error, warning, note }

/// The names of the script checks (spec §3.1). Story checks keep cerita_core's names, `LintChecks`. Like those, a
/// name is never changed or reused.
abstract final class ScriptChecks {
  static const syntax = "syntax";
  static const config = "config";
  static const yaml = "yaml";
  static const unusedCast = "unused-cast";
  static const translation = "translation";
  static const structure = "structure";
  static const silentVariable = "silent-variable";
  static const assetFolder = "asset-folder";

  /// A voice manifest warning. Not a lint check.
  static const voice = "voice";

  static const all = {syntax, config, yaml, unusedCast, translation, structure, silentVariable, assetFolder};
}

class Diagnostic {
  final Severity severity;

  /// The problem, ending with "Did you mean 'x'?" when there is a [suggestion].
  final String message;
  final SourceSpan? span;

  /// The check that found it: one of [ScriptChecks.all] or cerita_core's `LintChecks.all`.
  final String check;

  /// The closest existing name, for a problem about a name that doesn't exist.
  final String? suggestion;

  const Diagnostic(this.severity, this.message, this.span, {required this.check, this.suggestion});

  /// `file:line: severity: message`, with the file mapped through [displayPath].
  String format([String Function(String file)? displayPath]) {
    final span = this.span;
    final where = span == null ? "" : "${displayPath?.call(span.file) ?? span.file}:${span.line}: ";
    return "$where${severity.name}: $message";
  }

  /// The problem as `lint --json` prints it (spec §3.1), with the file mapped through [displayPath].
  Map<String, Object> toJson([String Function(String file)? displayPath]) {
    final span = this.span;
    return {
      if (span != null) "file": displayPath?.call(span.file) ?? span.file,
      if (span != null) "line": span.line,
      "severity": severity.name,
      "check": check,
      "message": message,
      "suggestion": ?suggestion,
    };
  }

  @override
  String toString() => format();
}

/// Collects every problem found, so one run reports all of them and not just the first.
class Diagnostics {
  final List<Diagnostic> _items = [];

  List<Diagnostic> get items => List.unmodifiable(_items);

  void error(SourceSpan? span, String check, String message, {String? suggestion}) =>
      _report(Severity.error, span, check, message, suggestion);

  void warning(SourceSpan? span, String check, String message, {String? suggestion}) =>
      _report(Severity.warning, span, check, message, suggestion);

  void note(SourceSpan? span, String check, String message) => _report(Severity.note, span, check, message, null);

  void _report(Severity severity, SourceSpan? span, String check, String message, String? suggestion) =>
      _items.add(Diagnostic(severity, withSuggestion(message, suggestion), span, check: check, suggestion: suggestion));

  void add(Diagnostic diagnostic) => _items.add(diagnostic);

  void addAll(Diagnostics other) => _items.addAll(other._items);

  int count(Severity severity) => sorted().where((d) => d.severity == severity).length;

  bool get hasErrors => _items.any((d) => d.severity == Severity.error);

  bool get isEmpty => _items.isEmpty;

  /// Sorted by file and line. Problems without a position come first. Duplicates are dropped.
  List<Diagnostic> sorted() {
    final seen = <String>{};
    final unique = _items.where((d) => seen.add("${d.span}|${d.severity}|${d.message}")).toList();
    int bySpan(SourceSpan? a, SourceSpan? b) {
      if (a == null || b == null) return a == null ? (b == null ? 0 : -1) : 1;
      return a.compareTo(b);
    }

    // List.sort isn't stable, so ties are broken on every field to keep the output deterministic.
    unique.sort((a, b) {
      final span = bySpan(a.span, b.span);
      if (span != 0) return span;
      final severity = a.severity.index.compareTo(b.severity.index);
      return severity != 0 ? severity : a.message.compareTo(b.message);
    });
    return unique;
  }
}
