import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseLedgerRepository implements LedgerRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  String _newUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  LedgerEntryModel _mapEntry(Map<String, dynamic> r) {
    final custId = (r['customer_id'] as num?)?.toInt();
    final supId = (r['supplier_id'] as num?)?.toInt();
    return LedgerEntryModel(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
      transactionType: r['entry_type']?.toString() ?? r['category']?.toString() ?? 'journal',
      referenceType: r['reference_type']?.toString() ?? 'manual',
      referenceId: (r['reference_id'] as num?)?.toInt(),
      partyType: custId != null ? 'customer' : (supId != null ? 'supplier' : null),
      partyId: custId ?? supId,
      accountId: (r['account_id'] as num?)?.toInt(),
      debit: (r['debit'] as num?)?.toDouble() ?? 0.0,
      credit: (r['credit'] as num?)?.toDouble() ?? 0.0,
      narration: r['description']?.toString(),
      createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  @override
  Future<void> postTransaction({
    int workspaceId = 1,
    required List<LedgerPostingItem> entries,
  }) async {
    if (entries.isEmpty) return;
    final grpId = _newUuidV4();
    final rows = entries.map((e) {
      return {
        'workspace_id': workspaceId,
        'entry_type': e.debit > 0 ? 'debit' : 'credit',
        'category': e.transactionType,
        'amount': e.debit > 0 ? e.debit : e.credit,
        'debit': e.debit,
        'credit': e.credit,
        'transaction_group_id': grpId,
        'reference_type': e.referenceType,
        'reference_id': e.referenceId,
        'customer_id': e.partyType == 'customer' ? e.partyId : null,
        'supplier_id': e.partyType == 'supplier' ? e.partyId : null,
        'account_id': e.accountId,
        'description': e.narration,
      };
    }).toList();
    await _sb.from('ledger_entries').insert(rows);
  }

  @override
  Future<double> getCustomerBalance(int customerId, {int workspaceId = 1}) async {
    final r = await _sb
        .from('customers')
        .select('balance')
        .eq('id', customerId)
        .eq('workspace_id', workspaceId)
        .maybeSingle();
    return (r?['balance'] as num?)?.toDouble() ?? 0.0;
  }

  @override
  Future<double> getSupplierBalance(int supplierId, {int workspaceId = 1}) async {
    final r = await _sb
        .from('suppliers')
        .select('balance')
        .eq('id', supplierId)
        .eq('workspace_id', workspaceId)
        .maybeSingle();
    return (r?['balance'] as num?)?.toDouble() ?? 0.0;
  }

  @override
  Future<double> getAccountBalance(int accountId, {int workspaceId = 1}) async {
    final r = await _sb
        .from('accounts')
        .select('balance')
        .eq('id', accountId)
        .eq('workspace_id', workspaceId)
        .maybeSingle();
    return (r?['balance'] as num?)?.toDouble() ?? 0.0;
  }

  @override
  Future<List<LedgerEntryModel>> getCustomerStatement(
    int customerId, {
    int workspaceId = 1,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    var q = _sb
        .from('ledger_entries')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('customer_id', customerId);
    if (fromDate != null) q = q.gte('created_at', fromDate.toIso8601String());
    if (toDate != null) q = q.lte('created_at', toDate.toIso8601String());
    final rows = await q.order('created_at', ascending: false);
    return rows.map<LedgerEntryModel>((r) => _mapEntry(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<List<LedgerEntryModel>> getSupplierStatement(
    int supplierId, {
    int workspaceId = 1,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    var q = _sb
        .from('ledger_entries')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('supplier_id', supplierId);
    if (fromDate != null) q = q.gte('created_at', fromDate.toIso8601String());
    if (toDate != null) q = q.lte('created_at', toDate.toIso8601String());
    final rows = await q.order('created_at', ascending: false);
    return rows.map<LedgerEntryModel>((r) => _mapEntry(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<List<LedgerEntryModel>> getAccountStatement(
    int accountId, {
    int workspaceId = 1,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    var q = _sb
        .from('ledger_entries')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('account_id', accountId);
    if (fromDate != null) q = q.gte('created_at', fromDate.toIso8601String());
    if (toDate != null) q = q.lte('created_at', toDate.toIso8601String());
    final rows = await q.order('created_at', ascending: false);
    return rows.map<LedgerEntryModel>((r) => _mapEntry(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<List<LedgerEntryModel>> getRecentLedgerEntries({
    int workspaceId = 1,
    int limit = 100,
    int? accountId,
    String? transactionType,
    DateTime? fromDate,
    DateTime? toDate,
    String? search,
  }) async {
    var q = _sb.from('ledger_entries').select().eq('workspace_id', workspaceId);
    if (accountId != null) q = q.eq('account_id', accountId);
    if (transactionType != null && transactionType.isNotEmpty) {
      q = q.eq('category', transactionType);
    }
    if (fromDate != null) q = q.gte('created_at', fromDate.toIso8601String());
    if (toDate != null) q = q.lte('created_at', toDate.toIso8601String());
    if (search != null && search.trim().isNotEmpty) {
      q = q.ilike('description', '%${search.trim()}%');
    }
    final rows = await q.order('created_at', ascending: false).limit(limit);
    return rows.map<LedgerEntryModel>((r) => _mapEntry(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<Map<String, dynamic>> reconcileBalances({int workspaceId = 1}) async {
    final rows = await _sb
        .from('ledger_entries')
        .select('debit, credit')
        .eq('workspace_id', workspaceId)
        .eq('is_legacy_orphaned', false);
    double totalDebit = 0, totalCredit = 0;
    for (final r in rows) {
      totalDebit += (r['debit'] as num?)?.toDouble() ?? 0.0;
      totalCredit += (r['credit'] as num?)?.toDouble() ?? 0.0;
    }
    return {
      'totalDebit': totalDebit,
      'totalCredit': totalCredit,
      'difference': (totalDebit - totalCredit).abs(),
      'balanced': (totalDebit - totalCredit).abs() < 0.01,
    };
  }
}
