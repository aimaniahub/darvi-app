import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabasePurchaseRepository implements PurchaseRepository {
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

  @override
  Future<int> createPurchaseInvoice(PurchaseInvoiceInput input) async {
    final itemsPayload = input.items.map((it) {
      return {
        'product_id': it.productId,
        'qty': it.qty,
        'unit_cost': it.unitCost,
        'gst_rate': it.gstRate,
        'discount': it.discount,
        'line_total': it.lineTotal,
        'batch_number': it.batchNumber,
        'expiry_date': it.expiryDate?.toIso8601String(),
      };
    }).toList();

    final res = await _sb.rpc('create_purchase_invoice', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_supplier_id': input.supplierId,
      'p_items': itemsPayload,
      'p_paid': input.paid,
      'p_account_id': input.accountId,
      'p_notes': input.notes,
    });
    final map = Map<String, dynamic>.from(res as Map);
    return (map['purchase_invoice_id'] as num).toInt();
  }

  @override
  Future<List<Map<String, dynamic>>> getPurchaseInvoices({
    int workspaceId = 1,
    String? searchQuery,
    String? statusFilter,
    DateTime? fromDate,
    DateTime? toDate,
    int? supplierId,
  }) async {
    var q = _sb
        .from('purchase_invoices')
        .select('*, suppliers(name)')
        .eq('workspace_id', workspaceId);
    if (supplierId != null) q = q.eq('supplier_id', supplierId);
    if (statusFilter != null && statusFilter.isNotEmpty && statusFilter != 'all') {
      q = q.eq('status', statusFilter);
    }
    if (fromDate != null) q = q.gte('invoice_date', fromDate.toIso8601String());
    if (toDate != null) q = q.lte('invoice_date', toDate.toIso8601String());
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      q = q.ilike('invoice_no', '%${searchQuery.trim()}%');
    }
    final rows = await q.order('created_at', ascending: false).limit(300);
    return rows.map<Map<String, dynamic>>((r) {
      final m = Map<String, dynamic>.from(r);
      final sup = m['suppliers'] is Map ? m['suppliers'] as Map : null;
      m['supplier_name'] = sup?['name']?.toString() ?? 'Supplier #${m['supplier_id']}';
      return m;
    }).toList();
  }

  @override
  Future<Map<String, dynamic>?> getPurchaseInvoiceDetail(int id) async {
    final inv = await _sb
        .from('purchase_invoices')
        .select('*, suppliers(name, phone, gstin, address)')
        .eq('id', id)
        .maybeSingle();
    if (inv == null) return null;
    final items = await _sb
        .from('purchase_invoice_items')
        .select('*, products(name, sku, unit)')
        .eq('purchase_invoice_id', id)
        .order('id');
    return {
      'invoice': inv,
      'items': items,
    };
  }

  @override
  Future<void> editPurchaseInvoice(int id, PurchaseInvoiceInput input) async {
    await _sb.from('purchase_invoices').update({
      'supplier_id': input.supplierId,
      'invoice_no': input.supplierInvoiceNo,
      'subtotal': input.subtotal,
      'tax_total': input.taxTotal,
      'total_amount': input.total,
      'notes': input.notes,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', id).eq('workspace_id', input.workspaceId);
  }

  @override
  Future<void> cancelPurchaseInvoice(int id, {String? reason}) async {
    await _sb.from('purchase_invoices').update({
      'status': 'cancelled',
      'notes': reason ?? 'Cancelled',
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', id);
  }

  @override
  Future<void> recordPurchasePayment({
    required int purchaseInvoiceId,
    required int accountId,
    required double amount,
    String? referenceNo,
    String? narration,
    DateTime? paymentDate,
  }) async {
    await _sb.rpc('record_purchase_invoice_payment', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_purchase_invoice_id': purchaseInvoiceId,
      'p_account_id': accountId,
      'p_amount': amount,
      'p_reference_no': referenceNo,
      'p_notes': narration ?? 'Purchase invoice #$purchaseInvoiceId payment',
    });
  }

  @override
  Future<int> createPurchaseReturn(PurchaseReturnInput input) async {
    final itemsPayload = input.items
        .map((item) => {
              'product_id': item.productId,
              'qty': item.quantity,
              'unit_cost': item.unitCost,
            })
        .toList();

    final res = await _sb.rpc('create_purchase_return', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_purchase_invoice_id': input.purchaseInvoiceId,
      'p_items': itemsPayload,
      'p_reason': input.reason,
    });
    final map = Map<String, dynamic>.from(res as Map);
    return (map['purchase_return_id'] as num).toInt();
  }

  @override
  Future<List<PurchaseReturnModel>> getPurchaseReturns({
    int workspaceId = 1,
    int? purchaseInvoiceId,
    int? supplierId,
  }) async {
    var q = _sb
        .from('purchase_returns')
        .select('*, suppliers(name), purchase_invoices(invoice_no)')
        .eq('workspace_id', workspaceId);
    if (purchaseInvoiceId != null) q = q.eq('purchase_invoice_id', purchaseInvoiceId);
    if (supplierId != null) q = q.eq('supplier_id', supplierId);
    final rows = await q.order('created_at', ascending: false);
    return rows.map<PurchaseReturnModel>((r) {
      final sup = r['suppliers'] is Map ? r['suppliers'] as Map : null;
      final inv = r['purchase_invoices'] is Map ? r['purchase_invoices'] as Map : null;
      return PurchaseReturnModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        purchaseInvoiceId: (r['purchase_invoice_id'] as num).toInt(),
        supplierId: (r['supplier_id'] as num).toInt(),
        debitNoteNumber: r['debit_note_number']?.toString() ?? '',
        returnDate: DateTime.tryParse(r['return_date']?.toString() ?? '') ?? DateTime.now(),
        subtotal: (r['subtotal'] as num?)?.toDouble() ?? 0.0,
        taxTotal: (r['tax_total'] as num?)?.toDouble() ?? 0.0,
        totalAmount: (r['total_amount'] as num?)?.toDouble() ?? 0.0,
        reason: r['reason']?.toString(),
        status: r['status']?.toString() ?? 'completed',
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
        supplierName: sup?['name']?.toString(),
        invoiceNumber: inv?['invoice_no']?.toString(),
      );
    }).toList();
  }

  @override
  Future<Map<String, dynamic>?> getPurchaseReturnDetail(int returnId) async {
    final ret = await _sb
        .from('purchase_returns')
        .select('*, suppliers(name)')
        .eq('id', returnId)
        .maybeSingle();
    if (ret == null) return null;
    final items = await _sb
        .from('purchase_return_items')
        .select('*, products(name, sku)')
        .eq('purchase_return_id', returnId);
    return {'return': ret, 'items': items};
  }

  @override
  Future<PurchaseDashboardMetrics> getPurchaseDashboardMetrics({
    int workspaceId = 1,
    DateTime? fromDate,
    DateTime? toDate,
    int? supplierId,
    String? paymentStatus,
  }) async {
    var q = _sb
        .from('purchase_invoices')
        .select('total_amount, paid_amount, status, invoice_date')
        .eq('workspace_id', workspaceId)
        .neq('status', 'cancelled');
    if (supplierId != null) q = q.eq('supplier_id', supplierId);
    if (paymentStatus != null && paymentStatus.isNotEmpty) q = q.eq('status', paymentStatus);
    if (fromDate != null) q = q.gte('invoice_date', fromDate.toIso8601String());
    if (toDate != null) q = q.lte('invoice_date', toDate.toIso8601String());

    final rows = await q;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final monthStart = DateTime(now.year, now.month, 1);

    double total = 0, today = 0, month = 0, paid = 0;
    int pendingCount = 0;
    for (final r in rows) {
      final t = (r['total_amount'] as num?)?.toDouble() ?? 0.0;
      final p = (r['paid_amount'] as num?)?.toDouble() ?? 0.0;
      final dt = DateTime.tryParse(r['invoice_date']?.toString() ?? '');
      total += t;
      paid += p;
      if (t - p > 0.01) pendingCount++;
      if (dt != null) {
        if (!dt.isBefore(todayStart)) today += t;
        if (!dt.isBefore(monthStart)) month += t;
      }
    }

    final returnsRows = await _sb
        .from('purchase_returns')
        .select('total_amount')
        .eq('workspace_id', workspaceId);
    final returnsTotal = returnsRows.fold<double>(
      0.0,
      (s, r) => s + ((r['total_amount'] as num?)?.toDouble() ?? 0.0),
    );

    final recentMoves = await _sb
        .from('stock_movements')
        .select('*, products(name, sku)')
        .eq('workspace_id', workspaceId)
        .eq('type', 'inward')
        .order('created_at', ascending: false)
        .limit(10);

    return PurchaseDashboardMetrics(
      totalPurchases: total,
      todayPurchases: today,
      monthlyPurchases: month,
      totalPaid: paid,
      totalOutstanding: (total - paid) < 0 ? 0.0 : (total - paid),
      pendingSupplierPayments: pendingCount,
      invoicesCount: rows.length,
      returnsTotal: returnsTotal,
      recentReceivedStock: recentMoves.map((e) => Map<String, dynamic>.from(e)).toList(),
    );
  }

  @override
  Future<Map<String, dynamic>> getPurchaseReport({
    int workspaceId = 1,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final invoices = await getPurchaseInvoices(
      workspaceId: workspaceId,
      fromDate: fromDate,
      toDate: toDate,
    );
    final total = invoices.fold<double>(0.0, (s, r) => s + ((r['total_amount'] as num?)?.toDouble() ?? 0.0));
    final paid = invoices.fold<double>(0.0, (s, r) => s + ((r['paid_amount'] as num?)?.toDouble() ?? 0.0));
    return {
      'count': invoices.length,
      'total': total,
      'paid': paid,
      'outstanding': total - paid,
      'invoices': invoices,
    };
  }
}
