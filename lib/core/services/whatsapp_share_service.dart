import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../app/app_scope.dart';
import '../../app/theme/app_theme.dart';
import '../../domain/entities/app_entities.dart';
import '../models/app_models.dart';
import '../state/app_cubit.dart';

class WhatsAppShareService {
  static const MethodChannel _channel = MethodChannel('com.darvi.billing/whatsapp_share');

  static Future<void> showShareCustomerReceiptDialog(
    BuildContext context, {
    required SaleDetailView saleDetail,
    String? initialCustomerName,
    String? initialCustomerPhone,
  }) async {
    final deps = AppScope.of(context);
    final appState = context.read<AppCubit>().state;
    final profile = await deps.settingsRepository.getBusinessProfile();

    String customerName = initialCustomerName ?? 'Walk-in Customer';
    String customerPhone = initialCustomerPhone ?? '';
    if (customerPhone.trim().isEmpty && saleDetail.sale.customerId != null) {
      try {
        final customers = await deps.partyRepository.getCustomers();
        final match = customers.where((c) => c.id == saleDetail.sale.customerId).firstOrNull;
        if (match != null) {
          customerName = match.name;
          customerPhone = match.phone ?? '';
        }
      } catch (_) {}
    }

    if (!context.mounted) return;
    final phoneCtrl = TextEditingController(text: customerPhone);
    final nameCtrl = TextEditingController(text: customerName);
    bool sending = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(TablerIcons.brandWhatsapp, color: Color(0xFF1B5E20)),
              SizedBox(width: 8),
              Expanded(child: Text('Share A4 Receipt to Customer')),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFA5D6A7)),
                  ),
                  child: Text(
                    'Generates an A4 Light-Green Customer Receipt PDF (${saleDetail.sale.invoiceNo}) with company logo, details & footer, and opens WhatsApp directly for this customer.',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF1B5E20)),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Customer Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Customer WhatsApp Number',
                    hintText: 'e.g. 9845012345',
                    prefixText: '+91 ',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1B5E20)),
              icon: sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(TablerIcons.brandWhatsapp, size: 18),
              label: Text(sending ? 'Preparing PDF...' : 'Send on WhatsApp'),
              onPressed: sending
                  ? null
                  : () async {
                      setDlgState(() => sending = true);
                      try {
                        final custName = nameCtrl.text.trim().isEmpty
                            ? 'Walk-in Customer'
                            : nameCtrl.text.trim();
                        final custPhone = phoneCtrl.text.trim();

                        final pdfFile = await deps.receiptPdfService.generateA4CustomerReceiptFile(
                          sale: saleDetail.sale,
                          items: saleDetail.items,
                          storeName: profile.businessName,
                          slogan: profile.businessSlogan,
                          address: profile.address,
                          phone: profile.phone,
                          email: profile.email,
                          gstin: profile.gstin,
                          footer: profile.invoiceFooter,
                          currency: appState.settings.currency,
                          logoPath: profile.logoPath,
                          customerName: custName,
                          customerPhone: custPhone,
                          cashierName: appState.session?.displayName ?? 'Nursery Staff',
                        );

                        final summary = _buildShortReceiptSummary(
                          saleDetail: saleDetail,
                          storeName: profile.businessName,
                          customerName: custName,
                          currency: appState.settings.currency,
                        );

                        bool launchedDirect = false;
                        if (Platform.isAndroid) {
                          try {
                            launchedDirect = await _channel.invokeMethod<bool>(
                                  'sharePdfToWhatsApp',
                                  {
                                    'phone': custPhone,
                                    'filePath': pdfFile.path,
                                    'text': summary,
                                  },
                                ) ??
                                false;
                          } catch (_) {}
                        }

                        if (!launchedDirect) {
                          await Share.shareXFiles(
                            [XFile(pdfFile.path)],
                            text: summary,
                            subject: 'Receipt ${saleDetail.sale.invoiceNo} - ${profile.businessName}',
                          );
                        }

                        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                      } catch (e) {
                        setDlgState(() => sending = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Failed to share receipt: $e')),
                          );
                        }
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  static String _buildShortReceiptSummary({
    required SaleDetailView saleDetail,
    required String storeName,
    required String customerName,
    required String currency,
  }) {
    final s = saleDetail.sale;
    final buf = StringBuffer()
      ..writeln('*$storeName*')
      ..writeln('Hello $customerName, thank you for your purchase!')
      ..writeln('Invoice: *${s.invoiceNo}*')
      ..writeln('Items (${saleDetail.items.length}):');
    for (final item in saleDetail.items.take(5)) {
      buf.writeln('• ${item.nameSnapshot} × ${item.qty} = $currency ${item.lineTotal.toStringAsFixed(2)}');
    }
    if (saleDetail.items.length > 5) {
      buf.writeln('• ...and ${saleDetail.items.length - 5} more items');
    }
    buf
      ..writeln('Total Paid: *$currency ${s.total.toStringAsFixed(2)}* (${s.paymentMethod.displayName})')
      ..writeln('Please find your A4 receipt PDF attached.');
    return buf.toString();
  }
}
