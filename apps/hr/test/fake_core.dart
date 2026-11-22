// An in-memory stand-in for the core, so every screen runs without the
// native library. The rules themselves are tested in Rust (`hr.rs`); this
// answers the cases the widget tests type, and records what it was asked.

import 'package:dutiva_hr/core_port.dart';

class FakeCore implements CorePort {
  final asked = <String>[];

  @override
  HrTerminationPay? terminationPay(Jurisdiction j, int completedMonths, String annualSalary) {
    asked.add('notice ${j.code} $completedMonths $annualSalary');
    if (annualSalary.trim().isEmpty || annualSalary.contains('-')) {
      throw const Failure(kind: FailureKind.invalidAmount, code: '');
    }
    if (j != Jurisdiction.ontario) return null;
    return switch (completedMonths) {
      72 => const HrTerminationPay(weeks: 6, weeklyWage: '1200.00', pay: '7200.00'),
      6 => const HrTerminationPay(weeks: 1, weeklyWage: '1200.00', pay: '1200.00'),
      _ => const HrTerminationPay(weeks: 0, weeklyWage: '1200.00', pay: '0.00'),
    };
  }

  @override
  HrOvertimePay? overtimePay(Jurisdiction j, String hoursWorked, String hourlyRate) {
    asked.add('overtime ${j.code} $hoursWorked $hourlyRate');
    if (hourlyRate.trim().isEmpty || hoursWorked.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidAmount, code: '');
    }
    if (j != Jurisdiction.ontario) return null;
    return const HrOvertimePay(hours: '6', threshold: '44', rate: '33.00', pay: '198.00');
  }
}
