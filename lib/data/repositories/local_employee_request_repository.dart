import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/models/app_models.dart';
import '../../core/models/employee_request_model.dart';
import '../../core/services/supabase_sync_service.dart';
import '../../domain/repositories/repositories.dart';
import '../local/db/app_database.dart';

class LocalEmployeeRequestRepository {
  LocalEmployeeRequestRepository(
    this._db,
    this._salesRepository,
    this._quotationRepository,
  );

  final AppDatabase _db;
  final SalesRepository _salesRepository;
  final QuotationRepository _quotationRepository;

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
    await _db.ensureEmployeeRequestsTable();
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

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final payloadStr = jsonEncode(payload);
    final reqId = await _db.customInsert(
      '''
      INSERT INTO employee_requests (
        request_type, reference_no, employee_name, customer_id, customer_name,
        customer_phone, payload_json, total_amount, status, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?)
      ''',
      variables: [
        Variable.withString('bill'),
        Variable.withString(refNo),
        Variable.withString(employeeName),
        customerId != null ? Variable.withInt(customerId) : const Variable<int>(null),
        Variable.withString(customerName),
        customerPhone != null ? Variable.withString(customerPhone) : const Variable<String>(null),
        Variable.withString(payloadStr),
        Variable.withReal(totalAmount),
        Variable.withInt(nowMs),
      ],
    );
    await SupabaseSyncService().pushEmployeeRequest(
      referenceNo: refNo,
      requestType: 'bill',
      employeeName: employeeName,
      customerName: customerName,
      payloadJson: payloadStr,
      totalAmount: totalAmount,
      status: 'pending',
    );
    return reqId;
  }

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
    await _db.ensureEmployeeRequestsTable();
    final payload = {
      'quotationNumber': quotationNumber,
      'notes': notes,
      'items': items,
    };

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final payloadStr = jsonEncode(payload);
    final reqId = await _db.customInsert(
      '''
      INSERT INTO employee_requests (
        request_type, reference_no, employee_name, customer_name,
        customer_phone, payload_json, total_amount, status, quotation_id, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?)
      ''',
      variables: [
        Variable.withString('quotation'),
        Variable.withString(quotationNumber),
        Variable.withString(employeeName),
        Variable.withString(customerName),
        customerPhone != null ? Variable.withString(customerPhone) : const Variable<String>(null),
        Variable.withString(payloadStr),
        Variable.withReal(totalAmount),
        Variable.withInt(quotationId),
        Variable.withInt(nowMs),
      ],
    );
    await SupabaseSyncService().pushEmployeeRequest(
      referenceNo: quotationNumber,
      requestType: 'quotation',
      employeeName: employeeName,
      customerName: customerName,
      payloadJson: payloadStr,
      totalAmount: totalAmount,
      status: 'pending',
    );
    return reqId;
  }

  Future<List<EmployeeRequestModel>> getRequests({
    String? statusFilter,
    String? employeeNameFilter,
  }) async {
    await _db.ensureEmployeeRequestsTable();
    final hasStatus = statusFilter != null && statusFilter.isNotEmpty && statusFilter != 'all';
    final hasEmp = employeeNameFilter != null && employeeNameFilter.trim().isNotEmpty;
    final whereParts = <String>[];
    final vars = <Variable>[];
    if (hasStatus) {
      whereParts.add('status = ?');
      vars.add(Variable.withString(statusFilter));
    }
    if (hasEmp) {
      whereParts.add('LOWER(employee_name) = ?');
      vars.add(Variable.withString(employeeNameFilter.trim().toLowerCase()));
    }
    final whereSql = whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final rows = await _db.customSelect(
      'SELECT * FROM employee_requests $whereSql ORDER BY created_at DESC',
      variables: vars,
    ).get();

    return rows.map((row) {
      final d = row.data;
      return EmployeeRequestModel(
        id: d['id'] as int,
        requestType: d['request_type'] as String,
        referenceNo: d['reference_no'] as String,
        employeeName: d['employee_name'] as String,
        customerId: d['customer_id'] as int?,
        customerName: d['customer_name'] as String,
        customerPhone: d['customer_phone'] as String?,
        payloadJson: d['payload_json'] as String,
        totalAmount: (d['total_amount'] as num).toDouble(),
        status: d['status'] as String,
        adminNote: d['admin_note'] as String?,
        saleId: d['sale_id'] as int?,
        quotationId: d['quotation_id'] as int?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(d['created_at'] as int),
        reviewedAt: d['reviewed_at'] != null
            ? DateTime.fromMillisecondsSinceEpoch(d['reviewed_at'] as int)
            : null,
      );
    }).toList();
  }

  Future<int> getPendingCount() async {
    await _db.ensureEmployeeRequestsTable();
    final rows = await _db.customSelect(
      "SELECT COUNT(*) AS cnt FROM employee_requests WHERE status = 'pending'",
    ).get();
    if (rows.isEmpty) return 0;
    return rows.first.read<int>('cnt');
  }

  PaymentMethod _parsePaymentMethod(String? raw) {
    return PaymentMethod.values.firstWhere(
      (m) => m.value == raw,
      orElse: () => PaymentMethod.cash,
    );
  }

  Future<void> approveRequest(EmployeeRequestModel request, {String? adminNote}) async {
    await _db.ensureEmployeeRequestsTable();
    int? createdSaleId = request.saleId;

    if (request.isBill && createdSaleId == null) {
      final p = request.payload;
      final rawItems = request.items;
      final cartItems = rawItems
          .map((m) => CartItem(
                productId: m['productId'] as int,
                name: m['name'] as String,
                sku: (m['sku'] as String?) ?? 'SKU-${m['productId']}',
                cost: (m['cost'] as num?)?.toDouble() ?? 0.0,
                price: (m['price'] as num).toDouble(),
                qty: (m['qty'] as num).round(),
                discount: (m['discount'] as num?)?.toDouble() ?? 0.0,
                unit: (m['unit'] as String?) ?? 'pcs',
                batchId: m['batchId'] as int?,
              ))
          .toList();

      final rawSplits = (p['splitPayments'] as List?) ?? [];
      final splits = rawSplits
          .whereType<Map>()
          .map((s) => SplitPaymentItem(
                method: _parsePaymentMethod(s['method'] as String?),
                amount: (s['amount'] as num).toDouble(),
                accountId: s['accountId'] as int?,
                referenceNo: s['referenceNo'] as String?,
              ))
          .toList();

      final input = SaleCheckoutInput(
        items: cartItems,
        customerId: request.customerId,
        cashierName: request.employeeName,
        orderDiscount: (p['orderDiscount'] as num?)?.toDouble() ?? 0.0,
        taxEnabled: (p['taxEnabled'] as bool?) ?? false,
        taxRate: (p['taxRate'] as num?)?.toDouble() ?? 0.18,
        paymentMethod: _parsePaymentMethod(p['paymentMethod'] as String?),
        paymentAccountId: p['paymentAccountId'] as int?,
        paymentReference: p['paymentReference'] as String?,
        splitPayments: splits.isNotEmpty ? splits : null,
        paid: (p['paid'] as num?)?.toDouble() ?? request.totalAmount,
        notes: p['notes'] as String?,
      );

      final result = await _salesRepository.checkout(input);
      createdSaleId = result.saleId;
    } else if (request.isQuotation && request.quotationId != null) {
      await _quotationRepository.updateQuotationStatus(request.quotationId!, 'accepted');
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await _db.customUpdate(
      '''
      UPDATE employee_requests
      SET status = 'approved', admin_note = ?, sale_id = ?, reviewed_at = ?
      WHERE id = ?
      ''',
      variables: [
        adminNote != null && adminNote.trim().isNotEmpty
            ? Variable.withString(adminNote.trim())
            : const Variable<String>(null),
        createdSaleId != null ? Variable.withInt(createdSaleId) : const Variable<int>(null),
        Variable.withInt(nowMs),
        Variable.withInt(request.id),
      ],
    );
    await SupabaseSyncService().pushEmployeeRequest(
      referenceNo: request.referenceNo,
      requestType: request.requestType,
      employeeName: request.employeeName,
      customerName: request.customerName,
      payloadJson: request.payloadJson,
      totalAmount: request.totalAmount,
      status: 'approved',
      adminNote: adminNote,
      reviewedAt: DateTime.now(),
    );
  }

  Future<void> rejectRequest(EmployeeRequestModel request, {String? adminNote}) async {
    await _db.ensureEmployeeRequestsTable();
    if (request.isQuotation && request.quotationId != null) {
      await _quotationRepository.updateQuotationStatus(request.quotationId!, 'rejected');
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await _db.customUpdate(
      '''
      UPDATE employee_requests
      SET status = 'rejected', admin_note = ?, reviewed_at = ?
      WHERE id = ?
      ''',
      variables: [
        adminNote != null && adminNote.trim().isNotEmpty
            ? Variable.withString(adminNote.trim())
            : const Variable<String>(null),
        Variable.withInt(nowMs),
        Variable.withInt(request.id),
      ],
    );
    await SupabaseSyncService().pushEmployeeRequest(
      referenceNo: request.referenceNo,
      requestType: request.requestType,
      employeeName: request.employeeName,
      customerName: request.customerName,
      payloadJson: request.payloadJson,
      totalAmount: request.totalAmount,
      status: 'rejected',
      adminNote: adminNote,
      reviewedAt: DateTime.now(),
    );
  }
}
