import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/app_models.dart';
import 'supabase_client_provider.dart';

class LiveNotificationItem {
  const LiveNotificationItem({
    required this.title,
    required this.subtitle,
    required this.route,
    required this.category,
  });

  final String title;
  final String subtitle;
  final String route;
  final String category; // 'request', 'leave', 'stock', 'payout', 'crm'
}

class LiveNotificationSummary {
  const LiveNotificationSummary({
    this.pendingRequestsCount = 0,
    this.pendingLeavesCount = 0,
    this.lowStockCount = 0,
    this.pendingFollowUpsCount = 0,
    this.payoutUpdatesCount = 0,
    this.items = const [],
  });

  final int pendingRequestsCount;
  final int pendingLeavesCount;
  final int lowStockCount;
  final int pendingFollowUpsCount;
  final int payoutUpdatesCount;
  final List<LiveNotificationItem> items;

  int get totalCount => items.length;
}

class LiveNotificationService {
  const LiveNotificationService();

  SupabaseClient get _sb => SupabaseClientProvider.client;

  Future<LiveNotificationSummary> load({
    required UserRole role,
    int? employeeId,
    String? employeeName,
    int workspaceId = 1,
  }) async {
    if (!SupabaseClientProvider.isAuthenticated) {
      return const LiveNotificationSummary();
    }

    final isAdmin = role == UserRole.admin || role == UserRole.manager;
    final items = <LiveNotificationItem>[];
    int pendingRequests = 0;
    int pendingLeaves = 0;
    int lowStock = 0;
    int followUps = 0;
    int payoutUpdates = 0;

    if (isAdmin) {
      // 1. Pending employee bill/quotation requests
      try {
        final reqRows = await _sb
            .from('employee_requests')
            .select('reference_no, employee_name, total_amount')
            .eq('workspace_id', workspaceId)
            .eq('status', 'pending')
            .order('created_at', ascending: false)
            .limit(10);
        pendingRequests = reqRows.length;
        for (final r in reqRows) {
          items.add(
            LiveNotificationItem(
              title: 'Pending Request: ${r['reference_no']}',
              subtitle: 'Submitted by ${r['employee_name']}',
              route: '/employees',
              category: 'request',
            ),
          );
        }
      } catch (_) {}

      // 2. Pending leave requests
      try {
        final leaveRows = await _sb
            .from('leave_requests')
            .select('leave_type, employees(name)')
            .eq('workspace_id', workspaceId)
            .eq('status', 'pending')
            .order('created_at', ascending: false)
            .limit(10);
        pendingLeaves = leaveRows.length;
        for (final r in leaveRows) {
          final emp = r['employees'] is Map ? r['employees'] as Map : null;
          items.add(
            LiveNotificationItem(
              title: 'Leave Request (${r['leave_type'] ?? 'Leave'})',
              subtitle: '${emp?['name'] ?? 'Employee'} awaiting approval',
              route: '/employees',
              category: 'leave',
            ),
          );
        }
      } catch (_) {}

      // 3. Low stock products
      try {
        final prodRows = await _sb
            .from('products')
            .select('name, stock_qty, low_stock_threshold, unit')
            .eq('workspace_id', workspaceId)
            .eq('is_active', true)
            .order('stock_qty', ascending: true)
            .limit(50);
        final lowRows = prodRows.where((r) {
          final qty = (r['stock_qty'] as num?)?.toInt() ?? 0;
          final thr = (r['low_stock_threshold'] as num?)?.toInt() ?? 5;
          return qty <= thr;
        }).take(10).toList();
        lowStock = lowRows.length;
        for (final r in lowRows) {
          items.add(
            LiveNotificationItem(
              title: 'Low Stock: ${r['name']}',
              subtitle: 'Stock: ${r['stock_qty']} ${r['unit'] ?? 'pcs'} (Min: ${r['low_stock_threshold']})',
              route: '/products',
              category: 'stock',
            ),
          );
        }
      } catch (_) {}

      // 4. CRM follow-ups
      try {
        final cutoff = DateTime.now().subtract(const Duration(days: 1)).toIso8601String();
        final leadRows = await _sb
            .from('leads')
            .select('name, phone')
            .eq('workspace_id', workspaceId)
            .not('status', 'in', '("lost","converted")')
            .gte('next_follow_up_date', cutoff)
            .order('next_follow_up_date', ascending: true)
            .limit(10);
        followUps = leadRows.length;
        for (final r in leadRows) {
          items.add(
            LiveNotificationItem(
              title: 'CRM Follow-Up: ${r['name']}',
              subtitle: '${r['phone'] ?? ''}',
              route: '/crm',
              category: 'crm',
            ),
          );
        }
      } catch (_) {}
    } else {
      // Employee / Cashier live notifications (isolated to this employee)
      final cleanName = employeeName?.trim() ?? '';
      if (cleanName.isNotEmpty) {
        try {
          final reqRows = await _sb
              .from('employee_requests')
              .select('reference_no, status')
              .eq('workspace_id', workspaceId)
              .ilike('employee_name', cleanName)
              .inFilter('status', ['approved', 'rejected'])
              .order('created_at', ascending: false)
              .limit(5);
          pendingRequests = reqRows.length;
          for (final r in reqRows) {
            final st = (r['status']?.toString() ?? '').toUpperCase();
            items.add(
              LiveNotificationItem(
                title: 'Request ${r['reference_no']} $st',
                subtitle: 'Reviewed by Administrator',
                route: '/billed-invoices',
                category: 'request',
              ),
            );
          }
        } catch (_) {}
      }

      if (employeeId != null) {
        try {
          final leaveRows = await _sb
              .from('leave_requests')
              .select('leave_type, status')
              .eq('employee_id', employeeId)
              .inFilter('status', ['approved', 'rejected'])
              .order('created_at', ascending: false)
              .limit(5);
          pendingLeaves = leaveRows.length;
          for (final r in leaveRows) {
            final st = (r['status']?.toString() ?? '').toUpperCase();
            items.add(
              LiveNotificationItem(
                title: 'Leave (${r['leave_type'] ?? 'Leave'}) $st',
                subtitle: 'Check your attendance & leave log',
                route: '/attendance',
                category: 'leave',
              ),
            );
          }
        } catch (_) {}

        try {
          final claimRows = await _sb
              .from('incentive_claims')
              .select('amount, status, notes')
              .eq('employee_id', employeeId)
              .inFilter('status', ['pending', 'approved'])
              .order('created_at', ascending: false)
              .limit(5);
          payoutUpdates = claimRows.length;
          for (final r in claimRows) {
            items.add(
              LiveNotificationItem(
                title: 'Incentive ₹${((r['amount'] as num?) ?? 0).toStringAsFixed(0)} (${(r['status']?.toString() ?? 'pending').toUpperCase()})',
                subtitle: '${r['notes'] ?? 'Sales incentive'}',
                route: '/employee-payouts',
                category: 'payout',
              ),
            );
          }
        } catch (_) {}
      }
    }

    return LiveNotificationSummary(
      pendingRequestsCount: pendingRequests,
      pendingLeavesCount: pendingLeaves,
      lowStockCount: lowStock,
      pendingFollowUpsCount: followUps,
      payoutUpdatesCount: payoutUpdates,
      items: items,
    );
  }
}
