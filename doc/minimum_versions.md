# Minimum supported versions

## Package floor

`all_image_cache 1.x` supports:

| Runtime | Minimum |
| --- | --- |
| Dart | 3.3.0 |
| Flutter | 3.19.0 stable |

These versions form a real installable pair. The previous declaration combined
Dart 3.9.2 with Flutter 3.16.0, but Flutter 3.16 cannot provide that Dart SDK.

## Derivation

The effective floor comes from `all_box 1.0.0`, whose Web backend requires Dart
3.3.0. The official Flutter archive pairs Dart 3.3.0 with Flutter 3.19.0, making
that the first stable SDK that can satisfy the complete package constraint.

Every other direct dependency allows the oldest version that exposes the API
used by this package:

| Dependency lower bound | Dart minimum | Flutter minimum |
| --- | --- | --- |
| `all_box 1.0.0` | 3.3.0 | Pure Dart |
| `all_image_compress 1.0.0` | 3.0.0 | 3.0.0 |
| `path_provider 2.1.0` | 2.18.0 | 3.3.0 |
| `http 1.0.0` | 3.0.0 | Not applicable |
| `flutter_svg 2.0.0` | 2.19.0 | 3.7.0 |
| `meta 1.9.1` | 2.12.0 | Not applicable |

The package source uses Dart 3 language features such as sealed classes,
interface-class modifiers, patterns, and switch expressions, but no language
or SDK API raises the floor above Dart 3.3.0.

`CachedSvgImage` pre-validates the shared `SvgBytesLoader` with
`vg.loadPicture` before mounting `SvgPicture`. That preserves parse-error
self-healing and readiness-gated fades without requiring the `imageBuilder`
parameter introduced in `flutter_svg 2.3.0`.

The development dependency on `platform >=3.1.0` intentionally tightens a
transitive `flutter_test` lower bound. `platform 3.0.0` references the removed
`dart:io Platform.packageRoot` API and cannot execute the test suite on
supported Dart SDKs. This does not affect package consumers.

References:

- [Official Flutter SDK archive](https://docs.flutter.dev/install/archive)
- [flutter_svg 2.0.0 package metadata](https://pub.dev/packages/flutter_svg/versions/2.0.0)
- [platform package changelog](https://pub.dev/packages/platform/changelog)

## Example tooling

The example application declares a separate development floor:

| Runtime | Minimum |
| --- | --- |
| Dart | 3.10.0 |
| Flutter | 3.38.0 stable |

This higher floor comes from `all_observer_lint 0.6.1`, a development-only
dependency requiring Dart 3.10.0. It does not affect dependency resolution for
applications consuming the root package.

## Continuous validation

CI has two independent jobs:

1. Flutter 3.19.0 copies `pubspec.yaml`, `analysis_options.yaml`, `lib`, and
   `test` into an isolated directory, then runs `flutter pub downgrade`,
   analysis, and the complete package test suite.
2. Current Flutter stable runs latest dependency resolution, full analysis and
   tests, example tests/custom lints, Web build, and publish dry-run.

The isolated minimum job intentionally excludes the example because Flutter
3.19 attempts to resolve it during tool startup and its lint tooling has the
separately documented Dart 3.10.0 floor. Formatting remains in the current
stable job because formatter output is tied to the Dart SDK version.
