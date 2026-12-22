import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/services/supabase_client_provider.dart';
import '../../../../core/services/thermal_printer_service.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';

enum _BillSortOption {
  newest('Newest First'),
  oldest('Oldest First'),
  highestTotal('Highest Bill'),
  lowestTotal('Lowest Bill'),
  highestIncentive('Highest Incentive');

  const _BillSortOption(this.label);
  final String label;
}

class _BilledItemEntry {
  const _BilledItemEntry({
    required this.productId,
    required this.productName,
    required this.categoryId,
    required this.categoryName,
    required this.qty,
    required this.price,
    required this.lineTotal,
  });

  final int productId;
  final String productName;
  final int? categoryId;
  final String categoryName;
  final int qty;
  final double price;
  final double lineTotal;
}

class _BilledInvoiceEntry {
  const _BilledInvoiceEntry({
    required this.saleId,
    required this.invoiceNo,
    required this.createdAt,
    required this.total,
    required this.subtotal,
    required this.discountTotal,
    required this.taxTotal,
    required this.paymentMethod,
    required this.status,
    required this.customerName,
    required this.employeeId,
    required this.nurseryName,
    required this.incentiveTotal,
    required this.items,
  });

  final int saleId;
  final String invoiceNo;
  final DateTime createdAt;
  final double total;
  final double subtotal;
  final double discountTotal;
  final double taxTotal;
  final String paymentMethod;
  final String status;
  final String customerName;
  final int? employeeId;
  final String nurseryName;
  final double incentiveTotal;
  final List<_BilledItemEntry> items;
}

class BilledInvoicesAnalyticsPage extends StatefulWidget {
  const BilledInvoicesAnalyticsPage({super.key});

  @override
  State<BilledInvoicesAnalyticsPage> createState() =>
      _BilledInvoicesAnalyticsPageState();
}

class _BilledInvoicesAnalyticsPageState
    extends State<BilledInvoicesAnalyticsPage> {
  bool _loading = true;
  String? _error;
  List<_BilledInvoiceEntry> _allInvoices = [];
  List<EmployeeModel> _employees = [];
  List<CategoryModel> _categories = [];

  int? _selectedEmployeeId;
  int? _selectedCategoryId;
  DateTimeRange? _dateRange;
  _BillSortOption _sortOption = _BillSortOption.newest;
  final TextEditingController _searchCtrl = TextEditingController();
  StreamSubscription<String>? _localSyncSub;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _localSyncSub = AppScope.of(context).syncService.onTableChanged.listen((table) {
        if (mounted && (table == 'sales' || table == 'sale_items' || table == 'incentive_claims' || table == 'manual_refresh')) {
          _load();
        }
      });
    });
  }

  @override
  void dispose() {
    _localSyncSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reprintInvoice(int saleId) async {
    try {
      final deps = AppScope.of(context);
      final detail = await deps.salesRepository.getInvoiceDetail(saleId);
      if (detail == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Invoice details not found')),
          );
        }
        return;
      }
      final settings = context.read<AppCubit>().state.settings;
      final profile = await deps.settingsRepository.getBusinessProfile();
      final paperWidth = profile.paperWidthMm >= 80
          ? ReceiptPaperWidth.mm80
          : ReceiptPaperWidth.mm58;

      final thermalPrinted = await deps.receiptPdfService.printThermalReceipt(
        sale: detail.sale,
        items: detail.items,
        businessName: profile.businessName,
        gstin: profile.gstin,
        address: profile.address,
        phone: profile.phone,
        receiptSlogan: profile.businessSlogan,
        receiptTerms: profile.invoiceFooter,
        logoPath: profile.logoPath,
        paperWidth: paperWidth,
      );
      if (thermalPrinted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Receipt ${detail.sale.invoiceNo} sent to thermal printer')),
          );
        }
        return;
      }

      final bytes = await deps.receiptPdfService.generateReceiptBytes(
        sale: detail.sale,
        items: detail.items,
        storeName: profile.businessName,
        header: '${profile.address}\nGSTIN: ${profile.gstin} | Ph: ${profile.phone}',
        footer: '${profile.businessSlogan}\n${profile.invoiceFooter}',
        currency: settings.currency,
        logoPath: profile.logoPath,
        paperWidth: paperWidth,
      );
      await Printing.layoutPdf(
        name: '${detail.sale.invoiceNo}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not reprint receipt: $e')),
        );
      }
    }
  }

  DateTime _parseDt(dynamic raw) {
    if (raw is int) {
      if (raw > 100000000000) {
        return DateTime.fromMillisecondsSinceEpoch(raw);
      }
      return DateTime.fromMillisecondsSinceEpoch(raw * 1000);
    }
    if (raw is String) {
      return DateTime.tryParse(raw) ?? DateTime.now();
    }
    return DateTime.now();
  }

  bool get _isAdminOrManager {
    try {
      final role = context.read<AppCubit>().currentRole;
      return role == UserRole.admin || role == UserRole.manager;
    } catch (_) {
      return false;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final deps = AppScope.of(context);
      final sb = SupabaseClientProvider.client;
      final appCubit = context.read<AppCubit>();
      final isAdmin = appCubit.currentRole == UserRole.admin ||
          appCubit.currentRole == UserRole.manager;
      final session = appCubit.state.session;
      final workspaceId = session?.workspaceId ?? 1;

      final employees = await deps.employeeRepository.getEmployees(workspaceId: workspaceId);
      final categories = await deps.productRepository.getCategories();

      final empMap = {for (final e in employees) e.id: e};

      var salesQ = sb
          .from('sales')
          .select('*, customers(name)')
          .eq('workspace_id', workspaceId);
      if (!isAdmin) {
        if (session?.userId != null) {
          salesQ = salesQ.eq('employee_id', session!.userId!);
        } else if (session?.displayName != null &&
            session!.displayName!.trim().isNotEmpty) {
          salesQ = salesQ.ilike('cashier_name', session.displayName!.trim());
        } else {
          if (mounted) {
            setState(() {
              _employees = employees;
              _categories = categories;
              _allInvoices = const [];
              _loading = false;
            });
          }
          return;
        }
      }

      final saleRows = await salesQ.order('created_at', ascending: false).limit(500);
      final saleIds = saleRows.map<int>((r) => (r['id'] as num).toInt()).toList();

      final itemsBySale = <int, List<_BilledItemEntry>>{};
      final incentiveBySale = <int, double>{};

      if (saleIds.isNotEmpty) {
        final itemRows = await sb
            .from('sale_items')
            .select('*, products(category_id, categories(name))')
            .inFilter('sale_id', saleIds);

        for (final r in itemRows) {
          final sId = (r['sale_id'] as num?)?.toInt() ?? 0;
          final prod = r['products'] is Map ? r['products'] as Map : null;
          final cat = prod?['categories'] is Map ? prod!['categories'] as Map : null;
          itemsBySale.putIfAbsent(sId, () => []).add(
                _BilledItemEntry(
                  productId: (r['product_id'] as num?)?.toInt() ?? 0,
                  productName: r['name_snapshot']?.toString() ?? 'Item',
                  categoryId: (prod?['category_id'] as num?)?.toInt(),
                  categoryName: cat?['name']?.toString() ?? 'Uncategorized',
                  qty: (r['qty'] as num? ?? 0).toInt(),
                  price: (r['price_snapshot'] as num? ?? 0.0).toDouble(),
                  lineTotal: (r['line_total'] as num? ?? 0.0).toDouble(),
                ),
              );
        }

        final claimRows = await sb
            .from('incentive_claims')
            .select('sale_id, amount')
            .inFilter('sale_id', saleIds)
            .neq('status', 'rejected');

        for (final r in claimRows) {
          final sId = (r['sale_id'] as num?)?.toInt() ?? 0;
          final amt = (r['amount'] as num? ?? 0.0).toDouble();
          incentiveBySale[sId] = (incentiveBySale[sId] ?? 0.0) + amt;
        }
      }

      final invoices = saleRows.map((r) {
        final saleId = (r['id'] as num?)?.toInt() ?? 0;
        final empId = (r['employee_id'] as num?)?.toInt();
        final emp = empId != null ? empMap[empId] : null;
        final cashier = r['cashier_name']?.toString();
        final cust = r['customers'] is Map ? r['customers'] as Map : null;
        final nurseryName = emp?.name ??
            (cashier != null && cashier.trim().isNotEmpty
                ? cashier
                : 'Store Counter');
        return _BilledInvoiceEntry(
          saleId: saleId,
          invoiceNo: r['invoice_no']?.toString() ?? '#$saleId',
          createdAt: _parseDt(r['created_at']),
          total: (r['total'] as num? ?? 0.0).toDouble(),
          subtotal: (r['subtotal'] as num? ?? 0.0).toDouble(),
          discountTotal: (r['discount_total'] as num? ?? 0.0).toDouble(),
          taxTotal: (r['tax_total'] as num? ?? 0.0).toDouble(),
          paymentMethod: r['payment_method']?.toString() ?? 'cash',
          status: r['status']?.toString() ?? 'completed',
          customerName: cust?['name']?.toString() ?? r['customer_name']?.toString() ?? 'Walk-in Customer',
          employeeId: empId,
          nurseryName: nurseryName,
          incentiveTotal: incentiveBySale[saleId] ?? 0.0,
          items: itemsBySale[saleId] ?? const [],
        );
      }).toList();

      if (mounted) {
        setState(() {
          _employees = employees;
          _categories = categories;
          _allInvoices = invoices;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  List<_BilledInvoiceEntry> get _filteredInvoices {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _allInvoices.where((inv) {
      if (_selectedEmployeeId != null && inv.employeeId != _selectedEmployeeId) {
        return false;
      }
      if (_selectedCategoryId != null &&
          !inv.items.any((it) => it.categoryId == _selectedCategoryId)) {
        return false;
      }
      if (_dateRange != null) {
        final start = DateTime(
          _dateRange!.start.year,
          _dateRange!.start.month,
          _dateRange!.start.day,
        );
        final end = DateTime(
          _dateRange!.end.year,
          _dateRange!.end.month,
          _dateRange!.end.day,
          23,
          59,
          59,
        );
        if (inv.createdAt.isBefore(start) || inv.createdAt.isAfter(end)) {
          return false;
        }
      }
      if (q.isNotEmpty) {
        final matchesInvoice = inv.invoiceNo.toLowerCase().contains(q);
        final matchesCustomer = inv.customerName.toLowerCase().contains(q);
        final matchesNursery = inv.nurseryName.toLowerCase().contains(q);
        final matchesItem =
            inv.items.any((it) => it.productName.toLowerCase().contains(q));
        if (!matchesInvoice &&
            !matchesCustomer &&
            !matchesNursery &&
            !matchesItem) {
          return false;
        }
      }
      return true;
    }).toList();

    switch (_sortOption) {
      case _BillSortOption.newest:
        filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case _BillSortOption.oldest:
        filtered.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case _BillSortOption.highestTotal:
        filtered.sort((a, b) => b.total.compareTo(a.total));
      case _BillSortOption.lowestTotal:
        filtered.sort((a, b) => a.total.compareTo(b.total));
      case _BillSortOption.highestIncentive:
        filtered.sort((a, b) => b.incentiveTotal.compareTo(a.incentiveTotal));
    }
    return filtered;
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _dateRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 30)),
            end: now,
          ),
    );
    if (picked != null) {
      setState(() => _dateRange = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredInvoices;
    final totalRevenue = filtered.fold<double>(0.0, (sum, i) => sum + i.total);
    final totalIncentives =
        filtered.fold<double>(0.0, (sum, i) => sum + i.incentiveTotal);
    final avgBill = filtered.isEmpty ? 0.0 : totalRevenue / filtered.length;

    // Nursery breakdown aggregation
    final nurseryTotals = <String, ({int bills, double revenue, double incentive})>{};
    for (final inv in filtered) {
      final prev = nurseryTotals[inv.nurseryName] ??
          (bills: 0, revenue: 0.0, incentive: 0.0);
      nurseryTotals[inv.nurseryName] = (
        bills: prev.bills + 1,
        revenue: prev.revenue + inv.total,
        incentive: prev.incentive + inv.incentiveTotal,
      );
    }
    final nurseryList = nurseryTotals.entries.toList()
      ..sort((a, b) => b.value.revenue.compareTo(a.value.revenue));

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Billed Invoices & Nursery Analytics',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            Text(
              'Sales, product mix, and nursery incentive performance',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(DarviIcons.refresh),
            tooltip: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const DarviLoadingState(message: 'Loading billed invoices & analytics...')
          : _error != null
              ? DarviErrorState(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      // KPI Summary Grid
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 700 ? 4 : 2;
                          return GridView.count(
                            crossAxisCount: cols,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: AppSpacing.sm,
                            crossAxisSpacing: AppSpacing.sm,
                            childAspectRatio: cols == 4 ? 1.85 : 1.75,
                            children: [
                              _KpiMiniCard(
                                label: 'Billed Revenue',
                                value: AppFormatters.money(totalRevenue, currency: 'INR'),
                                icon: TablerIcons.currencyRupee,
                                color: AppColors.primary,
                              ),
                              _KpiMiniCard(
                                label: 'Total Bills',
                                value: '${filtered.length}',
                                icon: TablerIcons.receipt,
                                color: AppColors.info,
                              ),
                              _KpiMiniCard(
                                label: 'Nursery Incentives',
                                value: AppFormatters.money(totalIncentives, currency: 'INR'),
                                icon: TablerIcons.award,
                                color: AppColors.success,
                              ),
                              _KpiMiniCard(
                                label: 'Avg Bill Value',
                                value: AppFormatters.money(avgBill, currency: 'INR'),
                                icon: TablerIcons.chartBar,
                                color: AppColors.warning,
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Nursery Performance Breakdown
                      if (nurseryList.isNotEmpty) ...[
                        AppCard.bordered(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(TablerIcons.buildingStore,
                                        size: 18, color: AppColors.primary),
                                    SizedBox(width: 8),
                                    Text(
                                      'Nursery Sales & Incentive Analytics',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                ...nurseryList.map((entry) {
                                  final share = totalRevenue > 0
                                      ? (entry.value.revenue / totalRevenue)
                                      : 0.0;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${entry.key} (${entry.value.bills} bills)',
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 13),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            Text(
                                              AppFormatters.money(
                                                  entry.value.revenue,
                                                  currency: 'INR'),
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppColors.primaryContainer,
                                                borderRadius: AppRadii.sm,
                                              ),
                                              child: Text(
                                                '+${AppFormatters.money(entry.value.incentive, currency: 'INR')} inc.',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.primaryDark,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        LinearProgressIndicator(
                                          value: share.clamp(0.0, 1.0),
                                          minHeight: 6,
                                          backgroundColor: Colors.grey.shade200,
                                          valueColor: const AlwaysStoppedAnimation(
                                              AppColors.primary),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],

                      // Filters & Sorting Card
                      AppCard.bordered(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: _searchCtrl,
                                decoration: InputDecoration(
                                  hintText:
                                      'Search invoice #, customer, nursery, or product...',
                                  prefixIcon: const Icon(TablerIcons.search, size: 18),
                                  suffixIcon: _searchCtrl.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(TablerIcons.x, size: 16),
                                          onPressed: () {
                                            _searchCtrl.clear();
                                            setState(() {});
                                          },
                                        )
                                      : null,
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: AppRadii.md,
                                  ),
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              // 2x2 Compact Filter Grid
                              Row(
                                children: [
                                  if (_isAdminOrManager) ...[
                                    Expanded(
                                      child: DropdownButtonFormField<int?>(
                                        isExpanded: true,
                                        value: _selectedEmployeeId,
                                        decoration: const InputDecoration(
                                          labelText: 'Nursery Staff',
                                          isDense: true,
                                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          border: OutlineInputBorder(),
                                        ),
                                        items: [
                                          const DropdownMenuItem<int?>(
                                            value: null,
                                            child: Text('All Staff', overflow: TextOverflow.ellipsis),
                                          ),
                                          ..._employees.map(
                                            (e) => DropdownMenuItem<int?>(
                                              value: e.id,
                                              child: Text(e.name, overflow: TextOverflow.ellipsis),
                                            ),
                                          ),
                                        ],
                                        onChanged: (v) => setState(() => _selectedEmployeeId = v),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                  ],
                                  Expanded(
                                    child: DropdownButtonFormField<int?>(
                                      isExpanded: true,
                                      value: _selectedCategoryId,
                                      decoration: const InputDecoration(
                                        labelText: 'Product Type',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        border: OutlineInputBorder(),
                                      ),
                                      items: [
                                        const DropdownMenuItem<int?>(
                                          value: null,
                                          child: Text('All Types', overflow: TextOverflow.ellipsis),
                                        ),
                                        ..._categories.map(
                                          (c) => DropdownMenuItem<int?>(
                                            value: c.id,
                                            child: Text(c.name, overflow: TextOverflow.ellipsis),
                                          ),
                                        ),
                                      ],
                                      onChanged: (v) => setState(() => _selectedCategoryId = v),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<_BillSortOption>(
                                      isExpanded: true,
                                      value: _sortOption,
                                      decoration: const InputDecoration(
                                        labelText: 'Sort By',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        border: OutlineInputBorder(),
                                      ),
                                      items: _BillSortOption.values
                                          .map(
                                            (opt) => DropdownMenuItem(
                                              value: opt,
                                              child: Text(opt.label, overflow: TextOverflow.ellipsis),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: (v) {
                                        if (v != null) {
                                          setState(() => _sortOption = v);
                                        }
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: OutlinedButton.icon(
                                        icon: const Icon(TablerIcons.calendar, size: 16),
                                        label: Text(
                                          _dateRange == null
                                              ? 'Date Range'
                                              : '${DateFormat('dd MMM').format(_dateRange!.start)} - ${DateFormat('dd MMM').format(_dateRange!.end)}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onPressed: _pickDateRange,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_dateRange != null ||
                                  _selectedEmployeeId != null ||
                                  _selectedCategoryId != null ||
                                  _searchCtrl.text.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    icon: const Icon(TablerIcons.filterOff, size: 15),
                                    label: const Text('Clear Filters'),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {
                                        _dateRange = null;
                                        _selectedEmployeeId = null;
                                        _selectedCategoryId = null;
                                        _sortOption = _BillSortOption.newest;
                                      });
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Billed Invoices List
                      if (filtered.isEmpty)
                        const AppEmptyState(
                          icon: TablerIcons.receiptOff,
                          title: 'No matching bills found',
                          message:
                              'Adjust your nursery, product type, or date range filters.',
                        )
                      else
                        ...filtered.map(
                          (inv) => Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: AppCard.bordered(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Row 1: Invoice No + Total Amount (zero overlap)
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            inv.invoiceNo,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          AppFormatters.money(inv.total, currency: 'INR'),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16,
                                            color: AppColors.primaryDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    // Row 2: Customer + Date + Staff Badge + Incentive
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${inv.customerName} • ${DateFormat('dd MMM, hh:mm a').format(inv.createdAt)}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppColors.textSecondary,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        AppBadge.info(label: inv.nurseryName),
                                      ],
                                    ),
                                    if (inv.incentiveTotal > 0) ...[
                                      const SizedBox(height: 4),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          'Incentive: ${AppFormatters.money(inv.incentiveTotal, currency: 'INR')}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.success,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (inv.items.isNotEmpty) ...[
                                      const Divider(height: 16),
                                      ...inv.items.take(3).map(
                                        (it) => Padding(
                                          padding: const EdgeInsets.only(bottom: 4),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '${it.productName} × ${it.qty}',
                                                  style: const TextStyle(fontSize: 12.5),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              Text(
                                                AppFormatters.money(it.lineTotal, currency: 'INR'),
                                                style: const TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (inv.items.length > 3)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 2),
                                          child: Text(
                                            '+ ${inv.items.length - 3} more items (tap Receipt / Print)',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontStyle: FontStyle.italic,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ),
                                    ],
                                    const SizedBox(height: 8),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Paid via ${inv.paymentMethod.toUpperCase()} • ${inv.status.toUpperCase()}',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textSecondary),
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (context.read<AppCubit>().isAdmin)
                                              TextButton.icon(
                                                icon: const Icon(TablerIcons.printer, size: 16),
                                                label: const Text('Print Again'),
                                                onPressed: () => _reprintInvoice(inv.saleId),
                                              ),
                                            TextButton.icon(
                                              icon: const Icon(TablerIcons.receipt, size: 16),
                                              label: const Text('Receipt / Print'),
                                              onPressed: () => context
                                                  .push('/reports/invoice/${inv.saleId}'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}

class _KpiMiniCard extends StatelessWidget {
  const _KpiMiniCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AppCard.bordered(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
