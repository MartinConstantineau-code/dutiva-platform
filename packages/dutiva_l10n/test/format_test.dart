import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter_test/flutter_test.dart';

const nb = ' ';

void main() {
  group('formatMoney: currency is never a bare dollar sign', () {
    test('English', () {
      expect(formatMoney('1234.5', 'CAD', french: false), r'CA$1,234.50');
      expect(formatMoney('1234567.89', 'CAD', french: false), r'CA$1,234,567.89');
      expect(formatMoney('0', 'CAD', french: false), r'CA$0.00');
      expect(formatMoney('-20.5', 'CAD', french: false), '−CA\$20.50');
      expect(formatMoney('1234.5', 'USD', french: false), r'US$1,234.50');
      expect(formatMoney('1234.5', 'EUR', french: false), 'EUR${nb}1,234.50');
    });

    test('French', () {
      expect(formatMoney('1234.5', 'CAD', french: true), '1${nb}234,50$nb\$${nb}CA');
      expect(formatMoney('999', 'CAD', french: true), '999,00$nb\$${nb}CA');
      expect(formatMoney('-20.5', 'CAD', french: true), '−20,50$nb\$${nb}CA');
      expect(formatMoney('1234.5', 'USD', french: true), '1${nb}234,50$nb\$${nb}US');
      expect(formatMoney('1234.5', 'EUR', french: true), '1${nb}234,50${nb}EUR');
    });

    test('exact decimals are never rounded through a double', () {
      expect(
        formatMoney('9007199254740993.10', 'CAD', french: false),
        r'CA$9,007,199,254,740,993.10',
      );
    });
  });

  test('formatWhen gives a short local date in each language', () {
    final en = formatWhen('2026-11-08T12:00:00Z', french: false);
    final fr = formatWhen('2026-11-08T12:00:00Z', french: true);
    expect(en, contains('2026'));
    expect(en, startsWith('Nov'));
    expect(fr, contains('nov.'));
    expect(formatWhen('not a date', french: false), '');
  });

  test('formatMonth names the local month in each language', () {
    expect(formatMonth('2026-11-15T12:00:00Z', french: false), 'November 2026');
    expect(formatMonth('2026-02-15T12:00:00Z', french: true), 'février 2026');
    expect(formatMonth('nope', french: true), '');
  });
}
