// The short first-run wizard: appearance, one real account, optional starter
// buckets and optional monthly income. Every money fact shown here is a
// member-reviewed choice; skipping creates nothing.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'operation.dart';
import 'ui.dart';
import 'workspace.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.prefs, required this.workspace});

  final Prefs prefs;
  final Workspace workspace;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _StarterBucket {
  const _StarterBucket({
    required this.name,
    required this.iconKey,
    required this.colorKey,
    required this.defaultLimit,
  });

  final Msg name;
  final String iconKey;
  final String colorKey;
  final String defaultLimit;
}

const _starterBuckets = [
  _StarterBucket(
    name: EconomieCommon.bucketEssentials,
    iconKey: 'home',
    colorKey: 'sage',
    defaultLimit: '1100.00',
  ),
  _StarterBucket(
    name: EconomieCommon.bucketGroceries,
    iconKey: 'groceries',
    colorKey: 'honey',
    defaultLimit: '450.00',
  ),
  _StarterBucket(
    name: EconomieCommon.bucketFun,
    iconKey: 'sparkles',
    colorKey: 'lavender',
    defaultLimit: '200.00',
  ),
  _StarterBucket(
    name: EconomieCommon.bucketHealth,
    iconKey: 'heart',
    colorKey: 'terracotta',
    defaultLimit: '150.00',
  ),
  _StarterBucket(
    name: EconomieCommon.bucketBuffer,
    iconKey: 'umbrella',
    colorKey: 'sage',
    defaultLimit: '200.00',
  ),
];

class _SetupScreenState extends State<SetupScreen> {
  final _accountName = TextEditingController();
  final _openingBalance = TextEditingController();
  final _creditLimit = TextEditingController();
  final _incomeAmount = TextEditingController();
  final _incomeDay = TextEditingController();
  late final Map<_StarterBucket, bool> _selected = {
    for (final bucket in _starterBuckets) bucket: true,
  };
  late final Map<_StarterBucket, TextEditingController> _limits = {
    for (final bucket in _starterBuckets) bucket: TextEditingController(text: bucket.defaultLimit),
  };

  int _step = 0;
  AccountType _type = AccountType.chequing;
  bool _busy = false;
  String? _error;
  int? _operationNowMs;

  @override
  void dispose() {
    for (final controller in [
      _accountName,
      _openingBalance,
      _creditLimit,
      _incomeAmount,
      _incomeDay,
      ..._limits.values,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  int get _nowMs => DateTime.now().millisecondsSinceEpoch;

  Future<int?> _signedAmount(String text) async {
    try {
      return await widget.workspace.core.parseSignedAmountMinor(text.trim(), 2);
    } on Object {
      return null;
    }
  }

  Future<int?> _nonnegativeAmount(String text) async {
    try {
      return await widget.workspace.core.parseNonnegativeAmountMinor(text.trim(), 2);
    } on Object {
      return null;
    }
  }

  Future<int?> _positiveAmount(String text) async {
    try {
      return await widget.workspace.core.parseAmountMinor(text.trim(), 2);
    } on Object {
      return null;
    }
  }

  Future<bool> _accountValid() async {
    if (_accountName.text.trim().isEmpty) return false;
    if (await _signedAmount(_openingBalance.text) == null) return false;
    if (_type == AccountType.creditCard && _creditLimit.text.trim().isNotEmpty) {
      return await _nonnegativeAmount(_creditLimit.text) != null;
    }
    return true;
  }

  Future<void> _continue() async {
    if (_step == 1 && !await _accountValid()) {
      final message = _accountName.text.trim().isEmpty
          ? EconomieCommon.invalidAccountName
          : EconomieCommon.invalidAmount;
      setState(() => _error = context.t(message));
      return;
    }
    setState(() {
      _error = null;
      _step += 1;
    });
  }

  Future<void> _finish() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final bucketNames = {for (final bucket in _starterBuckets) bucket: context.t(bucket.name)};
    final incomeTitle = context.t(EconomieCommon.defaultIncomeTitle);
    final invalidAccountNameText = context.t(EconomieCommon.invalidAccountName);
    final invalidAmountText = context.t(EconomieCommon.invalidAmount);
    final invalidDayText = context.t(EconomieCommon.invalidDay);
    final timezoneUnavailableText = context.t(EconomieCommon.timezoneUnavailable);
    final setupFailedText = context.t(EconomieCommon.setupFailed);
    try {
      final timezone = await widget.workspace.core.deviceTimezone();
      if (timezone == null || timezone.isEmpty) {
        setState(() => _error = timezoneUnavailableText);
        return;
      }
      final opening = await _signedAmount(_openingBalance.text);
      if (_accountName.text.trim().isEmpty) {
        setState(() => _error = invalidAccountNameText);
        return;
      }
      if (opening == null) {
        setState(() => _error = invalidAmountText);
        return;
      }
      var creditLimit = 0;
      if (_type == AccountType.creditCard && _creditLimit.text.trim().isNotEmpty) {
        creditLimit = await _nonnegativeAmount(_creditLimit.text) ?? -1;
        if (creditLimit < 0) {
          setState(() => _error = invalidAmountText);
          return;
        }
      }

      final bucketLimits = <_StarterBucket, int?>{};
      for (final bucket in _starterBuckets) {
        if (_selected[bucket] != true) continue;
        final limitText = _limits[bucket]!.text.trim();
        if (limitText.isEmpty) {
          bucketLimits[bucket] = null;
          continue;
        }
        final limit = await _nonnegativeAmount(limitText);
        if (limit == null) {
          setState(() => _error = invalidAmountText);
          return;
        }
        bucketLimits[bucket] = limit;
      }

      int? incomeAmountMinor;
      int? incomeDayOfMonth;
      if (_incomeAmount.text.trim().isNotEmpty) {
        incomeAmountMinor = await _positiveAmount(_incomeAmount.text);
        incomeDayOfMonth = int.tryParse(_incomeDay.text.trim());
        if (incomeAmountMinor == null) {
          setState(() => _error = invalidAmountText);
          return;
        }
        if (incomeDayOfMonth == null || incomeDayOfMonth < 1 || incomeDayOfMonth > 31) {
          setState(() => _error = invalidDayText);
          return;
        }
      }

      final now = _operationNowMs ??= _nowMs;
      final accountOperationId = stableOperationId(
        'account|${_accountName.text.trim()}|${_type.name}|$opening|$creditLimit|CAD|$now|$timezone',
      );
      final accountId = await widget.workspace.core.createAccount(
        NewAccount(
          operationId: accountOperationId,
          name: _accountName.text.trim(),
          accountType: _type,
          currency: 'CAD',
          openingBalanceMinor: opening,
          creditLimitMinor: creditLimit,
          nowMs: now,
          timezone: timezone,
        ),
      );

      final currentDate = await widget.workspace.core.civilDate(now, timezone);
      final currentMonth = currentDate.substring(0, 7);
      for (final bucket in _starterBuckets) {
        if (_selected[bucket] != true) continue;
        final categoryOperationId = stableOperationId(
          'category|${bucket.iconKey}|${bucketNames[bucket]!}|CAD|$now',
        );
        final categoryId = await widget.workspace.core.createCategory(
          NewCategory(
            operationId: categoryOperationId,
            name: bucketNames[bucket]!,
            iconKey: bucket.iconKey,
            colorKey: bucket.colorKey,
            currency: 'CAD',
            nowMs: now,
          ),
        );
        final limit = bucketLimits[bucket];
        if (limit == null) continue;
        await widget.workspace.core.setBudgetAllocation(
          SetBudgetAllocation(
            operationId: stableOperationId(
              'allocation|$categoryOperationId|$currentMonth|$limit|$now',
            ),
            categoryId: categoryId,
            effectiveMonth: currentMonth,
            limitMinor: limit,
            nowMs: now,
          ),
        );
      }

      if (incomeAmountMinor case final amount?) {
        final day = incomeDayOfMonth!;
        final nextDueOn = await widget.workspace.core.nextMonthlyDueOn(now, timezone, day);
        await widget.workspace.core.createRecurringRule(
          NewRecurringRule(
            operationId: stableOperationId(
              'income|$accountOperationId|$incomeTitle|$amount|$day|$nextDueOn|$now',
            ),
            title: incomeTitle,
            amountMinor: amount,
            currency: 'CAD',
            entryType: EntryType.income,
            accountId: accountId,
            cadence: Cadence.monthly,
            nextDueOn: nextDueOn,
            active: true,
            automationEnabled: true,
            anchorDayOfMonth: day,
            nowMs: now,
          ),
        );
      }

      await widget.workspace.reload();
      await widget.prefs.markSetupDone();
    } on Object {
      if (mounted) setState(() => _error = setupFailedText);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    Msg label, {
    Msg? hint,
    bool number = false,
    bool signed = false,
  }) => TextField(
    controller: controller,
    keyboardType: number ? TextInputType.numberWithOptions(decimal: true, signed: signed) : null,
    decoration: InputDecoration(
      labelText: context.t(label),
      hintText: hint == null ? null : context.t(hint),
    ),
  );

  Widget _appearanceStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.t(EconomieCommon.setupWelcomeTitle),
        style: TextStyle(
          fontSize: TypeScale.heroSmall,
          fontWeight: FontWeight.w700,
          color: EconomieTokens.of(context).text1,
        ),
      ),
      const SizedBox(height: Space.md),
      Quiet(context.t(EconomieCommon.setupWelcomeBody)),
      const SizedBox(height: Space.xl),
      EconomieCard(
        title: context.t(EconomieCommon.appearance),
        body: context.t(EconomieCommon.setupAppearanceBody),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Quiet(context.t(EconomieCommon.language)),
            const SizedBox(height: Space.sm),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'system', label: Text(context.t(EconomieCommon.system))),
                const ButtonSegment(value: 'en', label: Text('English')),
                const ButtonSegment(value: 'fr', label: Text('Français')),
              ],
              selected: {widget.prefs.locale?.languageCode ?? 'system'},
              onSelectionChanged: (selection) {
                Feel.selection();
                final value = selection.single;
                widget.prefs.setLocale(value == 'system' ? null : Locale(value, 'CA'));
              },
            ),
            const SizedBox(height: Space.lg),
            Quiet(context.t(EconomieCommon.theme)),
            const SizedBox(height: Space.sm),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(context.t(EconomieCommon.system)),
                ),
                ButtonSegment(value: ThemeMode.light, label: Text(context.t(EconomieCommon.light))),
                ButtonSegment(value: ThemeMode.dark, label: Text(context.t(EconomieCommon.dark))),
              ],
              selected: {widget.prefs.themeMode},
              onSelectionChanged: (selection) {
                Feel.selection();
                widget.prefs.setThemeMode(selection.single);
              },
            ),
            const SizedBox(height: Space.lg),
            Quiet(context.t(EconomieCommon.palette)),
            const SizedBox(height: Space.sm),
            PalettePicker(value: widget.prefs.palette, onChanged: widget.prefs.setPalette),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(EconomieCommon.lowStimulation)),
              subtitle: Text(context.t(EconomieCommon.lowStimulationHint)),
              value: widget.prefs.access.lowStimulation,
              onChanged: (on) => widget.prefs.setAccess(AccessSetting.lowStimulation, on),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(EconomieCommon.reduceMotion)),
              subtitle: Text(context.t(EconomieCommon.reduceMotionHint)),
              value: widget.prefs.access.reduceMotion,
              onChanged: (on) => widget.prefs.setAccess(AccessSetting.reduceMotion, on),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _accountStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.t(EconomieCommon.accountStepTitle),
        style: TextStyle(
          fontSize: TypeScale.heroSmall,
          fontWeight: FontWeight.w700,
          color: EconomieTokens.of(context).text1,
        ),
      ),
      const SizedBox(height: Space.md),
      Quiet(context.t(EconomieCommon.accountStepBody)),
      const SizedBox(height: Space.sm),
      Quiet(context.t(EconomieCommon.cadFirstHint)),
      const SizedBox(height: Space.xl),
      EconomieCard(
        title: context.t(EconomieCommon.accountType),
        child: Column(
          children: [
            DropdownButtonFormField<AccountType>(
              initialValue: _type,
              items: [
                for (final type in AccountType.values)
                  DropdownMenuItem(value: type, child: Text(context.t(_typeName(type)))),
              ],
              onChanged: (value) => setState(() => _type = value ?? AccountType.chequing),
            ),
            const SizedBox(height: Space.md),
            _field(_accountName, EconomieCommon.accountName, hint: EconomieCommon.accountNameHint),
            const SizedBox(height: Space.md),
            _field(
              _openingBalance,
              EconomieCommon.openingBalance,
              hint: EconomieCommon.amountHint,
              number: true,
              signed: true,
            ),
            if (_type == AccountType.creditCard) ...[
              const SizedBox(height: Space.sm),
              Quiet(context.t(EconomieCommon.creditCardBalanceHint)),
              const SizedBox(height: Space.md),
              _field(_creditLimit, EconomieCommon.creditLimit, number: true),
            ],
          ],
        ),
      ),
    ],
  );

  Msg _typeName(AccountType type) => switch (type) {
    AccountType.chequing => EconomieCommon.typeChequing,
    AccountType.savings => EconomieCommon.typeSavings,
    AccountType.cash => EconomieCommon.typeCash,
    AccountType.creditCard => EconomieCommon.typeCreditCard,
  };

  Widget _bucketRow(_StarterBucket bucket) {
    final selected = _selected[bucket] == true;
    return Column(
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(context.t(bucket.name)),
          value: selected,
          onChanged: (value) => setState(() => _selected[bucket] = value ?? false),
        ),
        if (selected)
          Padding(
            padding: const EdgeInsets.only(left: Space.xl, bottom: Space.sm),
            child: _field(
              _limits[bucket]!,
              EconomieCommon.monthlyLimit,
              hint: EconomieCommon.amountHint,
              number: true,
            ),
          ),
      ],
    );
  }

  Widget _bucketsStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.t(EconomieCommon.bucketsStepTitle),
        style: TextStyle(
          fontSize: TypeScale.heroSmall,
          fontWeight: FontWeight.w700,
          color: EconomieTokens.of(context).text1,
        ),
      ),
      const SizedBox(height: Space.md),
      Quiet(context.t(EconomieCommon.bucketsStepBody)),
      const SizedBox(height: Space.lg),
      EconomieCard(
        title: context.t(EconomieCommon.starterBuckets),
        child: Column(children: [for (final bucket in _starterBuckets) _bucketRow(bucket)]),
      ),
      const SizedBox(height: Space.lg),
      EconomieCard(
        title: context.t(EconomieCommon.incomeTitle),
        body: context.t(EconomieCommon.incomeBody),
        child: Column(
          children: [
            _field(
              _incomeAmount,
              EconomieCommon.incomeAmount,
              hint: EconomieCommon.amountHint,
              number: true,
            ),
            const SizedBox(height: Space.md),
            _field(
              _incomeDay,
              EconomieCommon.incomeDay,
              hint: EconomieCommon.incomeDayHint,
              number: true,
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final content = switch (_step) {
      0 => _appearanceStep(),
      1 => _accountStep(),
      _ => _bucketsStep(),
    };
    final last = _step == 2;
    return EconomiePage(
      title: EconomieCommon.setupTitle,
      actions: [
        TextButton(
          key: const ValueKey('skip-setup'),
          onPressed: _busy ? null : widget.prefs.markSetupDone,
          child: Text(context.t(EconomieCommon.skipSetup)),
        ),
      ],
      footer: Row(
        children: [
          if (_step > 0)
            TextButton(
              onPressed: _busy ? null : () => setState(() => _step -= 1),
              child: Text(context.t(EconomieCommon.back)),
            ),
          const Spacer(),
          FilledButton(
            key: const ValueKey('setup-next'),
            onPressed: _busy
                ? null
                : () {
                    Feel.commit();
                    if (last) {
                      _finish();
                    } else {
                      _continue();
                    }
                  },
            child: Text(
              context.t(last ? EconomieCommon.finishSetup : EconomieCommon.continueButton),
            ),
          ),
        ],
      ),
      children: [
        const SizedBox(height: Space.md),
        Quiet(context.tf(EconomieCommon.setupStep, {'step': '${_step + 1}'})),
        const SizedBox(height: Space.lg),
        content,
        if (_error case final error?) ...[
          const SizedBox(height: Space.md),
          Text(error, style: TextStyle(color: EconomieTokens.of(context).neg)),
        ],
      ],
    );
  }
}
