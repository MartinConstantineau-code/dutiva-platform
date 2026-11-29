// Money, formatted as every Dutiva app formats it: a port of the platform's
// `formatMoney` (packages/dutiva_l10n/lib/src/format.dart). A currency is never
// a bare `$`. Amounts are exact decimal strings, never doubles.

/// No-break space: French groups thousands with it, and it keeps the
/// currency marker on the same line as its amount (as the platform does).
const nbsp = ' ';

/// `24` → en `CA$24.00`, fr `24,00 $ CA`. With [wholeDollars], an amount
/// with no cents drops them: `CA$24`, `24 $ CA` (a "from" price in a
/// sentence; price tables keep the cents).
String formatMoney(
  String amount,
  String currency, {
  required bool french,
  bool wholeDollars = false,
}) {
  final negative = amount.startsWith('-');
  final digits = negative ? amount.substring(1) : amount;
  final parts = digits.split('.');
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac = (parts.length > 1 ? parts[1] : '').padRight(2, '0').substring(0, 2);

  final sep = french ? nbsp : ',';
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(sep);
    grouped.write(whole[i]);
  }
  final number = wholeDollars && frac == '00' ? '$grouped' : '$grouped${french ? ',' : '.'}$frac';
  final sign = negative ? '−' : '';
  if (french) {
    final marker = switch (currency) {
      'CAD' => '\$${nbsp}CA',
      'USD' => '\$${nbsp}US',
      _ => currency,
    };
    return '$sign$number$nbsp$marker';
  }
  final marker = switch (currency) {
    'CAD' => 'CA\$',
    'USD' => 'US\$',
    _ => '$currency$nbsp',
  };
  return '$sign$marker$number';
}
