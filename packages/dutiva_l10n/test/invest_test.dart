import 'dart:io';

import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every pair the catalogue ships, with where it came from.
Map<String, Msg> allPairs() => {
  for (final MapEntry(:key, :value) in investStatus.entries) 'status.$key': value,
  for (final MapEntry(:key, :value) in investErrors.entries) 'errors.$key': value,
  for (final MapEntry(:key, :value) in InvestTally.warnings.entries) 'warnings.$key': value,
  'errors.generic': investGenericError,
  'warnings.generic': InvestTally.genericWarning,
  ...commonPairs,
};

/// [InvestCommon] has no reflection; these are the entries a holder reads in
/// the native app today, plus the legal lines. The source-scan test below
/// covers the rest of the file.
const commonPairs = {
  'common.appName': InvestCommon.appName,
  'common.signInTitle': InvestCommon.signInTitle,
  'common.signInBody': InvestCommon.signInBody,
  'common.codeSentTo': InvestCommon.codeSentTo,
  'common.changeEmail': InvestCommon.changeEmail,
  'common.disclaimer': InvestCommon.disclaimer,
  'common.cancel': InvestCommon.cancel,
  'common.signOut': InvestCommon.signOut,
};

/// The `Msg('en', 'fr')` literals in Dart source, unescaped.
List<(String, String)> msgPairsIn(String source) {
  const lit = r"'((?:[^'\\]|\\.)*)'";
  String unescape(String s) =>
      s.replaceAll(r"\'", "'").replaceAll(r'\$', r'$').replaceAll(r'\n', '\n');
  return [
    for (final m in RegExp('Msg\\(\\s*$lit,\\s*$lit,?\\s*\\)').allMatches(source))
      (unescape(m.group(1)!), unescape(m.group(2)!)),
  ];
}

Set<String> placeholders(String s) =>
    RegExp(r'\{(\w+)\}').allMatches(s).map((m) => m.group(1)!).toSet();

void main() {
  test('every pair has both languages and the same placeholders', () {
    for (final MapEntry(key: where, value: m) in allPairs().entries) {
      expect(m.en.trim(), isNotEmpty, reason: '$where en');
      expect(m.fr.trim(), isNotEmpty, reason: '$where fr');
      expect(placeholders(m.fr), placeholders(m.en), reason: '$where placeholders');
    }
  });

  test('no pair shows a retired word', () {
    final hits = <String>{};
    for (final MapEntry(key: where, value: m) in allPairs().entries) {
      if (bannedIn(m.en, french: false).isNotEmpty || bannedIn(m.fr, french: true).isNotEmpty) {
        hits.add(where);
      }
    }
    expect(hits, <String>{});
  });

  test('every string in the common catalogue passes the same checks', () {
    final pairs = msgPairsIn(File('lib/src/invest/common.dart').readAsStringSync());
    expect(pairs, hasLength(127)); // the web catalogue's `common`, entry for entry
    for (final (en, fr) in pairs) {
      expect(placeholders(fr), placeholders(en), reason: en);
      expect(bannedIn(en, french: false), isEmpty, reason: en);
      expect(bannedIn(fr, french: true), isEmpty, reason: fr);
    }
  });

  test('the Charter builder strings pass the same checks', () {
    final pairs = msgPairsIn(File('lib/src/invest/charter_builder.dart').readAsStringSync());
    // The web's articles (290), lint lines (54), the builder's and the
    // review's own (54), and what each answer becomes (31).
    expect(pairs, hasLength(290 + 54 + 54 + 31));
    for (final (en, fr) in pairs) {
      expect(placeholders(fr), placeholders(en), reason: en);
      expect(bannedIn(en, french: false), isEmpty, reason: en);
      expect(bannedIn(fr, french: true), isEmpty, reason: fr);
    }
  });

  test('the headline strings pass the same checks', () {
    final pairs = msgPairsIn(File('lib/src/invest/news.dart').readAsStringSync());
    expect(pairs, hasLength(16));
    for (final (en, fr) in pairs) {
      expect(placeholders(fr), placeholders(en), reason: en);
      expect(bannedIn(en, french: false), isEmpty, reason: en);
      expect(bannedIn(fr, french: true), isEmpty, reason: fr);
    }
  });

  test('the memory strings pass the same checks', () {
    final pairs = msgPairsIn(File('lib/src/invest/memories.dart').readAsStringSync());
    expect(pairs, hasLength(14));
    for (final (en, fr) in pairs) {
      expect(placeholders(fr), placeholders(en), reason: en);
      expect(bannedIn(en, french: false), isEmpty, reason: en);
      expect(bannedIn(fr, french: true), isEmpty, reason: fr);
    }
  });

  test('the native ledger strings pass the same checks', () {
    final pairs = msgPairsIn(File('lib/src/invest/ledger.dart').readAsStringSync());
    expect(pairs, hasLength(14));
    for (final (en, fr) in pairs) {
      expect(placeholders(fr), placeholders(en), reason: en);
      expect(bannedIn(en, french: false), isEmpty, reason: en);
      expect(bannedIn(fr, french: true), isEmpty, reason: fr);
    }
  });

  test('a count reads in the singular where each language wants it', () {
    String accounts(int n, {required bool french}) => plural(
      n,
      InvestLedger.accountsOne,
      InvestLedger.accounts,
    ).forLanguage(french ? 'fr' : 'en').replaceAll('{count}', '$n');
    expect(accounts(1, french: false), '1 account');
    expect(accounts(0, french: false), '0 accounts');
    expect(accounts(0, french: true), '0 compte');
    expect(accounts(2, french: true), '2 comptes');
  });

  test('the vocabulary catches the words it is meant to catch', () {
    expect(bannedIn('Thesis broken', french: false), hasLength(2));
    expect(bannedIn('Nouvelle thèse', french: true), hasLength(1));
    expect(bannedIn('bookmark this', french: false), isEmpty);
    expect(bannedIn('your book', french: false).single.say, 'portfolio');
  });

  test('the standing disclaimer carries the facts the product must state', () {
    // Invest docs/FACTS.md: these phrases MUST_APPEAR.
    final d = InvestCommon.disclaimer.en;
    expect(d, contains('not investment advice'));
    expect(d, contains('not a registered dealer or adviser'));
    expect(d.toLowerCase(), contains('informational and educational'));
  });

  test('server codes map to sentences, through aliases, never raw text', () {
    expect(investErrorMessage('overdraft'), investErrors['overdraft']);
    expect(investErrorMessage('otp_expired'), investErrors['code_invalid']);
    expect(investErrorMessage('otp_disabled'), investErrors['invite_only']);
    expect(investErrorMessage('over_email_send_rate_limit'), investErrors['rate_limited']);
    expect(investErrorMessage('PGRST301'), investErrors['unauthorized']);
    expect(investErrorMessage('incomplete_thesis'), investErrors['incomplete']);
    expect(investErrorMessage('invalid_quantity'), investErrors['invalid_quantity']);
    expect(investErrorMessage('invalid_price'), investErrors['invalid_price']);
    expect(investErrorMessage('limit_price_required'), investErrors['limit_price_required']);
    expect(
      investErrorMessage('realized_export_too_large'),
      investErrors['realized_export_too_large'],
    );
    expect(investErrorMessage('fx_unavailable'), investErrors['fx_unavailable']);
    expect(investErrorMessage('fill_currency_mismatch'), investErrors['fill_currency_mismatch']);
    expect(investErrorMessage('fill_currency_unknown'), investErrors['fill_currency_unknown']);
    expect(investErrors['invalid_quantity']!.fr, isNot(investErrors['invalid_quantity']!.en));
    expect(investErrors['realized_export_too_large']!.fr, isNotEmpty);
    expect(investErrors['fx_unavailable']!.fr, isNotEmpty);
    expect(investErrors['fill_currency_mismatch']!.fr, isNotEmpty);
    expect(investErrors['fill_currency_unknown']!.fr, isNotEmpty);
    expect(investErrorMessage('a server said something odd'), investGenericError);
    expect(investErrorMessage(null), investGenericError);
  });

  test('Tally warning codes map to sentences without their diagnostic detail', () {
    expect(
      investWarningMessage('too_many_attachments'),
      InvestTally.warnings['too_many_attachments'],
    );
    expect(
      investWarningMessage('unverified_number:100'),
      InvestTally.warnings['unverified_number'],
    );
    expect(
      investWarningMessage('vision_rows_dropped:2'),
      InvestTally.warnings['vision_rows_dropped'],
    );
    expect(investWarningMessage('something_new:detail'), InvestTally.genericWarning);
    expect(investWarningMessage(null), InvestTally.genericWarning);
  });

  test('the extraction review rows keep the same placeholders in both languages', () {
    for (final m in [
      InvestTally.extractionRowCost,
      InvestTally.extractionRowNoCost,
      InvestTally.extractionMore,
    ]) {
      expect(m.en.trim(), isNotEmpty);
      expect(m.fr.trim(), isNotEmpty);
      expect(placeholders(m.fr), placeholders(m.en));
    }
  });

  test('status words, and unknown statuses as themselves', () {
    expect(statusLabel('deposit'), const Msg('Deposit', 'Dépôt'));
    expect(statusLabel('external'), const Msg('External', 'Externe'));
    expect(statusLabel('brand_new'), const Msg('brand_new', 'brand_new'));
  });

  test('plural: English singular only at 1, French below 2', () {
    const one = Msg('{n} entry', '{n} mouvement');
    const other = Msg('{n} entries', '{n} mouvements');
    expect(plural(0, one, other), const Msg('{n} entries', '{n} mouvement'));
    expect(plural(1, one, other), one);
    expect(plural(2, one, other), other);
  });
}
