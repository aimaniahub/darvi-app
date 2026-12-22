import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr/qr.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/services/payu_payment_service.dart';
import '../../../../core/utils/formatters.dart';

class PayuQrPaymentDialog extends StatefulWidget {
  const PayuQrPaymentDialog({
    super.key,
    required this.payuService,
    required this.amount,
    required this.customerName,
    required this.customerPhone,
    required this.productInfo,
    required this.onPaymentConfirmed,
    this.onSwitchToCheckoutPro,
  });

  final PayuPaymentService payuService;
  final double amount;
  final String customerName;
  final String customerPhone;
  final String productInfo;
  final void Function(PayuVerifyResult result) onPaymentConfirmed;
  final VoidCallback? onSwitchToCheckoutPro;

  @override
  State<PayuQrPaymentDialog> createState() => _PayuQrPaymentDialogState();
}

class _PayuQrPaymentDialogState extends State<PayuQrPaymentDialog> {
  late final String _txnid;
  PayuQrOrder? _qrOrder;
  bool _loading = true;
  bool _verifying = false;
  bool _paid = false;
  String? _error;
  int _secondsLeft = 300;
  Timer? _countdownTimer;
  Timer? _pollTimer;
  RealtimeChannel? _realtimeChannel;

  @override
  void initState() {
    super.initState();
    _txnid = PayuPaymentService.generateTxnId();
    _initQr();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    widget.payuService.unsubscribe(_realtimeChannel);
    super.dispose();
  }

  Future<void> _initQr() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final order = await widget.payuService.createDynamicQr(
        txnid: _txnid,
        amount: widget.amount,
        productInfo: widget.productInfo,
        customerName: widget.customerName,
        customerPhone: widget.customerPhone,
      );
      if (!mounted) return;
      setState(() {
        _qrOrder = order;
        _loading = false;
      });
      _startTimersAndRealtime();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _startTimersAndRealtime() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        t.cancel();
        _pollTimer?.cancel();
        setState(() => _error = 'QR expired. Tap Regenerate QR to try again.');
      } else {
        setState(() => _secondsLeft--);
      }
    });

    _realtimeChannel = widget.payuService.subscribeToPayment(_txnid, (res) {
      if (res.isSuccess) _handleSuccess(res);
    });

    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      _checkStatus(silent: true);
    });
  }

  Future<void> _checkStatus({bool silent = false}) async {
    if (_paid || _verifying) return;
    if (!silent) setState(() => _verifying = true);
    try {
      final res = await widget.payuService.verifyPayment(_txnid);
      if (!mounted) return;
      if (res.isSuccess) {
        _handleSuccess(res);
      } else if (res.isFailed) {
        setState(() => _error = 'Payment failed or declined by customer.');
      } else if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment still pending. Waiting for customer...')),
        );
      }
    } catch (_) {
      // Ignore transient poll errors
    } finally {
      if (mounted && !silent) setState(() => _verifying = false);
    }
  }

  void _handleSuccess(PayuVerifyResult res) {
    if (_paid) return;
    _paid = true;
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    setState(() {});
    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onPaymentConfirmed(res);
    });
  }

  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: AppRadii.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Darvi Branded Header
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/darvi_logo.png',
                      width: 38,
                      height: 38,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(TablerIcons.qrcode, color: Color(0xFF135D44), size: 22),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'DARVI GROUP AGRI TECH',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF135D44)),
                        ),
                        Text(
                          'Scan & Pay via UPI • PayU',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(TablerIcons.x, size: 20),
                    onPressed: _paid ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(height: 16),

              // Overflow-Safe Amount & Customer Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF135D44).withValues(alpha: 0.08),
                  borderRadius: AppRadii.md,
                  border: Border.all(color: const Color(0xFF135D44).withValues(alpha: 0.2)),
                ),
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        AppFormatters.money(widget.amount, currency: 'INR'),
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF135D44),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    Text(
                      'Txn: $_txnid',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (_paid) ...[
                const Icon(TablerIcons.circleCheckFilled, color: Colors.green, size: 64),
                const SizedBox(height: 10),
                const Text(
                  'Payment Confirmed!',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green),
                ),
                const SizedBox(height: 4),
                const Text('Completing sale & unlocking receipt print...'),
              ] else if (_loading) ...[
                const SizedBox(height: 30),
                const CircularProgressIndicator(color: Color(0xFF135D44)),
                const SizedBox(height: 14),
                const Text('Generating Dynamic QR with PayU...'),
                const SizedBox(height: 30),
              ] else if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: AppRadii.sm,
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Column(
                    children: [
                      const Icon(TablerIcons.alertCircle, color: Colors.red, size: 32),
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: Colors.red),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(TablerIcons.refresh, size: 16),
                        label: const Text('Retry QR'),
                        onPressed: () {
                          _secondsLeft = 300;
                          _initQr();
                        },
                      ),
                    ),
                    if (widget.onSwitchToCheckoutPro != null) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF135D44)),
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onSwitchToCheckoutPro!();
                          },
                          child: const Text('Use PayU SDK'),
                        ),
                      ),
                    ],
                  ],
                ),
              ] else if (_qrOrder != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: AppRadii.md,
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: SizedBox(
                    width: 210,
                    height: 210,
                    child: CustomPaint(
                      painter: _QrPainter(_qrOrder!.qrString),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF135D44)),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Waiting for payment • ${_formatTimer(_secondsLeft)}',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: _verifying
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(TablerIcons.refresh, size: 16),
                        label: const Text('Check Status'),
                        onPressed: _verifying ? null : () => _checkStatus(),
                      ),
                    ),
                    // Server-verified PayU payments only (Simulate Paid bypass removed)
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data);

  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    final moduleCount = qrImage.moduleCount;
    final moduleSize = size.width / moduleCount;

    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;

    for (var y = 0; y < moduleCount; y++) {
      for (var x = 0; x < moduleCount; x++) {
        if (qrImage.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(x * moduleSize, y * moduleSize, moduleSize, moduleSize),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => oldDelegate.data != data;
}
