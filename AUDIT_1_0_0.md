# all_image_cache 1.0.0 — auditoria inicial

Data da auditoria: 2026-07-28

> Atualização de implementação em 2026-07-28: os sete blockers selecionados
> para esta rodada foram corrigidos e cobertos por regressões. A auditoria
> original abaixo foi preservada como baseline; consulte a seção 0.1 para o
> estado posterior às correções.

## 0. Decisão executiva inicial

**Status atual: NÃO PRONTO PARA 1.0.0.**

A base `0.0.9` está saudável e possui boa cobertura de regressões de
concorrência, isolamento, decode e ownership de bytes. A atualização local para
`all_box 1.0.0` é compatível com a API atualmente usada: análise, testes e build
Web continuam verdes.

Ainda existem hipóteses P0 que precisam ser transformadas em testes antes de
qualquer release candidate e riscos P1 cuja semântica atual não é adequada para
um contrato estável. Os principais são:

1. isolamento físico dos blobs entre containers/managers;
2. política de stale ainda baseada em `catch` irrestrito;
3. escrita de blobs sem temporary-file + atomic rename;
4. lifecycle de `AllImageCache.init()`, `AllBox` e cliente HTTP;
5. falhas assíncronas de persistência do `all_box` não observadas pelo adapter;
6. metadata malformada ainda pode lançar em vez de virar miss/self-heal;
7. ausência de state-machine/fuzz para validar as invariantes como conjunto;
8. ausência de CI e de validação real da versão mínima anunciada.

Não se recomenda alterar a versão para `1.0.0` nem para `1.0.0-rc.1` antes de
resolver ou formalmente encerrar esses itens com testes.

### 0.1 Atualização após o hardening

| Blocker selecionado | Resultado implementado |
| --- | --- |
| Isolamento físico | Namespace de blobs versionado e derivado do container; stress multi-container e 100 identidades auth |
| Stale catch-all | `StaleFallbackPolicy` conservadora: transport/timeout/5xx; 401/403/404 e falhas locais não usam stale |
| Atomicidade | tmp + flush + marcador transacional + backup + rename; crash pré-commit invalida a geração ambígua |
| Lifecycle | `ImageCacheManager.dispose`, `AllImageCache.dispose`, reinit sequencial e fechamento de HTTP/AllBox |
| Falhas do all_box | commits via `writeAndSave`; touch otimista observado por `onPersistenceError` |
| Metadata malformada | schema explícito, parsing tolerante e self-heal/cold miss |
| State machine/fuzz | seed `12345`, 100 sequências × 50 operações, invariantes L1/L2/source verificadas |

Evidência após as correções:

- `dart format --output=none --set-exit-if-changed .`: PASS, 59 arquivos;
- `flutter analyze`: PASS;
- `flutter test`: PASS, 168 testes;
- `example/flutter test`: PASS, 3 testes;
- `example/dart run custom_lint`: PASS;
- `example/flutter build web`: PASS, incluindo o dry run de Wasm;
- `dart pub publish --dry-run`: pacote válido; único aviso é o working tree
  modificado, que desaparece após commit;
- contrato formal criado em `doc/cache_semantics.md`.

### 0.2 Congelamento explícito da API 1.x

O boundary foi formalizado em `doc/public_api_1x.md`:

- `StaleFallbackPolicy`, `validateContainerName`, os dois `dispose()` e as
  operações normais por `ImageSource` ficam estáveis durante toda a linha 1.x;
- `putBytes(String key)` e `evict(String key)` permanecem como escape hatches
  avançados e estáveis, com preferência documentada pelas variantes por source;
- `l2Stats()` passa a ser o nome canônico; `stats()` é alias deprecated,
  explicitamente L2, preservado até 2.0;
- `obtainProviderCacheToken()` e `evictSourceIfCurrent()` foram movidos para
  uma extension `@internal` não exportada pelo barrel público;
- `debugOverride()` e `debugReset()` foram marcados `@visibleForTesting`;
- exceptions próprias têm tipos e campos congelados; mensagens e exceptions
  propagadas por dependências não fazem parte do contrato.

### 0.3 Versão mínima real

A metadata foi alinhada ao primeiro par stable instalável que satisfaz código e
dependências do pacote:

- pacote: Dart `>=3.3.0 <4.0.0`, Flutter `>=3.19.0`;
- exemplo/tooling: Dart `>=3.10.0 <4.0.0`, Flutter `>=3.38.0`.

O limitante do pacote é `all_box 1.0.0` (Dart 3.3). `flutter_svg` foi ampliado
para `>=2.0.0 <3.0.0` usando pré-validação explícita do vetor, sem depender do
`imageBuilder` adicionado apenas na versão 2.3. O limitante adicional do exemplo
é `all_observer_lint 0.6.1` (Dart 3.10).

A CI agora possui um job isolado fixo no Flutter 3.19.0, sem resolver o tooling
mais novo do exemplo, com `flutter pub downgrade`, análise e testes. O job no
stable atual valida também exemplo, custom lint, build Web e publish dry-run. A
derivação está documentada em `doc/minimum_versions.md`.

## 1. Escopo, evidências e limites

### 1.1 Baseline auditada

| Item | Valor |
| --- | --- |
| Branch | `main` |
| Commit | `4a8e856ee92280  4f9db242fb1722d2782d547d2d` |
| Commit resumido | `4a8e856 feat: Atualiza a versão para 0.0.9 e adiciona melhorias na consistência do cache e recuperação de falhas de decode` |
| Versão do package | `0.0.9` |
| Flutter | `3.47.0-1.0.pre-68`, channel `stable`, revision `1cdffc3984` |
| Dart | `3.12.2` |
| all_box resolvido | `1.0.0` |
| all_image_compress resolvido | `1.0.2` |

### 1.2 Working tree encontrado

Já existiam alterações do usuário antes desta auditoria:

- `pubspec.yaml`: `all_box` passou de `>=0.6.0 <2.0.0` para
  `>=1.0.0 <2.0.0`;
- `example/pubspec.lock`: resolução atualizada para `all_box 1.0.0` e package
  local `all_image_cache 0.0.9`.

Essas alterações foram preservadas. Na etapa inicial, a única entrega criada
foi este arquivo; a seção 0.1 registra o hardening implementado posteriormente.

### 1.3 Comandos executados

| Comando | Resultado |
| --- | --- |
| `flutter analyze` | PASS — nenhum issue |
| `flutter test` | PASS — 145 testes |
| `cd example && flutter test` | PASS — 3 testes |
| `cd example && dart run custom_lint` | PASS — nenhum issue |
| `cd example && flutter build web` | PASS — dart2js; Wasm dry run também passou |

O uso de `all_observer` no example foi revisado contra o skill de boas práticas:
o `Observer` é granular, o controller fecha o `ObsString`, o lifecycle é
explícito e o preset do `all_observer_lint` está configurado corretamente.

### 1.4 Ainda não executado nesta primeira entrega

- `dart format --output=none --set-exit-if-changed .`;
- `dart pub publish --dry-run`;
- teste/compilação na versão mínima de Flutter/Dart;
- build Web real com `--wasm`;
- builds Android, iOS, macOS, Windows e Linux;
- cobertura;
- benchmarks completos;
- soak/mutation testing;
- teste em app consumidor real.

Esses itens pertencem aos gates posteriores, não ao audit inicial.

### 1.5 Convenção de classificação

| Classificação | Significado nesta auditoria |
| --- | --- |
| CONFIRMADO | Há teste executável existente ou comportamento já reproduzido. |
| NÃO CONFIRMADO | A hipótese ainda não possui teste suficiente. |
| RISCO TEÓRICO | O código permite o cenário, mas não foi criado um reproducer permanente. |
| MELHORIA DE DESIGN | Não há bug comprovado; a decisão deve ser tomada antes do freeze da API. |

Nenhum risco teórico abaixo deve ser chamado de bug confirmado antes de seu
teste falhar.

## 2. Arquitetura atual

### 2.1 Camadas

| Camada | Responsabilidade | Implementação principal |
| --- | --- | --- |
| Config | Montagem do singleton e defaults | `AllImageCache` |
| Domain | Sources, metadata, eventos e contratos | `src/domain` |
| Engine | L1 → L2 → fetch → compress → store; TTL, stale, negative cache e gerações | `ImageCacheManager` |
| Data/memory | L1 limitado por contagem/bytes | `LruMemoryStore` |
| Data/storage | Metadata + blob L2 | `AllBoxImageCacheStore` |
| Data/network | Rede, arquivo e bytes | fetchers nativos |
| Data/hash | Identidade e SHA-256 | `Sha256CacheKeyGenerator` |
| Presentation | Raster, SVG, provider e fade | `CachedImage`, `CachedSvgImage`, `CachedImageProvider` |

### 2.2 Fluxo de leitura

1. A source vira uma cache key.
2. O negative cache é consultado.
3. Requests simultâneos da mesma key/generation compartilham `_inFlight`.
4. Um L1 válido retorna bytes.
5. Um L2 válido é tocado, repopula L1 e retorna bytes.
6. Miss executa o primeiro fetcher compatível.
7. SVG não é comprimido; raster passa pelo compressor configurado.
8. A geração é validada dentro da mutação serializada por key.
9. L2 é escrito antes de L1.
10. Cleanup é tentado após a escrita.

Se fetch, compressão ou store lançar e havia bytes expirados, o código atual
retorna stale para **qualquer** erro.

### 2.3 Modelo de concorrência

O manager possui:

- `_inFlight` por key;
- `_negativeCache` por key;
- `_keyGenerations` por key;
- `_activeOperations` por key;
- `_keyMutations` para serializar mutações da mesma key;
- `_cacheGeneration` como barreira global de `clear()`;
- `_providerCacheRecords`, LRU limitado a 1.000 registros.

Esse modelo é local a uma instância de `ImageCacheManager`. Ele não coordena
duas instâncias que apontem para o mesmo diretório/metadata.

### 2.4 Persistência

Fora da Web:

- `all_box` guarda somente metadata;
- um `FileBytesStorage` próprio guarda um `.blob` por key;
- o filename é SHA-256 da key lógica;
- metadata contém `sizeBytes`, timestamps, `expiresAt` e `etag`;
- divergência de tamanho remove metadata e blob.

Na Web:

- L1 e L2 são em memória;
- o backend Web agora disponível no `all_box 1.0.0` não é usado;
- não há persistência Web entre sessões.

## 3. Auditoria da API pública

Todos os itens abaixo escapam por
`package:all_image_cache/all_image_cache.dart`. Uma linha agrupada cobre seus
constructors, propriedades públicas e métodos de contrato.

| API | Pública? | Uso normal? | Estável hoje? | Manter em 1.x? | Decisão antes do RC |
| --- | --- | --- | --- | --- | --- |
| `AllImageCache.instance`, `isInitialized`, `init` | Sim | Sim | Parcial | Sim | Definir reinit, ownership e dispose |
| `AllImageCache.debugOverride`, `debugReset` | Sim | Testes | Parcial | A decidir | Marcar intenção de teste e decidir compromisso 1.x |
| `ImageCacheManager` constructor | Sim | Avançado | Parcial | Sim | Documentar ownership/lifecycle das dependências |
| `getBytes`, `precache`, `stats` | Sim | Sim | Sim, com lacunas de erro | Sim | Formalizar exceptions, stale e progress deduplicado |
| `putSourceBytes`, `refresh`, `evictSource`, `clear` | Sim | Sim | Boa base | Sim | Formalizar autoridade e races restantes |
| `putBytes`, `evict` por key crua | Sim | Avançado | Parcial | A decidir | Preferir source API; decidir depreciação ou suporte 1.x |
| `obtainProviderCacheToken` | Sim | Interno | Não congelar ainda | Não como API comum | Encapsular ou marcar `@internal` antes de 1.0 |
| `evictSourceIfCurrent` | Sim | Interno | Semântica clara, exposição ruim | A decidir | Encapsular ou renomear para uma operação pública geral |
| `CachedImage` + constructors `network/file/memory` | Sim | Sim | Boa base | Sim | Completar matriz de formatos/lifecycle |
| `CachedSvgImage` + constructors `network/file/memory` | Sim | Sim | Boa base | Sim | Cobrir SVG grande/malformado |
| `CachedImageProvider` | Sim | Sim | Boa base | Sim | Cobrir animated formats e records stress |
| Builders/typedefs de raster e SVG | Sim | Sim | Sim | Sim | Completar dartdoc de readiness/ownership |
| `ImageSource` | Sim | Sim | Não | Sim, após decisão | `sealed` conflita com `extraFetchers` |
| `NetworkImageSource` | Sim | Sim | Parcial | Sim | Normalizar nomes de headers de forma case-insensitive |
| `FileImageSource` | Sim | Sim | Sim | Sim | Documentar path exato, sem canonicalização |
| `BytesImageSource` | Sim | Sim | Parcial | Sim | Decidir snapshot; hoje o buffer continua mutável |
| `CacheKeyGenerator` | Sim | Avançado | Sim | Sim | Documentar trust boundary e schema |
| `Sha256CacheKeyGenerator` | Sim | Sim/avançado | Sim | Sim | Manter default; versionar mudança de identidade |
| `AllValidationsKeyGenerator` | Sim | Compatibilidade | Sim | Sim | Manter alias durante 1.x ou deprecar antes do RC |
| `ValidationKeyGenerator`, `HashFunction` | Sim | Legado/testes | Parcial | A decidir | FNV não deve ser apresentado como opção equivalente ao SHA-256 |
| `ImageCacheLogger`, `NoopCacheLogger` | Sim | Avançado | Sim | Sim | Documentar que custom keys/errors podem conter dados sensíveis |
| `CacheTtlResolver` | Sim | Sim | Sim | Sim | Formalizar precedência e clock local |
| `CleanupStrategy`, `NoCleanupStrategy` | Sim | Avançado | Sim | Sim | Documentar que falha é engolida pelo manager |
| `TtlCleanupStrategy`, `LruCleanupStrategy` | Sim | Sim | Sim | Sim | Adicionar stress concorrente e size budget |
| `ImageCacheStore`, `CachedImageData` | Sim | Avançado | Parcial | Sim | Formalizar ownership, atomicidade e failure contract |
| `ImageCompressor`, `ImageCompressOptions`, `NoopImageCompressor` | Sim | Sim/avançado | Parcial | Sim | Validar ranges e separar erro de stale |
| `ImageFetcher`, `FetchProgressCallback` | Sim | Avançado | Parcial | Sim | Resolver extensão impossível e semântica de dedupe/progress |
| Exceptions de HTTP, limite e timeout | Sim | Sim | Boa base | Sim | Completar matriz de status e redaction |
| `CacheEntryMeta`, `CacheStoreStats` | Sim | Avançado | Parcial | Sim | Schema/versionamento; `copyWith` não limpa nullable fields |
| `CacheEventType`, `CacheEvent` | Sim | Avançado | Parcial | Sim | Congelar nomes/payload e adicionar stale reason se aprovado |

### 3.1 Inconsistências de API encontradas

#### Extensão de fetcher atualmente inalcançável

`ImageSource` é `sealed`, então um consumidor não pode criar um novo tipo de
source. Além disso, `extraFetchers` é adicionado **depois** dos fetchers nativos,
que já cobrem todos os subtipos possíveis.

Resultado: para consumidores externos, `extraFetchers` não consegue introduzir
uma source nova nem substituir o fetcher nativo de uma source existente.

Classificação: **MELHORIA DE DESIGN, P2**, comprovada por inspeção da API.

Decisão necessária:

- abrir `ImageSource` e definir como custom sources participam da geração de
  key; ou
- remover `extraFetchers` do entry point; ou
- permitir fetchers customizados antes/substituindo os nativos.

#### Métodos internos expostos

`obtainProviderCacheToken` e `evictSourceIfCurrent` existem para a camada de
presentation, mas são membros públicos do manager exportado.

Não há uso externo dentro deste repositório. Isso não prova ausência de uso por
consumidores publicados.

Classificação: **MELHORIA DE DESIGN, P2**.

Recomendação: não remover apenas por estética. Primeiro definir se serão:

- mantidos e documentados como operações avançadas;
- renomeados para semântica pública geral;
- marcados `@internal` preservando compatibilidade;
- encapsulados antes do RC, aceitando o breaking change pré-1.0.

#### APIs por key crua

`putBytes(String key, ...)` e `evict(String key)` exigem que o caller conheça a
mesma key produzida pelo generator do manager. Isso expõe acoplamento ao schema
e torna fácil inserir algo que `getBytes(source)` nunca encontrará.

`putSourceBytes` e `evictSource` são as APIs normais recomendadas.

Classificação: **MELHORIA DE DESIGN, P2**.

### 3.2 Breaking changes candidatas antes do freeze

Nenhuma deve ser aplicada sem teste/migração.

| Proposta | Motivo | Impacto |
| --- | --- | --- |
| Normalizar nomes de headers para lowercase no constructor | HTTP header names são case-insensitive | Muda igualdade e cache keys; requer boundary de schema |
| Snapshot de `BytesImageSource.bytes` | Impedir mudança silenciosa após construção | Remove constructor `const` e adiciona uma cópia |
| Resolver `sealed ImageSource` × `extraFetchers` | Tornar a extensão verdadeira ou removê-la | Pode mudar hierarquia pública e key generator |
| Reduzir superfície de provider/decode internals | Não congelar detalhe interno durante toda 1.x | Breaking se houver consumidor direto |
| Rever APIs por key crua | Reduzir acoplamento ao key schema | Preferir depreciação, não remoção abrupta |
| Reclassificar/deprecar `ValidationKeyGenerator` | FNV é legado e collision-prone comparado ao default | Código-fonte continua migrável para SHA-256 |

## 4. Auditoria específica do all_box 1.0.0

### 4.1 Compatibilidade confirmada

A integração atual usa APIs que permanecem disponíveis:

- `AllBox.init(container, path: ...)`;
- `AllBox(container)`;
- `read<T>()`;
- `write()`;
- `remove()`;
- `erase()`;
- `getKeys()`.

Com `all_box 1.0.0` resolvido:

- `flutter analyze` passou;
- os 145 testes do package passaram;
- os 3 testes do example passaram;
- o build Web passou.

Classificação: **CONFIRMADO**.

### 4.2 Proteções herdadas automaticamente

O arquivo de metadata do `all_box` recebe as proteções da versão 1.0.0:

- write-ahead + atomic rename;
- rejeição de segmentos `.` e `..`;
- proteção contra aliases que controlariam o mesmo arquivo físico;
- coordenação de close/destroy;
- tratamento consolidado de lifecycle e initialization failure.

Essas garantias valem para o container de metadata do `all_box`. Elas **não**
transformam os `.blob` do `FileBytesStorage` em escritas atômicas.

### 4.3 Recursos novos ainda não usados

| Recurso all_box 1.0.0 | Uso atual | Consequência |
| --- | --- | --- |
| `writeAndSave` / `writeAndFlush` | Não | O adapter conclui antes da persistência real |
| `onPersistenceError` | Não | Erro assíncrono de metadata não chega ao logger/manager |
| `close(flushPending: ...)` | Não | Reinit não fecha o container |
| `destroy()` | Não | Sem lifecycle explícito para reset definitivo |
| `validateContainerName` | Não | O nome customizado usa modo compatível |
| backend Web | Não | L2 Web continua em memória |

### 4.4 Contrato enganoso no adapter

`AllBoxMetadataPort.put/delete/clear` retornam `Future<void>`, porém delegam a
`write/remove/erase`, que apenas atualizam memória e agendam persistência
debounced. O `Future` do adapter conclui imediatamente.

Isso significa:

- `AllBoxImageCacheStore.write()` pode parecer concluído sem metadata durável;
- a cláusula `catch` que remove o blob só captura falha síncrona do adapter;
- falhas posteriores do flush não são propagadas;
- o teste atual com `_FailingPutBoxPort` não representa a falha assíncrona real
  do `all_box`;
- reiniciar logo após o `await store.write()` ainda pode perder o índice,
  embora isso resulte em cold miss, não em dado de usuário perdido.

Classificação: **RISCO TEÓRICO, P1 para observabilidade/consistência do cache**.

Teste obrigatório antes de correção:

1. custom `AllBoxStorage` falha no save;
2. `AllBox.init(..., onPersistenceError: ...)`;
3. escrita via adapter;
4. verificar estado em memória, erro reportado, blob e estado após reopen;
5. decidir entre `write`, `writeAndSave` e `writeAndFlush` com benchmark.

Não se deve migrar automaticamente para `writeAndFlush`: metadata de cache pode
não justificar fsync por entrada. `writeAndSave` ou flush agrupado pode oferecer
o melhor contrato, mas precisa de medição.

### 4.5 Lifecycle e reinit

`AllImageCache.init()`:

- cria um novo `NativeNetworkFetcher` a cada chamada;
- não fecha o cliente anterior;
- não fecha o `AllBox` anterior;
- substitui `_instance`, mas qualquer referência ao manager antigo continua
  ativa;
- depende do comportamento no-op de `AllBox.init()` para container já aberto.

Se o mesmo container for reinicializado com outro path, o `all_box` já aberto
pode manter a configuração anterior enquanto o novo `FileBytesStorage` usa o
novo path. Isso ainda não foi reproduzido em teste permanente.

Classificação: **RISCO TEÓRICO, P1/P2**.

## 5. Riscos priorizados

### 5.1 P0 — bloqueiam qualquer release

#### P0-1 — namespace físico de blobs entre containers/managers

`containerName` separa a metadata do `all_box`, mas o diretório de blobs é
sempre:

```text
<resolvedPath>/blobs
```

O container não participa do path. Dois managers/containers no mesmo
`cacheDirectoryPath` podem apontar keys iguais para o mesmo arquivo físico.
Além disso, `clear()` de um store remove recursivamente o diretório inteiro de
blobs.

Possíveis efeitos a validar:

- clear/delete de um container afeta blobs de outro;
- metadata A pode observar bytes sobrescritos por B;
- generators customizados distintos podem produzir a mesma key lógica para
  sources diferentes em containers diferentes;
- managers antigos mantidos após reinit não compartilham generation locks.

Classificação: **RISCO TEÓRICO P0**. O código mostra compartilhamento do path,
mas falta reproducer que demonstre contaminação observável.

Teste mínimo:

1. criar containers A e B no mesmo diretório;
2. gravar contents distintos;
3. limpar/evictar A;
4. esvaziar L1 de B ou reabrir B;
5. confirmar que B continua correto;
6. repetir com respostas fora de ordem e custom key generators.

Correção provável, somente após teste: incluir namespace físico seguro e
versionado no diretório de blobs, com política de migração/cold miss.

#### P0-2 — stress autenticado final ainda incompleto

Há cobertura para URL igual com `Authorization A` e `Authorization B`, e para
10.000 URLs distintas. Ainda não existe o gate final:

- 100 identities;
- mesma URL;
- 100 valores de `Authorization`;
- respostas em ordem invertida;
- zero contaminação;
- logout/login e rebuild/provider envolvidos.

Classificação: **NÃO CONFIRMADO P0** até o stress passar.

### 5.2 P1 — bloqueiam 1.0

#### P1-1 — stale catch-all

O manager usa stale quando qualquer exceção ocorre durante fetch, compressão
ou store. Não há distinção para:

- 401;
- 403;
- 404;
- erro de compressor;
- limite excedido;
- erro de storage;
- erro de programação do fetcher.

O fallback de `SocketException` está **CONFIRMADO** por teste. A segurança de
401/403 está **NÃO CONFIRMADA**.

Proposta mínima:

- política fechada e segura por default;
- permitir stale apenas para timeout, erro de rede e 5xx transitório aprovado;
- nunca fazer stale para 401/403 por default;
- decidir 404;
- não tratar compressor/storage error como erro de rede.

#### P1-2 — blob sem atomic write

`FileBytesStorage.write()` escreve diretamente no target com
`writeAsBytes(..., flush: true)`. Não há temporary unique, rename/replace nem
cleanup de temporário órfão.

O teste Windows de arquivo read-only mostra preservação do target naquele modo
específico, mas não prova falha no meio de uma escrita real.

Classificação: **CONFIRMADO que atomic write não existe; corrupção parcial é
RISCO TEÓRICO P1**.

#### P1-3 — overwrite + falha de metadata não preserva versão anterior

Após escrever o blob, uma falha de metadata chama `delete(key)`. Em overwrite,
isso pode remover o target novo sem restaurar o target antigo. O teste atual
cobre apenas uma entrada nova chamada `orphan`.

Classificação: **RISCO TEÓRICO P1**.

#### P1-4 — metadata malformada

`_metaOf` usa casts diretos de `dynamic` para `int`/`String`. Schema ausente,
tipo errado ou timestamp inválido pode lançar. Não há `METADATA_SCHEMA_VERSION`
nem self-heal para registro desconhecido.

Classificação: **RISCO TEÓRICO P1**.

#### P1-5 — clear concorrente com trabalho iniciado depois dele

`clear()` captura uma lista instantânea de `_keyMutations`, espera essa lista e
depois limpa L1/L2. Uma nova operação iniciada após `clear()` ser chamado, mas
antes de o clear terminar, não está necessariamente nessa lista.

É preciso definir e testar a linearização:

```text
clear() iniciado
put/get novo iniciado
clear() completa
```

O teste atual cobre apenas trabalho **anterior** ao clear.

Classificação: **NÃO CONFIRMADO P1**.

#### P1-6 — reinit e managers concorrentes

Gerações e mutações são locais ao manager. Reinit cria outro manager que pode
apontar ao mesmo L2 sem compartilhar locks com o anterior.

Classificação: **RISCO TEÓRICO P1**.

#### P1-7 — falha de manutenção derrubando hit

Em hit de L2, `touch()` e eventual rewrite de TTL são aguardados antes do
retorno. Se a manutenção falhar, bytes que já foram lidos com sucesso podem não
ser entregues.

O teste existente cobre falha de `entries()` após store, não falha de `touch`
durante hit.

Classificação: **RISCO TEÓRICO P1/P2**.

#### P1-8 — CI ausente

Não existe `.github/workflows`. O master prompt torna CI verde requisito
explícito de release.

Classificação: **CONFIRMADO P1 de processo de release**.

### 5.3 P2 — robustez, compatibilidade e performance

| ID | Área | Estado |
| --- | --- | --- |
| P2-1 | Header names case-insensitive | NÃO CONFIRMADO; implementação atual é case-sensitive |
| P2-2 | Snapshot de `BytesImageSource` | RISCO TEÓRICO; buffer externo permanece mutável |
| P2-3 | HTTP client dispose | CONFIRMADO que `close()` existe e não é chamado |
| P2-4 | Provider records stress 10.000 | NÃO CONFIRMADO |
| P2-5 | Cleanup 100 puts/size budget | Parcial; faltam stress e falhas de delete/metadata |
| P2-6 | Network status matrix/progress | Parcial |
| P2-7 | Timeout/limite default seguros | MELHORIA DE DESIGN |
| P2-8 | L1/L2 byte budgets default | MELHORIA DE DESIGN |
| P2-9 | Animated GIF/WebP/AVIF | NÃO CONFIRMADO |
| P2-10 | Large images/SVG | NÃO CONFIRMADO |
| P2-11 | Versão mínima | RESOLVIDO; Dart 3.3.0 / Flutter 3.19.0 validados |
| P2-12 | Web persistent L2 | MELHORIA DE DESIGN; hoje intencionalmente memory-only |
| P2-13 | URL canonicalization conservadora | NÃO CONFIRMADO; key usa string exata |
| P2-14 | Checksum de L2 | Decisão pendente após benchmark |
| P2-15 | Cancellation | Pode ser explicitamente não suportado em 1.0 |

#### Versão mínima declarada

O package declara simultaneamente:

```yaml
sdk: ^3.9.2
flutter: ">=3.16.0"
```

Flutter 3.16 não fornece Dart 3.9.2. Assim, o mínimo Flutter anunciado não
representa uma combinação realmente instalável. A versão mínima deve ser
descoberta por CI com `pub downgrade`/SDK matrix e então alinhada ao requisito
real de Dart/dependências.

Resolvido nesta estabilização: o pacote declara Dart 3.3.0 / Flutter 3.19.0,
com todas as dependências diretas no menor limite funcional. A matriz foi
executada localmente no Flutter 3.19.0 / Dart 3.3.0 com `pub downgrade`,
análise sem issues e 168 testes verdes.

### 5.4 P3 — produto, documentação e observabilidade

- `doc/cache_semantics.md` não existe;
- `doc/release_checklist.md` não existe;
- não há migration guide 1.0;
- não há SemVer policy 1.x;
- não há relatório de benchmark versionado;
- README ainda aponta `^0.0.9`;
- CHANGELOG `0.0.1` ainda contém TODO;
- não há tabela oficial de plataformas testadas;
- não há cobertura/documentação de todos os membros públicos;
- `hitStale` não inclui reason;
- não há public API smoke test dedicado;
- benchmark atual cobre somente cleanup em memória e importa `src/`.

Embora docs isoladamente sejam P3, checklist, CI e metadata corretos fazem parte
do gate de release.

## 6. Testes existentes por risco

| Área/invariante | Evidência existente | Estado |
| --- | --- | --- |
| Mesmo source, fetch simultâneo | `image_cache_manager_test.dart`, `cache_hardening_regression_test.dart` | Coberto |
| Sources diferentes em paralelo | `cache_concurrency_stress_test.dart` | Coberto |
| Clear barra trabalho antigo | `cache_hardening_regression_test.dart`, `cache_concurrency_stress_test.dart` | Coberto |
| Evict barra fetch antigo | `cache_hardening_regression_test.dart` | Coberto |
| Refresh vence request antiga | `cache_hardening_regression_test.dart` | Coberto |
| Put autoritativo | `final_hardening_manager_test.dart` | Coberto |
| Decode antigo não apaga novo | `decode_generation_race_test.dart` | Coberto em profundidade |
| Recuperação de decode atual | `final_hardening_manager_test.dart` | Coberto |
| Mutação do caller após put/get | `final_hardening_manager_test.dart` | Coberto para cache |
| Headers A/B isolados | `rigorous_edge_cases_test.dart` | Coberto para 2 identities |
| Header map snapshot | `cache_hardening_regression_test.dart` | Coberto |
| SHA-256 known vectors | `local_sha256_test.dart` | Coberto |
| 10.000 URLs sem colisão | `cache_key_collision_regression_test.dart` | Coberto |
| Separator/payload collision | `cache_key_collision_regression_test.dart` | Coberto |
| Filename/path traversal | `final_hardening_storage_test.dart` | Coberto |
| Missing blob self-heal | `all_box_store_test.dart` | Coberto |
| Size mismatch self-heal | `final_hardening_storage_test.dart` | Coberto |
| Metadata put fake falha | `final_hardening_storage_test.dart` | Parcial |
| all_box 1.0 API real | `all_box_store_test.dart` com `AllBox.memory` | Parcial; não testa persistência |
| Negative cache básico | `rigorous_edge_cases_test.dart` | Coberto |
| Clear/evict invalidam negative | `cache_hardening_regression_test.dart` | Coberto |
| Provider TTL/ImageCache | `cache_hardening_regression_test.dart` | Coberto |
| Widget source swap/reorder/scroll | `cached_image_stress_regression_test.dart` | Coberto |
| Fade aguarda frame/parse | `cached_image_frame_regression_test.dart` | Coberto |
| Timeout/limite de download | `data_adapters_test.dart`, `final_hardening_network_test.dart` | Parcial |
| Redaction de URL | `final_hardening_network_test.dart` | Coberto para erros nativos |
| SVG sem compressão | `rigorous_edge_cases_test.dart` | Coberto |
| Cleanup failure pós-store | `rigorous_edge_cases_test.dart` | Coberto para `entries()` |
| Cleanup fast path | `final_hardening_performance_test.dart` | Coberto |
| Web compile | build do example nesta auditoria | Coberto no SDK/host atual |
| all_observer example | example tests + custom_lint | Coberto |

## 7. Testes faltantes

### 7.1 P0 primeiro

1. Dois containers no mesmo diretório não compartilham/invalidam blobs.
2. Manager antigo e novo após reinit não sobrescrevem estado autoritativo.
3. 100 users, mesma URL, 100 tokens, conclusão invertida.
4. Troca de conta A → logout/clear → B com widget/provider.
5. Headers `Authorization` e `authorization` geram a identidade decidida.

### 7.2 State machine determinística

Criar um model test com:

```text
ABSENT
FETCHING
CACHED
EXPIRED
STALE
INVALIDATED
REFRESHING
FAILED
NEGATIVE_CACHED
```

Operações:

```text
GET
PUT
REFRESH
EVICT
CLEAR
EXPIRE
FETCH_SUCCESS
FETCH_FAILURE
DECODE_FAILURE
```

Primeiro conjunto obrigatório:

- `GET → PUT → FETCH_SUCCESS`;
- `GET → EVICT → FETCH_SUCCESS`;
- `GET → REFRESH → PUT → FETCH_SUCCESS`;
- `GET → CLEAR → FETCH_SUCCESS`;
- `GET → DECODE_FAILURE → PUT`;
- `NEGATIVE_CACHE → PUT → GET`;
- `CLEAR(start) → PUT → CLEAR(done)`;
- `GET(old manager) → REINIT → PUT(new manager) → FETCH_SUCCESS(old)`.

Depois evoluir para seeds fixas, começando menor que o alvo final:

```text
seed = 12345
100 sequências
50 operações
```

Escalar para 1.000 sequências somente quando o teste permanecer rápido e
diagnosticável.

### 7.3 Atomicidade e corrupção

- sucesso: target novo e nenhum tmp;
- falha ao escrever tmp: target antigo intacto;
- falha antes do rename: target antigo intacto;
- rename/replace failure: target antigo intacto;
- tmp órfão nunca vira hit e é limpo com segurança;
- metadata failure em overwrite preserva versão anterior;
- metadata ausente/malformada vira miss/self-heal;
- bytes corrompidos com mesmo tamanho;
- fixture 0.x vira cold miss ou migra conforme política;
- stress de 100 entradas com corrupção determinística.

### 7.4 all_box 1.0.0

- persistência real com reopen;
- `onPersistenceError`;
- escolha medida entre `write`, `writeAndSave`, `writeAndFlush`;
- init #1 → init #2 com mesma configuração;
- init #1 → init #2 com path/config diferente;
- close com flush pendente;
- falha de init e retry;
- nome de container inseguro;
- lifecycle sem timer/socket/container abandonado.

### 7.5 Stale policy

- timeout → stale;
- socket error → stale;
- 500/502/503/504 → decisão esperada;
- 401/403 → sem stale por default;
- 404 → decisão explícita;
- 408/429 → decisão explícita;
- compressor exception → sem stale de rede por default;
- storage exception → decisão explícita;
- logger recebe `hitStale` + reason sem credencial.

### 7.6 Headers e URL

- nomes de headers case-insensitive;
- valores preservados exatamente;
- Authorization A/B/C;
- Cookie A/B;
- ordem de headers;
- URL host/scheme case;
- porta default;
- query/path/fragment preservados;
- signed URL nunca aparece em log/exception nativa.

### 7.7 Network

- status 200, 204, 206, redirect, 304, 400, 401, 403, 404, 408, 429, 500,
  502, 503 e 504;
- Content-Length abaixo/igual/um byte acima;
- chunked abaixo/igual/um byte acima;
- progress monotônico;
- final received;
- total nullable;
- send timeout;
- stream inactivity timeout;
- zero-byte response;
- 10/20/50 MB artificiais.

### 7.8 Memory, provider e cleanup

- 10.000 provider identities e limite de records;
- estruturas transitórias retornam a zero após soak;
- 100 puts simultâneos com `maxEntries = 20`;
- size budget concorrente;
- `entries`, `delete`, `touch` e metadata falhando;
- L1 e L2 convergem após todas as operações;
- benchmarks L1/L2/put/cleanup/herd/many sources.

### 7.9 Presentation e formatos

- GIF animado;
- animated WebP;
- AVIF por plataforma;
- first frame e TTL em animated formats;
- fast scroll com 100 itens e respostas fora de ordem;
- source A → B com A completando por último para raster, provider e SVG;
- SVG grande/malformado;
- matriz oficial por plataforma.

### 7.10 API/release

- teste que importa somente `all_image_cache.dart`;
- constrói todos os fluxos públicos principais;
- dartdoc/links;
- `pub publish --dry-run`;
- version minimum + stable CI;
- build Web e `--wasm`;
- SemVer/migration/release checklist.

## 8. Mudanças propostas

As mudanças seguem a regra teste falhando → correção mínima → regressão.

### Bloco A — identidade e isolamento

1. Escrever os testes P0 de multi-container/multi-manager/auth stress.
2. Se confirmado, namespaciar fisicamente blobs por container + layout version.
3. Normalizar somente **nomes** de headers para lowercase.
4. Preservar valores, path, query e fragment exatamente.
5. Bump explícito do key schema se a canonicalização alterar cache keys.

### Bloco B — persistência e lifecycle

1. Implementar atomic write de blob com tmp unique + flush + replace/rename.
2. Preservar versão anterior em qualquer falha anterior ao commit.
3. Tornar metadata parsing tolerante a schema desconhecido/corrupto.
4. Formalizar `KEY_SCHEMA_VERSION`, `DISK_LAYOUT_VERSION` e
   `METADATA_SCHEMA_VERSION`.
5. Integrar observabilidade de erro do `all_box`.
6. Medir `writeAndSave` versus `writeAndFlush`.
7. Definir ownership e `dispose/close` do manager/config.
8. Fechar cliente HTTP e container corretamente em reinit.

### Bloco C — semântica do engine

1. Criar `doc/cache_semantics.md`.
2. Implementar state-machine tests.
3. Tornar stale policy explícita e segura.
4. Fechar races de clear/reinit/negative cache que os testes confirmarem.
5. Garantir que manutenção de metadata não derrube hit válido.
6. Formalizar progress quando requests são deduplicados.

### Bloco D — freeze da API

1. Resolver custom source/fetcher.
2. Decidir APIs internas expostas.
3. Decidir snapshot de `BytesImageSource`.
4. Decidir destino de FNV/raw-key APIs/debug hooks.
5. Completar dartdoc e public API smoke.

### Bloco E — performance/produto/release

1. Benchmarks versionados.
2. Large/animated formats.
3. CI stable + minimum.
4. README, migration, SemVer e checklist.
5. `1.0.0-rc.1` em app real.
6. Somente então gate final e `1.0.0`.

## 9. Ordem de execução recomendada

| Ordem | Entrega | Gate |
| --- | --- | --- |
| 1 | P0 multi-container/multi-manager/auth tests | Nenhuma contaminação |
| 2 | State-machine mínima + clear/reinit races | Autoridade temporal |
| 3 | Stale policy tests + correção | 401/403 nunca usam stale default |
| 4 | Atomic blob write + corruption suite | Última versão válida preservada |
| 5 | all_box persistence/lifecycle tests | Falhas observáveis, reopen correto |
| 6 | Header normalization + key migration | Identidade HTTP formal |
| 7 | API freeze decisions | Superfície 1.x assinada |
| 8 | Network/format/memory stress | Matriz documentada |
| 9 | Benchmark + leak/soak | Estruturas bounded/limpas |
| 10 | CI/docs/public API/dry-run | Release candidate |
| 11 | App real com `1.0.0-rc.1` | Feed, auth, SVG, scroll, logout/login |
| 12 | Gate final | `1.0.0` |

## 10. Matriz final P0/P1/P2/P3

| Prioridade | Item | Classificação | Bloqueia |
| --- | --- | --- | --- |
| P0 | Namespace de blobs entre containers/managers | RISCO TEÓRICO | Qualquer release |
| P0 | 100 identities autenticadas em ordem invertida | NÃO CONFIRMADO | Qualquer release |
| P1 | Stale para 401/403 e erros não transitórios | NÃO CONFIRMADO; catch-all atual confirmado por código | 1.0 |
| P1 | Blob sem atomic replace | Ausência CONFIRMADA; corrupção é risco teórico | 1.0 |
| P1 | Overwrite + metadata failure | RISCO TEÓRICO | 1.0 |
| P1 | Metadata schema/corruption | RISCO TEÓRICO | 1.0 |
| P1 | Clear concorrente com operação nova | NÃO CONFIRMADO | 1.0 |
| P1 | Reinit/managers sem coordenação | RISCO TEÓRICO | 1.0 |
| P1 | all_box async persistence invisível | RISCO TEÓRICO | 1.0 |
| P1 | CI ausente | CONFIRMADO | 1.0 |
| P2 | HTTP header-name normalization | MELHORIA DE DESIGN | Decidir antes do freeze |
| P2 | Bytes source snapshot | RISCO TEÓRICO | Decidir antes do freeze |
| P2 | Source/fetcher extension impossível | MELHORIA DE DESIGN | Decidir antes do freeze |
| P2 | HTTP/AllBox lifecycle | RISCO TEÓRICO | Avaliar antes do RC |
| P2 | Minimum Flutter real | CONFIRMADO: Flutter 3.19.0 / Dart 3.3.0 | Não |
| P2 | Provider/cleanup/memory stress | NÃO CONFIRMADO | RC |
| P2 | Animated/large formats | NÃO CONFIRMADO | Claims da documentação |
| P2 | Network defaults | MELHORIA DE DESIGN | Decidir antes do freeze |
| P3 | cache semantics/release checklist/migration | Ausente | Gate documental |
| P3 | benchmark baseline | Ausente | Gate de evidência |
| P3 | stale reason/observabilidade | MELHORIA DE DESIGN | Não isoladamente |

## 11. Critérios para encerrar a auditoria e iniciar RC

A auditoria deixa de bloquear o RC quando:

- toda hipótese P0 tem teste permanente e passa;
- riscos P1 estão corrigidos ou encerrados com decisão documentada e evidência;
- `doc/cache_semantics.md` corresponde ao comportamento testado;
- API pública foi congelada conscientemente;
- lifecycle de manager, HTTP e all_box está definido;
- metadata/blob corruption vira miss/self-heal, nunca conteúdo incorreto;
- stale default não retorna conteúdo privado após 401/403;
- CI passa no mínimo suportado e stable atual;
- benchmarks e plataformas são reportados sem claims não testados;
- `dart pub publish --dry-run` não possui warning evitável.

## 12. Conclusão

O `all_image_cache 0.0.9` já demonstra uma base de corretude acima do que a
quantidade bruta de features sugere: as regressões de geração, decode,
authoritative put, provider identity e source isolation existentes são
valiosas e passaram com `all_box 1.0.0`.

O próximo passo correto não é alterar a versão. É executar a ordem acima,
começando pelos testes P0 de namespace físico/múltiplos managers e pelo contrato
de stale. A adoção do `all_box 1.0.0` melhora a robustez da metadata, mas não
substitui atomicidade dos blobs nem resolve lifecycle/observabilidade do adapter
automaticamente.

Somente depois desses gates será defensável afirmar:

> Dada uma source e sua identidade HTTP, nenhum trabalho antigo, outro
> container ou outro manager consegue ressuscitar, remover ou entregar bytes
> pertencentes a um estado diferente.
