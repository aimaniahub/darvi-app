import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';
import '../models/app_models.dart';
import 'esc_pos_generator.dart';
import 'thermal_printer_service.dart';

class ReceiptPdfService {
  ReceiptPdfService({
    required PrinterService printerService,
    ThermalPrinterService? thermalPrinterService,
  })  : _printerService = printerService,
        _thermalPrinterService = thermalPrinterService ?? ThermalPrinterService();

  final PrinterService _printerService;
  final ThermalPrinterService _thermalPrinterService;

  ThermalPrinterService get thermalPrinterService => _thermalPrinterService;

  Future<pw.MemoryImage?> _loadLogoImage(String? logoPath) async {
    if (logoPath != null &&
        logoPath.trim().isNotEmpty &&
        !logoPath.startsWith('assets/')) {
      try {
        final file = File(logoPath);
        if (await file.exists()) {
          return pw.MemoryImage(await file.readAsBytes());
        }
      } catch (_) {}
    }
    try {
      final asset = (logoPath != null && logoPath.startsWith('assets/'))
          ? logoPath
          : 'assets/darvi_logo.png';
      final logoBytes = await rootBundle.load(asset);
      return pw.MemoryImage(logoBytes.buffer.asUint8List());
    } catch (_) {
      try {
        final fallback = await rootBundle.load('assets/darvi_icon.png');
        return pw.MemoryImage(fallback.buffer.asUint8List());
      } catch (_) {
        return null;
      }
    }
  }

  /// Generates a PDF receipt for fallback / standard printing or sharing
  Future<File> generateReceipt({
    required SaleView sale,
    required List<SaleItemView> items,
    required String storeName,
    required String header,
    required String footer,
    required String currency,
    String? logoPath,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58,
  }) async {
    final bytes = await generateReceiptBytes(
      sale: sale,
      items: items,
      storeName: storeName,
      header: header,
      footer: footer,
      currency: currency,
      logoPath: logoPath,
      customerName: customerName,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      paperWidth: paperWidth,
    );

    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, '${sale.invoiceNo}.pdf'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Generates Uint8List PDF bytes formatted for roll printers (58mm or 80mm) or A4
  Future<Uint8List> generateReceiptBytes({
    required SaleView sale,
    required List<SaleItemView> items,
    required String storeName,
    required String header,
    required String footer,
    required String currency,
    String? logoPath,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58,
  }) async {
    final logoImage = await _loadLogoImage(logoPath);

    final cleanHeader = header
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && l.toLowerCase() != storeName.trim().toLowerCase())
        .join('\n');

    final PdfPageFormat format;
    switch (paperWidth) {
      case ReceiptPaperWidth.mm80:
        format = PdfPageFormat.roll80;
        break;
      case ReceiptPaperWidth.a4:
        format = PdfPageFormat.a4;
        break;
      case ReceiptPaperWidth.mm58:
        format = const PdfPageFormat(58 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm);
        break;
    }

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (logoImage != null) ...[
                pw.Center(child: pw.Image(logoImage, height: 110)),
                pw.SizedBox(height: 6),
              ],
              pw.Center(
                child: pw.Text(
                  storeName,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
                ),
              ),
              if (cleanHeader.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Center(
                  child: pw.Text(
                    cleanHeader,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 8.5),
                  ),
                ),
              ],
              pw.SizedBox(height: 6),
              pw.Text('Invoice: ${sale.invoiceNo}', style: const pw.TextStyle(fontSize: 8.5)),
              pw.Text(
                'Date: ${sale.createdAt.day.toString().padLeft(2, '0')}/${sale.createdAt.month.toString().padLeft(2, '0')}/${sale.createdAt.year}',
                style: const pw.TextStyle(fontSize: 8.5),
              ),
              if (customerName != null && customerName.trim().isNotEmpty)
                pw.Text('Customer: ${customerName.trim()}', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
              if (customerPhone != null && customerPhone.trim().isNotEmpty)
                pw.Text('Phone: ${customerPhone.trim()}', style: const pw.TextStyle(fontSize: 8.5)),
              if (customerAddress != null && customerAddress.trim().isNotEmpty)
                pw.Text('Address: ${customerAddress.trim()}', style: const pw.TextStyle(fontSize: 8.5)),
              pw.Text('Pay Mode: ${sale.paymentMethod.displayName.toUpperCase()}', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
              pw.Divider(thickness: 0.6),
              pw.Table(
                columnWidths: const {
                  0: pw.FlexColumnWidth(3.6),
                  1: pw.FlexColumnWidth(1.0),
                  2: pw.FlexColumnWidth(1.6),
                  3: pw.FlexColumnWidth(1.8),
                },
                children: [
                  pw.TableRow(
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 3),
                        child: pw.Text('Item', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 3),
                        child: pw.Text('Qty', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 3),
                        child: pw.Text('Rate (Rs.)', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 3),
                        child: pw.Text('Amt (Rs.)', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                      ),
                    ],
                  ),
                  ...items.map(
                    (item) => pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text(item.nameSnapshot, style: const pw.TextStyle(fontSize: 8.5)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text('${item.qty}', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 8.5)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text('Rs.${item.priceSnapshot.toStringAsFixed(2)}', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 8.5)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Text('Rs.${item.lineTotal.toStringAsFixed(2)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              pw.Divider(thickness: 0.5),
              _buildRow(
                'Total Items: ${items.length}',
                'Total Qty: ${items.fold<int>(0, (sum, item) => sum + item.qty)}',
                isBold: true,
                fontSize: 8.5,
              ),
              pw.Divider(thickness: 0.5),
              _buildRow('Subtotal', 'Rs.${sale.subtotal.toStringAsFixed(2)}'),
              if (sale.discountTotal > 0)
                _buildRow('Discount', '-Rs.${sale.discountTotal.toStringAsFixed(2)}'),
              if (sale.taxTotal > 0)
                _buildRow('Tax', 'Rs.${sale.taxTotal.toStringAsFixed(2)}'),
              pw.Divider(thickness: 0.8),
              _buildRow('TOTAL', 'Rs.${sale.total.toStringAsFixed(2)}', isBold: true, fontSize: 11),
              _buildRow('Paid', 'Rs.${sale.paid.toStringAsFixed(2)}'),
              if (sale.changeAmount > 0)
                _buildRow('Change', 'Rs.${sale.changeAmount.toStringAsFixed(2)}'),
              finalDue(sale, currency),
              pw.SizedBox(height: 8),
              if (footer.isNotEmpty)
                pw.Center(child: pw.Text(footer, textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8))),
              pw.SizedBox(height: 6),
              pw.Center(
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: 'https://darvigroup.in',
                  width: 64,
                  height: 64,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Center(
                child: pw.Text(
                  'Thank You! Visit Again.',
                  style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.Center(
                child: pw.Text('www.darvigroup.in', style: const pw.TextStyle(fontSize: 7.5)),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  pw.Widget _buildRow(String label, String value, {bool isBold = false, double fontSize = 9}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(fontSize: fontSize, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          pw.Text(value, style: pw.TextStyle(fontSize: fontSize, fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ],
      ),
    );
  }

  pw.Widget finalDue(SaleView sale, String currency) {
    final due = sale.total - sale.paid;
    if (due <= 0) return pw.SizedBox();
    return _buildRow('Balance Due', 'Rs.${due.toStringAsFixed(2)}', isBold: true);
  }

  /// Print directly through OS System Spooler / Print Service (Universal on any device)
  Future<bool> printThermalViaSystemSpooler({
    required SaleView sale,
    required List<SaleItemView> items,
    required String storeName,
    required String header,
    required String footer,
    required String currency,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58,
  }) async {
    final pdfBytes = await generateReceiptBytes(
      sale: sale,
      items: items,
      storeName: storeName,
      header: header,
      footer: footer,
      currency: currency,
      customerName: customerName,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      paperWidth: paperWidth,
    );

    return Printing.layoutPdf(
      name: 'Receipt_${sale.invoiceNo}',
      onLayout: (format) async => pdfBytes,
    );
  }

  Future<Uint8List?> _loadLogoEscPosBytes(String? logoPath, int paperDotsWidth) async {
    try {
      Uint8List? rawBytes;
      if (logoPath != null &&
          logoPath.trim().isNotEmpty &&
          !logoPath.startsWith('assets/')) {
        final file = File(logoPath);
        if (await file.exists()) {
          rawBytes = await file.readAsBytes();
        }
      }
      if (rawBytes == null) {
        final asset = (logoPath != null && logoPath.startsWith('assets/'))
            ? logoPath
            : 'assets/darvi_logo.png';
        final data = await rootBundle.load(asset);
        rawBytes = data.buffer.asUint8List();
      }
      return await EscPosGenerator.rasterizePngForEscPos(
        rawBytes,
        maxWidth: paperDotsWidth,
        maxHeight: paperDotsWidth >= 480 ? 200 : 160,
      );
    } catch (_) {
      return null;
    }
  }

  /// Print to hardware thermal printer via ESC/POS command stream (Bluetooth or Clenter App)
  Future<bool> printThermalReceipt({
    required SaleView sale,
    required List<SaleItemView> items,
    required String businessName,
    required String gstin,
    required String address,
    required String phone,
    required String receiptSlogan,
    required String receiptTerms,
    String? logoPath,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    double cgst = 0.0,
    double sgst = 0.0,
    double igst = 0.0,
    double roundOff = 0.0,
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58,
  }) async {
    final int width = paperWidth == ReceiptPaperWidth.mm80 ? 48 : 32;
    final logoBytes = await _loadLogoEscPosBytes(
      logoPath,
      paperWidth == ReceiptPaperWidth.mm80 ? 512 : 368,
    );
    final Uint8List receiptBytes = EscPosGenerator.buildDarviReceipt(
      sale: sale,
      items: items,
      businessName: businessName,
      gstin: gstin,
      address: address,
      phone: phone,
      receiptSlogan: receiptSlogan,
      receiptTerms: receiptTerms,
      customerName: customerName,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      cgst: cgst,
      sgst: sgst,
      igst: igst,
      roundOff: roundOff,
      width: width,
      logoRasterBytes: logoBytes,
    );

    if (_thermalPrinterService.isClenterConnected) {
      return _thermalPrinterService.sendBytesToClenter(receiptBytes);
    }

    if (_thermalPrinterService.status == BluetoothPrinterStatus.connected) {
      return _thermalPrinterService.sendBytes(receiptBytes);
    }

    // If neither is directly connected, fallback to Clenter attempt
    final clenterSuccess = await _thermalPrinterService.sendBytesToClenter(receiptBytes);
    if (clenterSuccess) return true;

    return false;
  }

  /// Run hardware self-test diagnostic print
  Future<bool> printDiagnosticSelfTest({ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58}) async {
    final int width = paperWidth == ReceiptPaperWidth.mm80 ? 48 : 32;
    final Uint8List testBytes = EscPosGenerator.buildDiagnosticTestPrint(width: width);

    if (_thermalPrinterService.isClenterConnected) {
      return _thermalPrinterService.sendBytesToClenter(testBytes);
    }
    return _thermalPrinterService.sendBytes(testBytes);
  }

  /// Generates a dedicated A4 Light-Green themed Customer Receipt PDF for sharing
  Future<File> generateA4CustomerReceiptFile({
    required SaleView sale,
    required List<SaleItemView> items,
    required String storeName,
    required String slogan,
    required String address,
    required String phone,
    required String email,
    required String gstin,
    required String footer,
    required String currency,
    String? logoPath,
    String customerName = 'Walk-in Customer',
    String? customerPhone,
    String? customerAddress,
    String cashierName = 'Nursery Staff',
  }) async {
    final bytes = await generateA4CustomerReceiptBytes(
      sale: sale,
      items: items,
      storeName: storeName,
      slogan: slogan,
      address: address,
      phone: phone,
      email: email,
      gstin: gstin,
      footer: footer,
      currency: currency,
      logoPath: logoPath,
      customerName: customerName,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      cashierName: cashierName,
    );
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, '${sale.invoiceNo}_Customer_Receipt_A4.pdf'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<Uint8List> generateA4CustomerReceiptBytes({
    required SaleView sale,
    required List<SaleItemView> items,
    required String storeName,
    required String slogan,
    required String address,
    required String phone,
    required String email,
    required String gstin,
    required String footer,
    required String currency,
    String? logoPath,
    String customerName = 'Walk-in Customer',
    String? customerPhone,
    String? customerAddress,
    String cashierName = 'Nursery Staff',
  }) async {
    final logoImage = await _loadLogoImage(logoPath);
    final lightGreenBg = PdfColor.fromHex('#E8F5E9');
    final softGreenRow = PdfColor.fromHex('#F1F8E9');
    final borderGreen = PdfColor.fromHex('#A5D6A7');
    final forestGreen = PdfColor.fromHex('#1B5E20');
    final accentGreen = PdfColor.fromHex('#2E7D32');
    final darkText = PdfColor.fromHex('#1E293B');
    final mutedText = PdfColor.fromHex('#475569');

    final dateStr =
        '${sale.createdAt.day.toString().padLeft(2, '0')}/${sale.createdAt.month.toString().padLeft(2, '0')}/${sale.createdAt.year} '
        '${sale.createdAt.hour.toString().padLeft(2, '0')}:${sale.createdAt.minute.toString().padLeft(2, '0')}';

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // Light Green Header Banner
              pw.Container(
                padding: const pw.EdgeInsets.all(18),
                decoration: pw.BoxDecoration(
                  color: lightGreenBg,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: borderGreen, width: 1.2),
                ),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    if (logoImage != null) ...[
                      pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          borderRadius: pw.BorderRadius.circular(8),
                          border: pw.Border.all(color: borderGreen),
                        ),
                        child: pw.Image(logoImage, height: 120, width: 120, fit: pw.BoxFit.contain),
                      ),
                      pw.SizedBox(width: 14),
                    ],
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            storeName.toUpperCase(),
                            style: pw.TextStyle(
                              fontSize: 18,
                              fontWeight: pw.FontWeight.bold,
                              color: forestGreen,
                            ),
                          ),
                          if (slogan.trim().isNotEmpty)
                            pw.Text(
                              slogan,
                              style: pw.TextStyle(
                                fontSize: 10,
                                fontStyle: pw.FontStyle.italic,
                                color: accentGreen,
                              ),
                            ),
                          pw.SizedBox(height: 4),
                          pw.Text(address, style: pw.TextStyle(fontSize: 9.5, color: darkText)),
                          pw.Text(
                            'Phone: $phone  |  Email: $email  |  GSTIN: $gstin',
                            style: pw.TextStyle(fontSize: 9.5, color: mutedText),
                          ),
                        ],
                      ),
                    ),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: pw.BoxDecoration(
                        color: forestGreen,
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text(
                            'CUSTOMER RECEIPT',
                            style: pw.TextStyle(
                              color: PdfColors.white,
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            sale.invoiceNo,
                            style: pw.TextStyle(
                              color: lightGreenBg,
                              fontSize: 11,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),

              // Customer & Bill Metadata Row
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: softGreenRow,
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: borderGreen),
                ),
                child: pw.Row(
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('BILLED TO', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: accentGreen)),
                          pw.SizedBox(height: 3),
                          pw.Text(customerName, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: darkText)),
                          if (customerPhone != null && customerPhone.trim().isNotEmpty)
                            pw.Text('WhatsApp / Ph: $customerPhone', style: pw.TextStyle(fontSize: 10, color: mutedText)),
                          if (customerAddress != null && customerAddress.trim().isNotEmpty)
                            pw.Text('Address: ${customerAddress.trim()}', style: pw.TextStyle(fontSize: 9.5, color: mutedText)),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text('Date: $dateStr', style: pw.TextStyle(fontSize: 10, color: darkText)),
                          pw.Text('Payment: ${sale.paymentMethod.displayName}', style: pw.TextStyle(fontSize: 10, color: darkText)),
                          pw.Text('Served By: $cashierName', style: pw.TextStyle(fontSize: 10, color: mutedText)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),

              // Items Table
              pw.Table(
                border: pw.TableBorder.all(color: borderGreen, width: 0.7),
                columnWidths: const {
                  0: pw.FlexColumnWidth(0.7),
                  1: pw.FlexColumnWidth(4.2),
                  2: pw.FlexColumnWidth(1.0),
                  3: pw.FlexColumnWidth(1.4),
                  4: pw.FlexColumnWidth(1.6),
                },
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: lightGreenBg),
                    children: [
                      _a4HeaderCell('#', forestGreen),
                      _a4HeaderCell('Plant / Product Description', forestGreen),
                      _a4HeaderCell('Qty', forestGreen, align: pw.TextAlign.right),
                      _a4HeaderCell('Rate ($currency)', forestGreen, align: pw.TextAlign.right),
                      _a4HeaderCell('Amount ($currency)', forestGreen, align: pw.TextAlign.right),
                    ],
                  ),
                  ...items.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    final rowBg = idx.isOdd ? softGreenRow : PdfColors.white;
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(color: rowBg),
                      children: [
                        _a4Cell('${idx + 1}', darkText),
                        _a4Cell(item.nameSnapshot, darkText, bold: true),
                        _a4Cell('${item.qty}', darkText, align: pw.TextAlign.right),
                        _a4Cell(item.priceSnapshot.toStringAsFixed(2), darkText, align: pw.TextAlign.right),
                        _a4Cell(item.lineTotal.toStringAsFixed(2), darkText, align: pw.TextAlign.right, bold: true),
                      ],
                    );
                  }),
                ],
              ),
              pw.SizedBox(height: 16),

              // Totals Summary Box
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Container(
                    width: 240,
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      color: lightGreenBg,
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(color: borderGreen, width: 1.0),
                    ),
                    child: pw.Column(
                      children: [
                        _a4TotalRow('Subtotal', '$currency ${sale.subtotal.toStringAsFixed(2)}', darkText),
                        if (sale.discountTotal > 0)
                          _a4TotalRow('Discount', '-$currency ${sale.discountTotal.toStringAsFixed(2)}', accentGreen),
                        if (sale.taxTotal > 0)
                          _a4TotalRow('Tax / GST', '$currency ${sale.taxTotal.toStringAsFixed(2)}', darkText),
                        pw.Divider(color: borderGreen, thickness: 1),
                        _a4TotalRow(
                          'GRAND TOTAL',
                          '$currency ${sale.total.toStringAsFixed(2)}',
                          forestGreen,
                          bold: true,
                          fontSize: 13,
                        ),
                        pw.SizedBox(height: 4),
                        _a4TotalRow('Paid', '$currency ${sale.paid.toStringAsFixed(2)}', mutedText),
                        if (sale.changeAmount > 0)
                          _a4TotalRow('Change', '$currency ${sale.changeAmount.toStringAsFixed(2)}', mutedText),
                      ],
                    ),
                  ),
                ],
              ),

              pw.Spacer(),

              // Light Green Footer
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: lightGreenBg,
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: borderGreen),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      'Thank you for growing with $storeName!',
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: forestGreen),
                    ),
                    if (footer.trim().isNotEmpty) ...[
                      pw.SizedBox(height: 3),
                      pw.Text(
                        footer,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(fontSize: 8.5, color: mutedText),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  pw.Widget _a4HeaderCell(String text, PdfColor color, {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: color),
      ),
    );
  }

  pw.Widget _a4Cell(String text, PdfColor color, {pw.TextAlign align = pw.TextAlign.left, bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9.5,
          color: color,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  pw.Widget _a4TotalRow(String label, String value, PdfColor color, {bool bold = false, double fontSize = 10}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(fontSize: fontSize, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(fontSize: fontSize, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color),
          ),
        ],
      ),
    );
  }

  Future<void> sharePdf(File file) {
    return Share.shareXFiles([XFile(file.path)]);
  }

  Future<void> printPdf(File file) {
    return Printing.layoutPdf(onLayout: (_) => file.readAsBytes());
  }

  Future<void> printThroughStub(File file) async {
    final bytes = await file.readAsBytes();
    await _printerService.printReceiptPdfBytes(bytes);
  }
}
