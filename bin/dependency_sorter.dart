import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:dependency_sorter/dependency_sorter.dart';
import 'package:path/path.dart' as p;

/// Exit code used when `--check` finds a pubspec that needs sorting.
const int checkFailureExitCode = 1;

/// Exit code used for usage errors and unreadable/unwritable files.
const int errorExitCode = 2;

void main(final List<String> arguments) {
  // Pin UTF-8 for output: status marks (✔/✖) are non-ASCII, and the
  // platform default encoding (e.g. Windows-1252 on Windows consoles)
  // would otherwise mangle them.
  stdout.encoding = utf8;
  stderr.encoding = utf8;

  final parser = ArgParser()
    ..addOption('path', abbr: 'p', help: 'Path to a pubspec.yaml file or a directory containing one.', valueHelp: 'path')
    ..addFlag(
      'check',
      abbr: 'c',
      negatable: false,
      help:
          'Report unsorted dependencies without modifying files. '
          'Exits with code $checkFailureExitCode when sorting is needed.',
    )
    ..addFlag(
      'diff',
      negatable: false,
      help:
          'Show a unified diff of the pending changes without modifying '
          'files. Implies check-mode behavior: exits with code '
          '$checkFailureExitCode when sorting is needed.',
    )
    ..addFlag('sort-dependencies', help: 'Sort the dependencies section.', defaultsTo: null)
    ..addFlag('sort-dev-dependencies', help: 'Sort the dev_dependencies section.', defaultsTo: null)
    ..addFlag('sort-dependency-overrides', help: 'Sort the dependency_overrides section.', defaultsTo: null)
    ..addFlag(
      'color',
      defaultsTo: true,
      help:
          'Use colors in terminal output. Enabled by default when the '
          'terminal supports it; disable with --no-color or NO_COLOR=1.',
    )
    ..addFlag('version', abbr: 'v', negatable: false, help: 'Print the package version.')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show usage.');

  late final ArgResults results;
  try {
    results = parser.parse(arguments);
  } on FormatException catch (e) {
    _error('Error: ${e.message}', color: !arguments.contains('--no-color'));
    stderr
      ..writeln()
      ..writeln('Usage:')
      ..writeln(parser.usage);
    return;
  }

  final color = results['color'] as bool;
  final style = _style(stdout, color);

  if (results['help'] as bool) {
    stdout
      ..writeln(style.bold('Sort pubspec dependencies alphabetically.'))
      ..writeln()
      ..writeln(
        'Usage: dependency_sorter [options] [path]\n'
        '\n'
        'Fixes the file in place by default. Use --check in CI to fail '
        'instead of writing, or --diff to preview the pending changes.',
      )
      ..writeln()
      ..writeln(parser.usage);
    return;
  }

  if (results['version'] as bool) {
    // Plain on purpose: machine-readable, safe for scripts.
    stdout.writeln('dependency_sorter $packageVersion');
    return;
  }

  final flag = results['path'] as String?;
  final rest = results.rest;
  if (rest.length > 1) {
    _error('Error: expected at most one path argument.', color: color);
    return;
  }
  if (flag != null && rest.isNotEmpty) {
    _error('Error: pass a path either with --path or as an argument, not both.', color: color);
    return;
  }
  final rawPath = flag ?? (rest.isNotEmpty ? rest.single : '.');
  final file = _resolvePubspecFile(rawPath);
  if (!file.existsSync()) {
    _error('Error: no pubspec.yaml found at "${file.path}".', color: color);
    return;
  }

  late final String original;
  try {
    final bytes = file.readAsBytesSync();
    // The UTF-8 decoder consumes a leading byte order mark. Restore it
    // for both the patch and the rewritten file.
    final bom = bytes.length >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf;
    original = '${bom ? '\ufeff' : ''}${utf8.decode(bytes)}';
  } on FormatException {
    _error('Error: "${file.path}" is not valid UTF-8.', color: color);
    return;
  } on FileSystemException catch (e) {
    _error('Error: cannot read "${file.path}": ${e.message}', color: color);
    return;
  }

  late final SortConfig fileConfig;
  try {
    fileConfig = parseSortConfig(original);
  } on FormatException catch (e) {
    _error('Error: invalid pubspec "${file.path}": ${e.message}', color: color);
    return;
  }

  final config = _applyFlagOverrides(fileConfig, results);
  final check = results['check'] as bool;
  final diff = results['diff'] as bool;

  final result = sortPubspecContents(original, config);

  if (!result.changed) {
    stdout.writeln('${TerminalStyle.okMark} ${style.green('Already sorted:')} ${file.path}');
    return;
  }

  if (diff) {
    final path = p.relative(file.path).replaceAll(p.separator, '/');
    stdout.write(unifiedDiffText(path: path, from: original, to: result.contents, color: style.enabled));
    exitCode = checkFailureExitCode;
    return;
  }

  if (check) {
    stdout
      ..writeln('${TerminalStyle.failMark} ${style.yellow('Needs sorting:')} ${file.path}')
      ..writeln(style.dim('  unsorted: ${result.sortedSections.join(', ')}'))
      ..writeln(style.dim('  run without --check to fix.'));
    exitCode = checkFailureExitCode;
    return;
  }

  try {
    file.writeAsStringSync(result.contents);
  } on FileSystemException catch (e) {
    _error('Error: cannot write "${file.path}": ${e.message}', color: color);
    return;
  }
  stdout
    ..writeln('${TerminalStyle.okMark} ${style.green('Sorted:')} ${file.path}')
    ..writeln(style.dim('  sorted: ${result.sortedSections.join(', ')}'));
}

TerminalStyle _style(final Stdout stream, final bool color) => TerminalStyle(enabled: color && stream.supportsAnsiEscapes && !Platform.environment.containsKey('NO_COLOR'));

/// Writes an error to stderr, styled when the terminal supports it.
void _error(final String message, {required final bool color}) {
  stderr.writeln('${TerminalStyle.failMark} ${_style(stderr, color).red(message)}');
  exitCode = errorExitCode;
}

/// Resolves a user-supplied path to the pubspec file itself.
File _resolvePubspecFile(final String rawPath) {
  final type = FileSystemEntity.typeSync(rawPath);
  if (type == FileSystemEntityType.directory) {
    return File(p.join(rawPath, 'pubspec.yaml'));
  }
  return File(rawPath);
}

/// Applies explicit CLI flags over the in-pubspec config.
///
/// Only flags the user actually passed (`wasParsed`) override the file;
/// otherwise the pubspec config (or its defaults) wins.
SortConfig _applyFlagOverrides(final SortConfig base, final ArgResults results) {
  bool flagOr(final String name, {required final bool current}) => results.wasParsed(name) ? results[name] as bool : current;
  return SortConfig(
    sortDependencies: flagOr('sort-dependencies', current: base.sortDependencies),
    sortDevDependencies: flagOr('sort-dev-dependencies', current: base.sortDevDependencies),
    sortDependencyOverrides: flagOr('sort-dependency-overrides', current: base.sortDependencyOverrides),
  );
}
