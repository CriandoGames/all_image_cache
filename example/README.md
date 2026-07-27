# all_image_cache example

Example Flutter app showing the main package usage patterns:

- initialize the singleton with `AllImageCache.init()`;
- render bytes with `CachedImage.memory`;
- render network images with `CachedImage.network`;
- render SVG bytes with `CachedSvgImage.memory`;
- use `CachedImageProvider` where an `ImageProvider` is required;
- call `AllImageCache.instance.getBytes()` directly and read cache stats;
- update the direct API status reactively with `all_observer`, using a
  lifecycle-managed controller and a granular `Observer`.

Run it from this folder:

```sh
flutter pub get
flutter run
```

Run the example tests:

```sh
flutter test
dart run custom_lint
```

Validate the web target:

```sh
flutter build web
flutter build web --wasm
```

The regular web build also runs Flutter's Wasm compatibility dry run by
default.
