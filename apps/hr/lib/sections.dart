// Scanning structure shared with every app in `dutiva_access` (ADR-0038).
// Kept as HR's import point so screens do not each depend on the package's
// name.

export 'package:dutiva_access/dutiva_access.dart'
    show CappedList, CappedWrap, Disclosure, MeasureBar, SectionLabel;
