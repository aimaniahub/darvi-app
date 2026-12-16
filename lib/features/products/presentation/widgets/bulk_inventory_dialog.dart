import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../domain/entities/app_entities.dart';
import '../cubit/products_cubit.dart';

/// 3-mode Bulk Inventory & Product Center:
/// 0 = Bulk Stock-In (multi-row inward stock with batch & expiry)
/// 1 = Bulk New Products (multi-row quick catalog entry)
/// 2 = CSV / Excel Paste Import (with template copy & row-level validation)
class BulkInventoryDialog extends StatefulWidget {
  const BulkInventoryDialog({
    super.key,
    this.initialTab = 0,
    this.preloadLowStock = false,
  });

  final int initialTab;
  final bool preloadLowStock;

  @override
  State<BulkInventoryDialog> createState() => _BulkInventoryDialogState();
}

class _BulkInventoryDialogState extends State<BulkInventoryDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Tab 0: Bulk Stock-In rows
  final List<_StockInRow> _stockRows = [];
  final _stockReasonCtrl = TextEditingController(text: 'Bulk Nursery Inward');

  // Tab 1: Bulk New Product rows
  final List<_NewProductRow> _productRows = [];

  // Tab 2: CSV Import
  final _csvCtrl = TextEditingController();
  List<_ParsedCsvRow> _parsedCsvRows = [];
  bool _csvParsed = false;

  bool _submitting = false;

  static const String _sampleCsvTemplate =
      'sku,name,category,cost,price,stock,low_stock_threshold,gst_rate,unit,hsn_code\n'
      'PLT-MNG-01,Alphonso Mango Grafted 2ft,Fruit Plants,95,180,40,10,0,piece,0602\n'
      'PLT-TEAK-02,Tissue Culture Teak Sapling,Timber Plants,35,75,120,25,0,piece,0602';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<ProductsCubit>().state;
      if (widget.preloadLowStock) {
        _loadLowStockRows(state.products);
      } else if (state.products.isNotEmpty) {
        setState(() {
          _stockRows.add(_StockInRow(product: state.products.first));
        });
      }
      setState(() {
        _productRows.add(_NewProductRow(
          categoryId: state.categories.isNotEmpty ? state.categories.first.id : null,
        ));
      });
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _stockReasonCtrl.dispose();
    for (final r in _stockRows) {
      r.dispose();
    }
    for (final r in _productRows) {
      r.dispose();
    }
    _csvCtrl.dispose();
    super.dispose();
  }

  void _loadLowStockRows(List<ProductView> products) {
    final low = products.where((p) => p.isLowStock || p.isOutOfStock).toList();
    setState(() {
      for (final r in _stockRows) {
        r.dispose();
      }
      _stockRows.clear();
      if (low.isEmpty && products.isNotEmpty) {
        _stockRows.add(_StockInRow(product: products.first));
      } else {
        for (final p in low) {
          final suggestedQty = ((p.lowStockThreshold * 3) - p.stockQty).clamp(5, 500);
          _stockRows.add(_StockInRow(product: p, initialQty: suggestedQty));
        }
      }
    });
  }

  Future<void> _commitBulkStockIn() async {
    final valid = <BulkStockInItem>[];
    for (final r in _stockRows) {
      if (r.product == null) continue;
      final qty = int.tryParse(r.qtyCtrl.text.trim()) ?? 0;
      final cost = double.tryParse(r.costCtrl.text.trim()) ?? r.product!.cost;
      if (qty <= 0) continue;
      valid.add(
        BulkStockInItem(
          productId: r.product!.id,
          quantity: qty,
          costPrice: cost,
          batchNumber: r.batchCtrl.text.trim().isEmpty ? null : r.batchCtrl.text.trim(),
          expiryDate: r.expiryDate,
          notes: _stockReasonCtrl.text.trim().isEmpty ? 'Bulk Stock-In' : _stockReasonCtrl.text.trim(),
        ),
      );
    }
    if (valid.isEmpty) {
      _showMsg('Add at least one product row with quantity > 0.', isError: true);
      return;
    }

    setState(() => _submitting = true);
    final count = await context.read<ProductsCubit>().bulkStockIn(
          valid,
          reason: _stockReasonCtrl.text.trim(),
        );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (count > 0) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Bulk Stock-In saved for $count product(s) & synced to cloud!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _commitBulkNewProducts() async {
    final rows = <({ProductUpsertInput input, String? categoryName})>[];
    final state = context.read<ProductsCubit>().state;
    final catNames = {for (final c in state.categories) c.id: c.name};

    for (int i = 0; i < _productRows.length; i++) {
      final r = _productRows[i];
      final name = r.nameCtrl.text.trim();
      if (name.isEmpty) continue;
      final rawSku = r.skuCtrl.text.trim();
      final sku = rawSku.isNotEmpty
          ? rawSku
          : 'PLT-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}-${i + 1}';
      final cost = double.tryParse(r.costCtrl.text.trim()) ?? 0.0;
      final price = double.tryParse(r.priceCtrl.text.trim()) ?? 0.0;
      final stock = int.tryParse(r.stockCtrl.text.trim()) ?? 0;
      final lowAlert = int.tryParse(r.lowCtrl.text.trim()) ?? 5;
      if (price <= 0) {
        _showMsg('Row ${i + 1} ($name): Selling price must be > 0.', isError: true);
        return;
      }

      rows.add((
        input: ProductUpsertInput(
          name: name,
          sku: sku,
          categoryId: r.categoryId,
          cost: cost,
          price: price,
          stockQty: stock,
          lowStockThreshold: lowAlert,
          gstRate: r.gstRate,
          unit: r.unit,
        ),
        categoryName: r.categoryId != null ? catNames[r.categoryId] : null,
      ));
    }

    if (rows.isEmpty) {
      _showMsg('Enter at least one product name & selling price.', isError: true);
      return;
    }

    setState(() => _submitting = true);
    final res = await context.read<ProductsCubit>().bulkUpsertProducts(rows);
    if (!mounted) return;
    setState(() => _submitting = false);
    if (res.created > 0 || res.updated > 0) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Created ${res.created} product(s)${res.failed > 0 ? ', ${res.failed} failed' : ''} & synced!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  void _parseCsvText() {
    final raw = _csvCtrl.text.trim();
    if (raw.isEmpty) {
      _showMsg('Paste CSV or Excel rows first.', isError: true);
      return;
    }

    final existingSkus = {
      for (final p in context.read<ProductsCubit>().state.products)
        p.sku.trim().toLowerCase(),
    };

    final lines = raw.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return;

    // Detect delimiter (tab from Excel/Sheets or comma)
    final delimiter = lines.first.contains('\t') ? '\t' : ',';
    final parsed = <_ParsedCsvRow>[];

    int startIdx = 0;
    final firstLower = lines.first.toLowerCase();
    if (firstLower.contains('sku') && firstLower.contains('name')) {
      startIdx = 1; // skip header
    }

    for (int i = startIdx; i < lines.length; i++) {
      final cols = _splitCsvLine(lines[i], delimiter);
      final sku = cols.isNotEmpty ? cols[0].trim() : '';
      final name = cols.length > 1 ? cols[1].trim() : '';
      final category = cols.length > 2 ? cols[2].trim() : '';
      final cost = cols.length > 3 ? double.tryParse(cols[3].trim()) : 0.0;
      final price = cols.length > 4 ? double.tryParse(cols[4].trim()) : null;
      final stock = cols.length > 5 ? int.tryParse(cols[5].trim()) ?? 0 : 0;
      final lowThreshold = cols.length > 6 ? int.tryParse(cols[6].trim()) ?? 5 : 5;
      final gstRate = cols.length > 7 ? double.tryParse(cols[7].trim()) ?? 0.0 : 0.0;
      final unit = cols.length > 8 && cols[8].trim().isNotEmpty ? cols[8].trim() : 'piece';
      final hsn = cols.length > 9 && cols[9].trim().isNotEmpty ? cols[9].trim() : null;

      String? error;
      if (name.isEmpty) {
        error = 'Missing product name';
      } else if (sku.isEmpty) {
        error = 'Missing SKU';
      } else if (price == null || price <= 0) {
        error = 'Invalid selling price';
      }

      parsed.add(_ParsedCsvRow(
        lineNumber: i + 1,
        sku: sku,
        name: name,
        category: category.isEmpty ? 'General' : category,
        cost: cost ?? 0.0,
        price: price ?? 0.0,
        stock: stock,
        lowThreshold: lowThreshold,
        gstRate: gstRate,
        unit: unit,
        hsnCode: hsn,
        isUpdate: sku.isNotEmpty && existingSkus.contains(sku.toLowerCase()),
        error: error,
      ));
    }

    setState(() {
      _parsedCsvRows = parsed;
      _csvParsed = true;
    });
  }

  List<String> _splitCsvLine(String line, String delimiter) {
    if (delimiter == '\t') return line.split('\t');
    final result = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if (ch == ',' && !inQuotes) {
        result.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    result.add(buf.toString());
    return result;
  }

  Future<void> _commitCsvImport() async {
    final validRows = _parsedCsvRows.where((r) => r.error == null).toList();
    if (validRows.isEmpty) {
      _showMsg('No valid rows to import.', isError: true);
      return;
    }

    setState(() => _submitting = true);
    final payload = validRows
        .map((r) => (
              input: ProductUpsertInput(
                name: r.name,
                sku: r.sku,
                cost: r.cost,
                price: r.price,
                stockQty: r.stock,
                lowStockThreshold: r.lowThreshold,
                gstRate: r.gstRate,
                unit: r.unit,
                hsnCode: r.hsnCode,
              ),
              categoryName: r.category,
            ))
        .toList();

    final res = await context.read<ProductsCubit>().bulkUpsertProducts(payload);
    if (!mounted) return;
    setState(() => _submitting = false);
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('CSV Import: ${res.created} added, ${res.updated} updated${res.failed > 0 ? ', ${res.failed} failed' : ''}!'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  void _showMsg(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.error : AppColors.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductsCubit>().state;
    final size = MediaQuery.of(context).size;
    final dialogWidth = (size.width * 0.92).clamp(320.0, 980.0);
    final dialogHeight = (size.height * 0.86).clamp(420.0, 740.0);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: dialogWidth,
        height: dialogHeight,
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(TablerIcons.packages, color: AppColors.primary, size: 22),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bulk Inventory & Product Center',
                              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Multi-row stock inward, quick catalog entry & CSV/Excel import (auto-synced to Supabase)',
                              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(TablerIcons.x),
                        onPressed: _submitting ? null : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    labelColor: AppColors.primary,
                    unselectedLabelColor: AppColors.textSecondary,
                    indicatorColor: AppColors.primary,
                    labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    tabs: const [
                      Tab(icon: Icon(TablerIcons.truckDelivery, size: 17), text: 'Bulk Stock-In'),
                      Tab(icon: Icon(TablerIcons.playlistAdd, size: 17), text: 'Bulk New Products'),
                      Tab(icon: Icon(TablerIcons.fileSpreadsheet, size: 17), text: 'CSV / Excel Import'),
                    ],
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildBulkStockInTab(state),
                  _buildBulkNewProductsTab(state),
                  _buildCsvImportTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBulkStockInTab(ProductsState state) {
    final products = state.products;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _stockReasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Inward Reason / Reference',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(TablerIcons.alertTriangle, size: 16, color: AppColors.warning),
                    label: const Text('Load Low-Stock Items'),
                    onPressed: () => _loadLowStockRows(products),
                  ),
                  AppButton.primary(
                    label: 'Add Row',
                    icon: TablerIcons.plus,
                    onPressed: products.isEmpty
                        ? null
                        : () {
                            setState(() {
                              _stockRows.add(_StockInRow(product: products.first));
                            });
                          },
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: products.isEmpty
              ? const Center(child: Text('No products in catalog yet. Add products first.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _stockRows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, idx) {
                    final row = _stockRows[idx];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 240,
                            child: DropdownButtonFormField<ProductView>(
                              value: products.any((p) => p.id == row.product?.id)
                                  ? products.firstWhere((p) => p.id == row.product?.id)
                                  : products.first,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Product',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              items: products
                                  .map((p) => DropdownMenuItem(
                                        value: p,
                                        child: Text(
                                          '${p.name} (Stock: ${p.stockQty})',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (p) {
                                if (p != null) {
                                  setState(() {
                                    row.product = p;
                                    row.costCtrl.text = p.cost.toStringAsFixed(2);
                                  });
                                }
                              },
                            ),
                          ),
                          SizedBox(
                            width: 90,
                            child: TextField(
                              controller: row.qtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Qty +',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: row.costCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                labelText: 'Unit Cost ₹',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 140,
                            child: TextField(
                              controller: row.batchCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Batch # (Opt)',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(TablerIcons.calendar, size: 15),
                            label: Text(
                              row.expiryDate != null
                                  ? DateFormat('dd MMM yy').format(row.expiryDate!)
                                  : 'Expiry',
                              style: const TextStyle(fontSize: 12),
                            ),
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: row.expiryDate ?? DateTime.now().add(const Duration(days: 180)),
                                firstDate: DateTime.now(),
                                lastDate: DateTime.now().add(const Duration(days: 3650)),
                              );
                              if (picked != null) {
                                setState(() => row.expiryDate = picked);
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'Remove Row',
                            icon: const Icon(TablerIcons.trash, color: AppColors.error, size: 18),
                            onPressed: _stockRows.length <= 1
                                ? null
                                : () {
                                    setState(() {
                                      row.dispose();
                                      _stockRows.removeAt(idx);
                                    });
                                  },
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.border)),
            color: AppColors.surface,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${_stockRows.length} row(s) staged',
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textSecondary),
              ),
              AppButton.primary(
                label: 'Commit Bulk Stock-In',
                icon: TablerIcons.check,
                loading: _submitting,
                onPressed: _submitting ? null : _commitBulkStockIn,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBulkNewProductsTab(ProductsState state) {
    final cats = state.categories;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Quickly add multiple new plants or nursery items at once.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(TablerIcons.copy, size: 16),
                    label: const Text('Duplicate Last'),
                    onPressed: _productRows.isEmpty
                        ? null
                        : () {
                            final last = _productRows.last;
                            setState(() {
                              _productRows.add(_NewProductRow(
                                name: '${last.nameCtrl.text.trim()} (Variant)',
                                categoryId: last.categoryId,
                                cost: last.costCtrl.text,
                                price: last.priceCtrl.text,
                                stock: last.stockCtrl.text,
                                low: last.lowCtrl.text,
                                gstRate: last.gstRate,
                                unit: last.unit,
                              ));
                            });
                          },
                  ),
                  AppButton.primary(
                    label: 'Add Row',
                    icon: TablerIcons.plus,
                    onPressed: () {
                      setState(() {
                        _productRows.add(_NewProductRow(
                          categoryId: cats.isNotEmpty ? cats.first.id : null,
                        ));
                      });
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: _productRows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (ctx, idx) {
              final row = _productRows[idx];
              final cost = double.tryParse(row.costCtrl.text.trim()) ?? 0.0;
              final price = double.tryParse(row.priceCtrl.text.trim()) ?? 0.0;
              final marginPct = price > 0 ? (((price - cost) / price) * 100) : 0.0;

              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Item #${idx + 1}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                        Row(
                          children: [
                            if (price > 0)
                              DarviStatusBadge(
                                label: 'Margin: ${marginPct.toStringAsFixed(0)}%',
                                type: marginPct >= 20 ? DarviBadgeType.success : DarviBadgeType.warning,
                              ),
                            const SizedBox(width: 6),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(TablerIcons.trash, color: AppColors.error, size: 17),
                              onPressed: _productRows.length <= 1
                                  ? null
                                  : () {
                                      setState(() {
                                        row.dispose();
                                        _productRows.removeAt(idx);
                                      });
                                    },
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: 210,
                          child: TextField(
                            controller: row.nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Product Name *',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 130,
                          child: TextField(
                            controller: row.skuCtrl,
                            decoration: const InputDecoration(
                              labelText: 'SKU (Auto if empty)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (cats.isNotEmpty)
                          SizedBox(
                            width: 160,
                            child: DropdownButtonFormField<int>(
                              value: cats.any((c) => c.id == row.categoryId) ? row.categoryId : cats.first.id,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Category',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              items: cats
                                  .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis)))
                                  .toList(),
                              onChanged: (v) => setState(() => row.categoryId = v),
                            ),
                          ),
                        SizedBox(
                          width: 95,
                          child: TextField(
                            controller: row.costCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Cost ₹',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 95,
                          child: TextField(
                            controller: row.priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Price ₹ *',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 85,
                          child: TextField(
                            controller: row.stockCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Stock',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 85,
                          child: DropdownButtonFormField<double>(
                            value: row.gstRate,
                            decoration: const InputDecoration(
                              labelText: 'GST %',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: const [0.0, 5.0, 12.0, 18.0]
                                .map((g) => DropdownMenuItem(value: g, child: Text('${g.toInt()}%')))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => row.gstRate = v);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.border)),
            color: AppColors.surface,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${_productRows.length} product(s) ready',
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textSecondary),
              ),
              AppButton.primary(
                label: 'Create All Products',
                icon: TablerIcons.check,
                loading: _submitting,
                onPressed: _submitting ? null : _commitBulkNewProducts,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCsvImportTab() {
    final validCount = _parsedCsvRows.where((r) => r.error == null && !r.isUpdate).length;
    final updateCount = _parsedCsvRows.where((r) => r.error == null && r.isUpdate).length;
    final errorCount = _parsedCsvRows.where((r) => r.error != null).length;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Paste CSV or Tab-separated rows directly from Excel / Google Sheets:',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              OutlinedButton.icon(
                icon: const Icon(TablerIcons.copy, size: 15),
                label: const Text('Copy Sample CSV'),
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: _sampleCsvTemplate));
                  _csvCtrl.text = _sampleCsvTemplate;
                  _showMsg('Sample CSV copied & pasted into editor!');
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _csvCtrl,
            maxLines: 5,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: const InputDecoration(
              hintText: 'sku,name,category,cost,price,stock,low_stock_threshold,gst_rate,unit,hsn_code',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              AppButton.secondary(
                label: 'Parse & Validate Preview',
                icon: TablerIcons.listCheck,
                onPressed: _parseCsvText,
              ),
              const SizedBox(width: 12),
              if (_csvParsed) ...[
                DarviStatusBadge(label: 'New: $validCount', type: DarviBadgeType.success),
                const SizedBox(width: 6),
                DarviStatusBadge(label: 'Update: $updateCount', type: DarviBadgeType.info),
                const SizedBox(width: 6),
                if (errorCount > 0)
                  DarviStatusBadge(label: 'Errors: $errorCount', type: DarviBadgeType.error),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: !_csvParsed
                ? const Center(
                    child: Text(
                      'Click "Parse & Validate Preview" to inspect rows before importing.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  )
                : ListView.separated(
                    itemCount: _parsedCsvRows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final r = _parsedCsvRows[i];
                      final hasErr = r.error != null;
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          hasErr
                              ? TablerIcons.alertCircle
                              : r.isUpdate
                                  ? TablerIcons.refresh
                                  : TablerIcons.circleCheck,
                          color: hasErr
                              ? AppColors.error
                              : r.isUpdate
                                  ? AppColors.info
                                  : AppColors.success,
                        ),
                        title: Text(
                          '${r.name.isEmpty ? "(No Name)" : r.name} • SKU: ${r.sku.isEmpty ? "-" : r.sku}',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        subtitle: Text(
                          hasErr
                              ? 'Row ${r.lineNumber} Error: ${r.error}'
                              : '${r.category} • Cost: ${AppFormatters.money(r.cost)} • Price: ${AppFormatters.money(r.price)} • Stock: ${r.stock}',
                          style: TextStyle(
                            fontSize: 12,
                            color: hasErr ? AppColors.error : AppColors.textSecondary,
                          ),
                        ),
                        trailing: DarviStatusBadge(
                          label: hasErr ? 'ERROR' : (r.isUpdate ? 'UPDATE' : 'NEW'),
                          type: hasErr
                              ? DarviBadgeType.error
                              : (r.isUpdate ? DarviBadgeType.info : DarviBadgeType.success),
                        ),
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                AppButton.primary(
                  label: 'Import ${validCount + updateCount} Valid Rows',
                  icon: TablerIcons.upload,
                  loading: _submitting,
                  onPressed: (_submitting || (validCount + updateCount) == 0) ? null : _commitCsvImport,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StockInRow {
  _StockInRow({required this.product, int initialQty = 10})
      : qtyCtrl = TextEditingController(text: '$initialQty'),
        costCtrl = TextEditingController(text: (product?.cost ?? 0.0).toStringAsFixed(2)),
        batchCtrl = TextEditingController();

  ProductView? product;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;
  final TextEditingController batchCtrl;
  DateTime? expiryDate;

  void dispose() {
    qtyCtrl.dispose();
    costCtrl.dispose();
    batchCtrl.dispose();
  }
}

class _NewProductRow {
  _NewProductRow({
    String name = '',
    this.categoryId,
    String cost = '0',
    String price = '',
    String stock = '10',
    String low = '5',
    this.gstRate = 0.0,
    this.unit = 'piece',
  })  : nameCtrl = TextEditingController(text: name),
        skuCtrl = TextEditingController(),
        costCtrl = TextEditingController(text: cost),
        priceCtrl = TextEditingController(text: price),
        stockCtrl = TextEditingController(text: stock),
        lowCtrl = TextEditingController(text: low);

  final TextEditingController nameCtrl;
  final TextEditingController skuCtrl;
  final TextEditingController costCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController stockCtrl;
  final TextEditingController lowCtrl;
  int? categoryId;
  double gstRate;
  String unit;

  void dispose() {
    nameCtrl.dispose();
    skuCtrl.dispose();
    costCtrl.dispose();
    priceCtrl.dispose();
    stockCtrl.dispose();
    lowCtrl.dispose();
  }
}

class _ParsedCsvRow {
  const _ParsedCsvRow({
    required this.lineNumber,
    required this.sku,
    required this.name,
    required this.category,
    required this.cost,
    required this.price,
    required this.stock,
    required this.lowThreshold,
    required this.gstRate,
    required this.unit,
    this.hsnCode,
    required this.isUpdate,
    this.error,
  });

  final int lineNumber;
  final String sku;
  final String name;
  final String category;
  final double cost;
  final double price;
  final int stock;
  final int lowThreshold;
  final double gstRate;
  final String unit;
  final String? hsnCode;
  final bool isUpdate;
  final String? error;
}
