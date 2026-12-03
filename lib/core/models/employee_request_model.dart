import 'dart:convert';
import 'package:equatable/equatable.dart';

class EmployeeRequestModel extends Equatable {
  const EmployeeRequestModel({
    required this.id,
    required this.requestType,
    required this.referenceNo,
    required this.employeeName,
    this.customerId,
    required this.customerName,
    this.customerPhone,
    required this.payloadJson,
    required this.totalAmount,
    required this.status,
    this.adminNote,
    this.saleId,
    this.quotationId,
    required this.createdAt,
    this.reviewedAt,
  });

  final int id;
  final String requestType; // 'bill' or 'quotation'
  final String referenceNo;
  final String employeeName;
  final int? customerId;
  final String customerName;
  final String? customerPhone;
  final String payloadJson;
  final double totalAmount;
  final String status; // 'pending', 'approved', 'rejected'
  final String? adminNote;
  final int? saleId;
  final int? quotationId;
  final DateTime createdAt;
  final DateTime? reviewedAt;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';
  bool get isBill => requestType == 'bill';
  bool get isQuotation => requestType == 'quotation';

  Map<String, dynamic> get payload {
    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {};
  }

  List<Map<String, dynamic>> get items {
    final raw = payload['items'];
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  @override
  List<Object?> get props => [
        id,
        requestType,
        referenceNo,
        employeeName,
        customerId,
        customerName,
        customerPhone,
        payloadJson,
        totalAmount,
        status,
        adminNote,
        saleId,
        quotationId,
        createdAt,
        reviewedAt,
      ];
}
