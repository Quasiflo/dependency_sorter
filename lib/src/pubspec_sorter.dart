import 'package:dependency_sorter/src/sort_config.dart';
import 'package:yaml/yaml.dart';

/// The outcome of sorting a pubspec's dependency sections.
class SortResult {
  /// Creates a sort result.
  const SortResult({required this.contents, required this.sortedSections});

  /// The (possibly rewritten) pubspec contents.
  final String contents;

  /// Names of the sections that were reordered, in pubspec order.
  final List<String> sortedSections;

  /// Whether any section was reordered.
  bool get changed => sortedSections.isNotEmpty;
}

/// Reads the `dependency_sorter:` config section from pubspec [contents].
///
/// Returns [SortConfig.defaults] when the key is absent. Throws a
/// [FormatException] when the pubspec (or the config section) is malformed.
SortConfig parseSortConfig(final String contents) {
  final Object? document = loadYaml(_withoutBom(contents));
  if (document == null) {
    return SortConfig.defaults;
  }
  if (document is! YamlMap) {
    throw const FormatException('Pubspec does not contain a YAML map.');
  }
  final Object? raw = document['dependency_sorter'];
  if (raw == null) {
    return SortConfig.defaults;
  }
  if (raw is! YamlMap) {
    throw const FormatException('Invalid "dependency_sorter" section: expected a map of flags.');
  }
  return SortConfig.fromMap(Map<Object?, Object?>.from(raw));
}

String _withoutBom(final String text) => text.startsWith('\ufeff') ? text.substring(1) : text;

/// Reorders entries in enabled, top-level dependency maps.
///
/// Leading comments move with entries. Blank separators and line endings
/// stay in their original slots. Unsupported layouts are left unchanged.
/// Call [parseSortConfig] first to validate YAML and read project settings.
SortResult sortPubspecContents(final String contents, final SortConfig config) {
  final unchanged = SortResult(contents: contents, sortedSections: const []);
  if (!config.sortsAnything) {
    return unchanged;
  }

  final text = _withoutBom(contents);
  YamlMap? document;
  try {
    final node = loadYamlNode(text);
    if (node is! YamlMap || node.style != CollectionStyle.BLOCK) {
      return unchanged;
    }
    document = node;
  } on YamlException catch (error) {
    // The library historically sorts simple duplicate keys stably. The CLI
    // rejects duplicates during config validation, before reaching here.
    if (error.message != 'Duplicate mapping key.' || !_simpleEntriesOnly(text)) {
      return unchanged;
    }
  }
  // Keep each terminator separately, including in files with mixed endings.
  final breaks = RegExp(r'\r\n?|\n');
  final lines = text.split(breaks);
  final enabled = config.enabledSections;
  final sortedSections = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final header = _header.firstMatch(lines[i]);
    if (header == null || !enabled.contains(header[2])) {
      continue;
    }
    final start = i + 1;
    var end = start;
    while (end < lines.length && (lines[end].startsWith(' ') || _isTrivia(lines[end]))) {
      end++;
    }
    final section = document?.nodes[header[2]];
    if (document != null) {
      if (section is! YamlMap || section.style != CollectionStyle.BLOCK) {
        continue;
      }
      final headerLine = document.nodes.keys.cast<YamlNode>().firstWhere((final key) => key.value == header[2]).span.start.line;
      if (headerLine != i || !_canMove(section, Set.identity())) {
        continue;
      }
    }
    if (_sortSection(lines, start, end, section as YamlMap?)) {
      sortedSections.add(header[2]!);
    }
    i = end - 1;
  }
  if (sortedSections.isEmpty) {
    return unchanged;
  }

  final out = StringBuffer(contents.startsWith('\ufeff') ? '\ufeff' : '')..write(lines.first);
  var index = 1;
  for (final match in breaks.allMatches(text)) {
    out
      ..write(match[0])
      ..write(lines[index++]);
  }
  return SortResult(contents: out.toString(), sortedSections: List.unmodifiable(sortedSections));
}

final _header = RegExp(r'''^(['"]?)(dependencies|dev_dependencies|dependency_overrides)\1[ \t]*:(?:[ \t]+#.*)?[ \t]*$''');
final _bareEntry = RegExp(r'^([a-zA-Z0-9_.-]+)[ \t]*:(?=[ \t]|$)');

// Without a parse tree, only accept standalone, single-line key/value pairs.
bool _simpleEntriesOnly(final String text) {
  final simple = RegExp(r'''^ *[a-zA-Z0-9_.-]+: *(?:[a-zA-Z0-9_.^-]+|"[^"\\]*"|'[^']*')? *$''');
  return text.split(RegExp(r'\r\n?|\n')).every((final line) => _isTrivia(line) || simple.hasMatch(line));
}

// Anchors can depend on source order, and a multiline scalar can contain
// apparent comments, separators or even a dedented section header.
bool _canMove(final YamlNode node, final Set<YamlNode> seen) {
  if (!seen.add(node) || node.span.text.startsWith('&')) {
    return false;
  }
  if (node is YamlScalar) {
    return node.style != ScalarStyle.LITERAL && node.style != ScalarStyle.FOLDED && node.span.start.line == node.span.end.line;
  }
  if (node is YamlMap) {
    if (node.style == CollectionStyle.FLOW && node.span.start.line != node.span.end.line) {
      return false;
    }
    return node.nodes.keys.cast<YamlNode>().every((final key) => _canMove(key, seen)) && node.nodes.values.every((final value) => _canMove(value, seen));
  }
  return node is YamlList && node.span.start.line == node.span.end.line && node.nodes.every((final item) => _canMove(item, seen));
}

bool _isTrivia(final String line) => line.trim().isEmpty || line.trimLeft().startsWith('#');

/// An entry occupies [start, end), including its leading comments.
typedef _Entry = ({String key, int start, int end});

bool _sortSection(final List<String> lines, final int start, final int end, final YamlMap? section) {
  // A quoted multiline value can contain a line that looks exactly like
  // another dependency. Only move keys confirmed by the YAML parser.
  final keys = section?.nodes.keys.cast<YamlNode>().iterator;
  final entries = <_Entry>[];
  var needsSort = false;
  int? entryIndent;
  for (var i = start; i < end; i++) {
    final line = lines[i];
    if (_isTrivia(line)) {
      continue;
    }
    final trimmed = line.trimLeft();
    final indent = line.length - trimmed.length;
    entryIndent ??= indent;
    if (indent < entryIndent) {
      return false;
    }
    if (indent > entryIndent) {
      continue;
    }
    String? key;
    if (keys == null) {
      key = _bareEntry.firstMatch(trimmed)?[1];
    } else {
      if (!keys.moveNext() || keys.current.span.start.line != i || keys.current.span.start.column != indent) {
        return false;
      }
      final Object? value = keys.current.value;
      if (value is String) {
        key = value;
      }
    }
    if (key == null) {
      return false;
    }

    // Only adjacent comments at or above the entry indentation introduce
    // a new entry. Deeper comments belong to the previous nested value.
    var first = i;
    while (first > start) {
      final prev = lines[first - 1];
      final comment = prev.trimLeft();
      if (!comment.startsWith('#') || prev.length - comment.length > entryIndent) {
        break;
      }
      first--;
    }
    if (entries.isNotEmpty) {
      needsSort |= entries.last.key.compareTo(key) > 0;
      _finishEntry(entries, lines, first, entryIndent);
    }
    entries.add((key: key, start: first, end: i + 1));
  }
  if (!needsSort || (keys != null && keys.moveNext())) {
    return false;
  }
  _finishEntry(entries, lines, end, entryIndent!);
  final sorted = entries.toList()
    ..sort((final a, final b) {
      final order = a.key.compareTo(b.key);
      return order != 0 ? order : a.start.compareTo(b.start);
    });

  // Copy the gaps from the original layout and the entries in sorted order.
  final rebuilt = <String>[];
  var cursor = start;
  for (var i = 0; i < entries.length; i++) {
    rebuilt
      ..addAll(lines.getRange(cursor, entries[i].start))
      ..addAll(lines.getRange(sorted[i].start, sorted[i].end));
    cursor = entries[i].end;
  }
  lines.setRange(start, cursor, rebuilt);
  return true;
}

/// Trim only the separator at the end. Blanks and comments *inside* a
/// nested value stay together even when the next line is also a comment.
void _finishEntry(final List<_Entry> entries, final List<String> lines, final int limit, final int indent) {
  final entry = entries.last;
  var end = limit;
  while (end > entry.end) {
    final line = lines[end - 1];
    if (!_isTrivia(line) || (line.trim().isNotEmpty && line.length - line.trimLeft().length > indent)) {
      break;
    }
    end--;
  }
  entries.last = (key: entry.key, start: entry.start, end: end);
}
