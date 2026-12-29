import 'package:flutter_test/flutter_test.dart';
import 'package:mi_despensa_app/utils/validators.dart';

void main() {
  test('el teléfono es opcional, pero si se escribe tiene que serlo', () {
    String? check(String text) =>
        FormValidators.validateOptionalPhone(text, lang: 'es');
    for (final good in ['', '  ', '+41 44 555 01 23', '(044) 555-0123']) {
      expect(check(good), isNull, reason: good);
    }
    for (final bad in ['abc', '123', '044 555 ext 2', '++41445550123']) {
      expect(check(bad), isNotNull, reason: bad);
    }
  });
}
