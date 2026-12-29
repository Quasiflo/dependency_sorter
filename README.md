# Dependency Sorter

[![pub package](https://img.shields.io/pub/v/dependency_sorter.svg)](https://pub.dev/packages/dependency_sorter)
[![pub points](https://img.shields.io/pub/points/dependency_sorter?label=pub%20points)](https://pub.dev/packages/dependency_sorter/score)
[![License](https://img.shields.io/badge/license-Apache_2.0-blue.svg)](https://github.com/Quasiflo/dependency_sorter/blob/main/LICENSE)

Sort `dependencies`, `dev_dependencies` and `dependency_overrides` alphabetically in a Dart or Flutter pubspec. Use it with the [`sort_pub_dependencies`](https://dart.dev/tools/linter-rules/sort_pub_dependencies) lint or as a standalone CI check.

- Fixes in place, or previews with `--diff` and gates CI with `--check`
- Comment- and blank-line-preserving: entries move, separators stay
- Colored, script-friendly output (`--no-color` and `NO_COLOR` supported)

![demo: sorting a pubspec](https://raw.githubusercontent.com/Quasiflo/dependency_sorter/main/doc/assets/demo-fix.svg)

## Install

Requires Dart 3.10 or later in the 3.x series. Add the package to your existing `dev_dependencies` section:

<!-- x-release-please-start-version -->

```yaml
dev_dependencies:
  dependency_sorter: ^0.2.0
```

<!-- x-release-please-end -->

```sh
dart pub get
dart run dependency_sorter
```

Or activate globally:

```sh
dart pub global activate dependency_sorter
dependency_sorter
```

## Usage

Fix the pubspec in place (default):

```sh
dart run dependency_sorter
```

Check without writing (for CI) — exits non-zero when sorting is needed:

```sh
dart run dependency_sorter --check
```

Preview the pending changes without writing — exits non-zero when
sorting is needed:

```sh
dart run dependency_sorter --diff
```

![demo: previewing with --diff](https://raw.githubusercontent.com/Quasiflo/dependency_sorter/main/doc/assets/demo-diff.svg)

Point at a specific file or directory. Each invocation processes one file. A directory selects its `pubspec.yaml` without searching subdirectories:

```sh
dart run dependency_sorter --path packages/my_app
dart run dependency_sorter packages/my_app/pubspec.yaml
```

Gate CI (GitHub Actions example) — fails the build when dependencies
are unsorted:

```yaml
- name: Check pubspec sorting
  run: dart run dependency_sorter --check
```

Full options:

```sh
dart run dependency_sorter --help
```

| Flag | Description |
| --- | --- |
| `--path`, `-p` | Pubspec file or directory (default: `.`) |
| `--check`, `-c` | Report only; exit `1` when sorting is needed |
| `--diff` | Show a unified diff of pending changes; never writes, exit `1` when sorting is needed |
| `--[no-]color` | Use colors in terminal output (default: on when supported; `NO_COLOR=1` also disables) |
| `--[no-]sort-dependencies` | Toggle the `dependencies` section |
| `--[no-]sort-dev-dependencies` | Toggle the `dev_dependencies` section |
| `--[no-]sort-dependency-overrides` | Toggle the `dependency_overrides` section |
| `--version`, `-v` | Print the version |
| `--help`, `-h` | Show usage |

## Configuration

All three sections are sorted by default. Disable any of them per project with a `dependency_sorter` key in your pubspec (no effect on `pub get`):

```yaml
dependency_sorter:
  sort_dependencies: true
  sort_dev_dependencies: true
  sort_dependency_overrides: false
```

CLI flags take precedence over this config. Each setting must be a YAML boolean (`true` or `false`). Unknown settings are ignored.

## Dart API

Read the same project settings as the CLI and get the sorted text without touching the file system:

```dart
import 'package:dependency_sorter/dependency_sorter.dart';

String sortPubspec(String contents) {
  final config = parseSortConfig(contents);
  return sortPubspecContents(contents, config).contents;
}
```

Use `SortConfig.defaults` to sort all three sections regardless of project settings.

## Behavior Notes

- Leading comments move with their entry. Inline comments stay on their line. The UTF-8 byte order mark, line endings and presence or absence of a final newline are preserved.
- Sorting is case-sensitive code-unit order (`Args` before `args`), matching the lint.
- Exit codes: `0` success, `1` changes needed in `--check` or `--diff` mode, `2` usage errors, invalid UTF-8, malformed YAML, invalid configuration or I/O errors.

## Troubleshooting

### Blank Lines Stay Where They Are

Blank-line separators are positional: entries reorder around them instead
of dragging them along. For example, the blank line separating
`dev_dependencies` from `flutter:` stays at the end of the section:

```yaml
# Before
dev_dependencies:
  test:
    git: https://example.com/test.git
  flutter_test:
    sdk: flutter

flutter:
  uses-material-design: true
```

```yaml
# After
dev_dependencies:
  flutter_test:
    sdk: flutter
  test:
    git: https://example.com/test.git

flutter:
  uses-material-design: true
```

### Sections Left Untouched

The sorter handles top-level block maps with one dependency key per line.
It skips unsupported layouts such as inline flow maps. It also skips sections
with YAML anchors, multiline scalars or multiline flow collections where moving an entry
could change its meaning. Skipped sections do not cause `--check` to fail.

```yaml
dependencies: {yaml: any, args: any} # left as-is; expand it to sort it
```

Use `--diff` to preview exactly what would change before fixing.

## Get Help & Contribute

- Found a pubspec this tool sorts wrong (or refuses to sort)? Please
  [file an issue](https://github.com/Quasiflo/dependency_sorter/issues)
  and attach the pubspec — edge cases are what make this robust.
- Contributions welcome! See [CONTRIBUTING.md](https://github.com/Quasiflo/dependency_sorter/blob/main/CONTRIBUTING.md).
- Roadmap: ship this as an analyzer plugin with a real `dart fix`
  quick-fix once the SDK supports diagnostics on YAML files
  (see [dart-lang/sdk#61881](https://github.com/dart-lang/sdk/issues/61881)).
  Until then, this CLI is the fix.

## License

This repository is licensed under the Apache License 2.0.

- **Copyright (c) 2026 Quasiflo**
- **Permission Granted:** You are free to use, copy, modify, distribute, and sublicense this software, including for commercial purposes, subject to the terms of the license.
- **Conditions:** You must include the original copyright notice and a copy of the license in any distribution, clearly state any significant changes made to the original files, and retain any attribution notices from a NOTICE file (if present).
- **Patent Grant:** Contributors grant a patent license covering their contributions. This patent license terminates if you institute patent litigation alleging that the Work (or a Contribution) infringes a patent.
- **No Warranty:** This software is provided "as is," without warranties or conditions of any kind, express or implied.

See the [LICENSE](LICENSE) file for the full legal text.
