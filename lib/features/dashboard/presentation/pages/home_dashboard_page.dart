import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/services/live_notification_service.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/widgets/widgets.dart';
import '../cubit/dashboard_cubit.dart';
import '../cubit/dashboard_state.dart';
import '../widgets/dashboard_activity_feed.dart';
import '../widgets/dashboard_charts_section.dart';
import '../widgets/dashboard_kpi_grid.dart';
import '../widgets/dashboard_quick_actions.dart';

class HomeDashboardPage extends StatelessWidget {
  const HomeDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final deps = AppScope.of(context);
    bool isAdmin = true;
    int? empId;
    try {
      final appCubit = context.read<AppCubit>();
      isAdmin = appCubit.currentRole == UserRole.admin || appCubit.currentRole == UserRole.manager;
      empId = appCubit.state.session?.userId;
    } catch (_) {}
    return BlocProvider(
      create: (_) => DashboardCubit(
        salesRepository: deps.salesRepository,
        productRepository: deps.productRepository,
        partyRepository: deps.partyRepository,
        purchaseRepository: deps.purchaseRepository,
        expenseRepository: deps.expenseRepository,
        plotRepository: deps.plotRepository,
        crmRepository: deps.crmRepository,
        bookingRepository: deps.bookingRepository,
        syncService: deps.syncService,
      )..load(isAdmin: isAdmin, employeeId: empId),
      child: const _HomeDashboardView(),
    );
  }
}

class _HomeDashboardView extends StatelessWidget {
  const _HomeDashboardView();

  Future<LiveNotificationSummary> _loadNotifications(BuildContext context) async {
    try {
      final appCubit = context.read<AppCubit>();
      final session = appCubit.state.session;
      return await const LiveNotificationService().load(
        role: appCubit.currentRole,
        employeeId: session?.userId,
        employeeName: session?.displayName,
        workspaceId: session?.workspaceId ?? 1,
      );
    } catch (_) {
      return const LiveNotificationSummary();
    }
  }

  void _showNotificationsSheet(BuildContext context, LiveNotificationSummary summary) {
    final totalAlerts = summary.totalCount;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(TablerIcons.bell, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Text(
                        'Notification Centre ($totalAlerts)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(TablerIcons.x, size: 20),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const Divider(),
              Expanded(
                child: totalAlerts == 0
                    ? const Center(
                        child: Text('No live notifications or pending actions', style: TextStyle(color: Colors.grey)),
                      )
                    : ListView.separated(
                        itemCount: summary.items.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final item = summary.items[index];
                          final (icon, color) = switch (item.category) {
                            'stock' => (TablerIcons.packages, AppColors.error),
                            'request' => (TablerIcons.fileCheck, AppColors.primary),
                            'leave' => (TablerIcons.calendarEvent, AppColors.warning),
                            'payout' => (TablerIcons.wallet, AppColors.success),
                            _ => (TablerIcons.phoneCall, AppColors.leafAccent),
                          };
                          return ListTile(
                            dense: true,
                            leading: Icon(icon, color: color),
                            title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(item.subtitle),
                            trailing: TextButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                context.go(item.route);
                              },
                              child: const Text('Open'),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DashboardCubit, DashboardState>(
      builder: (context, state) {
        final nowFormatted = DateFormat('EEEE, dd MMMM yyyy').format(DateTime.now());

        if (state.loading && state.salesTrend.isEmpty) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppHeader(
              title: 'Dashboard',
              subtitle: nowFormatted,
              actions: [
                IconButton(
                  icon: const Icon(TablerIcons.refresh, size: 20, color: AppColors.textPrimary),
                  tooltip: 'Refresh',
                  onPressed: () {},
                ),
              ],
            ),
            body: const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: AppLoadingSkeleton(count: 8),
            ),
          );
        }

        if (state.error != null && state.salesTrend.isEmpty) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppHeader(
              title: 'Dashboard',
              subtitle: nowFormatted,
              actions: [
                IconButton(
                  icon: const Icon(TablerIcons.refresh, size: 20, color: AppColors.textPrimary),
                  tooltip: 'Refresh',
                  onPressed: () => context.read<DashboardCubit>().load(period: state.selectedPeriod),
                ),
              ],
            ),
            body: AppEmptyState(
              icon: TablerIcons.alertCircle,
              title: 'Unable to Load Dashboard Data',
              message: state.error!,
              action: AppButton.primary(
                label: 'Retry Loading',
                icon: TablerIcons.refresh,
                onPressed: () => context.read<DashboardCubit>().load(period: state.selectedPeriod),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppHeader(
            title: 'Dashboard',
            subtitle: nowFormatted,
            actions: [
              FutureBuilder<LiveNotificationSummary>(
                future: _loadNotifications(context),
                builder: (context, snap) {
                  final summary = snap.data ?? const LiveNotificationSummary();
                  final count = summary.totalCount;
                  return IconButton(
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(TablerIcons.bell, size: 20, color: AppColors.textPrimary),
                        if (count > 0)
                          Positioned(
                            right: -3,
                            top: -3,
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: const BoxDecoration(
                                color: AppColors.error,
                                shape: BoxShape.circle,
                              ),
                              constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
                              child: Text(
                                count > 99 ? '99+' : count.toString(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                      ],
                    ),
                    tooltip: 'Notification Centre ($count)',
                    onPressed: () => _showNotificationsSheet(context, summary),
                  );
                },
              ),
              IconButton(
                icon: const Icon(TablerIcons.refresh, size: 20, color: AppColors.textPrimary),
                tooltip: 'Refresh Dashboard',
                onPressed: () {
                  final appCubit = context.read<AppCubit>();
                  final isAdmin = appCubit.currentRole == UserRole.admin || appCubit.currentRole == UserRole.manager;
                  context.read<DashboardCubit>().load(
                        period: state.selectedPeriod,
                        isAdmin: isAdmin,
                        employeeId: appCubit.state.session?.userId,
                      );
                },
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () {
              final appCubit = context.read<AppCubit>();
              final isAdmin = appCubit.currentRole == UserRole.admin || appCubit.currentRole == UserRole.manager;
              return context.read<DashboardCubit>().load(
                    period: state.selectedPeriod,
                    isAdmin: isAdmin,
                    employeeId: appCubit.state.session?.userId,
                  );
            },
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
              children: () {
                bool isAdmin = true;
                try {
                  isAdmin = context.watch<AppCubit>().isAdmin;
                } catch (_) {}

                if (!isAdmin) {
                  final empId = context.read<AppCubit>().state.session?.userId;
                  return <Widget>[
                    DarviContentCard(
                      backgroundColor: AppColors.primaryContainer.withValues(alpha: 0.45),
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Employee Billing Workspace',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryDark,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Create bills, generate quotations, print 58mm Bluetooth receipts, and track your units sold, earned incentives, and payouts.',
                            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Row(
                            children: [
                              Expanded(
                                child: DarviPrimaryButton(
                                  label: 'New Bill',
                                  icon: DarviIcons.posBilling,
                                  onPressed: () => context.go('/pos'),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: DarviSecondaryButton(
                                  label: 'My Payouts',
                                  icon: DarviIcons.accounts,
                                  onPressed: () => context.go('/employee-payouts'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (empId != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      FutureBuilder<Map<String, dynamic>>(
                        future: AppScope.of(context).employeeRepository.getEmployeeIncentiveSummary(employeeId: empId),
                        builder: (context, snap) {
                          final summary = snap.data ?? const <String, dynamic>{};
                          final unitsMonth = (summary['unitsSoldMonth'] as num?)?.toInt() ?? 0;
                          final unitsTotal = (summary['unitsSoldTotal'] as num?)?.toInt() ?? 0;
                          final incMonth = (summary['incentiveEarnedMonth'] as num?)?.toDouble() ?? 0.0;
                          final incTotal = (summary['incentiveEarnedTotal'] as num?)?.toDouble() ?? 0.0;
                          final salesMonth = (summary['salesAmountMonth'] as num?)?.toDouble() ?? state.kpis.monthSales;
                          final billsMonth = (summary['invoicesCountMonth'] as num?)?.toInt() ?? state.kpis.monthInvoices;
                          return DarviMetricGrid(
                            childAspectRatio: 1.5,
                            cards: [
                              DarviStatCard(
                                title: 'Units Sold (Month)',
                                value: '$unitsMonth',
                                subtitle: 'All-time: $unitsTotal units',
                                icon: DarviIcons.products,
                              ),
                              DarviStatCard(
                                title: 'Incentives Earned',
                                value: '₹${incMonth.toStringAsFixed(0)}',
                                subtitle: 'All-time: ₹${incTotal.toStringAsFixed(0)}',
                                icon: DarviIcons.checkCircle,
                              ),
                              DarviStatCard(
                                title: 'My Month Sales',
                                value: '₹${salesMonth.toStringAsFixed(0)}',
                                subtitle: '$billsMonth bills completed',
                                icon: DarviIcons.cash,
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    const DashboardQuickActions(),
                    const SizedBox(height: AppSpacing.xxl),
                  ];
                }

                return <Widget>[
                  const DashboardQuickActions(),
                  const SizedBox(height: AppSpacing.lg),
                  DashboardKpiGrid(kpis: state.kpis),
                  const SizedBox(height: AppSpacing.lg),
                  DashboardChartsSection(
                    state: state,
                    onPeriodChanged: (period) => context.read<DashboardCubit>().changePeriod(period),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  DashboardActivityFeed(state: state),
                  const SizedBox(height: AppSpacing.xxl),
                ];
              }(),
            ),
          ),
        );
      },
    );
  }
}

