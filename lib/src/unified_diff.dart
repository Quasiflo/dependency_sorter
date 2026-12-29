import 'dart:math';

import 'package:dependency_sorter/src/terminal.dart';

/// A unified diff of two lists of lines without line terminators.
///
/// Kept dependency-free on purpose to preserve this package's tiny
/// footprint. Pubspec files are small, so a simple longest-common-subsequence
/// diff is plenty fast.
///
/// When [color] is `true`, deletions print red, insertions green, and hunk
/// headers cyan. Defaults to plain text suitable for pipes and CI logs.
String unifiedDiff({required final String path, required final List<String> from, required final List<String> to, final int context = 3, final bool color = false}) => _renderDiff(path, from, to, context, color, terminated: false);

/// Diffs complete files, including any missing final newline.
String unifiedDiffText({required final String path, required final String from, required final String to, final int context = 3, final bool color = false}) {
  // Include LF in comparisons: a line moved away from an unterminated EOF
  // needs a new terminator even if its text hasn't changed.
  List<String> lines(final String text) => [for (final match in RegExp(r'[^\n]*\n|[^\n]+$').allMatches(text)) match[0]!];
  return _renderDiff(path, lines(from), lines(to), context, color, terminated: true);
}

String _renderDiff(final String path, final List<String> from, final List<String> to, final int context, final bool color, {required final bool terminated}) {
  RangeError.checkNotNegative(context, 'context');
  final style = TerminalStyle(enabled: color);
  final edits = _diffEdits(from, to);
  if (edits.every((final edit) => edit is _Equal)) {
    return '';
  }
  final out = StringBuffer()
    ..writeln(style.bold('--- a/$path'))
    ..writeln(style.bold('+++ b/$path'));

  // Line numbers (1-based) of each edit in the from/to files.
  var fromLine = 1;
  var toLine = 1;
  final numbered = <(_Edit, int, int)>[
    for (final edit in edits)
      switch (edit) {
        _Equal() => (edit, fromLine++, toLine++),
        _Delete() => (edit, fromLine++, toLine),
        _Insert() => (edit, fromLine, toLine++),
      },
  ];

  // Group changed edits into hunks, expanded by [context] lines.
  final hunks = <(int, int)>[];
  for (var i = 0; i < numbered.length; i++) {
    final (edit, _, _) = numbered[i];
    if (edit is _Equal) {
      continue;
    }
    final int start = max(0, i - context);
    final end = min(numbered.length, i + context + 1);
    if (hunks.isNotEmpty && start <= hunks.last.$2) {
      hunks.last = (hunks.last.$1, end);
    } else {
      hunks.add((start, end));
    }
  }

  for (final (start, end) in hunks) {
    final hunk = numbered.getRange(start, end);
    final (_, firstFrom, firstTo) = hunk.first;
    var fromCount = 0;
    var toCount = 0;
    for (final (edit, _, _) in hunk) {
      switch (edit) {
        case _Equal():
          fromCount++;
          toCount++;
        case _Delete():
          fromCount++;
        case _Insert():
          toCount++;
      }
    }
    // A hunk touching no lines of a file starts at the line before the
    // hunk (`-0,0` for an empty file), per unified-diff convention.
    final fromStart = fromCount == 0 ? firstFrom - 1 : firstFrom;
    final toStart = toCount == 0 ? firstTo - 1 : firstTo;
    out.writeln(style.cyan('@@ -$fromStart,$fromCount +$toStart,$toCount @@'));
    for (final (edit, _, _) in hunk) {
      final hasLf = terminated && edit.line.endsWith('\n');
      final line = hasLf ? edit.line.substring(0, edit.line.length - 1) : edit.line;
      out.writeln(switch (edit) {
        _Equal() => ' $line',
        _Delete() => style.red('-$line'),
        _Insert() => style.green('+$line'),
      });
      if (terminated && !hasLf) {
        out.writeln(r'\ No newline at end of file');
      }
    }
  }
  return out.toString();
}

sealed class _Edit {
  const _Edit(this.line);
  final String line;
}

class _Equal extends _Edit {
  const _Equal(super.line);
}

class _Delete extends _Edit {
  const _Delete(super.line);
}

class _Insert extends _Edit {
  const _Insert(super.line);
}

/// Computes the edit script turning [from] into [to].
List<_Edit> _diffEdits(final List<String> from, final List<String> to) {
  var start = 0;
  while (start < from.length && start < to.length && from[start] == to[start]) {
    start++;
  }
  var m = from.length;
  var n = to.length;
  while (m > start && n > start && from[m - 1] == to[n - 1]) {
    m--;
    n--;
  }
  return [...from.take(start).map(_Equal.new), ..._diffMiddle(from.sublist(start, m), to.sublist(start, n)), ...from.skip(m).map(_Equal.new)];
}

List<_Edit> _diffMiddle(final List<String> from, final List<String> to) {
  final m = from.length;
  final n = to.length;
  // Bound the quadratic table for unusually large inputs. Replacing the
  // changed region is still a valid patch, though less compact.
  if (m == 0 || n == 0 || m * n > 4000000) {
    return [...from.map(_Delete.new), ...to.map(_Insert.new)];
  }
  final lengths = List<List<int>>.generate(m + 1, (_) => List.filled(n + 1, 0));
  for (var i = m - 1; i >= 0; i--) {
    for (var j = n - 1; j >= 0; j--) {
      lengths[i][j] = from[i] == to[j] ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1]);
    }
  }
  final edits = <_Edit>[];
  var i = 0;
  var j = 0;
  while (i < m && j < n) {
    if (from[i] == to[j]) {
      edits.add(_Equal(from[i]));
      i++;
      j++;
    } else if (lengths[i + 1][j] >= lengths[i][j + 1]) {
      edits.add(_Delete(from[i]));
      i++;
    } else {
      edits.add(_Insert(to[j]));
      j++;
    }
  }
  while (i < m) {
    edits.add(_Delete(from[i]));
    i++;
  }
  while (j < n) {
    edits.add(_Insert(to[j]));
    j++;
  }
  return edits;
}
