import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/theme/darvi_icons.dart';
import '../../../../core/widgets/cards.dart';

class DashboardQuickActions extends StatelessWidget {
  const DashboardQuickActions({super.key});

  UserRole _resolveRole(BuildContext context) {
    try {
      return context.watch<AppCubit>().currentRole;
    } catch (_) {
      return UserRole.admin;
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = _resolveRole(context);
    bool can(PermissionModule m, PermissionAction a) => PermissionMatrix.can(role, m, a);

    final actions = <Widget>[];
    void addAction(Widget btn) {
      if (actions.isNotEmpty) actions.add(const SizedBox(width: AppSpacing.sm));
      actions.add(btn);
    }

    if (can(PermissionModule.pos, PermissionAction.create)) {
      addAction(
        QuickActionButton(
          label: 'New Sale POS',
          icon: DarviIcons.posBilling,
          color: AppColors.primary,
          onTap: () => context.go('/pos'),
        ),
      );
    }
    if (can(PermissionModule.reports, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'Billed Invoices',
          icon: DarviIcons.reports,
          color: Colors.orange.shade700,
          onTap: () => context.go('/billed-invoices'),
        ),
      );
    } else if (can(PermissionModule.pos, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'Sales & Receipts',
          icon: DarviIcons.billing,
          color: Colors.orange.shade700,
          onTap: () => context.go('/billed-invoices'),
        ),
      );
    }
    if (can(PermissionModule.quotations, PermissionAction.create)) {
      addAction(
        QuickActionButton(
          label: 'New Quotation',
          icon: DarviIcons.quotations,
          color: Colors.blue.shade700,
          onTap: () => context.go('/quotations'),
        ),
      );
    }
    if (can(PermissionModule.crm, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'CRM & Visits',
          icon: DarviIcons.crm,
          color: Colors.teal,
          onTap: () => context.go('/crm'),
        ),
      );
    }
    if (can(PermissionModule.plots, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'Plots & Crops',
          icon: DarviIcons.plots,
          color: Colors.green.shade700,
          onTap: () => context.go('/plots'),
        ),
      );
    }
    if (can(PermissionModule.deliveries, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'Deliveries',
          icon: DarviIcons.deliveries,
          color: Colors.indigo,
          onTap: () => context.go('/deliveries'),
        ),
      );
    }
    if (can(PermissionModule.products, PermissionAction.create)) {
      addAction(
        QuickActionButton(
          label: 'Plant Catalog',
          icon: DarviIcons.leaf,
          color: Colors.deepPurple,
          onTap: () => context.go('/products'),
        ),
      );
    } else if (can(PermissionModule.products, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'Plant Catalog',
          icon: DarviIcons.leaf,
          color: Colors.deepPurple,
          onTap: () => context.go('/products'),
        ),
      );
    }
    if (can(PermissionModule.purchases, PermissionAction.create)) {
      addAction(
        QuickActionButton(
          label: 'Inward Purchase',
          icon: DarviIcons.purchases,
          color: Colors.blue.shade800,
          onTap: () => context.go('/purchases'),
        ),
      );
    }
    if (can(PermissionModule.parties, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'Customers',
          icon: DarviIcons.parties,
          color: Colors.teal.shade700,
          onTap: () => context.go('/parties'),
        ),
      );
    }
    if (can(PermissionModule.financials, PermissionAction.create)) {
      addAction(
        QuickActionButton(
          label: 'Record Expense',
          icon: DarviIcons.accounts,
          color: Colors.red.shade700,
          onTap: () => context.go('/financials'),
        ),
      );
    }
    if (!can(PermissionModule.employees, PermissionAction.view) && can(PermissionModule.attendance, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'My Attendance',
          icon: DarviIcons.calendar,
          color: Colors.orange.shade700,
          onTap: () => context.go('/attendance'),
        ),
      );
    }
    if (!can(PermissionModule.employees, PermissionAction.view) && can(PermissionModule.payroll, PermissionAction.view)) {
      addAction(
        QuickActionButton(
          label: 'My Payouts',
          icon: DarviIcons.cash,
          color: Colors.green.shade700,
          onTap: () => context.go('/employee-payouts'),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DarviSectionHeader(title: 'Quick Operations'),
        const SizedBox(height: AppSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: actions),
        ),
      ],
    );
  }
}
