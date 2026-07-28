### Tipo de mudança

**Tipo:** 🆕 Feature · 🐛 Fix · ♻️ Refactor · ⚙️ Infra  
**Contexto:** estabiliza o `all_image_cache` para o primeiro contrato público
1.x, com persistência recuperável, políticas de erro explícitas, compatibilidade
mínima ampliada e gates automatizados de release.

---

### O que foi feito

1. O cache em disco passou a isolar fisicamente os blobs de cada container.
2. Escritas interrompidas agora são detectadas e invalidadas sem combinar bytes
   novos com metadata antiga.
3. Metadata inválida ou de schema desconhecido passa a gerar miss e autocorreção.
4. O fallback stale ficou restrito a falhas transitórias e não devolve conteúdo
   privado após respostas 401 ou 403.
5. Inicialização, reinicialização e descarte agora fecham manager, `all_box` e
   cliente HTTP de forma previsível.
6. Falhas assíncronas de persistência do `all_box` passaram a ser observáveis.
7. A API pública 1.x foi documentada, incluindo exceptions e o escopo L2 de
   `l2Stats()`.
8. O piso do pacote foi reduzido para Dart 3.3.0 e Flutter 3.19.0, mantendo o
   exemplo e seu tooling moderno com requisitos separados.
9. A CI passou a validar tanto o SDK mínimo com dependências mínimas quanto o
   Flutter stable atual, incluindo testes, lint, Web e publish dry-run.

---

### Recursos impactados

- **Contrato público Dart:** novos contratos `StaleFallbackPolicy`,
  `AllImageCache.dispose()`, `ImageCacheManager.dispose()` e `l2Stats()`.
- **Compatibilidade mantida:** `stats()` continua disponível em toda a linha 1.x
  como alias deprecated de `l2Stats()`.
- **Persistência L2 nativa:** arquivos de blob usam namespace por container,
  temporary file, backup e marcador transacional durável.
- **Decode SVG:** o renderer padrão pré-valida o vetor antes do fade; um
  `svgBuilder` customizado continua dono do próprio pipeline.
- **Versões suportadas:** Dart `>=3.3.0 <4.0.0` e Flutter `>=3.19.0`.
- **Sem alterações:** não há endpoint HTTP, banco, fila ou enum de domínio.

---

### Sugestão de testes

**Cenário 1 — Aplicativo no SDK mínimo**
- **Dado que** o projeto usa Flutter 3.19.0 e Dart 3.3.0
- **Quando** resolver o pacote com as menores versões permitidas
- **Então** análise e todos os testes do pacote devem concluir sem erro

**Cenário 2 — Crash entre blob e metadata**
- **Dado que** a chave possui bytes e metadata A
- **Quando** bytes B do mesmo tamanho forem instalados e o processo parar antes
  do commit da nova metadata
- **Então** a próxima inicialização deve invalidar a geração ambígua e retornar miss

**Cenário 3 — Containers independentes**
- **Dado que** dois managers usam containers diferentes e a mesma chave lógica
- **Quando** cada manager persistir bytes distintos
- **Então** cada leitura deve retornar somente os bytes do próprio container

**Cenário 4 — Fallback stale seguro**
- **Dado que** existe uma entrada expirada
- **Quando** a atualização retornar 401 ou 403
- **Então** os bytes expirados não devem ser devolvidos

**Cenário 5 — Falha transitória**
- **Dado que** existe uma entrada expirada
- **Quando** a atualização falhar por timeout, transporte ou HTTP 5xx
- **Então** a política padrão deve permitir o retorno stale

**Cenário 6 — Lifecycle**
- **Dado que** `AllImageCache` já foi inicializado
- **Quando** ocorrer reinicialização seguida de `dispose()`
- **Então** o manager anterior, o cliente HTTP e o `all_box` devem ser fechados
  sem apagar os dados persistidos

**Cenário 7 — SVG padrão e customizado**
- **Dado que** o pacote está resolvido com `flutter_svg 2.0.0`
- **Quando** renderizar um SVG válido, um inválido e bytes tratados por
  `svgBuilder`
- **Então** o SVG válido deve aparecer após parse, o inválido deve autocorrigir
  o cache e o builder customizado não deve ser forçado pelo parser padrão

**Critérios de aceite**

- [ ] O manifesto publicado informa a versão `1.0.0`.
- [ ] Flutter 3.19.0 com dependências mínimas passa em análise e testes.
- [ ] Flutter stable passa em formato, análise e 168 testes.
- [ ] O exemplo passa em 3 testes e custom lint.
- [ ] O exemplo compila para Web e conclui o Wasm dry-run.
- [ ] `dart pub publish --dry-run` não apresenta warning além de working tree suja.
- [ ] O arquivo publicado não contém `.github`, `.release`, locks ou auditoria interna.

---

### Massa de teste

> 📋 Preencha com dados do ambiente antes de executar testes manuais.

| Campo | Valor |
|---|---|
| Flutter mínimo | `3.19.0` |
| Flutter stable | _(preencher)_ |
| Container A | _(preencher)_ |
| Container B | _(preencher)_ |
| URL que responde 200 | _(preencher)_ |
| URL que responde 401/403 | _(preencher)_ |
| URL que responde 5xx ou timeout | _(preencher)_ |
| SVG válido | _(preencher)_ |
| SVG inválido | _(preencher)_ |

---

### Riscos de regressão

> ⚠️ **Atenção:** a pré-validação do renderer SVG padrão adiciona uma etapa de
> decode antes da montagem; vale observar SVGs muito grandes em dispositivos
> modestos.

> ⚠️ **Atenção:** o namespace físico novo transforma entradas persistidas por
> versões anteriores em cold miss, sem migração automática de blobs legados.

> ⚠️ **Atenção:** consumidores que dependiam do fallback stale irrestrito agora
> precisam injetar uma política explícita para permitir erros não transitórios.
