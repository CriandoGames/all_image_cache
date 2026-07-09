# all_image_cache example

Example Flutter app showing the main package usage patterns:

- initialize the singleton with `AllImageCache.init()`;
- render bytes with `CachedImage.memory`;
- render network images with `CachedImage.network`;
- render SVG bytes with `CachedSvgImage.memory`;
- use `CachedImageProvider` where an `ImageProvider` is required;
- call `AllImageCache.instance.getBytes()` directly and read cache stats.

Run it from this folder:

```sh
flutter pub get
flutter run
```

Run the example tests:

```sh
flutter test
```
