import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseAccountRepository implements AccountRepository {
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

  AccountModel _mapAccount(Map<String, dynamic> r) {
    return AccountModel(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
      name: r['name']?.toString() ?? '',
      type: r['type']?.toString() ?? 'cash',
      accountNumber: r['account_number']?.toString(),
      balance: (r['balance'] as num?)?.toDouble() ?? 0.0,
      isDefault: r['is_default'] == true,
      bankName: r['bank_name']?.toString(),
      ifsc: r['ifsc']?.toString(),
      upiId: r['upi_id']?.toString(),
      isActive: r['is_active'] != false,
    );
  }

  @override
  Future<List<AccountModel>> getAccounts({
    int workspaceId = 1,
    bool activeOnly = true,
  }) async {
    var q = _sb.from('accounts').select().eq('workspace_id', workspaceId);
    if (activeOnly) {
      q = q.eq('is_active', true);
    }
    final rows = await q.order('is_default', ascending: false).order('name');
    return rows.map<AccountModel>((r) => _mapAccount(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<AccountModel?> getDefaultAccount({int workspaceId = 1}) async {
    final r = await _sb
        .from('accounts')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('is_active', true)
        .order('is_default', ascending: false)
        .limit(1)
        .maybeSingle();
    return r == null ? null : _mapAccount(r);
  }

  @override
  Future<int> createAccount({
    int workspaceId = 1,
    required String name,
    required String type,
    String? accountNumber,
    double initialBalance = 0,
    bool isDefault = false,
    String? bankName,
    String? ifsc,
    String? upiId,
  }) async {
    if (isDefault) {
      await _sb
          .from('accounts')
          .update({'is_default': false})
          .eq('workspace_id', workspaceId);
    }
    final row = await _sb.from('accounts').insert({
      'workspace_id': workspaceId,
      'name': name.trim(),
      'type': type,
      'account_number': accountNumber,
      'balance': initialBalance,
      'is_default': isDefault,
      'bank_name': bankName,
      'ifsc': ifsc,
      'upi_id': upiId,
      'is_active': true,
    }).select('id').single();
    return (row['id'] as num).toInt();
  }

  @override
  Future<void> updateAccount({
    required int id,
    int workspaceId = 1,
    required String name,
    required String type,
    String? accountNumber,
    bool? isDefault,
    String? bankName,
    String? ifsc,
    String? upiId,
    bool? isActive,
  }) async {
    if (isDefault == true) {
      await _sb
          .from('accounts')
          .update({'is_default': false})
          .eq('workspace_id', workspaceId);
    }
    await _sb.from('accounts').update({
      'name': name.trim(),
      'type': type,
      'account_number': accountNumber,
      if (isDefault != null) 'is_default': isDefault,
      'bank_name': bankName,
      'ifsc': ifsc,
      'upi_id': upiId,
      if (isActive != null) 'is_active': isActive,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', id).eq('workspace_id', workspaceId);
  }

  @override
  Future<void> deactivateAccount(int id) async {
    await _sb.from('accounts').update({'is_active': false}).eq('id', id);
  }

  @override
  Future<void> transferFunds({
    int workspaceId = 1,
    required int fromAccountId,
    required int toAccountId,
    required double amount,
    String? referenceNo,
    String? narration,
    DateTime? transferDate,
  }) async {
    await _sb.rpc('post_account_transaction', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_from_account_id': fromAccountId,
      'p_to_account_id': toAccountId,
      'p_amount': amount,
      'p_description': narration ?? 'Account transfer',
    });
  }

  @override
  Future<void> recordPayment({
    int workspaceId = 1,
    required String paymentType,
    int? customerId,
    int? supplierId,
    required int accountId,
    required double amount,
    String? referenceNo,
    String? narration,
    DateTime? paymentDate,
  }) async {
    if (customerId != null) {
      await _sb.rpc('record_party_payment', params: {
        'p_idempotency_key': _newUuidV4(),
        'p_party_type': 'customer',
        'p_party_id': customerId,
        'p_account_id': accountId,
        'p_amount': amount,
        'p_direction': 'in',
        'p_payment_method': paymentType,
        'p_reference_no': referenceNo,
        'p_notes': narration ?? 'Payment received',
      });
    } else if (supplierId != null) {
      await _sb.rpc('record_party_payment', params: {
        'p_idempotency_key': _newUuidV4(),
        'p_party_type': 'supplier',
        'p_party_id': supplierId,
        'p_account_id': accountId,
        'p_amount': amount,
        'p_direction': 'out',
        'p_payment_method': paymentType,
        'p_reference_no': referenceNo,
        'p_notes': narration ?? 'Supplier payment',
      });
    }
  }

  @override
  Future<void> recordMoneyReceived({
    int workspaceId = 1,
    required int accountId,
    required double amount,
    required String category,
    int? customerId,
    String? referenceNo,
    String? description,
    DateTime? receiptDate,
  }) async {
    if (customerId != null) {
      await _sb.rpc('record_party_payment', params: {
        'p_idempotency_key': _newUuidV4(),
        'p_party_type': 'customer',
        'p_party_id': customerId,
        'p_account_id': accountId,
        'p_amount': amount,
        'p_direction': 'in',
        'p_payment_method': 'cash',
        'p_reference_no': referenceNo,
        'p_notes': description ?? category,
      });
      return;
    }

    await _sb.rpc('record_account_receipt', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_account_id': accountId,
      'p_amount': amount,
      'p_category': category,
      'p_reference_no': referenceNo,
      'p_description': description ?? category,
    });
  }

  @override
  Future<void> recordMoneyPaid({
    int workspaceId = 1,
    required int accountId,
    required double amount,
    required String category,
    int? supplierId,
    int? employeeId,
    String? referenceNo,
    String? description,
    DateTime? paymentDate,
  }) async {
    if (supplierId != null) {
      await _sb.rpc('record_party_payment', params: {
        'p_idempotency_key': _newUuidV4(),
        'p_party_type': 'supplier',
        'p_party_id': supplierId,
        'p_account_id': accountId,
        'p_amount': amount,
        'p_direction': 'out',
        'p_payment_method': 'cash',
        'p_reference_no': referenceNo,
        'p_notes': description ?? category,
      });
      return;
    }

    await _sb.rpc('record_expense', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_category': category,
      'p_amount': amount,
      'p_account_id': accountId,
      'p_payment_method': 'cash',
      'p_description': description ?? category,
    });
  }

  @override
  Future<List<CashbookEntry>> getCashbookEntries({
    int workspaceId = 1,
    int? accountId,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    var q = _sb
        .from('ledger_entries')
        .select('*, accounts(name)')
        .eq('workspace_id', workspaceId)
        .not('account_id', 'is', null);
    if (accountId != null) {
      q = q.eq('account_id', accountId);
    }
    if (fromDate != null) {
      q = q.gte('created_at', fromDate.toIso8601String());
    }
    if (toDate != null) {
      q = q.lte('created_at', toDate.toIso8601String());
    }
    final rows = await q.order('created_at', ascending: true).limit(300);
    double running = 0.0;
    return rows.map<CashbookEntry>((r) {
      final debit = (r['debit'] as num?)?.toDouble() ?? 0.0;
      final credit = (r['credit'] as num?)?.toDouble() ?? 0.0;
      running += (debit - credit);
      final acc = r['accounts'] is Map ? r['accounts'] as Map : null;
      final refType = r['reference_type']?.toString() ?? 'ledger';
      final type = refType.contains('transfer')
          ? 'transfer'
          : (debit > 0 ? 'receipt' : 'payment');
      return CashbookEntry(
        date: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
        description: r['description']?.toString() ?? r['category']?.toString() ?? '',
        referenceNo: r['reference_id']?.toString(),
        accountName: acc?['name']?.toString() ?? 'Account',
        type: type,
        debit: debit,
        credit: credit,
        runningBalance: running,
      );
    }).toList().reversed.toList();
  }

  @override
  Future<FinancialDashboardMetrics> getFinancialDashboardMetrics({
    int workspaceId = 1,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final accounts = await getAccounts(workspaceId: workspaceId);
    double cash = 0, bank = 0, upi = 0;
    for (final a in accounts) {
      final t = a.type.toLowerCase();
      if (t == 'cash') {
        cash += a.balance;
      } else if (t == 'upi') {
        upi += a.balance;
      } else {
        bank += a.balance;
      }
    }

    final custRows = await _sb
        .from('customers')
        .select('balance')
        .eq('workspace_id', workspaceId)
        .gt('balance', 0);
    final receivables = custRows.fold<double>(0.0, (s, r) => s + ((r['balance'] as num?)?.toDouble() ?? 0.0));

    final supRows = await _sb
        .from('suppliers')
        .select('balance')
        .eq('workspace_id', workspaceId)
        .gt('balance', 0);
    final payables = supRows.fold<double>(0.0, (s, r) => s + ((r['balance'] as num?)?.toDouble() ?? 0.0));

    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1).toIso8601String();
    final expRows = await _sb
        .from('expenses')
        .select('amount')
        .eq('workspace_id', workspaceId)
        .neq('status', 'cancelled')
        .gte('expense_date', monthStart);
    final monthlyExp = expRows.fold<double>(0.0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0.0));

    final todayStart = DateTime(now.year, now.month, now.day).toIso8601String();
    final todayLedger = await _sb
        .from('ledger_entries')
        .select('debit, credit')
        .eq('workspace_id', workspaceId)
        .not('account_id', 'is', null)
        .gte('created_at', todayStart);
    double todayIn = 0, todayOut = 0;
    for (final r in todayLedger) {
      todayIn += (r['debit'] as num?)?.toDouble() ?? 0.0;
      todayOut += (r['credit'] as num?)?.toDouble() ?? 0.0;
    }

    final payrollRows = await _sb
        .from('payroll_records')
        .select('net_salary')
        .eq('workspace_id', workspaceId)
        .eq('status', 'paid');
    final payrollPaid = payrollRows.fold<double>(0.0, (s, r) => s + ((r['net_salary'] as num?)?.toDouble() ?? 0.0));

    final incRows = await _sb
        .from('incentive_claims')
        .select('amount')
        .eq('workspace_id', workspaceId)
        .eq('status', 'paid');
    final incPaid = incRows.fold<double>(0.0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0.0));

    return FinancialDashboardMetrics(
      totalCash: cash,
      totalBank: bank,
      totalUpi: upi,
      totalLiquidBalance: cash + bank + upi,
      todayCollections: todayIn,
      todayPayments: todayOut,
      monthlyExpenses: monthlyExp,
      customerReceivables: receivables,
      supplierPayables: payables,
      payrollPaid: payrollPaid,
      incentivesPaid: incPaid,
    );
  }

  @override
  Future<Map<String, dynamic>> getProfitAndLossReport({
    int workspaceId = 1,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    var salesQ = _sb
        .from('sales')
        .select('total, tax_total')
        .eq('workspace_id', workspaceId)
        .eq('status', 'completed');
    if (fromDate != null) salesQ = salesQ.gte('created_at', fromDate.toIso8601String());
    if (toDate != null) salesQ = salesQ.lte('created_at', toDate.toIso8601String());
    final sales = await salesQ;
    final revenue = sales.fold<double>(0.0, (s, r) => s + ((r['total'] as num?)?.toDouble() ?? 0.0));

    var expQ = _sb
        .from('expenses')
        .select('amount')
        .eq('workspace_id', workspaceId)
        .neq('status', 'cancelled');
    if (fromDate != null) expQ = expQ.gte('expense_date', fromDate.toIso8601String());
    if (toDate != null) expQ = expQ.lte('expense_date', toDate.toIso8601String());
    final expenses = await expQ;
    final totalExp = expenses.fold<double>(0.0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0.0));

    return {
      'revenue': revenue,
      'expenses': totalExp,
      'netProfit': revenue - totalExp,
    };
  }
}
