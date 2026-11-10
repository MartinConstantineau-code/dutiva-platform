// Money and time formatting. Amounts arrive as exact decimal strings from
// the core and are formatted as text: never parsed into a double.

/// `1234.5` → en-CA `$1,234.50`, fr-CA `1 234,50 $`. Other currencies carry
/// their code: `1,234.50 USD` / `1 234,50 USD`.
String formatMoney(String amount, String currency, {required bool french}) {
  final negative = amount.startsWith('-');
  final digits = negative ? amount.substring(1) : amount;
  final parts = digits.split('.');
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac = (parts.length > 1 ? parts[1] : '').padRight(2, '0').substring(0, 2);

  final sep = french ? ' ' : ',';
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(sep);
    grouped.write(whole[i]);
  }
  final number = '$grouped${french ? ',' : '.'}$frac';
  final sign = negative ? '−' : '';
  if (currency == 'CAD') {
    return french ? '$sign$number \$' : '$sign\$$number';
  }
  return '$sign$number $currency';
}

/// The local month of an RFC 3339 time as `November 2026` /
/// `novembre 2026`, or '' when it does not parse.
String formatMonth(String rfc3339, {required bool french}) {
  final t = DateTime.tryParse(rfc3339)?.toLocal();
  if (t == null) return '';
  const en = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  const fr = [
    'janvier', 'février', 'mars', 'avril', 'mai', 'juin', //
    'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
  ];
  return '${(french ? fr : en)[t.month - 1]} ${t.year}';
}

/// A short local date and time from an RFC 3339 string.
String formatWhen(String rfc3339, {required bool french}) {
  final t = DateTime.tryParse(rfc3339)?.toLocal();
  if (t == null) return '';
  const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const fr = [
    'janv.',
    'févr.',
    'mars',
    'avr.',
    'mai',
    'juin',
    'juil.',
    'août',
    'sept.',
    'oct.',
    'nov.',
    'déc.',
  ];
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return french
      ? '${t.day} ${fr[t.month - 1]} ${t.year}, $hh h $mm'
      : '${en[t.month - 1]} ${t.day}, ${t.year}, $hh:$mm';
}
