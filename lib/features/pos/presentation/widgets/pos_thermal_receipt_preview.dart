import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../domain/entities/app_entities.dart';

class PosThermalReceiptPreview extends StatelessWidget {
  const PosThermalReceiptPreview({
    super.key,
    required this.saleDetail,
    this.cashierName = 'Cashier 1',
    this.customerName,
  });

  final SaleDetailView saleDetail;
  final String cashierName;
  final String? customerName;

  @override
  Widget build(BuildContext context) {
    final sale = saleDetail.sale;
    final items = saleDetail.items;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Container(
          width: 330,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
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
              Center(
                child: Image.asset(
                  'assets/darvi_logo.png',
                  height: 48,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'DARVI GROUP AGRI TECH',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Courier',
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const Text(
                '#2 Totad Bldg, Gokul Rd, Hubli 580030',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Courier', fontSize: 11),
              ),
              const Text(
                'GSTIN: 29BKZPA0053M1ZQ • Ph: 9986890777',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Courier', fontSize: 11),
              ),
              const SizedBox(height: 6),
              const Divider(thickness: 1.2, color: Colors.black87),
              const Text(
                'TAX INVOICE',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Courier',
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Divider(thickness: 0.8, color: Colors.black54),

              // Invoice Details
              _receiptRow('Invoice No:', sale.invoiceNo),
              _receiptRow(
                'Date/Time :',
                '${sale.createdAt.day.toString().padLeft(2, '0')}/${sale.createdAt.month.toString().padLeft(2, '0')}/${sale.createdAt.year} ${sale.createdAt.hour.toString().padLeft(2, '0')}:${sale.createdAt.minute.toString().padLeft(2, '0')}',
              ),
              _receiptRow('Cashier   :', cashierName),
              _receiptRow('Customer  :', customerName ?? 'Walk-in Customer'),
              const Divider(thickness: 0.8, color: Colors.black54),

              // Properly Aligned Product Table Header
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Text(
                        'ITEM',
                        style: TextStyle(fontFamily: 'Courier', fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(
                      width: 34,
                      child: Text(
                        'QTY',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontFamily: 'Courier', fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(
                      width: 56,
                      child: Text(
                        'RATE',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontFamily: 'Courier', fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: Text(
                        'AMT',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontFamily: 'Courier', fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(thickness: 0.8, color: Colors.black54),

              // Properly Aligned Product Rows
              ...items.map((it) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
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
                              style: const TextStyle(fontFamily: 'Courier', fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              '${it.qty}',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontFamily: 'Courier',
                                fontSize: 11,
                                fontFeatures: AppTypography.tabularFigures,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 56,
                            child: Text(
                              it.price.toStringAsFixed(2),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontFamily: 'Courier',
                                fontSize: 11,
                                fontFeatures: AppTypography.tabularFigures,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 64,
                            child: Text(
                              it.lineTotal.toStringAsFixed(2),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontFamily: 'Courier',
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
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
                            style: TextStyle(fontFamily: 'Courier', fontSize: 10, color: Colors.grey.shade700),
                          ),
                        ),
                    ],
                  ),
                );
              }),

              const Divider(thickness: 0.8, color: Colors.black54),

              // Calculations
              _receiptRow('Subtotal :', AppFormatters.money(sale.subtotal, currency: "INR")),
              if (sale.discountTotal > 0)
                _receiptRow('Discount :', '-${AppFormatters.money(sale.discountTotal, currency: "INR")}'),
              if (sale.taxTotal > 0) ...[
                _receiptRow('CGST (9%):', AppFormatters.money(sale.taxTotal / 2, currency: "INR")),
                _receiptRow('SGST (9%):', AppFormatters.money(sale.taxTotal / 2, currency: "INR")),
              ],
              if (sale.roundOff != 0)
                _receiptRow('Round-Off:', sale.roundOff.toStringAsFixed(2)),
              const Divider(thickness: 0.8, color: Colors.black54),
              _receiptRow(
                'GRAND TOTAL:',
                AppFormatters.money(sale.total, currency: "INR"),
                isBold: true,
                fontSize: 13,
              ),
              _receiptRow('Pay Mode   :', sale.paymentMethod.name.toUpperCase()),
              _receiptRow('Paid Amount:', AppFormatters.money(sale.paid, currency: "INR")),
              if (sale.changeAmount > 0)
                _receiptRow('Change Due :', AppFormatters.money(sale.changeAmount, currency: "INR")),
              if (sale.total > sale.paid)
                _receiptRow('Balance Due:', AppFormatters.money(sale.total - sale.paid, currency: "INR")),

              const SizedBox(height: 8),
              const Divider(thickness: 1.2, color: Colors.black87),
              const SizedBox(height: 4),
              const Text(
                'Improving Agriculture,\nImproving lives.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Courier',
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Goods once sold will not be\ntaken back or exchanged.',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Courier', fontSize: 10),
              ),
              const SizedBox(height: 10),

              // Website QR Code from Assets + Thank You
              Center(
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: SvgPicture.asset(
                    'assets/logo/qr-code.svg',
                    width: 84,
                    height: 84,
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
                'www.darvigroups.com',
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
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Courier',
              fontSize: fontSize,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Courier',
              fontSize: fontSize,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              fontFeatures: AppTypography.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
