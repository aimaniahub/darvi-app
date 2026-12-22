import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseExpenseRepository implements ExpenseRepository {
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

  ExpenseModel _mapExpense(Map<String, dynamic> r) {
    return ExpenseModel(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
      accountId: (r['account_id'] as num?)?.toInt() ?? 0,
      category: r['category']?.toString() ?? 'General',
      amount: (r['amount'] as num?)?.toDouble() ?? 0.0,
      expenseDate: DateTime.tryParse(r['expense_date']?.toString() ?? r['created_at']?.toString() ?? '') ??
          DateTime.now(),
      referenceNo: r['reference_no']?.toString(),
      notes: r['notes']?.toString() ?? r['description']?.toString(),
      vendorPayee: r['vendor_payee']?.toString(),
      taxAmount: (r['tax_amount'] as num?)?.toDouble() ?? 0.0,
      isCancelled: r['status']?.toString() == 'cancelled' || r['is_cancelled'] == true,
      attachmentUrl: r['attachment_url']?.toString(),
    );
  }

  @override
  Future<List<ExpenseModel>> getExpenses({
    int workspaceId = 1,
    DateTime? from,
    DateTime? to,
    String? category,
    String? search,
  }) async {
    var q = _sb.from('expenses').select().eq('workspace_id', workspaceId);
    if (from != null) q = q.gte('expense_date', from.toIso8601String());
    if (to != null) q = q.lte('expense_date', to.toIso8601String());
    if (category != null && category.isNotEmpty) q = q.eq('category', category);
    if (search != null && search.trim().isNotEmpty) {
      final s = search.trim();
      q = q.or('category.ilike.%$s%,vendor_payee.ilike.%$s%,description.ilike.%$s%');
    }
    final rows = await q.order('expense_date', ascending: false).limit(300);
    return rows.map<ExpenseModel>((r) => _mapExpense(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<int> addExpense({
    int workspaceId = 1,
    required int accountId,
    required String category,
    required double amount,
    DateTime? expenseDate,
    String? referenceNo,
    String? notes,
    String? vendorPayee,
    double taxAmount = 0.0,
    String? attachmentUrl,
  }) async {
    final res = await _sb.rpc('record_expense', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_category': category,
      'p_amount': amount,
      'p_account_id': accountId,
      'p_payment_method': 'cash',
      'p_vendor_payee': vendorPayee,
      'p_description': notes,
    });
    final map = Map<String, dynamic>.from(res as Map);
    final expId = (map['expense_id'] as num).toInt();

    if (expenseDate != null || referenceNo != null || taxAmount != 0.0 || attachmentUrl != null) {
      await _sb.from('expenses').update({
        if (expenseDate != null) 'expense_date': expenseDate.toIso8601String(),
        if (referenceNo != null) 'reference_no': referenceNo,
        if (taxAmount != 0.0) 'tax_amount': taxAmount,
        if (attachmentUrl != null) 'attachment_url': attachmentUrl,
      }).eq('id', expId);
    }

    return expId;
  }

  @override
  Future<void> updateExpense({
    required int id,
    int workspaceId = 1,
    required int accountId,
    required String category,
    required double amount,
    DateTime? expenseDate,
    String? referenceNo,
    String? notes,
    String? vendorPayee,
    double taxAmount = 0.0,
  }) async {
    await _sb.from('expenses').update({
      'account_id': accountId,
      'category': category,
      'amount': amount,
      if (expenseDate != null) 'expense_date': expenseDate.toIso8601String(),
      'reference_no': referenceNo,
      'description': notes,
      'notes': notes,
      'vendor_payee': vendorPayee,
      'tax_amount': taxAmount,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', id).eq('workspace_id', workspaceId);
  }

  @override
  Future<void> deleteExpense(int id) async {
    await cancelExpense(id, reason: 'Deleted by user');
  }

  @override
  Future<void> cancelExpense(int id, {String? reason}) async {
    await _sb.rpc('cancel_expense', params: {
      'p_expense_id': id,
      'p_reason': reason ?? 'Cancelled',
    });
  }
}
