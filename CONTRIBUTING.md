# Contributing

## Run the Checks

Use Dart 3.13 or later in the 3.x series for development. The shared lint package requires 3.13; the published CLI supports Dart 3.10 and later in the 3.x series.

From the repository root:

```sh
dart pub get
dart format --output=none --set-exit-if-changed bin lib example test
dart analyze --fatal-infos
dart run dependency_sorter --check
dart test
```

These checks also run on pull requests and pushes to `main`.

## Test a Sorting Change

Add a regression test for the smallest input that illustrates the problem. For layout changes, add a pair of `name.unsorted.yaml` and `name.sorted.yaml` files under `test/fixtures/`. The golden tests compare the entire result, including comments, whitespace and the final newline.

To refresh all expected files after an intentional change, run `UPDATE_GOLDENS=true dart test test/golden_test.dart`. Review every changed fixture before committing.

## Optional Tooling

[Mise](https://mise.jdx.dev/getting-started.html) installs the pinned tools, including Flutter with its Dart SDK. Generate the shared configuration before running [hk](https://hk.jdx.dev/getting_started.html):

```sh
mise install
templatry generate
dart pub get
hk check --all
```

Use `hk install` to enable hooks for this checkout. `hk fix --all` applies automatic fixes. Run `dart test` separately.

Run `bash scripts/generate-demos.sh` to refresh the README recordings with `asciinema` and `nemasvg`.

## Commits and Releases

Use [Conventional Commits](https://www.conventionalcommits.org/), for example `fix: preserve nested comments`. Keep changes focused and include the relevant tests.

[Release Please](https://github.com/googleapis/release-please) updates `pubspec.yaml`, `lib/src/version.dart`, the README version example and [CHANGELOG.md](CHANGELOG.md). Leave the version markers intact and let the release workflow make those updates.
