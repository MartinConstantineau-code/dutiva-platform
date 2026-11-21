// An amount as the steadying rules allow it today (ADR-0013): formatted
// money, or "Amount hidden" when the core says to hide amounts.

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'book.dart';
import 'strings.dart';

String shownMoney(BuildContext context, Book book, String amount, String currency) =>
    book.amountsHidden
    ? context.t(S.amountHidden)
    : formatMoney(amount, currency, french: context.isFrench);
