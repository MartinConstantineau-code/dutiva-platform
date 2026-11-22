// What the HR app needs from the core. The real one is the Rust core over
// flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so every
// screen is checked in both languages and themes without the native library.
//
// Today that is the statutory estimates (the core's `hr` module, ADR-0019):
// pure rules, no store, so they work before sign-in and offline. People,
// cases and the rest join when the core syncs HR's workspace.

import 'package:dutiva_bridge/dutiva_bridge.dart';

export 'package:dutiva_bridge/dutiva_bridge.dart'
    show Failure, FailureKind, HrOvertimePay, HrTerminationPay;

/// HR's jurisdictions, as the core's codes (its fact sheet: three, no more).
enum Jurisdiction {
  ontario('ON'),
  quebec('QC'),
  federal('FED');

  const Jurisdiction(this.code);
  final String code;
}

abstract interface class CorePort {
  /// Statutory termination pay in lieu of notice; null where the
  /// jurisdiction is not encoded (the app hedges, never shows zero).
  /// Throws a [Failure] (`invalidAmount`) for a salary that is not a
  /// positive amount.
  HrTerminationPay? terminationPay(Jurisdiction j, int completedMonths, String annualSalary);

  /// One week's statutory overtime pay; null where not encoded.
  HrOvertimePay? overtimePay(Jurisdiction j, String hoursWorked, String hourlyRate);
}

/// The real core.
class BridgeCore implements CorePort {
  const BridgeCore();

  @override
  HrTerminationPay? terminationPay(Jurisdiction j, int completedMonths, String annualSalary) =>
      hrTerminationPay(
        jurisdiction: j.code,
        completedMonths: completedMonths,
        annualSalary: annualSalary,
      );

  @override
  HrOvertimePay? overtimePay(Jurisdiction j, String hoursWorked, String hourlyRate) =>
      hrOvertimePay(jurisdiction: j.code, hoursWorked: hoursWorked, hourlyRate: hourlyRate);
}
