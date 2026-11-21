// Money and time, formatted the same way in every Dutiva app. Amounts
// arrive as exact decimal strings from the core and are formatted as text:
// never parsed into a double.
//
// The money rules are Invest's (docs/BRAND.md, src/i18n/format.ts): a
// currency is never a bare `$`, because a CAD and USD portfolio cannot
// tell CA$ from US$ by the glyph.

/// No-break space: French groups thousands with it, as fr-CA does, and it
/// keeps a currency marker on the same line as its amount.
const _nbsp = ' ';

/// `1234.5` → en `CA$1,234.50` / `US$1,234.50` / `EUR 1,234.50`;
/// fr `1 234,50 $ CA` / `1 234,50 $ US` / `1 234,50 EUR`.
/// A negative amount takes a true minus sign: `−CA$20.50`.
String formatMoney(String amount, String currency, {required bool french}) {
  final negative = amount.startsWith('-');
  final digits = negative ? amount.substring(1) : amount;
  final parts = digits.split('.');
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac = (parts.length > 1 ? parts[1] : '').padRight(2, '0').substring(0, 2);

  final sep = french ? _nbsp : ',';
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(sep);
    grouped.write(whole[i]);
  }
  final number = '$grouped${french ? ',' : '.'}$frac';
  final sign = negative ? '−' : '';
  if (french) {
    final marker = switch (currency) {
      'CAD' => '\$${_nbsp}CA',
      'USD' => '\$${_nbsp}US',
      _ => currency,
    };
    return '$sign$number$_nbsp$marker';
  }
  final marker = switch (currency) {
    'CAD' => 'CA\$',
    'USD' => 'US\$',
    _ => '$currency$_nbsp',
  };
  return '$sign$marker$number';
}

/// An unsigned percent the core already rounded (`2.3`): en `2.3%`, fr
/// `2,3 %` with the narrow no-break space fr-CA sets before `%` (the web
/// app's `formatPct`).
String formatPct(String pct, {required bool french}) =>
    french ? '${pct.replaceAll('.', ',')} %' : '$pct%';

/// A calendar day from `YYYY-MM-DD`: `Oct 22, 2026` / `22 oct. 2026` (the
/// web app's `formatDay`), read as the date it names, never shifted by a
/// time zone; the input itself when it does not parse.
String formatDay(String day, {required bool french}) {
  final t = DateTime.tryParse(day);
  if (t == null) return day;
  const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const fr = [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
  ];
  return french
      ? '${t.day} ${fr[t.month - 1]} ${t.year}'
      : '${en[t.month - 1]} ${t.day}, ${t.year}';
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

/// A short local date and time from an RFC 3339 string:
/// `Nov 10, 2026, 15:03` / `10 nov. 2026, 15 h 03`, or '' when it does not
/// parse.
String formatWhen(String rfc3339, {required bool french}) {
  final t = DateTime.tryParse(rfc3339)?.toLocal();
  if (t == null) return '';
  const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const fr = [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
  ];
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return french
      ? '${t.day} ${fr[t.month - 1]} ${t.year}, $hh h $mm'
      : '${en[t.month - 1]} ${t.day}, ${t.year}, $hh:$mm';
}
