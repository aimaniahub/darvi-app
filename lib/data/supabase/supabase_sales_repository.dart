import 'dart:convert';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseSalesRepository implements SalesRepository {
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
  Future<SaleCheckoutResult> checkout(SaleCheckoutInput input) async {
    if (input.items.isEmpty) {
      throw AppException('Cannot checkout an empty cart');
    }

    final itemsPayload = input.items
        .map((item) => {
              'product_id': item.productId,
              'qty': item.qty,
              'price': item.price,
              'discount': item.discount,
              'gst_rate': item.gstRate,
              'batch_number': item.batchNumber,
              'unit': item.unit,
            })
        .toList();

    final paymentsPayload = (input.splitPayments != null && input.splitPayments!.isNotEmpty)
        ? input.splitPayments!
            .map((p) => {
                  'method': p.method.value,
                  'amount': p.amount,
                  'account_id': p.accountId ?? input.paymentAccountId,
                  'reference_no': p.referenceNo ?? input.paymentReference,
                })
            .toList()
        : [
            {
              'method': input.paymentMethod.value,
              'amount': input.paid,
              'account_id': input.paymentAccountId,
              'reference_no': input.paymentReference,
            },
          ];

    final res = await _sb.rpc('create_pos_sale', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_customer_id': input.customerId,
      'p_items': itemsPayload,
      'p_payments': paymentsPayload,
      'p_order_discount': input.orderDiscount,
      'p_payment_method': input.paymentMethod.value,
      'p_notes': input.notes,
    });

    final map = Map<String, dynamic>.from(res as Map);
    final total = (map['total'] as num?)?.toDouble() ?? 0.0;
    final paid = (map['paid'] as num?)?.toDouble() ?? 0.0;
    final change = (map['change_amount'] as num?)?.toDouble() ?? (paid > total ? paid - total : 0.0);

    return SaleCheckoutResult(
      saleId: (map['sale_id'] as num).toInt(),
      invoiceNo: map['invoice_no']?.toString() ?? '',
      total: total,
      paid: paid,
      change: change,
    );
  }

  @override
  Future<List<SaleSummary>> getInvoices({
    InvoiceFilter filter = const InvoiceFilter(),
    int workspaceId = 1,
  }) async {
    var q = _sb
        .from('sales')
        .select('id, invoice_no, created_at, total, payment_method, status, employee_id')
        .eq('workspace_id', workspaceId);

    if (filter.from != null) {
      q = q.gte('created_at', filter.from!.toIso8601String());
    }
    if (filter.to != null) {
      q = q.lte('created_at', filter.to!.toIso8601String());
    }
    if (filter.paymentMethod != null) {
      q = q.eq('payment_method', filter.paymentMethod!.value);
    }

    final rows = await q.order('created_at', ascending: false).limit(500);
    return rows.map<SaleSummary>((r) {
      return SaleSummary(
        id: (r['id'] as num).toInt(),
        invoiceNo: r['invoice_no']?.toString() ?? '',
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
        total: (r['total'] as num?)?.toDouble() ?? 0.0,
        paymentMethod: PaymentMethodX.fromValue(r['payment_method']?.toString() ?? 'cash'),
        status: SaleStatusX.fromValue(r['status']?.toString() ?? 'completed'),
        employeeId: (r['employee_id'] as num?)?.toInt(),
      );
    }).toList();
  }

  @override
  Future<SaleDetailView?> getInvoiceDetail(int saleId, {int? workspaceId}) async {
    var q = _sb.from('sales').select().eq('id', saleId);
    if (workspaceId != null) {
      q = q.eq('workspace_id', workspaceId);
    }
    final r = await q.maybeSingle();
    if (r == null) return null;

    final itemsRows = await _sb
        .from('sale_items')
        .select()
        .eq('sale_id', saleId)
        .order('id');

    final sale = SaleView(
      id: (r['id'] as num).toInt(),
      invoiceNo: r['invoice_no']?.toString() ?? '',
      createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      customerId: (r['customer_id'] as num?)?.toInt(),
      subtotal: (r['subtotal'] as num?)?.toDouble() ?? 0.0,
      discountTotal: (r['discount_total'] as num?)?.toDouble() ?? 0.0,
      taxTotal: (r['tax_total'] as num?)?.toDouble() ?? 0.0,
      total: (r['total'] as num?)?.toDouble() ?? 0.0,
      paid: (r['paid'] as num?)?.toDouble() ?? 0.0,
      changeAmount: (r['change_amount'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: PaymentMethodX.fromValue(r['payment_method']?.toString() ?? 'cash'),
      status: SaleStatusX.fromValue(r['status']?.toString() ?? 'completed'),
      employeeId: (r['employee_id'] as num?)?.toInt(),
      cgstTotal: (r['cgst_total'] as num?)?.toDouble() ?? 0.0,
      sgstTotal: (r['sgst_total'] as num?)?.toDouble() ?? 0.0,
      igstTotal: (r['igst_total'] as num?)?.toDouble() ?? 0.0,
      roundOff: (r['round_off'] as num?)?.toDouble() ?? 0.0,
    );

    final items = itemsRows.map<SaleItemView>((it) {
      return SaleItemView(
        id: (it['id'] as num).toInt(),
        saleId: (it['sale_id'] as num).toInt(),
        productId: (it['product_id'] as num).toInt(),
        nameSnapshot: it['name_snapshot']?.toString() ?? '',
        costSnapshot: (it['cost_snapshot'] as num?)?.toDouble() ?? 0.0,
        priceSnapshot: (it['price_snapshot'] as num?)?.toDouble() ?? 0.0,
        qty: (it['qty'] as num?)?.toInt() ?? 0,
        returnedQty: (it['returned_qty'] as num?)?.toInt() ?? 0,
        discount: (it['discount'] as num?)?.toDouble() ?? 0.0,
        lineTotal: (it['line_total'] as num?)?.toDouble() ?? 0.0,
        batchNumber: it['batch_number']?.toString(),
        unit: it['unit']?.toString() ?? 'Unit',
      );
    }).toList();

    return SaleDetailView(sale: sale, items: items);
  }

  @override
  Future<ReturnResult> returnItems({
    required int saleId,
    required List<ReturnItemInput> items,
    UserRole? callerRole,
  }) async {
    final res = await _sb.rpc('process_sale_return', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_sale_id': saleId,
      'p_items': items.map((i) => {'sale_item_id': i.saleItemId, 'qty': i.qty}).toList(),
      'p_reason': 'Customer return',
    });
    final map = Map<String, dynamic>.from(res as Map);
    return ReturnResult(
      returnSaleId: (map['sale_id'] as num?)?.toInt() ?? saleId,
      invoiceNo: map['invoice_no']?.toString() ?? '',
    );
  }

  @override
  Future<List<HeldBillModel>> getHeldBills({int workspaceId = 1}) async {
    final rows = await _sb
        .from('held_bills')
        .select()
        .eq('workspace_id', workspaceId)
        .order('created_at', ascending: false);

    return rows.map<HeldBillModel>((r) {
      final rawItems = r['items_json'];
      final List<dynamic> itemsList = rawItems is String
          ? (jsonDecode(rawItems) as List<dynamic>)
          : (rawItems is List ? rawItems : const []);
      return HeldBillModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        referenceNote: r['reference_note']?.toString(),
        customerId: (r['customer_id'] as num?)?.toInt(),
        customerName: r['customer_name']?.toString(),
        customerPhone: r['customer_phone']?.toString(),
        items: itemsList
            .map((e) => CartItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        orderDiscount: (r['order_discount'] as num?)?.toDouble() ?? 0.0,
        taxEnabled: r['tax_enabled'] == true,
        taxRate: (r['tax_rate'] as num?)?.toDouble() ?? 0.18,
        subtotal: (r['subtotal'] as num?)?.toDouble() ?? 0.0,
        totalAmount: (r['total_amount'] as num?)?.toDouble() ?? 0.0,
        itemCount: (r['item_count'] as num?)?.toInt() ?? itemsList.length,
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<int> saveHeldBill(HeldBillModel bill) async {
    final payload = {
      'workspace_id': bill.workspaceId,
      'reference_note': bill.referenceNote,
      'customer_id': bill.customerId,
      'customer_name': bill.customerName,
      'customer_phone': bill.customerPhone,
      'items_json': bill.items.map((i) => i.toJson()).toList(),
      'order_discount': bill.orderDiscount,
      'tax_enabled': bill.taxEnabled,
      'tax_rate': bill.taxRate,
      'subtotal': bill.subtotal,
      'total_amount': bill.totalAmount,
      'item_count': bill.itemCount,
    };
    if (bill.id != null && bill.id! > 0) {
      await _sb.from('held_bills').update(payload).eq('id', bill.id!);
      return bill.id!;
    }
    final row = await _sb.from('held_bills').insert(payload).select('id').single();
    return (row['id'] as num).toInt();
  }

  @override
  Future<void> deleteHeldBill(int id) async {
    await _sb.from('held_bills').delete().eq('id', id);
  }

  @override
  Future<void> deleteInvoiceCompletely(int saleId, {UserRole? callerRole}) async {
    await _sb.rpc('void_sale_with_audit', params: {
      'p_sale_id': saleId,
      'p_reason': 'Voided from invoices screen',
    });
  }
}
