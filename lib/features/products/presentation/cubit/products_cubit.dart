import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/services/realtime_sync_service.dart';
import '../../../../domain/entities/app_entities.dart';
import '../../../../domain/repositories/repositories.dart';

class BulkStockInItem {
  const BulkStockInItem({
    required this.productId,
    required this.quantity,
    required this.costPrice,
    this.batchNumber,
    this.expiryDate,
    this.notes,
  });

  final int productId;
  final int quantity;
  final double costPrice;
  final String? batchNumber;
  final DateTime? expiryDate;
  final String? notes;
}

class BulkImportResult {
  const BulkImportResult({
    required this.created,
    required this.updated,
    required this.failed,
    this.errors = const [],
  });

  final int created;
  final int updated;
  final int failed;
  final List<String> errors;
}

class ProductsState extends Equatable {
  const ProductsState({
    this.loading = false,
    this.error,
    this.successMessage,
    this.products = const [],
    this.filteredProducts = const [],
    this.categories = const [],
    this.batches = const [],
    this.stockMovements = const [],
    this.filter = const ProductFilter(),
    this.isGridView = false,
    this.selectedCategoryFilter,
  });

  final bool loading;
  final String? error;
  final String? successMessage;
  final List<ProductView> products;
  final List<ProductView> filteredProducts;
  final List<CategoryModel> categories;
  final List<ProductBatchView> batches;
  final List<StockMovementView> stockMovements;
  final ProductFilter filter;
  final bool isGridView;
  final String? selectedCategoryFilter;

  // KPI Computations
  int get totalProductsCount => products.length;
  int get activeProductsCount => products.where((p) => p.isActive).length;
  int get lowStockCount => products.where((p) => p.isLowStock).length;
  int get outOfStockCount => products.where((p) => p.isOutOfStock).length;
  double get totalStockValuation => products.fold<double>(0.0, (acc, p) => acc + p.stockValuation);

  ProductsState copyWith({
    bool? loading,
    String? error,
    bool clearError = false,
    String? successMessage,
    bool clearSuccess = false,
    List<ProductView>? products,
    List<ProductView>? filteredProducts,
    List<CategoryModel>? categories,
    List<ProductBatchView>? batches,
    List<StockMovementView>? stockMovements,
    ProductFilter? filter,
    bool? isGridView,
    String? selectedCategoryFilter,
    bool clearCategoryFilter = false,
  }) {
    return ProductsState(
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      successMessage: clearSuccess ? null : successMessage ?? this.successMessage,
      products: products ?? this.products,
      filteredProducts: filteredProducts ?? this.filteredProducts,
      categories: categories ?? this.categories,
      batches: batches ?? this.batches,
      stockMovements: stockMovements ?? this.stockMovements,
      filter: filter ?? this.filter,
      isGridView: isGridView ?? this.isGridView,
      selectedCategoryFilter: clearCategoryFilter
          ? null
          : (selectedCategoryFilter ?? this.selectedCategoryFilter),
    );
  }

  @override
  List<Object?> get props => [
        loading,
        error,
        successMessage,
        products,
        filteredProducts,
        categories,
        batches,
        stockMovements,
        filter,
        isGridView,
        selectedCategoryFilter,
      ];
}

class ProductsCubit extends Cubit<ProductsState> {
  ProductsCubit(
    this._productRepository, {
    RealtimeSyncService? syncService,
  }) : super(const ProductsState()) {
    _syncSub = syncService?.onTableChanged.listen((table) {
      if (isClosed) return;
      if (const {
        'manual_refresh',
        'products',
        'categories',
        'product_batches',
        'stock_movements',
        'inward_stock_receipts',
        'purchases',
        'purchase_invoices',
        'sales',
      }.contains(table)) {
        _reloadSilently();
      }
    });
  }

  final ProductRepository _productRepository;
  StreamSubscription<String>? _syncSub;

  @override
  Future<void> close() async {
    await _syncSub?.cancel();
    return super.close();
  }

  void toggleViewMode() {
    emit(state.copyWith(isGridView: !state.isGridView));
  }

  Future<void> _reloadSilently() async {
    try {
      final categories = await _productRepository.getCategories();
      final products = await _productRepository.getProducts(filter: state.filter);
      final batches = await _productRepository.getBatches();
      final movements = await _productRepository.getStockMovements(limit: 50);
      if (!isClosed) {
        emit(
          state.copyWith(
            categories: categories,
            products: products,
            filteredProducts: products,
            batches: batches,
            stockMovements: movements,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> load({bool syncRemote = false}) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      final categories = await _productRepository.getCategories();
      final products = await _productRepository.getProducts(filter: state.filter);
      final batches = await _productRepository.getBatches();
      final movements = await _productRepository.getStockMovements(limit: 50);

      emit(
        state.copyWith(
          loading: false,
          categories: categories,
          products: products,
          filteredProducts: products,
          batches: batches,
          stockMovements: movements,
        ),
      );
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> applyFilter({
    String? search,
    int? categoryId,
    bool? lowStockOnly,
    String? categoryName,
  }) async {
    final filter = state.filter.copyWith(
      search: search,
      categoryId: categoryId,
      lowStockOnly: lowStockOnly,
      clearCategory: categoryId == -1,
    );
    emit(
      state.copyWith(
        filter: filter,
        selectedCategoryFilter: categoryName,
        clearCategoryFilter: categoryId == -1,
      ),
    );
    await load();
  }

  Future<void> saveProduct(ProductUpsertInput input) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _productRepository.upsertProduct(input);
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> archiveProduct(int id, bool isActive) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _productRepository.archiveProduct(id, isActive);
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> deleteProduct(int id) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _productRepository.deleteProduct(id);
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> saveCategory(String name) async {
    if (name.trim().isEmpty) return;
    await _productRepository.addCategory(name.trim());
    await load();
  }

  Future<void> updateCategory(CategoryModel category) async {
    await _productRepository.updateCategory(category);
    await load();
  }

  Future<void> deleteCategory(int id) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _productRepository.deleteCategory(id);
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> adjustStock({
    required int productId,
    required int newQuantity,
    required String reason,
    int? batchId,
  }) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _productRepository.adjustStock(
        productId: productId,
        newQuantity: newQuantity,
        reason: reason,
        batchId: batchId,
      );
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> writeOffStock({
    required int productId,
    required int quantity,
    required String reason,
    int? batchId,
  }) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _productRepository.writeOffStock(
        productId: productId,
        quantity: quantity,
        reason: reason,
        batchId: batchId,
      );
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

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
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _productRepository.inwardStock(
        productId: productId,
        quantity: quantity,
        costPrice: costPrice,
        batchNumber: batchNumber,
        expiryDate: expiryDate,
        supplierId: supplierId,
        supplierInvoiceNo: supplierInvoiceNo,
        receivedAt: receivedAt,
        location: location,
        notes: notes,
      );
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> applyStockMovement(StockMovementInput input) async {
    emit(state.copyWith(loading: true, clearError: true, clearSuccess: true));
    try {
      await _productRepository.addStockMovement(input);
      await load();
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  /// Bulk inward stock for multiple products at once (creates batches, movements, and syncs to Supabase).
  Future<int> bulkStockIn(List<BulkStockInItem> items, {String? reason}) async {
    if (items.isEmpty) return 0;
    emit(state.copyWith(loading: true, clearError: true, clearSuccess: true));
    int processed = 0;
    try {
      for (final item in items) {
        if (item.quantity <= 0) continue;
        await _productRepository.inwardStock(
          productId: item.productId,
          quantity: item.quantity,
          costPrice: item.costPrice,
          batchNumber: item.batchNumber,
          expiryDate: item.expiryDate,
          notes: item.notes ?? reason ?? 'Bulk Stock-In',
        );
        processed++;
      }
      await load();
      emit(state.copyWith(
        successMessage: 'Bulk Stock-In completed for $processed item${processed == 1 ? '' : 's'} & synced!',
      ));
      return processed;
    } on AppException catch (e) {
      emit(state.copyWith(loading: false, error: e.message));
      return processed;
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
      return processed;
    }
  }

  /// Bulk create or update products (used by Bulk New Products & CSV Import).
  /// Auto-creates missing categories by name and syncs every product to Supabase.
  Future<BulkImportResult> bulkUpsertProducts(List<({ProductUpsertInput input, String? categoryName})> rows) async {
    if (rows.isEmpty) {
      return const BulkImportResult(created: 0, updated: 0, failed: 0);
    }
    emit(state.copyWith(loading: true, clearError: true, clearSuccess: true));
    int created = 0;
    int updated = 0;
    int failed = 0;
    final errors = <String>[];

    try {
      var cats = await _productRepository.getCategories();
      final catMap = <String, int>{
        for (final c in cats) c.name.trim().toLowerCase(): c.id,
      };
      final existingBySku = <String, ProductView>{
        for (final p in state.products) p.sku.trim().toLowerCase(): p,
      };

      for (int i = 0; i < rows.length; i++) {
        final row = rows[i];
        try {
          int? catId = row.input.categoryId;
          final catName = row.categoryName?.trim();
          if (catId == null && catName != null && catName.isNotEmpty) {
            final key = catName.toLowerCase();
            if (catMap.containsKey(key)) {
              catId = catMap[key];
            } else {
              catId = await _productRepository.addCategory(catName);
              catMap[key] = catId;
            }
          }

          final skuKey = row.input.sku.trim().toLowerCase();
          final existing = existingBySku[skuKey];
          final finalInput = ProductUpsertInput(
            id: existing?.id ?? row.input.id,
            name: row.input.name.trim(),
            sku: row.input.sku.trim(),
            barcode: row.input.barcode,
            categoryId: catId ?? existing?.categoryId,
            cost: row.input.cost,
            price: row.input.price,
            stockQty: row.input.stockQty,
            lowStockThreshold: row.input.lowStockThreshold,
            unit: row.input.unit,
            notes: row.input.notes,
            hsnCode: row.input.hsnCode,
            gstRate: row.input.gstRate,
            isActive: row.input.isActive,
            mrp: row.input.mrp,
            brand: row.input.brand,
          );

          await _productRepository.upsertProduct(finalInput);
          if (existing != null) {
            updated++;
          } else {
            created++;
          }
        } catch (e) {
          failed++;
          errors.add('Row ${i + 1} (${row.input.name}): $e');
        }
      }

      await load();
      emit(state.copyWith(
        successMessage: 'Bulk import done: $created added, $updated updated${failed > 0 ? ', $failed failed' : ''}.',
      ));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }

    return BulkImportResult(created: created, updated: updated, failed: failed, errors: errors);
  }
}
