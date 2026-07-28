# Release checklist — all_image_cache 1.0.0

## Código e contrato

- [x] Versão do `pubspec.yaml` definida como `1.0.0`.
- [x] Changelog fechado e datado.
- [x] README em inglês e português usando `^1.0.0`.
- [x] API pública 1.x e exceptions documentadas.
- [x] Piso real documentado: Dart 3.3.0 / Flutter 3.19.0.

## Gates locais

- [x] Dependências mínimas resolvidas com `pub downgrade`.
- [x] Análise sem issues com dependências mínimas.
- [x] 168 testes verdes com dependências mínimas.
- [x] Análise sem issues no Flutter stable atual.
- [x] 168 testes verdes no Flutter stable atual.
- [x] 3 testes do exemplo verdes.
- [x] Custom lint do exemplo verde.
- [x] Build Web verde, incluindo Wasm dry-run.
- [x] Publish dry-run repetido após o bump para `1.0.0` (único aviso: árvore Git ainda não commitada).

## Publicação

- [x] Revisar o diff final e confirmar que não há secrets ou arquivos internos.
- [ ] Confirmar CI verde no commit de release.
- [ ] Commitar com mensagem de release.
- [ ] Criar tag anotada `v1.0.0`.
- [ ] Publicar com `dart pub publish`.
- [ ] Criar GitHub Release usando o changelog.
- [ ] Confirmar página e documentação de `1.0.0` no pub.dev.
