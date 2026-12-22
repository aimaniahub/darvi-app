import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseReportsRepository implements ReportsRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  @override
  Future<DashboardMetrics> getDashboardMetrics({int workspaceId = 1}) async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final monthStart = DateTime(now.year, now.month, 1);

    final salesRows = await _sb
        .from('sales')
        .select('id, total, status, created_at')
        .eq('workspace_id', workspaceId)
        .eq('status', 'completed')
        .gte('created_at', monthStart.toIso8601String());

    double todaySales = 0, monthSales = 0;
    int todayInv = 0, monthInv = 0;
    final todayIds = <int>[];
    final monthIds = <int>[];

    for (final s in salesRows) {
      final total = (s['total'] as num?)?.toDouble() ?? 0.0;
      final id = (s['id'] as num).toInt();
      final dt = DateTime.tryParse(s['created_at']?.toString() ?? '');
      monthSales += total;
      monthInv++;
      monthIds.add(id);
      if (dt != null && !dt.isBefore(todayStart)) {
        todaySales += total;
        todayInv++;
        todayIds.add(id);
      }
    }

    double todayProfit = 0, monthProfit = 0;
    final bestMap = <String, int>{};

    if (monthIds.isNotEmpty) {
      final itemRows = await _sb
          .from('sale_items')
          .select('sale_id, name_snapshot, qty, cost_snapshot, line_total')
          .inFilter('sale_id', monthIds);

      for (final it in itemRows) {
        final saleId = (it['sale_id'] as num).toInt();
        final name = it['name_snapshot']?.toString() ?? 'Item';
        final qty = (it['qty'] as num?)?.toInt() ?? 0;
        final cost = (it['cost_snapshot'] as num?)?.toDouble() ?? 0.0;
        final lineTotal = (it['line_total'] as num?)?.toDouble() ?? 0.0;
        final profit = lineTotal - (cost * qty);
        monthProfit += profit;
        if (todayIds.contains(saleId)) {
          todayProfit += profit;
        }
        bestMap[name] = (bestMap[name] ?? 0) + qty;
      }
    }

    final bestList = bestMap.entries
        .map((e) => BestSellerMetric(productName: e.key, qty: e.value))
        .toList()
      ..sort((a, b) => b.qty.compareTo(a.qty));

    return DashboardMetrics(
      todaySales: todaySales,
      todayInvoices: todayInv,
      monthSales: monthSales,
      monthInvoices: monthInv,
      todayProfit: todayProfit,
      monthProfit: monthProfit,
      bestSellers: bestList.take(5).toList(),
    );
  }

  @override
  Future<List<SalesByProductMetric>> salesByProduct({
    DateTime? from,
    DateTime? to,
    int workspaceId = 1,
  }) async {
    var salesQ = _sb
        .from('sales')
        .select('id')
        .eq('workspace_id', workspaceId)
        .eq('status', 'completed');
    if (from != null) salesQ = salesQ.gte('created_at', from.toIso8601String());
    if (to != null) salesQ = salesQ.lte('created_at', to.toIso8601String());
    final salesRows = await salesQ;
    final ids = salesRows.map<int>((s) => (s['id'] as num).toInt()).toList();
    if (ids.isEmpty) return [];

    final items = await _sb
        .from('sale_items')
        .select('product_id, name_snapshot, qty, line_total')
        .inFilter('sale_id', ids);

    final agg = <int, SalesByProductMetric>{};
    for (final it in items) {
      final pid = (it['product_id'] as num).toInt();
      final name = it['name_snapshot']?.toString() ?? 'Product #$pid';
      final qty = (it['qty'] as num?)?.toInt() ?? 0;
      final total = (it['line_total'] as num?)?.toDouble() ?? 0.0;
      final prev = agg[pid];
      agg[pid] = SalesByProductMetric(
        productId: pid,
        productName: name,
        qty: (prev?.qty ?? 0) + qty,
        total: (prev?.total ?? 0.0) + total,
      );
    }
    final list = agg.values.toList()..sort((a, b) => b.total.compareTo(a.total));
    return list;
  }

  @override
  Future<List<ProductView>> lowStockProducts({int workspaceId = 1}) async {
    final rows = await _sb
        .from('products')
        .select('*, categories(name)')
        .eq('workspace_id', workspaceId)
        .eq('is_active', true)
        .order('stock_qty', ascending: true);

    return rows
        .map<ProductView>((r) {
          final cat = r['categories'] is Map ? r['categories'] as Map : null;
          return ProductView(
            id: (r['id'] as num).toInt(),
            name: r['name']?.toString() ?? '',
            sku: r['sku']?.toString() ?? '',
            barcode: r['barcode']?.toString(),
            categoryId: (r['category_id'] as num?)?.toInt(),
            categoryName: cat?['name']?.toString(),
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
        })
        .where((p) => p.isLowStock)
        .toList();
  }

  @override
  Future<List<SalesReportRow>> salesReportRows({
    DateTime? from,
    DateTime? to,
    int workspaceId = 1,
  }) async {
    var q = _sb
        .from('sales')
        .select('invoice_no, created_at, total, payment_method, status')
        .eq('workspace_id', workspaceId);
    if (from != null) q = q.gte('created_at', from.toIso8601String());
    if (to != null) q = q.lte('created_at', to.toIso8601String());
    final rows = await q.order('created_at', ascending: false).limit(500);
    return rows.map<SalesReportRow>((r) {
      return SalesReportRow(
        invoiceNo: r['invoice_no']?.toString() ?? '',
        date: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
        total: (r['total'] as num?)?.toDouble() ?? 0.0,
        paymentMethod: r['payment_method']?.toString() ?? 'cash',
        status: r['status']?.toString() ?? 'completed',
      );
    }).toList();
  }

  @override
  Future<List<InventoryReportRow>> inventoryReportRows({int workspaceId = 1}) async {
    final rows = await _sb
        .from('products')
        .select('name, sku, stock_qty, low_stock_threshold, cost, price, categories(name)')
        .eq('workspace_id', workspaceId)
        .eq('is_active', true)
        .order('name');
    return rows.map<InventoryReportRow>((r) {
      final cat = r['categories'] is Map ? r['categories'] as Map : null;
      final stock = (r['stock_qty'] as num?)?.toInt() ?? 0;
      final thr = (r['low_stock_threshold'] as num?)?.toInt() ?? 5;
      return InventoryReportRow(
        name: r['name']?.toString() ?? '',
        sku: r['sku']?.toString() ?? '',
        category: cat?['name']?.toString() ?? 'Uncategorized',
        stock: stock,
        cost: (r['cost'] as num?)?.toDouble() ?? 0.0,
        price: (r['price'] as num?)?.toDouble() ?? 0.0,
        lowStock: stock <= thr,
      );
    }).toList();
  }

  @override
  Future<ComprehensiveReportSummary> getComprehensiveSummary({
    DateTime? from,
    DateTime? to,
    int workspaceId = 1,
  }) async {
    var salesQ = _sb
        .from('sales')
        .select('id, total, tax_total, status')
        .eq('workspace_id', workspaceId)
        .neq('status', 'voided');
    if (from != null) salesQ = salesQ.gte('created_at', from.toIso8601String());
    if (to != null) salesQ = salesQ.lte('created_at', to.toIso8601String());
    final sales = await salesQ;

    double totalSales = 0, outputGst = 0;
    final saleIds = <int>[];
    for (final s in sales) {
      totalSales += (s['total'] as num?)?.toDouble() ?? 0.0;
      outputGst += (s['tax_total'] as num?)?.toDouble() ?? 0.0;
      saleIds.add((s['id'] as num).toInt());
    }

    double cogs = 0;
    if (saleIds.isNotEmpty) {
      final items = await _sb
          .from('sale_items')
          .select('qty, cost_snapshot')
          .inFilter('sale_id', saleIds);
      for (final it in items) {
        cogs += ((it['qty'] as num?)?.toInt() ?? 0) * ((it['cost_snapshot'] as num?)?.toDouble() ?? 0.0);
      }
    }

    var purQ = _sb
        .from('purchase_invoices')
        .select('total_amount, tax_total')
        .eq('workspace_id', workspaceId)
        .neq('status', 'cancelled');
    if (from != null) purQ = purQ.gte('invoice_date', from.toIso8601String());
    if (to != null) purQ = purQ.lte('invoice_date', to.toIso8601String());
    final purchases = await purQ;
    double totalPurchases = 0, inputGst = 0;
    for (final p in purchases) {
      totalPurchases += (p['total_amount'] as num?)?.toDouble() ?? 0.0;
      inputGst += (p['tax_total'] as num?)?.toDouble() ?? 0.0;
    }

    var expQ = _sb
        .from('expenses')
        .select('amount')
        .eq('workspace_id', workspaceId)
        .neq('status', 'cancelled');
    if (from != null) expQ = expQ.gte('expense_date', from.toIso8601String());
    if (to != null) expQ = expQ.lte('expense_date', to.toIso8601String());
    final expenses = await expQ;
    final totalExp = expenses.fold<double>(0.0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0.0));

    var ledQ = _sb
        .from('ledger_entries')
        .select('debit, credit')
        .eq('workspace_id', workspaceId)
        .not('account_id', 'is', null);
    if (from != null) ledQ = ledQ.gte('created_at', from.toIso8601String());
    if (to != null) ledQ = ledQ.lte('created_at', to.toIso8601String());
    final ledger = await ledQ;
    double cashIn = 0, cashOut = 0;
    for (final l in ledger) {
      cashIn += (l['debit'] as num?)?.toDouble() ?? 0.0;
      cashOut += (l['credit'] as num?)?.toDouble() ?? 0.0;
    }

    final custRows = await _sb
        .from('customers')
        .select('balance')
        .eq('workspace_id', workspaceId)
        .gt('balance', 0);
    final receivables = custRows.fold<double>(0.0, (s, r) => s + ((r['balance'] as num?)?.toDouble() ?? 0.0));

    final supRows = await _sb
        .from('suppliers')
        .select('balance')
        .eq('workspace_id', workspaceId)
        .gt('balance', 0);
    final payables = supRows.fold<double>(0.0, (s, r) => s + ((r['balance'] as num?)?.toDouble() ?? 0.0));

    final prodRows = await _sb
        .from('products')
        .select('stock_qty, cost, low_stock_threshold')
        .eq('workspace_id', workspaceId)
        .eq('is_active', true);
    double invVal = 0;
    int lowCount = 0;
    for (final p in prodRows) {
      final qty = (p['stock_qty'] as num?)?.toInt() ?? 0;
      final cost = (p['cost'] as num?)?.toDouble() ?? 0.0;
      final thr = (p['low_stock_threshold'] as num?)?.toInt() ?? 5;
      invVal += qty * cost;
      if (qty <= thr) lowCount++;
    }

    final grossProfit = totalSales - cogs;
    return ComprehensiveReportSummary(
      totalSales: totalSales,
      totalSalesInvoices: sales.length,
      totalPurchases: totalPurchases,
      totalPurchaseInvoices: purchases.length,
      grossProfit: grossProfit,
      totalExpenses: totalExp,
      netProfit: grossProfit - totalExp,
      cashInflow: cashIn,
      cashOutflow: cashOut,
      netCashFlow: cashIn - cashOut,
      outstandingReceivables: receivables,
      outstandingPayables: payables,
      inventoryValuation: invVal,
      lowStockCount: lowCount,
      outputGstTotal: outputGst,
      inputGstTotal: inputGst,
      netGstLiability: outputGst - inputGst,
    );
  }

  @override
  Future<List<GstReportRow>> getGstReportRows({
    DateTime? from,
    DateTime? to,
    int workspaceId = 1,
  }) async {
    final rows = <GstReportRow>[];

    var salesQ = _sb
        .from('sales')
        .select('invoice_no, created_at, customer_name, taxable_amount, cgst_total, sgst_total, igst_total, tax_total, total, customers(name, gstin)')
        .eq('workspace_id', workspaceId)
        .neq('status', 'voided');
    if (from != null) salesQ = salesQ.gte('created_at', from.toIso8601String());
    if (to != null) salesQ = salesQ.lte('created_at', to.toIso8601String());
    final sales = await salesQ.order('created_at', ascending: false);

    for (final s in sales) {
      final cust = s['customers'] is Map ? s['customers'] as Map : null;
      final tax = (s['tax_total'] as num?)?.toDouble() ?? 0.0;
      final total = (s['total'] as num?)?.toDouble() ?? 0.0;
      final taxable = (s['taxable_amount'] as num?)?.toDouble() ?? (total - tax);
      rows.add(GstReportRow(
        invoiceNo: s['invoice_no']?.toString() ?? '',
        invoiceDate: DateTime.tryParse(s['created_at']?.toString() ?? '') ?? DateTime.now(),
        partyName: cust?['name']?.toString() ?? s['customer_name']?.toString() ?? 'Walk-in Customer',
        partyGstin: cust?['gstin']?.toString() ?? '',
        type: 'sales_output',
        taxableAmount: taxable,
        cgst: (s['cgst_total'] as num?)?.toDouble() ?? (tax / 2),
        sgst: (s['sgst_total'] as num?)?.toDouble() ?? (tax / 2),
        igst: (s['igst_total'] as num?)?.toDouble() ?? 0.0,
        totalGst: tax,
        totalInvoiceValue: total,
      ));
    }

    var purQ = _sb
        .from('purchase_invoices')
        .select('invoice_no, invoice_date, subtotal, tax_total, total_amount, suppliers(name, gstin)')
        .eq('workspace_id', workspaceId)
        .neq('status', 'cancelled');
    if (from != null) purQ = purQ.gte('invoice_date', from.toIso8601String());
    if (to != null) purQ = purQ.lte('invoice_date', to.toIso8601String());
    final purchases = await purQ.order('invoice_date', ascending: false);

    for (final p in purchases) {
      final sup = p['suppliers'] is Map ? p['suppliers'] as Map : null;
      final tax = (p['tax_total'] as num?)?.toDouble() ?? 0.0;
      final total = (p['total_amount'] as num?)?.toDouble() ?? 0.0;
      final taxable = (p['subtotal'] as num?)?.toDouble() ?? (total - tax);
      rows.add(GstReportRow(
        invoiceNo: p['invoice_no']?.toString() ?? '',
        invoiceDate: DateTime.tryParse(p['invoice_date']?.toString() ?? '') ?? DateTime.now(),
        partyName: sup?['name']?.toString() ?? 'Supplier',
        partyGstin: sup?['gstin']?.toString() ?? '',
        type: 'purchase_input',
        taxableAmount: taxable,
        cgst: tax / 2,
        sgst: tax / 2,
        igst: 0.0,
        totalGst: tax,
        totalInvoiceValue: total,
      ));
    }

    rows.sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));
    return rows;
  }

  @override
  Future<List<FinancialTrialBalanceRow>> getFinancialTrialBalance({
    DateTime? from,
    DateTime? to,
    int workspaceId = 1,
  }) async {
    final rows = <FinancialTrialBalanceRow>[];
    final accounts = await _sb
        .from('accounts')
        .select('id, name, type, balance')
        .eq('workspace_id', workspaceId)
        .eq('is_active', true);

    for (final a in accounts) {
      final bal = (a['balance'] as num?)?.toDouble() ?? 0.0;
      rows.add(FinancialTrialBalanceRow(
        accountCode: 'ACC-${a['id']}',
        accountName: a['name']?.toString() ?? 'Account',
        accountType: 'asset',
        debit: bal >= 0 ? bal : 0.0,
        credit: bal < 0 ? -bal : 0.0,
      ));
    }

    final custs = await _sb.from('customers').select('balance').eq('workspace_id', workspaceId);
    final rec = custs.fold<double>(0.0, (s, r) => s + ((r['balance'] as num?)?.toDouble() ?? 0.0));
    if (rec != 0) {
      rows.add(FinancialTrialBalanceRow(
        accountCode: 'AR-001',
        accountName: 'Accounts Receivable',
        accountType: 'asset',
        debit: rec > 0 ? rec : 0.0,
        credit: rec < 0 ? -rec : 0.0,
      ));
    }

    final sups = await _sb.from('suppliers').select('balance').eq('workspace_id', workspaceId);
    final pay = sups.fold<double>(0.0, (s, r) => s + ((r['balance'] as num?)?.toDouble() ?? 0.0));
    if (pay != 0) {
      rows.add(FinancialTrialBalanceRow(
        accountCode: 'AP-001',
        accountName: 'Accounts Payable',
        accountType: 'liability',
        debit: pay < 0 ? -pay : 0.0,
        credit: pay > 0 ? pay : 0.0,
      ));
    }

    return rows;
  }

  @override
  Future<List<PurchaseReportRow>> getPurchaseReportRows({
    DateTime? from,
    DateTime? to,
    int workspaceId = 1,
  }) async {
    var q = _sb
        .from('purchase_invoices')
        .select('invoice_no, invoice_date, total_amount, paid_amount, status, suppliers(name)')
        .eq('workspace_id', workspaceId);
    if (from != null) q = q.gte('invoice_date', from.toIso8601String());
    if (to != null) q = q.lte('invoice_date', to.toIso8601String());
    final rows = await q.order('invoice_date', ascending: false);
    return rows.map<PurchaseReportRow>((r) {
      final sup = r['suppliers'] is Map ? r['suppliers'] as Map : null;
      final total = (r['total_amount'] as num?)?.toDouble() ?? 0.0;
      final paid = (r['paid_amount'] as num?)?.toDouble() ?? 0.0;
      return PurchaseReportRow(
        invoiceNo: r['invoice_no']?.toString() ?? '',
        date: DateTime.tryParse(r['invoice_date']?.toString() ?? '') ?? DateTime.now(),
        supplierName: sup?['name']?.toString() ?? 'Supplier',
        totalAmount: total,
        paidAmount: paid,
        balanceDue: (total - paid) < 0 ? 0.0 : (total - paid),
        paymentStatus: r['status']?.toString() ?? 'unpaid',
      );
    }).toList();
  }

  @override
  Future<HrReportSummary> getHrReportSummary({
    int? month,
    int? year,
    int workspaceId = 1,
  }) async {
    final now = DateTime.now();
    final res = await _sb.rpc('get_hr_report_summary', params: {
      'p_month': month ?? now.month,
      'p_year': year ?? now.year,
    });
    final m = Map<String, dynamic>.from(res as Map);
    return HrReportSummary(
      totalEmployees: (m['total_employees'] as num?)?.toInt() ?? 0,
      activeEmployees: (m['active_employees'] as num?)?.toInt() ?? 0,
      attendancePercentage: (m['attendance_percentage'] as num?)?.toDouble() ?? 0.0,
      totalWorkingDays: (m['total_working_days'] as num?)?.toInt() ?? 0,
      approvedLeaves: (m['approved_leaves'] as num?)?.toInt() ?? 0,
      totalPayrollDisbursed: (m['total_payroll_disbursed'] as num?)?.toDouble() ?? 0.0,
      pendingPayrollAmount: (m['pending_payroll_amount'] as num?)?.toDouble() ?? 0.0,
      totalIncentivesPaid: (m['total_incentives_paid'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
