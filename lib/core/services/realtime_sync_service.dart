import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../domain/repositories/repositories.dart';

/// Scoped Supabase Realtime service replacing legacy 30-table full hydration.
/// Emits table names when workspace-scoped Postgres changes occur.
class RealtimeSyncService implements SyncService {
  final StreamController<String> _tableChanges = StreamController<String>.broadcast();
  final Map<String, RealtimeChannel> _channels = {};
  Timer? _debounce;
  int? _activeWorkspaceId;

  Stream<String> get onTableChanged => _tableChanges.stream;

  static const List<String> _watchedTables = [
    'sales',
    'sale_items',
    'held_bills',
    'products',
    'categories',
    'product_batches',
    'stock_movements',
    'inward_stock_receipts',
    'inward_stock_items',
    'customers',
    'suppliers',
    'accounts',
    'payments',
    'expenses',
    'purchase_invoices',
    'purchase_returns',
    'employees',
    'attendances',
    'leave_requests',
    'payroll_records',
    'incentive_rules',
    'incentive_claims',
    'employee_requests',
    'role_permissions',
    'workspaces',
    'backup_records',
    'projects',
    'projects',
    'plots',
    'leads',
    'site_visits',
    'crm_follow_ups',
    'quotations',
    'plot_bookings',
    'delivery_orders',
    'payment_transactions',
  ];

  void startForWorkspace(int workspaceId) {
    if (_activeWorkspaceId == workspaceId && _channels.isNotEmpty) return;
    stop();
    _activeWorkspaceId = workspaceId;

    final client = Supabase.instance.client;
    for (final table in _watchedTables) {
      final channelName = 'ws_${workspaceId}_$table';
      final channel = client.channel(channelName).onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            callback: (_) => _emitTableChange(table),
          );
      channel.subscribe();
      _channels[table] = channel;
    }
  }

  void _emitTableChange(String table) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!_tableChanges.isClosed) {
        _tableChanges.add(table);
      }
    });
  }

  void stop() {
    _debounce?.cancel();
    final client = Supabase.instance.client;
    for (final ch in _channels.values) {
      client.removeChannel(ch);
    }
    _channels.clear();
    _activeWorkspaceId = null;
  }

  @override
  Future<void> syncNow() async {
    if (!_tableChanges.isClosed) {
      _tableChanges.add('manual_refresh');
    }
  }

  void dispose() {
    stop();
    _tableChanges.close();
  }
}
