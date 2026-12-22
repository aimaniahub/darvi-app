import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/models/employee_request_model.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseEmployeeRequestRepository implements EmployeeRequestRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  EmployeeRequestModel _mapRequest(Map<String, dynamic> r) {
    final rawPayload = r['payload_json'];
    final payloadStr = rawPayload is String ? rawPayload : jsonEncode(rawPayload ?? {});
    return EmployeeRequestModel(
      id: (r['id'] as num).toInt(),
      requestType: r['request_type']?.toString() ?? 'bill',
      referenceNo: r['reference_no']?.toString() ?? '',
      employeeName: r['employee_name']?.toString() ?? '',
      customerId: (r['customer_id'] as num?)?.toInt(),
      customerName: r['customer_name']?.toString() ?? '',
      customerPhone: r['customer_phone']?.toString(),
      payloadJson: payloadStr,
      totalAmount: (r['total_amount'] as num?)?.toDouble() ?? 0.0,
      status: r['status']?.toString() ?? 'pending',
      adminNote: r['admin_note']?.toString(),
      saleId: (r['sale_id'] as num?)?.toInt(),
      quotationId: (r['quotation_id'] as num?)?.toInt(),
      createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      reviewedAt: r['reviewed_at'] != null ? DateTime.tryParse(r['reviewed_at'].toString()) : null,
    );
  }

  @override
  Future<int> submitBillRequest({
    required String employeeName,
    int? customerId,
    required String customerName,
    String? customerPhone,
    required SaleCheckoutInput checkoutInput,
    required List<CartItem> cartItems,
    required double subtotal,
    required double discountTotal,
    required double taxTotal,
    required double totalAmount,
  }) async {
    final refNo = 'REQ-BILL-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    final payload = {
      'subtotal': subtotal,
      'discountTotal': discountTotal,
      'taxTotal': taxTotal,
      'total': totalAmount,
      'orderDiscount': checkoutInput.orderDiscount,
      'paid': checkoutInput.paid,
      'paymentMethod': checkoutInput.paymentMethod.value,
      'paymentAccountId': checkoutInput.paymentAccountId,
      'paymentReference': checkoutInput.paymentReference,
      'notes': checkoutInput.notes,
      'taxEnabled': checkoutInput.taxEnabled,
      'taxRate': checkoutInput.taxRate,
      'splitPayments': (checkoutInput.splitPayments ?? [])
          .map((s) => {
                'method': s.method.value,
                'amount': s.amount,
                'accountId': s.accountId,
                'referenceNo': s.referenceNo,
              })
          .toList(),
      'items': cartItems
          .map((c) => {
                'productId': c.productId,
                'name': c.name,
                'sku': c.sku,
                'cost': c.cost,
                'qty': c.qty,
                'price': c.price,
                'discount': c.discount,
                'lineTotal': c.lineTotal,
                'unit': c.unit,
                'batchId': c.batchId,
              })
          .toList(),
    };

    final row = await _sb.from('employee_requests').insert({
      'workspace_id': checkoutInput.workspaceId ?? 1,
      'request_type': 'bill',
      'reference_no': refNo,
      'employee_id': checkoutInput.employeeId,
      'employee_name': employeeName,
      'customer_id': customerId,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'payload_json': jsonEncode(payload),
      'total_amount': totalAmount,
      'status': 'pending',
    }).select('id').single();

    return (row['id'] as num).toInt();
  }

  @override
  Future<int> submitQuotationRequest({
    required String employeeName,
    required int quotationId,
    required String quotationNumber,
    required String customerName,
    String? customerPhone,
    required double totalAmount,
    required List<Map<String, dynamic>> items,
    String? notes,
  }) async {
    final payload = {
      'quotationNumber': quotationNumber,
      'notes': notes,
      'items': items,
    };

    final row = await _sb.from('employee_requests').insert({
      'request_type': 'quotation',
      'reference_no': quotationNumber,
      'employee_name': employeeName,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'payload_json': jsonEncode(payload),
      'total_amount': totalAmount,
      'status': 'pending',
      'quotation_id': quotationId,
    }).select('id').single();

    return (row['id'] as num).toInt();
  }

  @override
  Future<List<EmployeeRequestModel>> getRequests({
    String? statusFilter,
    String? employeeNameFilter,
  }) async {
    var q = _sb.from('employee_requests').select();
    if (statusFilter != null && statusFilter.isNotEmpty && statusFilter != 'all') {
      q = q.eq('status', statusFilter);
    }
    if (employeeNameFilter != null && employeeNameFilter.trim().isNotEmpty) {
      q = q.ilike('employee_name', employeeNameFilter.trim());
    }
    final rows = await q.order('created_at', ascending: false).limit(200);
    return rows
        .map<EmployeeRequestModel>((r) => _mapRequest(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<int> getPendingCount() async {
    final rows = await _sb
        .from('employee_requests')
        .select('id')
        .eq('status', 'pending');
    return rows.length;
  }

  @override
  Future<void> approveRequest(EmployeeRequestModel request, {String? adminNote}) async {
    await _sb.rpc('approve_employee_request', params: {
      'p_request_id': request.id,
      'p_approve': true,
      'p_admin_note': adminNote,
    });
  }

  @override
  Future<void> rejectRequest(EmployeeRequestModel request, {String? adminNote}) async {
    await _sb.rpc('approve_employee_request', params: {
      'p_request_id': request.id,
      'p_approve': false,
      'p_admin_note': adminNote,
    });
  }
}
