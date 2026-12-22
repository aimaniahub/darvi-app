import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../domain/entities/app_entities.dart';

class PosThermalReceiptPreview extends StatelessWidget {
  const PosThermalReceiptPreview({
    super.key,
    required this.saleDetail,
    this.cashierName = 'Nursery Employee',
    this.customerName,
    this.customerPhone,
    this.customerAddress,
    this.logoPath,
    this.storeName = 'DARVI GROUP AGRI TECH',
    this.address = '#2 Totad Bldg, Gokul Rd, Hubli 580030',
    this.gstin = '29BKZPA0053M1ZQ',
    this.phone = '9986890777',
    this.slogan = 'Improving Agriculture, Improving lives.',
    this.footerText,
  });

  final SaleDetailView saleDetail;
  final String cashierName;
  final String? customerName;
  final String? customerPhone;
  final String? customerAddress;
  final String? logoPath;
  final String storeName;
  final String address;
  final String gstin;
  final String phone;
  final String slogan;
  final String? footerText;

  Widget _buildLogo() {
    if (logoPath != null &&
        logoPath!.trim().isNotEmpty &&
        !logoPath!.startsWith('assets/') &&
        File(logoPath!).existsSync()) {
      return Image.file(
        File(logoPath!),
        height: 120,
        fit: BoxFit.contain,
      );
    }
    return Image.asset(
      logoPath != null && logoPath!.startsWith('assets/') ? logoPath! : 'assets/darvi_logo.png',
      height: 120,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => Image.asset(
        'assets/darvi_icon.png',
        height: 96,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sale = saleDetail.sale;
    final items = saleDetail.items;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 330),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          decoration: BoxDecoration(
            color: const Color(0xFFFDFDFD),
            borderRadius: AppRadii.sm,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Brand Logo
              Center(child: _buildLogo()),
              const SizedBox(height: 8),
              Text(
                storeName.toUpperCase(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Courier',
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              Text(
                address,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Courier', fontSize: 10.5),
              ),
              Text(
                'GSTIN: $gstin • Ph: $phone',
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Courier', fontSize: 10.5),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF111827),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'TAX INVOICE / RECEIPT',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Courier',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Invoice Details
              _receiptRow('Invoice No:', sale.invoiceNo),
              _receiptRow(
                'Date/Time :',
                '${sale.createdAt.day.toString().padLeft(2, '0')}/${sale.createdAt.month.toString().padLeft(2, '0')}/${sale.createdAt.year} ${sale.createdAt.hour.toString().padLeft(2, '0')}:${sale.createdAt.minute.toString().padLeft(2, '0')}',
              ),
              _receiptRow('Cashier   :', cashierName),
              _receiptRow('Customer  :', (customerName != null && customerName!.trim().isNotEmpty) ? customerName!.trim() : 'Walk-in Customer'),
              if (customerPhone != null && customerPhone!.trim().isNotEmpty)
                _receiptRow('Phone     :', customerPhone!.trim()),
              if (customerAddress != null && customerAddress!.trim().isNotEmpty)
                _receiptRow('Address   :', customerAddress!.trim()),
              const SizedBox(height: 6),

              // Dark Product Table Header
              Container(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                decoration: const BoxDecoration(
                  color: Color(0xFF1F2937),
                ),
                child: const Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Text(
                        'ITEM',
                        style: TextStyle(fontFamily: 'Courier', fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                    SizedBox(
                      width: 30,
                      child: Text(
                        'QTY',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontFamily: 'Courier', fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                    SizedBox(
                      width: 60,
                      child: Text(
                        'RATE',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontFamily: 'Courier', fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                    SizedBox(
                      width: 68,
                      child: Text(
                        'AMT',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontFamily: 'Courier', fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),

              // Properly Aligned Product Rows with Rupee Symbol
              ...items.asMap().entries.map((entry) {
                final idx = entry.key;
                final it = entry.value;
                return Container(
                  color: idx.isOdd ? const Color(0xFFF3F4F6) : Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Text(
                              it.name,
                              style: const TextStyle(
                                fontFamily: 'Courier',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.black,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 30,
                            child: Text(
                              '${it.qty}',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontFamily: 'Courier',
                                fontSize: 11,
                                color: Colors.black,
                                fontFeatures: AppTypography.tabularFigures,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 60,
                            child: Text(
                              '₹${it.price.toStringAsFixed(2)}',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontFamily: 'Courier',
                                fontSize: 10.5,
                                color: Colors.black87,
                                fontFeatures: AppTypography.tabularFigures,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 68,
                            child: Text(
                              '₹${it.lineTotal.toStringAsFixed(2)}',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontFamily: 'Courier',
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.black,
                                fontFeatures: AppTypography.tabularFigures,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (it.discount > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            '  Disc: -₹${it.discount.toStringAsFixed(2)}',
                            style: const TextStyle(fontFamily: 'Courier', fontSize: 10, color: Colors.black87),
                          ),
                        ),
                    ],
                  ),
                );
              }),

              const Divider(thickness: 1.0, color: Colors.black87),

              // Total Number of Items & Total Qty Row
              _receiptRow(
                'Total Items: ${items.length}',
                'Total Qty: ${items.fold<int>(0, (sum, it) => sum + it.qty)}',
                isBold: true,
              ),
              const Divider(thickness: 0.8, color: Colors.black54),

              // Calculations
              _receiptRow('Subtotal :', AppFormatters.money(sale.subtotal, currency: "INR")),
              if (sale.discountTotal > 0)
                _receiptRow('Discount :', '-${AppFormatters.money(sale.discountTotal, currency: "INR")}'),
              if (sale.cgstTotal > 0)
                _receiptRow('CGST     :', AppFormatters.money(sale.cgstTotal, currency: "INR")),
              if (sale.sgstTotal > 0)
                _receiptRow('SGST     :', AppFormatters.money(sale.sgstTotal, currency: "INR")),
              if (sale.igstTotal > 0)
                _receiptRow('IGST     :', AppFormatters.money(sale.igstTotal, currency: "INR")),
              if (sale.taxTotal > 0 && sale.cgstTotal == 0 && sale.sgstTotal == 0 && sale.igstTotal == 0)
                _receiptRow('Tax Total:', AppFormatters.money(sale.taxTotal, currency: "INR")),
              if (sale.roundOff != 0)
                _receiptRow('Round-Off:', AppFormatters.money(sale.roundOff, currency: "INR")),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF111827),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'GRAND TOTAL:',
                      style: TextStyle(
                        fontFamily: 'Courier',
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      AppFormatters.money(sale.total, currency: "INR"),
                      style: const TextStyle(
                        fontFamily: 'Courier',
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontFeatures: AppTypography.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              _receiptRow('Pay Mode   :', sale.paymentMethod.displayName.toUpperCase()),
              _receiptRow('Paid Amount:', AppFormatters.money(sale.paid, currency: "INR")),
              if (sale.changeAmount > 0)
                _receiptRow('Change Due :', AppFormatters.money(sale.changeAmount, currency: "INR")),
              if (sale.total > sale.paid)
                _receiptRow('Balance Due:', AppFormatters.money(sale.total - sale.paid, currency: "INR")),

              const SizedBox(height: 8),
              const Divider(thickness: 1.2, color: Colors.black87),
              const SizedBox(height: 4),
              if (slogan.trim().isNotEmpty)
                Text(
                  slogan,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Courier',
                    fontSize: 10,
                    fontStyle: FontStyle.italic,
                    color: Colors.black87,
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                (footerText != null && footerText!.trim().isNotEmpty)
                    ? footerText!.trim()
                    : 'Goods once sold will not be\ntaken back or exchanged.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Courier', fontSize: 10, color: Colors.black87),
              ),
              const SizedBox(height: 10),

              // Website QR Code for https://darvigroup.in + Thank You
              Center(
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const _DarviQrCodeWidget(
                    data: 'https://darvigroup.in',
                    size: 84,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Thank You! Visit Again.',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Courier', fontSize: 11, fontWeight: FontWeight.bold),
              ),
              const Text(
                'www.darvigroup.in',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Courier', fontSize: 10, color: Colors.black87),
              ),
              const SizedBox(height: 6),
              const Text(
                '* * * END OF RECEIPT * * *',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Courier', fontSize: 9, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _receiptRow(
    String label,
    String value, {
    bool isBold = false,
    double fontSize = 11,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Courier',
              fontSize: fontSize,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: Colors.black,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: 'Courier',
                fontSize: fontSize,
                fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
                color: Colors.black,
                fontFeatures: AppTypography.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DarviQrCodeWidget extends StatelessWidget {
  const _DarviQrCodeWidget({required this.data, required this.size});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    return CustomPaint(
      size: Size.square(size),
      painter: _DarviQrPainter(qrImage),
    );
  }
}

class _DarviQrPainter extends CustomPainter {
  _DarviQrPainter(this.qrImage);

  final QrImage qrImage;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    final count = qrImage.moduleCount;
    final moduleSize = size.width / count;
    for (int y = 0; y < count; y++) {
      for (int x = 0; x < count; x++) {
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
  bool shouldRepaint(covariant _DarviQrPainter oldDelegate) => false;
}
