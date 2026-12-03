import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/theme/darvi_icons.dart';
import '../../../../core/widgets/cards.dart';

class DashboardQuickActions extends StatelessWidget {
  const DashboardQuickActions({super.key});

  bool _resolveIsAdmin(BuildContext context) {
    try {
      return context.watch<AppCubit>().isAdmin;
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _resolveIsAdmin(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DarviSectionHeader(title: 'Quick Operations'),
        const SizedBox(height: AppSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: isAdmin
                ? [
                    QuickActionButton(
                      label: 'Employee Requests',
                      icon: DarviIcons.checkCircle,
                      color: Colors.orange.shade700,
                      onTap: () => context.go('/admin-requests'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'New Sale POS',
                      icon: DarviIcons.posBilling,
                      color: AppColors.primary,
                      onTap: () => context.go('/pos'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'Add Product',
                      icon: DarviIcons.products,
                      color: Colors.deepPurple,
                      onTap: () => context.go('/products'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'Inward Purchase',
                      icon: DarviIcons.purchases,
                      color: Colors.blue.shade700,
                      onTap: () => context.go('/purchases'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'New Customer',
                      icon: DarviIcons.leads,
                      color: Colors.teal,
                      onTap: () => context.go('/parties'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'Record Expense',
                      icon: DarviIcons.accounts,
                      color: Colors.red.shade700,
                      onTap: () => context.go('/financials'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'New Lead CRM',
                      icon: DarviIcons.crm,
                      color: AppColors.leafAccent,
                      onTap: () => context.go('/crm'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'Register Plot',
                      icon: DarviIcons.plots,
                      color: AppColors.primaryLight,
                      onTap: () => context.go('/plots'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'Plot Booking',
                      icon: DarviIcons.bookings,
                      color: Colors.amber.shade800,
                      onTap: () => context.go('/bookings'),
                    ),
                  ]
                : [
                    QuickActionButton(
                      label: 'New Bill (POS)',
                      icon: DarviIcons.posBilling,
                      color: AppColors.primary,
                      onTap: () => context.go('/pos'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'New Quotation',
                      icon: DarviIcons.quotations,
                      color: Colors.blue.shade700,
                      onTap: () => context.go('/quotations'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'My Requests & QR',
                      icon: DarviIcons.checkCircle,
                      color: Colors.teal,
                      onTap: () => context.go('/employee-requests'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'Attendance',
                      icon: DarviIcons.calendar,
                      color: Colors.orange.shade700,
                      onTap: () => context.go('/attendance'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'My Payouts',
                      icon: DarviIcons.cash,
                      color: Colors.green.shade700,
                      onTap: () => context.go('/employee-payouts'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    QuickActionButton(
                      label: 'Customers',
                      icon: DarviIcons.parties,
                      color: Colors.deepPurple,
                      onTap: () => context.go('/parties'),
                    ),
                  ],
          ),
        ),
      ],
    );
  }
}
