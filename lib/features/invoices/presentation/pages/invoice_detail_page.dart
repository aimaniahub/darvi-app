import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/services/thermal_printer_service.dart';
import '../../../../core/services/whatsapp_share_service.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../domain/entities/app_entities.dart';
import '../../../pos/presentation/widgets/pos_thermal_receipt_preview.dart';
import '../cubit/invoice_detail_cubit.dart';

class InvoiceDetailPage extends StatelessWidget {
  const InvoiceDetailPage({super.key, required this.saleId});

  final int saleId;

  @override
  Widget build(BuildContext context) {
    final deps = AppScope.of(context);
    final appCubit = context.read<AppCubit>();
    final isAdmin = appCubit.currentRole == UserRole.admin || appCubit.currentRole == UserRole.manager;
    final allowedEmpId = isAdmin ? null : (appCubit.state.session?.userId ?? -1);
    return BlocProvider(
      create: (_) => InvoiceDetailCubit(deps.salesRepository)..load(saleId, allowedEmployeeId: allowedEmpId),
      child: const _InvoiceDetailView(),
    );
  }
}

class _InvoiceDetailView extends StatelessWidget {
  const _InvoiceDetailView();

  Future<void> _reprintReceipt(BuildContext context, SaleDetailView detail) async {
    try {
      final deps = AppScope.of(context);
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
        if (context.mounted) {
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
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not reprint receipt: $e')),
        );
      }
    }
  }

  Future<void> _showReceiptPreviewDialog(BuildContext context, SaleDetailView detail) async {
    final deps = AppScope.of(context);
    final profile = await deps.settingsRepository.getBusinessProfile();
    if (!context.mounted) return;
    final appCubit = context.read<AppCubit>();
    final isAdmin = appCubit.isAdmin;
    final cashier = appCubit.state.session?.displayName ?? 'Nursery Employee';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Saved Receipt • ${detail.sale.invoiceNo}'),
        content: SingleChildScrollView(
          child: PosThermalReceiptPreview(
            saleDetail: detail,
            cashierName: cashier,
            logoPath: profile.logoPath,
            storeName: profile.businessName,
            address: profile.address,
            gstin: profile.gstin,
            phone: profile.phone,
            slogan: profile.businessSlogan,
            footerText: profile.invoiceFooter,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          OutlinedButton.icon(
            icon: const Icon(DarviIcons.share, size: 16),
            label: const Text('Share PDF'),
            onPressed: () async {
              Navigator.pop(ctx);
              await _shareReceiptPdf(context, detail);
            },
          ),
          if (isAdmin)
            FilledButton.icon(
              icon: const Icon(DarviIcons.printer, size: 16),
              label: const Text('Print Receipt Again'),
              onPressed: () async {
                Navigator.pop(ctx);
                await _reprintReceipt(context, detail);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _shareReceiptPdf(BuildContext context, SaleDetailView detail) async {
    try {
      final deps = AppScope.of(context);
      final settings = context.read<AppCubit>().state.settings;
      final profile = await deps.settingsRepository.getBusinessProfile();
      final bytes = await deps.receiptPdfService.generateReceiptBytes(
        sale: detail.sale,
        items: detail.items,
        storeName: profile.businessName,
        header: '${profile.address}\nGSTIN: ${profile.gstin} | Ph: ${profile.phone}',
        footer: '${profile.businessSlogan}\n${profile.invoiceFooter}',
        currency: settings.currency,
        logoPath: profile.logoPath,
        paperWidth: ReceiptPaperWidth.mm58,
      );
      await Printing.sharePdf(bytes: bytes, filename: '${detail.sale.invoiceNo}.pdf');
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not generate receipt PDF: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.watch<AppCubit>().isAdmin;
    return BlocBuilder<InvoiceDetailCubit, InvoiceDetailState>(
      builder: (context, state) {
        if (state.loading && state.detail == null) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: DarviLoadingState(message: 'Loading invoice details...'),
            ),
          );
        }

        final detail = state.detail;
        if (detail == null) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: DarviPageHeader(
              title: 'Invoice Details',
              breadcrumbs: const ['Reports', 'Invoices'],
              showBackButton: true,
              onBackPressed: () => context.pop(),
            ),
            body: DarviEmptyState(
              icon: DarviIcons.billing,
              title: 'Invoice Not Found',
              subtitle: state.error ?? 'The requested transaction could not be located in Supabase.',
              actionLabel: 'Back to Reports',
              onAction: () => context.pop(),
            ),
          );
        }

        final sale = detail.sale;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: DarviPageHeader(
            title: sale.invoiceNo,
            breadcrumbs: const ['Reports', 'Invoices'],
            subtitle:
                '${AppFormatters.shortDate(sale.createdAt)} • ${sale.paymentMethod.value.toUpperCase()}',
            showBackButton: true,
            onBackPressed: () => context.pop(),
            actions: [
              IconButton(
                icon: const Icon(DarviIcons.billing, color: AppColors.primary),
                tooltip: 'View Receipt',
                onPressed: () => _showReceiptPreviewDialog(context, detail),
              ),
              IconButton(
                icon: const Icon(DarviIcons.printer, color: AppColors.textPrimary),
                tooltip: 'Print / Share Receipt PDF',
                onPressed: () => _shareReceiptPdf(context, detail),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              // Invoice Summary Card
              DarviContentCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(DarviIcons.billing, color: AppColors.primary, size: 28),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sale.invoiceNo,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${AppFormatters.shortDate(sale.createdAt)} • ${sale.paymentMethod.value.toUpperCase()}',
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      AppFormatters.money(sale.total),
                      style: AppTypography.financialTotal,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Itemized breakdown
              DarviContentCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const DarviSectionHeader(title: 'Purchased Items'),
                    const SizedBox(height: AppSpacing.sm),
                    ...detail.items.map(
                      (item) {
                        final canReturnThis = isAdmin &&
                            (sale.status == SaleStatus.completed || sale.status == SaleStatus.partiallyReturned);
                        final returnQty = state.returnQtyByItemId[item.id] ?? 0;
                        final maxQty = (item.qty - item.returnedQty).abs();

                        return Container(
                          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.border),
                            borderRadius: AppRadii.md,
                            color: Colors.white,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.nameSnapshot,
                                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                                    ),
                                  ),
                                  DarviStatusBadge(
                                    label: 'x${item.qty} • Returned ${item.returnedQty} • ${AppFormatters.money(item.lineTotal)}',
                                    type: DarviBadgeType.info,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Price: ${AppFormatters.money(item.priceSnapshot)}  |  Cost: ${AppFormatters.money(item.costSnapshot)}  |  Discount: ${AppFormatters.money(item.discount)}',
                                style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                              ),
                              if (canReturnThis) ...[
                                const SizedBox(height: AppSpacing.sm),
                                Row(
                                  children: [
                                    Text(
                                      'Return qty (max $maxQty):',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                                    ),
                                    const Spacer(),
                                    IconButton.filledTonal(
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      padding: EdgeInsets.zero,
                                      onPressed: returnQty <= 0
                                          ? null
                                          : () => context
                                              .read<InvoiceDetailCubit>()
                                              .setReturnQty(item.id, returnQty - 1),
                                      icon: const Icon(DarviIcons.remove, size: 16),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      child: Text(
                                        '$returnQty',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                      ),
                                    ),
                                    IconButton.filled(
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      padding: EdgeInsets.zero,
                                      style: IconButton.styleFrom(backgroundColor: AppColors.primary),
                                      onPressed: returnQty >= maxQty
                                          ? null
                                          : () => context
                                              .read<InvoiceDetailCubit>()
                                              .setReturnQty(item.id, returnQty + 1),
                                      icon: const Icon(DarviIcons.add, size: 16, color: Colors.white),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Totals summary
              DarviCheckoutTotalCard(
                subtotal: sale.subtotal,
                discount: sale.discountTotal,
                tax: sale.taxTotal,
                roundOff: 0.0,
                total: sale.total,
              ),
              const SizedBox(height: AppSpacing.md),

              _BillHistoryPrintPanel(
                detail: detail,
                onViewReceipt: () => _showReceiptPreviewDialog(context, detail),
              ),
              const SizedBox(height: AppSpacing.md),

              if (isAdmin && (sale.status == SaleStatus.completed || sale.status == SaleStatus.partiallyReturned))
                DarviPrimaryButton(
                  label: state.returning ? 'Processing return...' : 'Return selected items',
                  icon: DarviIcons.refresh,
                  loading: state.returning,
                  onPressed: state.canReturn && !state.returning
                      ? () => context.read<InvoiceDetailCubit>().submitReturn()
                      : null,
                ),

              if (state.lastReturnInvoice != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.successContainer,
                    borderRadius: AppRadii.md,
                    border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(DarviIcons.checkCircle, color: AppColors.success, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Return processed successfully: ${state.lastReturnInvoice}',
                          style: const TextStyle(color: AppColors.successText, fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (state.error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  state.error!,
                  style: const TextStyle(color: AppColors.error, fontSize: 13),
                ),
              ],
              const SizedBox(height: AppSpacing.xl),
            ],
          ),
        );
      },
    );
  }
}

class _BillHistoryPrintPanel extends StatefulWidget {
  const _BillHistoryPrintPanel({
    required this.detail,
    required this.onViewReceipt,
  });

  final SaleDetailView detail;
  final VoidCallback onViewReceipt;

  @override
  State<_BillHistoryPrintPanel> createState() => _BillHistoryPrintPanelState();
}

class _BillHistoryPrintPanelState extends State<_BillHistoryPrintPanel> {
  List<BluetoothDeviceInfo> _seznikPrinters = [];
  bool _scanning = false;
  bool _printing = false;
  bool _isConnected = false;
  String? _connectedName;
  String? _connectedAddress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scanSeznikPrinters());
  }

  Future<void> _scanSeznikPrinters() async {
    if (!mounted) return;
    final printer = AppScope.of(context).receiptPdfService.thermalPrinterService;
    setState(() {
      _scanning = true;
      _isConnected = printer.status == BluetoothPrinterStatus.connected;
      _connectedAddress = printer.connectedAddress;
    });
    try {
      final all = await printer.getPairedDevices();
      final filtered = all.where((d) {
        final lower = d.name.toLowerCase();
        return lower.contains('seznik') || lower.contains('sseznik');
      }).toList();
      if (!mounted) return;
      setState(() {
        _seznikPrinters = filtered;
        _scanning = false;
      });
    } catch (_) {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _connect(BluetoothDeviceInfo dev) async {
    final printer = AppScope.of(context).receiptPdfService.thermalPrinterService;
    final ok = await printer.connect(dev.address);
    if (!mounted) return;
    setState(() {
      _isConnected = ok;
      _connectedName = ok ? dev.name : null;
      _connectedAddress = ok ? dev.address : null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Connected to ${dev.name}' : (printer.errorMessage ?? 'Failed to connect')),
      ),
    );
  }

  Future<void> _print58mm() async {
    setState(() => _printing = true);
    try {
      final deps = AppScope.of(context);
      final profile = await deps.settingsRepository.getBusinessProfile();
      final ok = await deps.receiptPdfService.printThermalReceipt(
        sale: widget.detail.sale,
        items: widget.detail.items,
        businessName: profile.businessName,
        gstin: profile.gstin,
        address: profile.address,
        phone: profile.phone,
        receiptSlogan: profile.businessSlogan,
        receiptTerms: profile.invoiceFooter,
        logoPath: profile.logoPath,
        paperWidth: ReceiptPaperWidth.mm58,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '58mm receipt ${widget.detail.sale.invoiceNo} printed!'
                : 'Connect a Seznik Bluetooth printer above to print.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(DarviIcons.printer, color: Color(0xFF135D44), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Seznik 58mm Print & WhatsApp',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              IconButton(
                icon: _scanning
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(DarviIcons.refresh, size: 18),
                tooltip: 'Scan Seznik Printers',
                onPressed: _scanning ? null : _scanSeznikPrinters,
              ),
            ],
          ),
          const Divider(height: 16),
          if (_seznikPrinters.isNotEmpty) ...[
            ..._seznikPrinters.map((dev) {
              final isCurrent = _isConnected && _connectedAddress == dev.address;
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  isCurrent ? DarviIcons.checkCircle : Icons.bluetooth,
                  size: 18,
                  color: isCurrent ? Colors.green : const Color(0xFF135D44),
                ),
                title: Text(dev.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                subtitle: Text(dev.address, style: const TextStyle(fontSize: 10.5)),
                trailing: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isCurrent ? Colors.green : const Color(0xFF135D44),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: const Size(0, 30),
                  ),
                  onPressed: () => _connect(dev),
                  child: Text(isCurrent ? 'Connected' : 'Connect', style: const TextStyle(fontSize: 11)),
                ),
              );
            }),
            const SizedBox(height: 8),
          ] else ...[
            Text(
              _isConnected
                  ? 'Connected: ${_connectedName ?? _connectedAddress ?? "Seznik Printer"}'
                  : 'Turn on Bluetooth & pair Seznik printer, then tap refresh.',
              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF135D44),
                minimumSize: const Size(0, 46),
              ),
              icon: _printing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(DarviIcons.printer, size: 18),
              label: Text(_printing ? 'Printing...' : 'Print 58mm Thermal Receipt'),
              onPressed: _printing ? null : _print58mm,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1B5E20),
                minimumSize: const Size(0, 46),
              ),
              icon: const Icon(DarviIcons.share, size: 18),
              label: const Text('Share A4 PDF to Customer (WhatsApp)'),
              onPressed: () => WhatsAppShareService.showShareCustomerReceiptDialog(
                context,
                saleDetail: widget.detail,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(DarviIcons.billing, size: 18),
              label: const Text('View 58mm Receipt Preview'),
              onPressed: widget.onViewReceipt,
            ),
          ),
        ],
      ),
    );
  }
}
