import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/vikshha_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseQuotationRepository implements QuotationRepository {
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
  Future<List<Quotation>> getQuotations({
    int workspaceId = 1,
    String? status,
    String? query,
  }) async {
    var q = _sb.from('quotations').select().eq('workspace_id', workspaceId);
    if (status != null && status.isNotEmpty && status != 'all') {
      q = q.eq('status', status);
    }
    if (query != null && query.trim().isNotEmpty) {
      final s = query.trim();
      q = q.or('quotation_number.ilike.%$s%,customer_name.ilike.%$s%,customer_phone.ilike.%$s%');
    }
    final rows = await q.order('created_at', ascending: false);
    return rows.map<Quotation>((r) => Quotation.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<Quotation?> getQuotationById(int quotationId) async {
    final r = await _sb.from('quotations').select().eq('id', quotationId).maybeSingle();
    return r == null ? null : Quotation.fromJson(r);
  }

  @override
  Future<List<QuotationItem>> getQuotationItems(int quotationId) async {
    final rows = await _sb
        .from('quotation_items')
        .select()
        .eq('quotation_id', quotationId)
        .order('id');
    return rows.map<QuotationItem>((r) => QuotationItem.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<int> createQuotation({
    int workspaceId = 1,
    required String quotationNumber,
    int? customerId,
    int? leadId,
    required String customerName,
    required String customerPhone,
    required DateTime validUntil,
    required double subtotal,
    double discountTotal = 0.0,
    double taxTotal = 0.0,
    double cgstTotal = 0.0,
    double sgstTotal = 0.0,
    double igstTotal = 0.0,
    required double totalAmount,
    String status = 'draft',
    String? terms,
    String? notes,
    required List<Map<String, dynamic>> items,
  }) async {
    final qRow = await _sb.from('quotations').insert({
      'workspace_id': workspaceId,
      'quotation_number': quotationNumber,
      'customer_id': customerId,
      'lead_id': leadId,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'valid_until': validUntil.toIso8601String(),
      'subtotal': subtotal,
      'discount_total': discountTotal,
      'tax_total': taxTotal,
      'cgst_total': cgstTotal,
      'sgst_total': sgstTotal,
      'igst_total': igstTotal,
      'total_amount': totalAmount,
      'status': status,
      'terms': terms,
      'notes': notes,
    }).select('id').single();

    final qId = (qRow['id'] as num).toInt();
    if (items.isNotEmpty) {
      final itemRows = items.map((it) {
        return {
          'quotation_id': qId,
          'product_id': it['productId'] ?? it['product_id'],
          'plot_id': it['plotId'] ?? it['plot_id'],
          'description': it['description'] ?? it['name'] ?? '',
          'qty': it['qty'] ?? 1,
          'unit_price': it['unitPrice'] ?? it['unit_price'] ?? it['price'] ?? 0.0,
          'discount': it['discount'] ?? 0.0,
          'tax_rate': it['taxRate'] ?? it['tax_rate'] ?? it['gstRate'] ?? 0.0,
          'line_total': it['lineTotal'] ?? it['line_total'] ?? 0.0,
        };
      }).toList();
      await _sb.from('quotation_items').insert(itemRows);
    }

    return qId;
  }

  @override
  Future<void> updateQuotationStatus(int quotationId, String status) async {
    await _sb.from('quotations').update({
      'status': status,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', quotationId);
  }

  @override
  Future<int> convertQuotationToSale({
    required int quotationId,
    required int accountId,
    required String paymentMode,
  }) async {
    final res = await _sb.rpc('convert_quotation_to_sale', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_quotation_id': quotationId,
      'p_account_id': accountId,
      'p_payment_method': paymentMode,
    });
    final map = Map<String, dynamic>.from(res as Map);
    return (map['sale_id'] as num).toInt();
  }
}
