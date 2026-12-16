import 'package:drift/drift.dart';

import '../../data/local/db/app_database.dart';
import '../models/app_models.dart';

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
  const LiveNotificationService(this._db);

  final AppDatabase _db;

  Future<LiveNotificationSummary> load({
    required UserRole role,
    int? employeeId,
    String? employeeName,
  }) async {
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
        final reqRows = await _db.customSelect(
          "SELECT reference_no, employee_name, total_amount FROM employee_requests WHERE status = 'pending' ORDER BY created_at DESC LIMIT 10",
          readsFrom: {},
        ).get();
        pendingRequests = reqRows.length;
        for (final r in reqRows) {
          items.add(
            LiveNotificationItem(
              title: 'Pending Request: ${r.data['reference_no']}',
              subtitle: 'Submitted by ${r.data['employee_name']}',
              route: '/employees',
              category: 'request',
            ),
          );
        }
      } catch (_) {}

      // 2. Pending leave requests
      try {
        final leaveRows = await _db.customSelect(
          "SELECT lr.leave_type, e.name AS emp_name FROM leave_requests lr LEFT JOIN employees e ON e.id = lr.employee_id WHERE lr.status = 'pending' ORDER BY lr.created_at DESC LIMIT 10",
          readsFrom: {},
        ).get();
        pendingLeaves = leaveRows.length;
        for (final r in leaveRows) {
          items.add(
            LiveNotificationItem(
              title: 'Leave Request (${r.data['leave_type'] ?? 'Leave'})',
              subtitle: '${r.data['emp_name'] ?? 'Employee'} awaiting approval',
              route: '/employees',
              category: 'leave',
            ),
          );
        }
      } catch (_) {}

      // 3. Low stock products (real inventory)
      try {
        final stockRows = await _db.customSelect(
          'SELECT name, stock_qty, low_stock_threshold, unit FROM products WHERE stock_qty <= low_stock_threshold ORDER BY stock_qty ASC LIMIT 10',
          readsFrom: {},
        ).get();
        lowStock = stockRows.length;
        for (final r in stockRows) {
          items.add(
            LiveNotificationItem(
              title: 'Low Stock: ${r.data['name']}',
              subtitle: 'Stock: ${r.data['stock_qty']} ${r.data['unit'] ?? 'pcs'} (Min: ${r.data['low_stock_threshold']})',
              route: '/products',
              category: 'stock',
            ),
          );
        }
      } catch (_) {}

      // 4. Real user-created CRM follow-ups (if any)
      try {
        final nowSec = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
        final leadRows = await _db.customSelect(
          "SELECT name, phone FROM leads WHERE stage NOT IN ('lost', 'converted') AND next_follow_up_date IS NOT NULL AND next_follow_up_date >= ? ORDER BY next_follow_up_date ASC LIMIT 10",
          variables: [Variable.withInt(nowSec)],
          readsFrom: {},
        ).get();
        followUps = leadRows.length;
        for (final r in leadRows) {
          items.add(
            LiveNotificationItem(
              title: 'CRM Follow-Up: ${r.data['name']}',
              subtitle: '${r.data['phone']}',
              route: '/crm',
              category: 'crm',
            ),
          );
        }
      } catch (_) {}
    } else {
      // Employee / Cashier live notifications (strictly isolated to this employee)
      final cleanName = employeeName?.trim().toLowerCase() ?? '';
      if (cleanName.isNotEmpty) {
        try {
          final reqRows = await _db.customSelect(
            "SELECT reference_no, status FROM employee_requests WHERE LOWER(employee_name) = ? AND status IN ('approved', 'rejected') ORDER BY created_at DESC LIMIT 5",
            variables: [Variable.withString(cleanName)],
            readsFrom: {},
          ).get();
          pendingRequests = reqRows.length;
          for (final r in reqRows) {
            final st = (r.data['status'] as String? ?? '').toUpperCase();
            items.add(
              LiveNotificationItem(
                title: 'Request ${r.data['reference_no']} $st',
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
          final leaveRows = await _db.customSelect(
            "SELECT leave_type, status FROM leave_requests WHERE employee_id = ? AND status IN ('approved', 'rejected') ORDER BY created_at DESC LIMIT 5",
            variables: [Variable.withInt(employeeId)],
            readsFrom: {},
          ).get();
          pendingLeaves = leaveRows.length;
          for (final r in leaveRows) {
            final st = (r.data['status'] as String? ?? '').toUpperCase();
            items.add(
              LiveNotificationItem(
                title: 'Leave (${r.data['leave_type'] ?? 'Leave'}) $st',
                subtitle: 'Check your attendance & leave log',
                route: '/attendance',
                category: 'leave',
              ),
            );
          }
        } catch (_) {}

        try {
          final claimRows = await _db.customSelect(
            "SELECT amount, status, description FROM incentive_claims WHERE employee_id = ? AND status IN ('pending', 'approved') ORDER BY created_at DESC LIMIT 5",
            variables: [Variable.withInt(employeeId)],
            readsFrom: {},
          ).get();
          payoutUpdates = claimRows.length;
          for (final r in claimRows) {
            items.add(
              LiveNotificationItem(
                title: 'Incentive ₹${((r.data['amount'] as num?) ?? 0).toStringAsFixed(0)} (${(r.data['status'] as String? ?? 'pending').toUpperCase()})',
                subtitle: '${r.data['description'] ?? 'Sales incentive'}',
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
