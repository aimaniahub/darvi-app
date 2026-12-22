import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/vikshha_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseDeliveryRepository implements DeliveryRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  @override
  Future<List<DeliveryOrder>> getDeliveries({
    int workspaceId = 1,
    String? status,
    String? query,
  }) async {
    var q = _sb.from('delivery_orders').select().eq('workspace_id', workspaceId);
    if (status != null && status.isNotEmpty && status != 'all') {
      q = q.eq('status', status);
    }
    if (query != null && query.trim().isNotEmpty) {
      final s = query.trim();
      q = q.or('delivery_number.ilike.%$s%,tracking_number.ilike.%$s%,delivery_address.ilike.%$s%');
    }
    final rows = await q.order('created_at', ascending: false);
    return rows.map<DeliveryOrder>((r) => DeliveryOrder.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<DeliveryOrder?> getDeliveryById(int deliveryId) async {
    final r = await _sb.from('delivery_orders').select().eq('id', deliveryId).maybeSingle();
    return r == null ? null : DeliveryOrder.fromJson(r);
  }

  @override
  Future<List<DeliveryOrderItem>> getDeliveryItems(int deliveryId) async {
    final rows = await _sb
        .from('delivery_order_items')
        .select()
        .eq('delivery_order_id', deliveryId)
        .order('id');
    return rows
        .map<DeliveryOrderItem>((r) => DeliveryOrderItem.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<int> createDelivery({
    int workspaceId = 1,
    required String deliveryNumber,
    int? saleId,
    required int customerId,
    required String deliveryAddress,
    String? transporterName,
    String? vehicleNumber,
    String? trackingNumber,
    double shippingCharges = 0.0,
    DateTime? dispatchDate,
    DateTime? expectedDeliveryDate,
    String status = 'pending',
    String? notes,
    required List<Map<String, dynamic>> items,
  }) async {
    final row = await _sb.from('delivery_orders').insert({
      'workspace_id': workspaceId,
      'delivery_number': deliveryNumber,
      'sale_id': saleId,
      'customer_id': customerId,
      'delivery_address': deliveryAddress,
      'transporter_name': transporterName,
      'vehicle_number': vehicleNumber,
      'tracking_number': trackingNumber,
      'shipping_charges': shippingCharges,
      'dispatch_date': dispatchDate?.toIso8601String(),
      'expected_delivery_date': expectedDeliveryDate?.toIso8601String(),
      'status': status,
      'notes': notes,
    }).select('id').single();

    final delId = (row['id'] as num).toInt();
    if (items.isNotEmpty) {
      final itemRows = items.map((it) {
        return {
          'delivery_order_id': delId,
          'product_id': it['productId'] ?? it['product_id'],
          'product_name': it['productName'] ?? it['product_name'] ?? it['name'] ?? '',
          'qty': it['qty'] ?? 1,
          'unit': it['unit'] ?? 'Unit',
        };
      }).toList();
      await _sb.from('delivery_order_items').insert(itemRows);
    }

    return delId;
  }

  @override
  Future<void> updateDeliveryStatus({
    required int deliveryId,
    required String status,
    DateTime? deliveredDate,
    String? proofOfDelivery,
    String? notes,
  }) async {
    await _sb.from('delivery_orders').update({
      'status': status,
      if (deliveredDate != null) 'delivered_date': deliveredDate.toIso8601String(),
      if (proofOfDelivery != null) 'proof_of_delivery': proofOfDelivery,
      if (notes != null) 'notes': notes,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', deliveryId);
  }
}
