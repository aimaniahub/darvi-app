import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabasePartyRepository implements PartyRepository {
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

  CustomerModel _mapCustomer(Map<String, dynamic> r) {
    return CustomerModel(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
      name: r['name']?.toString() ?? '',
      phone: r['phone']?.toString(),
      notes: r['notes']?.toString(),
      balance: (r['balance'] as num?)?.toDouble() ?? 0.0,
      gstin: r['gstin']?.toString(),
      address: r['address']?.toString(),
      creditLimit: (r['credit_limit'] as num?)?.toDouble() ?? 10000.0,
      code: r['code']?.toString(),
      alternatePhone: r['alternate_phone']?.toString(),
      email: r['email']?.toString(),
      state: r['state']?.toString() ?? 'Karnataka',
      customerType: r['customer_type']?.toString() ?? 'individual',
      creditPeriodDays: (r['credit_period_days'] as num?)?.toInt() ?? 30,
      isActive: r['is_active'] != false,
      openingBalance: (r['opening_balance'] as num?)?.toDouble() ?? 0.0,
    );
  }

  SupplierModel _mapSupplier(Map<String, dynamic> r) {
    return SupplierModel(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
      name: r['name']?.toString() ?? '',
      phone: r['phone']?.toString(),
      gstin: r['gstin']?.toString(),
      address: r['address']?.toString(),
      balance: (r['balance'] as num?)?.toDouble() ?? 0.0,
      code: r['code']?.toString(),
      contactPerson: r['contact_person']?.toString(),
      email: r['email']?.toString(),
      state: r['state']?.toString() ?? 'Karnataka',
      paymentTerms: r['payment_terms']?.toString() ?? '30 Days',
      isActive: r['is_active'] != false,
      openingBalance: (r['opening_balance'] as num?)?.toDouble() ?? 0.0,
      notes: r['notes']?.toString(),
    );
  }

  @override
  Future<List<CustomerModel>> getCustomers({
    int workspaceId = 1,
    bool activeOnly = false,
  }) async {
    var q = _sb.from('customers').select().eq('workspace_id', workspaceId);
    if (activeOnly) {
      q = q.eq('is_active', true);
    }
    final rows = await q.order('name');
    return rows.map<CustomerModel>((r) => _mapCustomer(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<CustomerModel?> getCustomerById(int id) async {
    final r = await _sb.from('customers').select().eq('id', id).maybeSingle();
    return r == null ? null : _mapCustomer(r);
  }

  @override
  Future<int> upsertCustomer({
    int? id,
    int workspaceId = 1,
    required String name,
    String? phone,
    String? notes,
    double balance = 0,
    String? gstin,
    String? address,
    double creditLimit = 10000.0,
    String? code,
    String? alternatePhone,
    String? email,
    String state = 'Karnataka',
    String customerType = 'individual',
    int creditPeriodDays = 30,
    bool isActive = true,
    double openingBalance = 0.0,
  }) async {
    final payload = {
      'workspace_id': workspaceId,
      'name': name.trim(),
      'phone': phone?.trim(),
      'notes': notes,
      'balance': balance,
      'gstin': gstin?.trim(),
      'address': address,
      'credit_limit': creditLimit,
      'code': code?.trim(),
      'alternate_phone': alternatePhone?.trim(),
      'email': email?.trim(),
      'state': state,
      'customer_type': customerType,
      'credit_period_days': creditPeriodDays,
      'is_active': isActive,
      'opening_balance': openingBalance,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null || id == 0) {
      final row = await _sb.from('customers').insert(payload).select('id').single();
      return (row['id'] as num).toInt();
    } else {
      await _sb.from('customers').update(payload).eq('id', id);
      return id;
    }
  }

  @override
  Future<void> deleteCustomer(int id) async {
    await _sb.from('customers').update({'is_active': false}).eq('id', id);
  }

  @override
  Future<List<SupplierModel>> getSuppliers({
    int workspaceId = 1,
    bool activeOnly = false,
  }) async {
    var q = _sb.from('suppliers').select().eq('workspace_id', workspaceId);
    if (activeOnly) {
      q = q.eq('is_active', true);
    }
    final rows = await q.order('name');
    return rows.map<SupplierModel>((r) => _mapSupplier(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<SupplierModel?> getSupplierById(int id) async {
    final r = await _sb.from('suppliers').select().eq('id', id).maybeSingle();
    return r == null ? null : _mapSupplier(r);
  }

  @override
  Future<int> upsertSupplier({
    int? id,
    int workspaceId = 1,
    required String name,
    String? phone,
    String? gstin,
    String? address,
    double balance = 0,
    String? code,
    String? contactPerson,
    String? email,
    String state = 'Karnataka',
    String paymentTerms = '30 Days',
    bool isActive = true,
    double openingBalance = 0.0,
    String? notes,
  }) async {
    final payload = {
      'workspace_id': workspaceId,
      'name': name.trim(),
      'phone': phone?.trim(),
      'gstin': gstin?.trim(),
      'address': address,
      'balance': balance,
      'code': code?.trim(),
      'contact_person': contactPerson?.trim(),
      'email': email?.trim(),
      'state': state,
      'payment_terms': paymentTerms,
      'is_active': isActive,
      'opening_balance': openingBalance,
      'notes': notes,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null || id == 0) {
      final row = await _sb.from('suppliers').insert(payload).select('id').single();
      return (row['id'] as num).toInt();
    } else {
      await _sb.from('suppliers').update(payload).eq('id', id);
      return id;
    }
  }

  @override
  Future<void> deleteSupplier(int id) async {
    await _sb.from('suppliers').update({'is_active': false}).eq('id', id);
  }

  @override
  Future<Map<String, dynamic>> getCustomerProfile(int customerId, {int workspaceId = 1}) async {
    final cust = await getCustomerById(customerId);
    final sales = await _sb
        .from('sales')
        .select('id, invoice_no, total, paid, status, created_at')
        .eq('workspace_id', workspaceId)
        .eq('customer_id', customerId)
        .order('created_at', ascending: false)
        .limit(50);
    return {
      'customer': cust,
      'sales': sales,
      'outstanding': cust?.balance ?? 0.0,
    };
  }

  @override
  Future<Map<String, dynamic>> getSupplierProfile(int supplierId, {int workspaceId = 1}) async {
    final sup = await getSupplierById(supplierId);
    final purchases = await _sb
        .from('purchase_invoices')
        .select('id, invoice_no, total_amount, paid_amount, status, invoice_date')
        .eq('workspace_id', workspaceId)
        .eq('supplier_id', supplierId)
        .order('created_at', ascending: false)
        .limit(50);
    return {
      'supplier': sup,
      'purchases': purchases,
      'outstanding': sup?.balance ?? 0.0,
    };
  }

  @override
  Future<void> recordCustomerCollection({
    int workspaceId = 1,
    required int customerId,
    required int accountId,
    required double amount,
    String? referenceNo,
    String? narration,
    DateTime? paymentDate,
    List<Map<String, dynamic>>? invoiceAllocations,
  }) async {
    await _sb.rpc('record_party_payment', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_party_type': 'customer',
      'p_party_id': customerId,
      'p_account_id': accountId,
      'p_amount': amount,
      'p_direction': 'in',
      'p_payment_method': 'cash',
      'p_reference_no': referenceNo,
      'p_notes': narration ?? 'Customer collection',
    });
  }

  @override
  Future<void> recordSupplierPayout({
    int workspaceId = 1,
    required int supplierId,
    required int accountId,
    required double amount,
    String? referenceNo,
    String? narration,
    DateTime? paymentDate,
    List<Map<String, dynamic>>? invoiceAllocations,
  }) async {
    await _sb.rpc('record_party_payment', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_party_type': 'supplier',
      'p_party_id': supplierId,
      'p_account_id': accountId,
      'p_amount': amount,
      'p_direction': 'out',
      'p_payment_method': 'bank_transfer',
      'p_reference_no': referenceNo,
      'p_notes': narration ?? 'Supplier payout',
    });
  }

  @override
  Future<void> adjustPartyOpeningBalance({
    int workspaceId = 1,
    required String partyType,
    required int partyId,
    required double newOpeningBalance,
    required String reason,
  }) async {
    final table = partyType == 'supplier' ? 'suppliers' : 'customers';
    await _sb.from(table).update({
      'opening_balance': newOpeningBalance,
      'balance': newOpeningBalance,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', partyId).eq('workspace_id', workspaceId);
  }
}
