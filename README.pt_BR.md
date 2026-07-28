# all_image_cache

Portugues | [English](https://github.com/CriandoGames/all_image_cache/blob/main/README.md)

[![pub package](https://img.shields.io/pub/v/all_image_cache.svg)](https://pub.dev/packages/all_image_cache)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/CriandoGames/all_image_cache/blob/main/LICENSE)
[![pub points](https://img.shields.io/pub/points/all_image_cache?label=pub%20points)](https://pub.dev/packages/all_image_cache/score)
![168 testes](https://img.shields.io/badge/tests-168-brightgreen)

Cache de imagens para Flutter com L1 em memoria, L2 persistente, fontes de rede/arquivo/bytes, suporte SVG, compressao opcional, fallback stale, cache negativo e widgets prontos para producao.

![all_image_cache hero](https://raw.githubusercontent.com/CriandoGames/all_image_cache/main/doc/assets/all_image_cache_hero.png)

## Requisitos

O pacote suporta Dart 3.3.0+ e Flutter 3.19.0+. Esse e o menor par stable
instalavel suportado pelo `all_box 1.0.0`; as demais dependencias diretas
permitem deliberadamente suas APIs compativeis mais antigas.

O tooling de desenvolvimento do exemplo possui piso separado: Dart 3.10.0 e
Flutter 3.38.0, por causa de `all_observer_lint 0.6.1`. Isso nao aumenta o
requisito dos aplicativos que consomem `all_image_cache`.

A CI valida o pacote no Flutter 3.19.0 com as menores versoes permitidas das
dependencias e tambem no Flutter stable atual. Veja a
[politica de versoes minimas](doc/minimum_versions.md).

## Instalacao

```sh
flutter pub add all_image_cache
```
```yaml
dependencies:
  all_image_cache: ^1.0.0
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
  ttl: const Duration(hours: 6),
)
```

### 9. Use TTL em imagens que podem mudar

Por padrao, entradas positivas de imagem nao expiram por tempo. Elas sao
reutilizadas ate a URL/chave mudar, a entrada sair por limpeza, ou o cache ser
limpo.

Para imagens que podem mudar mantendo a mesma URL, informe um TTL:

```dart
CachedImage.network(
  'https://api.example.com/me/avatar',
  ttl: const Duration(hours: 6),
)
```

Na API direta:

```dart
final bytes = await AllImageCache.instance.getBytes(
  NetworkImageSource('https://api.example.com/me/avatar'),
  ttl: const Duration(hours: 6),
);
```

Quando o backend puder enviar versao, prefira URLs versionadas como
`?v=updatedAt` ou `?v=hash`. TTL ajuda como fallback para URLs que nao podem ser
versionadas.

### 10. Use onde Flutter pede `ImageProvider`

Use `CachedImageProvider` para imagens raster em APIs como `DecorationImage`.

```dart
Container(
  decoration: const BoxDecoration(
    image: DecorationImage(
      image: CachedImageProvider(
        NetworkImageSource('https://example.com/background.jpg'),
        ttl: Duration(days: 7),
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

`CachedImageProvider` fornece apenas frames ao `ImageCache` global do Flutter.
Como ele nao e um widget, nao pode controlar placeholder, fade ou crossfade.
Para animar um `Container`, `ClipRRect`, `CircleAvatar` ou `Stack`, use
`CachedImage.imageBuilder`:

```dart
CachedImage.network(
  'https://example.com/background.jpg',
  fadeInDuration: const Duration(milliseconds: 300),
  fadeOutDuration: const Duration(milliseconds: 200),
  imageBuilder: (context, provider) {
    return Container(
      decoration: BoxDecoration(
        image: DecorationImage(
          image: provider,
          fit: BoxFit.cover,
        ),
      ),
    );
  },
)
```

O placeholder permanece durante fetch e decode. O builder customizado so e
revelado depois que o provider publica o primeiro frame. O caminho raster
padrao e `imageBuilder` aceitam `fadeInDuration`, `fadeOutDuration`,
`fadeInCurve` e `fadeOutCurve`; sem `fadeOutDuration`, a duracao de fade-in e
reutilizada.

O caminho padrao de `CachedSvgImage` espera o `flutter_svg` informar que o SVG
foi parseado e esta pronto para pintura. Um `svgBuilder` customizado recebe os
bytes e controla seu proprio renderer; por isso a package nao consegue detectar
o primeiro paint desse renderer, e a transicao comeca quando o builder e
montado.

## Migracao das chaves de cache

O generator padrao usa uma implementacao SHA-256 local sobre a representacao
canonica da source (tipo, URL/path/unique key e headers ordenados). As chaves
recebem o prefixo `v2_`. UUIDs antigos nao sao reutilizados porque podem conter
dados contaminados por colisao; eles ficam intocados e expiram naturalmente,
sem limpeza arbitraria a cada inicializacao.

A partir da `0.0.8`, o armazenamento em arquivo converte cada chave logica em
um nome SHA-256 com extensao `.blob`. As chaves publicas nao mudam. Arquivos
antigos com o nome logico viram cold miss e sao buscados novamente; a limpeza
normal do cache ou `clear()` remove esses arquivos.

## API direta e atualizacao autoritativa

Use a source diretamente para ler, aquecer ou substituir bytes:

```dart
final source = NetworkImageSource('https://example.com/me/avatar');

final bytes = await AllImageCache.instance.getBytes(source);

await AllImageCache.instance.putSourceBytes(
  source,
  uploadedAvatarBytes,
);
```

`putSourceBytes` e autoritativo: invalida fetches antigos em andamento, cache
negativo e a identidade de frames decodificados antes de armazenar os novos
bytes. `putBytes` continua disponivel para quem ja possui a chave interna.

## Recursos principais

- cache L1 em memoria + L2 persistente;
- chaves de cache sensiveis a headers;
- TTL positivo opcional por imagem, default global ou resolver por fonte;
- SVG separado do decoder raster;
- compressao opcional;
- fallback stale quando refresh falha;
- cache negativo opt-in para HTTP 404 ou outros status;
- invalidacao segura por source com `evictSource` e `refresh`;
- escrita autoritativa por source com `putSourceBytes`;
- recuperacao isolada de falhas reais de decode raster e SVG;
- views imutaveis nos hits, sem copiar a imagem inteira a cada leitura;
- nomes de arquivo SHA-256 e autocorrecao de pares bytes/metadata inconsistentes;
- limite L1 por entradas e bytes;
- timeout e limite opcional de download;
- API testavel por contratos.

## Exemplo de configuracao

```dart
await AllImageCache.init(
  maxEntries: 300,
  maxSizeBytes: 200 * 1024 * 1024,
  memoryCacheMaxEntries: 120,
  memoryCacheMaxSizeBytes: 64 * 1024 * 1024,
  networkTimeout: const Duration(seconds: 30),
  maxDownloadBytes: 20 * 1024 * 1024,
  defaultTtl: const Duration(days: 7),
  ttlResolver: (source) {
    if (source is NetworkImageSource &&
        source.url.contains('/avatar/')) {
      return const Duration(hours: 6);
    }
    return null;
  },
  enableCompression: true,
  negativeCacheDuration: const Duration(minutes: 5),
  negativeCacheStatusCodes: const {404},
);
```

## Compressao antes de salvar

Sim, a lib consegue reduzir imagens raster antes de gravar no cache persistente.

Para ligar a compressao:

```dart
await AllImageCache.init(
  enableCompression: true,
);
```

Para controlar qualidade e tamanho maximo:

```dart
await AllImageCache.init(
  enableCompression: true,
  compressOptions: const ImageCompressOptions(
    quality: 72,
    maxWidth: 1080,
    maxHeight: 1080,
  ),
);
```

O fluxo fica assim:

1. A imagem original e buscada da rede, arquivo ou memoria.
2. Os bytes raster sao comprimidos.
3. Os bytes comprimidos sao gravados no cache L2.
4. As proximas leituras usam os bytes menores ja cacheados.

Use isso para imagens muito maiores do que o tamanho exibido na UI, como
avatares, listas, feeds, produtos, galerias e imagens de chat.

Exemplo de resultado:

```text
Antes de salvar no cache

Bytes raster originais      ████████████████████ 100%
Bytes raster comprimidos    ████████              ~40%
Bytes SVG                   ████████████████████ 100% (nao comprime)
```

Suporte de compressao por formato:

| Formato | Comprime antes de salvar? | Por que |
| --- | --- | --- |
| JPEG / JPG | Sim | Formato raster; util para reduzir qualidade e dimensoes. |
| PNG | Sim | Formato raster; util quando a imagem e maior que a UI precisa. |
| WebP | Sim | Formato raster; pode ser reduzido antes de gravar no cache persistente. |
| GIF / imagens animadas | Depende do compressor | Teste seu formato alvo se animacao for importante. |
| BMP e outros raster | Depende do compressor | O cache funciona; a compressao depende do compressor configurado. |
| SVG | Nao | SVG e XML/vetor e renderiza via `flutter_svg`, nao pelo decoder raster. |

Tambem e possivel injetar um compressor proprio:

```dart
await AllImageCache.init(
  compressor: MyImageCompressor(),
  compressOptions: const ImageCompressOptions(
    quality: 80,
    maxWidth: 1600,
  ),
);
```

`compressor` sobrepoe `enableCompression`. SVG nao passa pelo caminho de
compressao raster.

## Memoria, decode e recuperacao

Cada insercao bem-sucedida faz uma unica copia defensiva dos bytes. Os hits
retornam views imutaveis desse buffer, evitando mutacao externa e novas copias
de varios megabytes a cada leitura.

Se Flutter ou `flutter_svg` confirmar uma falha real de decode, os bytes que
falharam so sao removidos se ainda forem o conteudo atual de L1/L2. Uma falha
antiga nao apaga bytes gravados depois por `putSourceBytes` ou `refresh`. O
pacote nao limpa o `ImageCache` global e nao repete a requisicao
automaticamente; um rebuild posterior pode buscar o conteudo corrigido sem
criar loop de retry.

## Stale, persistencia e lifecycle

A politica stale padrao e conservadora: retorna bytes expirados somente para
falhas de transporte, timeout de rede configurado e HTTP 5xx. Ela nao mascara
401/403/404, falhas de compressao/storage, limite de download ou erros de
programacao. Uma politica diferente pode ser injetada por
`staleFallbackPolicy`.

Fora da Web, cada container `all_box` possui um namespace fisico versionado
para blobs. Escritas usam arquivo temporario unico, flush, backup recuperavel e
rename antes do commit da metadata. Um marcador transacional sincronizado so e
removido depois desse commit; se o processo for interrompido, a geracao
ambigua do blob e invalidada. Metadata desconhecida/malformada e escritas
interrompidas viram cold miss, nunca hit incorreto, mesmo com blobs do mesmo
tamanho.

`AllImageCache.init()` descarta o manager anterior antes de reinicializar.
Recursos HTTP e `all_box` tambem podem ser fechados explicitamente, sem apagar
o cache persistente:

```dart
await AllImageCache.dispose();
```

Veja o contrato completo em [semantica do cache](doc/cache_semantics.md).
O congelamento de simbolos, exceptions, APIs avancadas e membros internos esta
documentado em [API publica estavel para 1.x](doc/public_api_1x.md).

## Web e testes

O exemplo inclui o target web e e validado com dart2js e o dry run de Wasm. A
suite do pacote possui 168 testes.

```sh
flutter test
cd example
flutter test
flutter build web
```

Veja tambem a politica de
[consistencia e concorrencia do cache](doc/cache_consistency.md).

## Contribuidores

[![Contributors](https://contrib.rocks/image?repo=CriandoGames/all_image_cache)](https://github.com/CriandoGames/all_image_cache/graphs/contributors)

Feito com [contrib.rocks](https://contrib.rocks).

## Como contribuir

Contribuicoes sao bem-vindas! Leia [CONTRIBUTING.md](https://github.com/CriandoGames/all_image_cache/blob/main/CONTRIBUTING.md) para comecar.

---

Veja o README em ingles para a documentacao completa.
