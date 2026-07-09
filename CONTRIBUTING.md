# Contributing

Thanks for your interest in contributing to `all_image_cache`.

## Before opening a pull request

1. Keep public API changes intentional and documented.
2. Add or update tests for behavior changes.
3. Run the local checks:

```sh
flutter analyze
flutter test
flutter pub publish --dry-run
```

## Development notes

- Use `CachedImage` for raster images.
- Use `CachedSvgImage` for SVG.
- Keep cache behavior testable through the public contracts.
- Do not introduce network-dependent tests when a fake fetcher can cover the behavior.

## Reporting issues

When reporting a bug, include:

- Flutter and Dart versions.
- Target platform.
- Image source type: network, file, or memory.
- Image format: JPEG, PNG, WebP, GIF, BMP, SVG, or another format.
- Minimal reproduction when possible.
