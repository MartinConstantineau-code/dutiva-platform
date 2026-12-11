// Scanning structure is shared with every app in `dutiva_access`
// (ADR-0038). This file keeps Invest's small count helpers beside the
// re-export so existing screens read one local import.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';

export 'package:dutiva_access/dutiva_access.dart'
    show CappedList, CappedWrap, Disclosure, MeasureBar, SectionLabel;

/// The count a scan section may show. In hide-counts mode the number is
/// absent, as that preference promises, while the section still scans.
int? scanCount(BuildContext context, int count) =>
    AccessScope.of(context).hideCounts ? null : count;

/// A capped list's opening words, counted unless numbers are hidden.
String cappedShowAll(BuildContext context, int count) => AccessScope.of(context).hideCounts
    ? context.t(S.showAll)
    : context.tf(S.showAllItems, {'n': '$count'});
