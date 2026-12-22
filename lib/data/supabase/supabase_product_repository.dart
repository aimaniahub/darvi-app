import 'dart:io';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseProductRepository implements ProductRepository {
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

  ProductView _mapProduct(Map<String, dynamic> r, {Map<int, String>? catNames}) {
    final catId = (r['category_id'] as num?)?.toInt();
    final nestedCat = r['categories'];
    String? catName;
    if (nestedCat is Map) {
      catName = nestedCat['name']?.toString();
    } else if (catId != null && catNames != null) {
      catName = catNames[catId];
    }
    return ProductView(
      id: (r['id'] as num).toInt(),
      name: r['name']?.toString() ?? '',
      sku: r['sku']?.toString() ?? '',
      barcode: r['barcode']?.toString(),
      categoryId: catId,
      categoryName: catName,
      cost: (r['cost'] as num?)?.toDouble() ?? 0.0,
      price: (r['price'] as num?)?.toDouble() ?? 0.0,
      stockQty: (r['stock_qty'] as num?)?.toInt() ?? 0,
      lowStockThreshold: (r['low_stock_threshold'] as num?)?.toInt() ?? 5,
      unit: r['unit']?.toString() ?? 'piece',
      notes: r['notes']?.toString(),
      imagePath: r['image_path']?.toString(),
      hsnCode: r['hsn_code']?.toString(),
      gstRate: (r['gst_rate'] as num?)?.toDouble() ?? 0.0,
      isActive: r['is_active'] != false,
      mrp: (r['mrp'] as num?)?.toDouble(),
      brand: r['brand']?.toString(),
    );
  }

  @override
  Future<List<ProductView>> getProducts({
    ProductFilter filter = const ProductFilter(),
    int workspaceId = 1,
  }) async {
    var q = _sb
        .from('products')
        .select('*, categories(name)')
        .eq('workspace_id', workspaceId);

    if (filter.categoryId != null) {
      q = q.eq('category_id', filter.categoryId!);
    }
    final s = filter.search.trim();
    if (s.isNotEmpty) {
      q = q.or('name.ilike.%$s%,sku.ilike.%$s%,barcode.ilike.%$s%');
    }

    final rows = await q.order('name');
    var list = rows
        .map<ProductView>((r) => _mapProduct(Map<String, dynamic>.from(r)))
        .toList();
    if (filter.lowStockOnly) {
      list = list.where((p) => p.isLowStock).toList();
    }
    return list;
  }

  @override
  Future<List<ProductView>> getPopularProducts() async {
    final rows = await _sb
        .from('products')
        .select('*, categories(name)')
        .eq('is_active', true)
        .order('id')
        .limit(20);
    return rows
        .map<ProductView>((r) => _mapProduct(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<ProductView?> getProduct(int id, {int? workspaceId}) async {
    var q = _sb.from('products').select('*, categories(name)').eq('id', id);
    if (workspaceId != null) {
      q = q.eq('workspace_id', workspaceId);
    }
    final r = await q.maybeSingle();
    return r == null ? null : _mapProduct(r);
  }

  @override
  Future<ProductView?> findByBarcode(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;
    final r = await _sb
        .from('products')
        .select('*, categories(name)')
        .or('barcode.eq.$code,sku.eq.$code')
        .limit(1)
        .maybeSingle();
    return r == null ? null : _mapProduct(r);
  }

  Future<String?> _maybeUploadProductImage(String? imagePath, int workspaceId) async {
    if (imagePath == null || imagePath.trim().isEmpty) return null;
    if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      return imagePath;
    }
    final file = File(imagePath);
    if (!await file.exists()) return imagePath;
    final ext = imagePath.split('.').last.toLowerCase();
    final safeExt = ['png', 'jpg', 'jpeg', 'webp'].contains(ext) ? ext : 'jpg';
    final objPath = 'ws_$workspaceId/prod_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
    final bytes = await file.readAsBytes();
    await _sb.storage.from('product-images').uploadBinary(
          objPath,
          bytes,
          fileOptions: FileOptions(contentType: 'image/$safeExt', upsert: true),
        );
    return _sb.storage.from('product-images').getPublicUrl(objPath);
  }

  @override
  Future<int> upsertProduct(
    ProductUpsertInput input, {
    int workspaceId = 1,
    UserRole? callerRole,
  }) async {
    final imageUrl = await _maybeUploadProductImage(input.imagePath, workspaceId);
    final payload = <String, dynamic>{
      'workspace_id': workspaceId,
      'name': input.name.trim(),
      'sku': input.sku.trim(),
      'barcode': input.barcode?.trim().isEmpty == true ? null : input.barcode?.trim(),
      'category_id': input.categoryId,
      'cost': input.cost,
      'price': input.price,
      'stock_qty': input.stockQty,
      'low_stock_threshold': input.lowStockThreshold,
      'unit': input.unit.trim().isEmpty ? 'piece' : input.unit.trim(),
      'notes': input.notes,
      'image_path': imageUrl,
      'hsn_code': input.hsnCode,
      'gst_rate': input.gstRate,
      'is_active': input.isActive,
      'mrp': input.mrp,
      'brand': input.brand,
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (input.id == null || input.id == 0) {
      final inserted = await _sb.from('products').insert(payload).select('id').single();
      return (inserted['id'] as num).toInt();
    } else {
      await _sb.from('products').update(payload).eq('id', input.id!);
      return input.id!;
    }
  }

  @override
  Future<bool> canDeleteProduct(int id) async {
    final used = await _sb.from('sale_items').select('id').eq('product_id', id).limit(1);
    return used.isEmpty;
  }

  @override
  Future<void> deleteProduct(int id, {UserRole? callerRole}) async {
    if (!await canDeleteProduct(id)) {
      await archiveProduct(id, false, callerRole: callerRole);
      return;
    }
    await _sb.from('products').delete().eq('id', id);
  }

  @override
  Future<void> archiveProduct(int id, bool isActive, {UserRole? callerRole}) async {
    await _sb.from('products').update({
      'is_active': isActive,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', id);
  }

  @override
  Future<List<CategoryModel>> getCategories() async {
    final rows = await _sb.from('categories').select().order('name');
    return rows.map<CategoryModel>((r) {
      return CategoryModel(
        id: (r['id'] as num).toInt(),
        name: r['name']?.toString() ?? '',
      );
    }).toList();
  }

  @override
  Future<int> addCategory(String name) async {
    final row = await _sb.from('categories').insert({'name': name.trim()}).select('id').single();
    return (row['id'] as num).toInt();
  }

  @override
  Future<void> updateCategory(CategoryModel category) async {
    await _sb.from('categories').update({'name': category.name.trim()}).eq('id', category.id);
  }

  @override
  Future<void> deleteCategory(int id) async {
    await _sb.from('categories').delete().eq('id', id);
  }

  @override
  Future<void> addStockMovement(StockMovementInput input) async {
    await _sb.rpc('record_stock_movement', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_product_id': input.productId,
      'p_type': input.type.value,
      'p_qty_change': input.qtyChange,
      'p_reason': input.reason,
      'p_supplier_id': input.supplierId,
      'p_unit_cost': input.unitCost,
      'p_batch_number': null,
    });
  }

  @override
  Future<List<StockMovementView>> getStockMovements({
    int? productId,
    int limit = 100,
    int workspaceId = 1,
  }) async {
    var q = _sb
        .from('stock_movements')
        .select('*, products(name, sku)')
        .eq('workspace_id', workspaceId);
    if (productId != null) {
      q = q.eq('product_id', productId);
    }
    final rows = await q.order('created_at', ascending: false).limit(limit);
    return rows.map<StockMovementView>((r) {
      final prod = r['products'] is Map ? r['products'] as Map : const {};
      return StockMovementView(
        id: (r['id'] as num).toInt(),
        productId: (r['product_id'] as num).toInt(),
        productName: prod['name']?.toString() ?? 'Product #${r['product_id']}',
        productSku: prod['sku']?.toString() ?? '',
        type: r['type']?.toString() ?? 'adjustment',
        qtyChange: (r['qty_change'] as num?)?.toInt() ?? 0,
        reason: r['reason']?.toString(),
        batchNumber: r['batch_number']?.toString(),
        balanceAfter: (r['balance_after'] as num?)?.toInt(),
        unitCost: (r['unit_cost'] as num?)?.toDouble(),
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<List<ProductBatchView>> getBatches({
    int? productId,
    String? status,
    int workspaceId = 1,
  }) async {
    var q = _sb
        .from('product_batches')
        .select('*, suppliers(name)')
        .eq('workspace_id', workspaceId);
    if (productId != null) {
      q = q.eq('product_id', productId);
    }
    if (status != null && status.isNotEmpty) {
      q = q.eq('status', status);
    }
    final rows = await q.order('expiry_date', ascending: true);
    return rows.map<ProductBatchView>((r) {
      final sup = r['suppliers'] is Map ? r['suppliers'] as Map : null;
      return ProductBatchView(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        productId: (r['product_id'] as num).toInt(),
        batchNumber: r['batch_number']?.toString() ?? '',
        mfgDate: r['mfg_date'] != null ? DateTime.tryParse(r['mfg_date'].toString()) : null,
        expiryDate: r['expiry_date'] != null ? DateTime.tryParse(r['expiry_date'].toString()) : null,
        costPrice: (r['cost_price'] as num?)?.toDouble() ?? 0.0,
        sellingPrice: (r['selling_price'] as num?)?.toDouble() ?? 0.0,
        quantity: (r['quantity'] as num?)?.toInt() ?? 0,
        initialQuantity: (r['initial_quantity'] as num?)?.toInt() ?? 0,
        status: r['status']?.toString() ?? 'active',
        supplierId: (r['supplier_id'] as num?)?.toInt(),
        supplierName: sup?['name']?.toString(),
        notes: r['notes']?.toString(),
      );
    }).toList();
  }

  @override
  Future<int> addBatch(ProductBatchView batch) async {
    final row = await _sb.from('product_batches').insert({
      'workspace_id': batch.workspaceId,
      'product_id': batch.productId,
      'batch_number': batch.batchNumber,
      'mfg_date': batch.mfgDate?.toIso8601String(),
      'expiry_date': batch.expiryDate?.toIso8601String(),
      'cost_price': batch.costPrice,
      'selling_price': batch.sellingPrice,
      'quantity': batch.quantity,
      'initial_quantity': batch.initialQuantity,
      'status': batch.status,
      'supplier_id': batch.supplierId,
      'notes': batch.notes,
    }).select('id').single();
    return (row['id'] as num).toInt();
  }

  @override
  Future<void> adjustStock({
    required int productId,
    required int newQuantity,
    required String reason,
    int? batchId,
    UserRole? callerRole,
  }) async {
    await _sb.rpc('adjust_product_stock', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_product_id': productId,
      'p_new_quantity': newQuantity,
      'p_reason': reason,
      'p_batch_id': batchId,
    });
  }

  @override
  Future<void> writeOffStock({
    required int productId,
    required int quantity,
    required String reason,
    int? batchId,
    UserRole? callerRole,
  }) async {
    await _sb.rpc('write_off_product_stock', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_product_id': productId,
      'p_quantity': quantity,
      'p_reason': reason,
      'p_batch_id': batchId,
    });
  }

  @override
  Future<void> inwardStock({
    required int productId,
    required int quantity,
    required double costPrice,
    String? batchNumber,
    DateTime? expiryDate,
    int? supplierId,
    String? supplierInvoiceNo,
    DateTime? receivedAt,
    String? location,
    String? notes,
  }) async {
    await _sb.rpc('record_inward_stock', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_product_id': productId,
      'p_quantity': quantity,
      'p_unit_cost': costPrice,
      'p_batch_number': batchNumber,
      'p_expiry_date': expiryDate?.toIso8601String().split('T').first,
      'p_supplier_id': supplierId,
      'p_supplier_invoice_no': supplierInvoiceNo,
      'p_received_at': receivedAt?.toUtc().toIso8601String(),
      'p_location': location,
      'p_notes': notes,
    });
  }

  @override
  Future<List<ProductView>> getLowStockProducts({int workspaceId = 1}) async {
    final all = await getProducts(workspaceId: workspaceId);
    return all.where((p) => p.isLowStock).toList();
  }
}
