import 'package:all_box/all_box.dart';

import 'box_port.dart';

/// Adapter real sobre o `all_box`: implementa [BoxPort] delegando pra API
/// de verdade da lib. Guarda só METADADOS (registros pequenos e
/// JSON-encodáveis: tamanho, timestamps, etag) — nunca os bytes da imagem.
///
/// Por quê separar bytes de metadado (e não simplesmente jogar tudo no
/// `all_box`): o `all_box` carrega o container inteiro em memória no
/// `init()` e persiste como um único arquivo JSON. Ótimo pra configurações,
/// flags, contadores — péssimo pra um cache de imagens, onde só as
/// metadatas (pequenas) valem a pena ficar nesse formato; os bytes (que
/// podem somar dezenas/centenas de MB) vão direto pro sistema de arquivos
/// via [FileBytesStorage], como qualquer cache de imagem faz.
///
/// Usa `write()` (otimista, debounced) em vez de `writeAndFlush()`: é o
/// caminho rápido recomendado pelo próprio all_box, e metadado de cache não
/// exige durabilidade imediata — na pior hipótese de crash entre o write e
/// o flush (~100ms debounced), perde-se uma entrada de índice e a imagem é
/// rebaixada de novo. Não é perda de dado do usuário, é cache.
class AllBoxMetadataPort implements BoxPort<Map<String, dynamic>> {
  AllBoxMetadataPort(this._box);

  final AllBox _box;

  @override
  Future<Map<String, dynamic>?> get(String key) async {
    return _box.read<Map<String, dynamic>>(key);
  }

  @override
  Future<void> put(String key, Map<String, dynamic> value) async {
    _box.write(key, value);
  }

  @override
  Future<void> delete(String key) async {
    _box.remove(key);
  }

  @override
  Future<void> clear() async {
    _box.erase();
  }

  @override
  Future<List<String>> keys() async {
    return _box.getKeys().toList();
  }
}
