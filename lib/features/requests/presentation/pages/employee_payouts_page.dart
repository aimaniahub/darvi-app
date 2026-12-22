import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';

class EmployeePayoutsPage extends StatefulWidget {
  const EmployeePayoutsPage({super.key});

  @override
  State<EmployeePayoutsPage> createState() => _EmployeePayoutsPageState();
}

class _EmployeePayoutsPageState extends State<EmployeePayoutsPage> {
  bool _loading = true;
  String? _error;
  List<PayrollRecordModel> _payrolls = [];
  List<IncentiveClaimModel> _claims = [];
  List<IncentiveRuleModel> _rules = [];
  Map<int, String> _empNames = {};
  Map<String, dynamic> _incentiveSummary = const {};
  StreamSubscription<String>? _syncSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      if (!mounted) return;
      _syncSub = AppScope.of(context).syncService.onTableChanged.listen((table) {
        if (!mounted) return;
        if (const {'manual_refresh', 'sales', 'incentive_claims', 'payroll_records', 'incentive_rules'}.contains(table)) {
          _load();
        }
      });
    });
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final appCubit = context.read<AppCubit>();
      final session = appCubit.state.session;
      final empId = session?.userId;
      final workspaceId = session?.workspaceId ?? 1;

      final employees = await deps.employeeRepository.getEmployees(workspaceId: workspaceId);
      final nameMap = {for (final e in employees) e.id: e.name};

      final List<PayrollRecordModel> filteredPayrolls;
      if (empId != null) {
        filteredPayrolls = await deps.employeeRepository.getPayrollRecords(
          workspaceId: workspaceId,
          employeeId: empId,
          callerRole: appCubit.currentRole,
        );
      } else if (appCubit.isManagerOrAdmin) {
        filteredPayrolls = await deps.employeeRepository.getPayrollRecords(
          workspaceId: workspaceId,
          callerRole: appCubit.currentRole,
        );
      } else {
        filteredPayrolls = const [];
      }

      final allClaims = await deps.employeeRepository.getIncentiveClaims(workspaceId: workspaceId);
      final rules = await deps.employeeRepository.getIncentiveRules(workspaceId: workspaceId);
      final summary = empId != null
          ? await deps.employeeRepository.getEmployeeIncentiveSummary(employeeId: empId)
          : const <String, dynamic>{};

      final filteredClaims = empId != null
          ? allClaims.where((c) => c.employeeId == empId).toList()
          : allClaims;

      if (mounted) {
        setState(() {
          _empNames = nameMap;
          _payrolls = filteredPayrolls;
          _claims = filteredClaims;
          _rules = rules.where((r) => r.isActive).toList();
          _incentiveSummary = summary;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AppCubit>().state.session;
    final totalPaid = _payrolls
        .where((p) => p.status.toLowerCase() == 'paid')
        .fold<double>(0.0, (sum, p) => sum + p.netSalary);
    final claimsIncentives = _claims
        .where((c) => c.status.toLowerCase() == 'approved' || c.status.toLowerCase() == 'paid')
        .fold<double>(0.0, (sum, c) => sum + c.amount);
    final dynamicEarned = (_incentiveSummary['incentiveEarnedTotal'] as num?)?.toDouble() ?? 0.0;
    final totalIncentives = claimsIncentives > 0 ? claimsIncentives : dynamicEarned;
    final unitsSoldMonth = (_incentiveSummary['unitsSoldMonth'] as num?)?.toInt() ?? 0;
    final unitsSoldTotal = (_incentiveSummary['unitsSoldTotal'] as num?)?.toInt() ?? 0;
    final productBreakdown =
        (_incentiveSummary['productBreakdownMonth'] as List?)?.cast<Map<String, dynamic>>() ??
            const <Map<String, dynamic>>[];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppHeader(
        title: 'My Payouts & Incentives',
        breadcrumbs: const ['Employee'],
        subtitle: session?.displayName ?? 'Salary slips & incentive logs',
        actions: [
          IconButton(
            icon: const Icon(DarviIcons.refresh, size: 20),
            tooltip: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const DarviLoadingState(message: 'Loading payouts & incentives...')
          : _error != null
              ? DarviErrorState(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      DarviMetricGrid(
                        childAspectRatio: 1.5,
                        cards: [
                          DarviStatCard(
                            title: 'Units Sold (Month)',
                            value: '$unitsSoldMonth',
                            subtitle: 'All-time: $unitsSoldTotal units',
                            icon: DarviIcons.products,
                          ),
                          DarviStatCard(
                            title: 'Incentives Earned',
                            value: Formatters.currency(totalIncentives),
                            icon: DarviIcons.checkCircle,
                          ),
                          DarviStatCard(
                            title: 'Total Paid Salary',
                            value: Formatters.currency(totalPaid),
                            icon: DarviIcons.cash,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      const DarviSectionHeader(title: 'PRODUCTS SOLD & INCENTIVE EARNED (THIS MONTH)'),
                      if (productBreakdown.isEmpty)
                        const DarviContentCard(
                          padding: EdgeInsets.all(AppSpacing.md),
                          child: Text(
                            'No products sold this month yet. Completed POS sales will show units sold & incentives here.',
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                          ),
                        )
                      else
                        ...productBreakdown.map((item) {
                          final pName = item['productName']?.toString() ?? 'Product';
                          final pSku = item['sku']?.toString() ?? '';
                          final qty = (item['unitsSold'] as num?)?.toInt() ?? 0;
                          final rev = (item['revenue'] as num?)?.toDouble() ?? 0.0;
                          final inc = (item['incentiveEarned'] as num?)?.toDouble() ?? 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                            child: DarviContentCard(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              child: Row(
                                children: [
                                  const Icon(DarviIcons.leaf, size: 18, color: AppColors.primary),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          pName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                        ),
                                        Text(
                                          '${pSku.isNotEmpty ? '$pSku • ' : ''}$qty units sold • Sales: ${Formatters.currency(rev)}',
                                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '$qty units',
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.primaryDark),
                                      ),
                                      if (inc > 0)
                                        Text(
                                          '+${Formatters.currency(inc)}',
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: AppColors.successText),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      const SizedBox(height: AppSpacing.lg),

                      const DarviSectionHeader(title: 'SALARY PAYOUT LOGS'),
                      if (_payrolls.isEmpty)
                        const DarviContentCard(
                          padding: EdgeInsets.all(AppSpacing.md),
                          child: Text(
                            'No salary payout records generated yet.',
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                          ),
                        )
                      else
                        ..._payrolls.map((p) {
                          final isPaid = p.status.toLowerCase() == 'paid';
                          final periodLabel = DateFormat('MMM yyyy').format(DateTime(p.year, p.month));
                          final empName = _empNames[p.employeeId] ?? 'Staff #${p.employeeId}';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: DarviContentCard(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '$empName • $periodLabel',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                        ),
                                      ),
                                      DarviStatusBadge(
                                        label: p.status.toUpperCase(),
                                        type: isPaid ? DarviBadgeType.success : DarviBadgeType.warning,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  DarviInfoRow(label: 'Basic Salary', value: Formatters.currency(p.basicSalary)),
                                  if (p.incentiveAmount > 0)
                                    DarviInfoRow(label: 'Incentives', value: Formatters.currency(p.incentiveAmount)),
                                  if (p.allowances > 0)
                                    DarviInfoRow(label: 'Allowances', value: Formatters.currency(p.allowances)),
                                  if (p.deductions > 0)
                                    DarviInfoRow(label: 'Deductions', value: '-${Formatters.currency(p.deductions)}'),
                                  const Divider(height: 12),
                                  DarviInfoRow(
                                    label: 'Net Payout',
                                    value: Formatters.currency(p.netSalary),
                                    isPrimary: true,
                                    isBold: true,
                                  ),
                                  if (p.paidDate != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        'Paid on ${AppFormatters.shortDate(p.paidDate!)}',
                                        style: const TextStyle(fontSize: 11.5, color: AppColors.successText),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }),

                      const SizedBox(height: AppSpacing.lg),
                      const DarviSectionHeader(title: 'MY INCENTIVE CLAIMS'),
                      if (_claims.isEmpty)
                        const DarviContentCard(
                          padding: EdgeInsets.all(AppSpacing.md),
                          child: Text(
                            'No incentive claims recorded yet.',
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                          ),
                        )
                      else
                        ..._claims.map((c) {
                          final st = c.status.toLowerCase();
                          final empName = _empNames[c.employeeId] ?? 'Staff #${c.employeeId}';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: DarviContentCard(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          c.description,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '$empName • ${AppFormatters.shortDate(c.createdAt)}',
                                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      DarviAmountText(amount: c.amount, fontSize: 14),
                                      const SizedBox(height: 4),
                                      DarviStatusBadge(
                                        label: c.status.toUpperCase(),
                                        type: st == 'paid' || st == 'approved'
                                            ? DarviBadgeType.success
                                            : st == 'rejected'
                                                ? DarviBadgeType.error
                                                : DarviBadgeType.warning,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),

                      if (_rules.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        const DarviSectionHeader(title: 'ACTIVE INCENTIVE SCHEMES'),
                        ..._rules.map((r) => Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                              child: DarviContentCard(
                                padding: const EdgeInsets.all(AppSpacing.sm),
                                child: Row(
                                  children: [
                                    const Icon(DarviIcons.discount, size: 18, color: AppColors.primary),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${r.name} (${r.ruleType.replaceAll('_', ' ')})',
                                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                      ),
                                    ),
                                    Text(
                                      r.ruleType.contains('percent')
                                          ? '${r.rewardRate.toStringAsFixed(1)}%'
                                          : Formatters.currency(r.rewardRate),
                                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
                                    ),
                                  ],
                                ),
                              ),
                            )),
                      ],
                    ],
                  ),
                ),
    );
  }
}
