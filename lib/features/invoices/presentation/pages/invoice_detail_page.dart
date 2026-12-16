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
              subtitle: state.error ?? 'The requested transaction could not be located in local database.',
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
                        final maxQty = item.qty.abs();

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
                                    label: 'x${item.qty} • ${AppFormatters.money(item.lineTotal)}',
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

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(DarviIcons.billing, size: 18),
                      label: const Text('View Receipt'),
                      onPressed: () => _showReceiptPreviewDialog(context, detail),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(DarviIcons.printer, size: 18),
                      label: const Text('Print / PDF'),
                      onPressed: () => _shareReceiptPdf(context, detail),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1B5E20)),
                  icon: const Icon(DarviIcons.share, size: 18),
                  label: const Text('Share Receipt to Customer (WhatsApp A4)'),
                  onPressed: () => WhatsAppShareService.showShareCustomerReceiptDialog(
                    context,
                    saleDetail: detail,
                  ),
                ),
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
