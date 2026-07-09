import 'package:all_image_cache/src/data/data.dart';
import 'package:all_image_cache/src/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AllValidationsKeyGenerator', () {
    test('mesma fonte gera sempre a mesma chave', () {
      final gen = AllValidationsKeyGenerator();
      const source = NetworkImageSource('https://x.com/a.png');
      expect(gen.generate(source), gen.generate(source));
    });

    test('fontes diferentes geram chaves diferentes', () {
      final gen = AllValidationsKeyGenerator();
      const a = NetworkImageSource('https://x.com/a.png');
      const b = NetworkImageSource('https://x.com/b.png');
      expect(gen.generate(a), isNot(equals(gen.generate(b))));
    });

    test(
      'mesma URL gera a mesma chave entre instâncias diferentes do gerador',
      () {
        const source = NetworkImageSource('https://x.com/a.png');
        expect(
          AllValidationsKeyGenerator().generate(source),
          AllValidationsKeyGenerator().generate(source),
        );
      },
    );

    test('a chave é um UUID (formato com hífens, 36 caracteres)', () {
      final gen = AllValidationsKeyGenerator();
      const source = NetworkImageSource('https://x.com/a.png');
      final key = gen.generate(source);

      expect(key.length, 36);
      expect(
        key,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
          ),
        ),
      );
    });

    test('namespace customizado muda a chave gerada', () {
      const source = NetworkImageSource('https://x.com/a.png');
      final defaultKey = AllValidationsKeyGenerator().generate(source);
      final customKey = AllValidationsKeyGenerator(
        namespace: '11111111-1111-1111-1111-111111111111',
      ).generate(source);

      expect(defaultKey, isNot(equals(customKey)));
    });
  });
}
