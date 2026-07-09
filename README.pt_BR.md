# all_image_cache

Português | [English](README.md)

Cache de imagens para Flutter com L1 em memoria, L2 persistente, fontes de rede/arquivo/bytes, suporte SVG, compressao opcional, fallback stale, cache negativo e widgets prontos para producao.

![all_image_cache hero](doc/assets/all_image_cache_hero.png)

## Instalacao

```sh
flutter pub add all_image_cache
```

```dart
import 'package:all_image_cache/all_image_cache.dart';
```

## Inicio rapido

Depois de instalar o pacote e importar `all_image_cache`, a maioria dos apps
precisa de apenas dois passos:

1. Inicializar o cache uma vez no `main`.
2. Renderizar a imagem com `CachedImage` ou `CachedSvgImage`.

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await AllImageCache.init();

  runApp(const MyApp());
}
```

```dart
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key});

  @override
  Widget build(BuildContext context) {
    return CachedImage.network(
      'https://example.com/avatar.jpg',
      width: 96,
      height: 96,
      fit: BoxFit.cover,
      placeholderBuilder: (_) => const CircularProgressIndicator(),
      errorBuilder: (_, error) => const Icon(Icons.broken_image),
    );
  }
}
```

## Passo a passo

### 1. Adicione o pacote

```sh
flutter pub add all_image_cache
```

### 2. Importe a lib

```dart
import 'package:all_image_cache/all_image_cache.dart';
```

### 3. Inicialize uma vez

Chame `AllImageCache.init()` antes de renderizar qualquer imagem cacheada.

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AllImageCache.init();
  runApp(const MyApp());
}
```

### 4. Use imagem raster de rede

Use `CachedImage` para imagens normais como JPG, PNG, WebP, GIF e BMP.

```dart
CachedImage.network(
  'https://example.com/products/42.jpg',
  width: 120,
  height: 120,
  fit: BoxFit.cover,
  placeholderBuilder: (_) => const Center(
    child: CircularProgressIndicator(),
  ),
  errorBuilder: (_, error) => const Icon(Icons.broken_image),
)
```

### 5. Use SVG cacheado

SVG usa um widget separado porque o decoder normal de imagem do Flutter nao decodifica SVG.

```dart
CachedSvgImage.network(
  'https://example.com/icons/cart.svg',
  width: 32,
  height: 32,
)
```

### 6. Use arquivo local

```dart
CachedImage.file(
  imageFile.path,
  width: 160,
  height: 160,
  fit: BoxFit.cover,
)
```

Para SVG local:

```dart
CachedSvgImage.file(
  svgFile.path,
  width: 48,
  height: 48,
)
```

### 7. Use bytes em memoria

Quando voce ja tem os bytes da imagem, informe um `uniqueKey` estavel. Essa chave identifica os bytes no cache.

```dart
CachedImage.memory(
  bytes,
  uniqueKey: 'user-avatar-42',
  width: 96,
  height: 96,
  fit: BoxFit.cover,
)
```

Para bytes SVG:

```dart
CachedSvgImage.memory(
  svgBytes,
  uniqueKey: 'brand-logo-svg',
  width: 120,
  height: 40,
)
```

### 8. Use URLs autenticadas

Headers entram na chave do cache. Isso evita que usuarios ou tokens diferentes compartilhem bytes por acidente.

```dart
CachedImage.network(
  'https://api.example.com/me/avatar',
  headers: {
    'Authorization': 'Bearer $token',
  },
)
```

### 9. Use onde Flutter pede `ImageProvider`

Use `CachedImageProvider` para imagens raster em APIs como `DecorationImage`.

```dart
Container(
  decoration: const BoxDecoration(
    image: DecorationImage(
      image: CachedImageProvider(
        NetworkImageSource('https://example.com/background.jpg'),
      ),
      fit: BoxFit.cover,
    ),
  ),
)
```

## Tipos de imagem suportados

`all_image_cache` cacheia bytes vindos de rede, arquivo local ou memoria. O suporte de renderizacao depende do widget usado.

| Tipo | Use | Observacao |
| --- | --- | --- |
| JPEG / JPG | `CachedImage` | Suportado pelo decoder raster do Flutter. |
| PNG | `CachedImage` | Suportado pelo decoder raster do Flutter. |
| WebP | `CachedImage` | Suportado nos alvos comuns de Flutter mobile, desktop e web. |
| GIF | `CachedImage` | Suportado pelo pipeline de imagens do Flutter. |
| BMP | `CachedImage` | Suportado quando o decoder do Flutter no alvo suporta. |
| Outros formatos raster do Flutter | `CachedImage` | Se `Image.memory` decodifica no alvo, `CachedImage` consegue renderizar. |
| SVG | `CachedSvgImage` | Renderizado via `flutter_svg`; nao use `CachedImage` para SVG. |

Resumo:

- `CachedImage` e para imagens raster.
- `CachedSvgImage` e para SVG.
- O cache guarda bytes; o widget decide como renderizar esses bytes.
- Compressao e pensada para imagens raster. SVG fica fora do caminho de compressao raster.

## Widgets

- `CachedImage`: imagens raster como PNG, JPEG, WebP, GIF e BMP.
- `CachedSvgImage`: SVG usando `flutter_svg`.
- `CachedImageProvider`: quando voce precisa de um `ImageProvider`, como em `DecorationImage`.

## Recursos principais

- cache L1 em memoria + L2 persistente;
- chaves de cache sensiveis a headers;
- SVG separado do decoder raster;
- compressao opcional;
- fallback stale quando refresh falha;
- cache negativo opt-in para HTTP 404 ou outros status;
- API testavel por contratos.

## Exemplo de configuracao

```dart
await AllImageCache.init(
  maxEntries: 300,
  maxSizeBytes: 200 * 1024 * 1024,
  memoryCacheMaxEntries: 120,
  enableCompression: true,
  negativeCacheDuration: const Duration(minutes: 5),
  negativeCacheStatusCodes: const {404},
);
```

Veja o README em ingles para a documentacao completa.
