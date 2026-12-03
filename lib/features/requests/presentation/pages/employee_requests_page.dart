import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/employee_request_model.dart';
import '../../../../core/services/thermal_printer_service.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';

class EmployeeRequestsPage extends StatefulWidget {
  const EmployeeRequestsPage({super.key});

  @override
  State<EmployeeRequestsPage> createState() => _EmployeeRequestsPageState();
}

class _EmployeeRequestsPageState extends State<EmployeeRequestsPage> {
  String _statusFilter = 'all';
  bool _loading = true;
  List<EmployeeRequestModel> _requests = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = AppScope.of(context).employeeRequestRepository;
      final list = await repo.getRequests(statusFilter: _statusFilter);
      if (mounted) {
        setState(() {
          _requests = list;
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

  Future<void> _printApprovedBill(EmployeeRequestModel req) async {
    if (req.saleId == null) return;
    final deps = AppScope.of(context);
    try {
      final detail = await deps.salesRepository.getInvoiceDetail(req.saleId!);
      if (detail == null) return;
      final settings = await deps.settingsRepository.getSettings();
      await deps.receiptPdfService.printThermalViaSystemSpooler(
        sale: detail.sale,
        items: detail.items,
        storeName: settings.storeName.isNotEmpty ? settings.storeName : 'Darvi Group Agri Tech',
        header: settings.receiptHeader,
        footer: settings.receiptFooter,
        currency: settings.currency,
        paperWidth: ReceiptPaperWidth.mm58,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sent ${detail.sale.invoiceNo} for ${req.customerName} to printer'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print failed: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }

  Future<void> _showQrDialog(EmployeeRequestModel req) async {
    final deps = AppScope.of(context);
    String invoiceRef = req.referenceNo;
    if (req.saleId != null) {
      try {
        final detail = await deps.salesRepository.getInvoiceDetail(req.saleId!);
        if (detail != null) invoiceRef = detail.sale.invoiceNo;
      } catch (_) {}
    }

    final upiAccounts = await deps.accountRepository.getAccounts();
    String? upiId;
    for (final a in upiAccounts) {
      if (a.type == 'upi' && (a.upiId ?? '').isNotEmpty) {
        upiId = a.upiId;
        break;
      }
    }

    final qrPayload = upiId != null
        ? 'upi://pay?pa=$upiId&pn=Darvi%20Group&am=${req.totalAmount.toStringAsFixed(2)}&cu=INR&tn=$invoiceRef'
        : 'DARVI|$invoiceRef|${req.customerName}|INR ${req.totalAmount.toStringAsFixed(2)}';

    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(DarviIcons.qr, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Customer QR • ${req.customerName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: SizedBox(
                width: 200,
                height: 200,
                child: CustomPaint(
                  painter: _QrCodePainter(data: qrPayload),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              invoiceRef,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            const SizedBox(height: 4),
            DarviAmountText(amount: req.totalAmount, fontSize: 20),
            const SizedBox(height: 4),
            Text(
              upiId != null ? 'Scan with any UPI app to pay' : 'Customer Invoice Verification QR',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppHeader(
        title: 'My Requests & Billed Customers',
        breadcrumbs: const ['Employee'],
        subtitle: 'Track admin approvals, print bills & show QR',
        actions: [
          IconButton(
            icon: const Icon(DarviIcons.refresh, size: 20),
            tooltip: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
            child: DarviFilterChips(
              options: const ['all', 'pending', 'approved', 'rejected'],
              selectedOption: _statusFilter,
              onSelected: (val) {
                setState(() => _statusFilter = val);
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const DarviLoadingState(message: 'Loading your requests...')
                : _error != null
                    ? DarviErrorState(message: _error!, onRetry: _load)
                    : _requests.isEmpty
                        ? const DarviEmptyState(
                            icon: DarviIcons.inbox,
                            title: 'No requests submitted yet',
                            subtitle: 'Create a bill in POS Billing or a Quotation to send an approval request to Admin.',
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.separated(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              itemCount: _requests.length,
                              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                              itemBuilder: (context, index) {
                                final req = _requests[index];
                                return DarviContentCard(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          CircleAvatar(
                                            backgroundColor: req.isBill
                                                ? AppColors.primaryContainer
                                                : AppColors.infoContainer,
                                            child: Icon(
                                              req.isBill ? DarviIcons.billing : DarviIcons.quotations,
                                              color: req.isBill ? AppColors.primary : AppColors.info,
                                              size: 20,
                                            ),
                                          ),
                                          const SizedBox(width: AppSpacing.md),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        req.customerName,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    DarviStatusBadge(
                                                      label: req.status.toUpperCase(),
                                                      type: req.isApproved
                                                          ? DarviBadgeType.success
                                                          : req.isRejected
                                                              ? DarviBadgeType.error
                                                              : DarviBadgeType.warning,
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '${req.isBill ? "Bill" : "Quotation"} • ${req.referenceNo} • ${AppFormatters.shortDate(req.createdAt)}',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          DarviAmountText(amount: req.totalAmount, fontSize: 15),
                                        ],
                                      ),
                                      if (req.adminNote != null && req.adminNote!.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: req.isRejected
                                                ? AppColors.errorContainer
                                                : AppColors.primaryContainer.withValues(alpha: 0.5),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'Admin Note: ${req.adminNote}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: req.isRejected ? AppColors.errorText : AppColors.primaryDark,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (req.isApproved && req.isBill) ...[
                                        const SizedBox(height: 10),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                icon: const Icon(DarviIcons.printer, size: 16),
                                                label: const Text('Print Bill'),
                                                onPressed: () => _printApprovedBill(req),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: FilledButton.icon(
                                                icon: const Icon(DarviIcons.qr, size: 16),
                                                label: const Text('Show QR'),
                                                onPressed: () => _showQrDialog(req),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _QrCodePainter extends CustomPainter {
  _QrCodePainter({required this.data});

  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    final moduleCount = qrCode.moduleCount;
    final cellSize = size.width / moduleCount;
    final paint = Paint()..color = Colors.black;

    for (var x = 0; x < moduleCount; x++) {
      for (var y = 0; y < moduleCount; y++) {
        if (qrImage.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(x * cellSize, y * cellSize, cellSize, cellSize),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrCodePainter oldDelegate) => oldDelegate.data != data;
}
