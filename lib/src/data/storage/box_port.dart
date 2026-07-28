/// Porta de armazenamento de METADADOS (nunca dos bytes da imagem — ver
/// [AllBoxImageCacheStore]). A implementação de produção é
/// [AllBoxMetadataPort], que delega pro `all_box` de verdade; esta
/// abstração existe pra que a engine e o store nunca precisem importar
/// `all_box` diretamente.
///
/// [T] é o tipo do valor guardado; usamos `Map<String, dynamic>` (ver
/// [AllBoxImageCacheStore]) por ser um registro pequeno e JSON-encodável —
/// exatamente o que o `all_box` foi desenhado pra guardar bem.
abstract interface class BoxPort<T> {
  Future<T?> get(String key);

  Future<void> put(String key, T value);

  Future<void> delete(String key);

  Future<void> clear();

  Future<List<String>> keys();
}

/// Optional fast path for metadata updates that do not change entry identity
/// or byte integrity, such as LRU touch timestamps.
abstract interface class OptimisticBoxPort<T> implements BoxPort<T> {
  Future<void> putOptimistic(String key, T value);
}

/// Implementação em memória de [BoxPort] — não persiste entre execuções.
/// Útil em dois cenários: testes (sem precisar de `all_box` real) e como
/// default seguro caso a lib seja usada sem persistência configurada.
class InMemoryBoxPort<T> implements BoxPort<T> {
  final Map<String, T> _data = <String, T>{};

  @override
  Future<T?> get(String key) async => _data[key];

  @override
  Future<void> put(String key, T value) async => _data[key] = value;

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<void> clear() async => _data.clear();

  @override
  Future<List<String>> keys() async => _data.keys.toList(growable: false);
}
