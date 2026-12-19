import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/features/expenses/domain/money.dart';

import 'package:house_expenses/core/currency.dart';

void main() {
  test('new Syrian pounds use hundredths and are easy to find', () {
    final currency = Currency.fromCode('SYP');
    expect(currency, Currency.syrian);
    for (final query in ['سوريا', 'الليرة السورية', 'ل.س', 'syp', 'syria']) {
      expect(currency.matches(query), isTrue, reason: query);
    }
    expect(parseMinorUnits('١٫٢٥', currency), 125);
    expect(decimalAmount(125, currency), '1.25');
    expect(parseMinorUnits('1.251', currency), isNull);
  });

  test('all currencies support search, exact precision and legacy houses', () {
    expect(Currency.values.length, 11);
    expect(Currency.fromCode(null), Currency.turkish);
    expect(Currency.emirates.matches('الامارات'), isTrue);
    expect(Currency.dollar.matches(r'$'), isTrue);
    expect(Currency.oman.matches('ريال عماني'), isTrue);
    for (final c in Currency.values) {
      expect(c.matches(c.code.toLowerCase()), isTrue);
      final three = {'JOD', 'KWD', 'BHD', 'OMR'}.contains(c.code);
      expect(parseMinorUnits('١٫٢٣٤', c), three ? 1234 : null);
      expect(decimalAmount(1, c), three ? '0.001' : '0.01');
      expect(parseMinorUnits('9999999999999999.999', c), isNull);
    }
  });
  test('reads Arabic, Persian and Latin digits without floating point', () {
    for (final text in ['١٢٫٣', '۱۲,۳۰', ' 12.30 ', '١٢،٣٠']) {
      expect(parseMinorUnits(text), 1230);
    }
    expect(parseMinorUnits('0.01'), 1);
    expect(parseMinorUnits('10'), 1000);
    expect(decimalAmount(-101), '-1.01');
    expect(decimalAmount(5), '0.05');
  });

  test('rejects zero, ambiguous separators, precision loss and overflow', () {
    for (final text in [
      '',
      '0',
      '٠٫٠٠',
      '-9',
      '1,000',
      '1.2.3',
      '1e5',
      '99999999999999999999',
    ]) {
      expect(parseMinorUnits(text), isNull, reason: text);
    }
  });
}
