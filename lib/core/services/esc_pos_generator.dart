import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../domain/entities/app_entities.dart';
import '../models/app_models.dart';

/// Clean, robust ESC/POS thermal command generator supporting both 58mm (32 cols)
/// and 80mm (48 cols) roll paper.
/// Implements safe mode, chunked pacing, and feed-before-cut techniques
/// inspired by web-escpos-printer (GomdimApps/web-escpos-printer).
class EscPosGenerator {
  static const int columns58mm = 32;
  static const int columns80mm = 48;

  // Standard ESC/POS Control Bytes
  static const int esc = 0x1B;
  static const int fs = 0x1C;
  static const int gs = 0x1D;

  // Initialise
  static final List<int> initPrinter = [esc, 0x40]; // ESC @

  // Text Alignment
  static final List<int> alignLeft = [esc, 0x61, 0x00]; // ESC a 0
  static final List<int> alignCenter = [esc, 0x61, 0x01]; // ESC a 1
  static final List<int> alignRight = [esc, 0x61, 0x02]; // ESC a 2

  // Text Styling
  static final List<int> boldOn = [esc, 0x45, 0x01]; // ESC E 1
  static final List<int> boldOff = [esc, 0x45, 0x00]; // ESC E 0
  static final List<int> doubleHeightOn = [esc, 0x21, 0x10]; // ESC ! 16
  static final List<int> doubleWidthOn = [esc, 0x21, 0x20]; // ESC ! 32
  static final List<int> textNormal = [esc, 0x21, 0x00]; // ESC ! 0

  // Feeds and Cuts (Feed-before-cut technique from web-escpos-printer)
  static List<int> feedLines([int n = 4]) => [esc, 0x64, n]; // ESC d n
  static final List<int> partialCut = [gs, 0x56, 0x42, 0x00]; // GS V 66 0
  static final List<int> fullCut = [gs, 0x56, 0x41, 0x00]; // GS V 65 0

  /// Formats a single divider line (safe ASCII rule fallback)
  static List<int> divider([String char = '-', int width = columns58mm]) {
    return textLine(char * width);
  }

  /// Formats a double divider line (safe ASCII rule fallback)
  static List<int> doubleDivider([int width = columns58mm]) {
    return textLine('=' * width);
  }

  /// Converts a text line to ASCII/Latin1 bytes with newline (sanitizing ₹ -> Rs.)
  static List<int> textLine(String text) {
    final sanitized = text
        .replaceAll('₹', 'Rs.')
        .replaceAll('•', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-');
    final bytes = sanitized.codeUnits.map((c) => (c >= 0x20 && c <= 0xFF) ? c : 0x3F).toList();
    return [...bytes, 0x0A];
  }

  /// Formats two strings left and right justified within the given column width
  static String formatTwoColumns(String left, String right, {int width = columns58mm}) {
    final available = width - right.length;
    if (available <= 0) {
      return '$left $right';
    }
    if (left.length > available) {
      left = left.substring(0, available - 1);
    }
    final spaces = ' ' * (width - left.length - right.length);
    return '$left$spaces$right';
  }

  /// Formats three columns (e.g., Description, Qty, Total)
  static String formatThreeColumns(String col1, String col2, String col3, {int width = columns58mm}) {
    final rightWidth = col3.length;
    final midWidth = col2.length;
    final leftWidth = width - rightWidth - midWidth - 2;

    String cleanCol1 = col1;
    if (cleanCol1.length > leftWidth && leftWidth > 0) {
      cleanCol1 = cleanCol1.substring(0, leftWidth);
    }
    final space1 = ' ' * (leftWidth - cleanCol1.length + 1);
    final space2 = ' ' * 1;

    return '$cleanCol1$space1$col2$space2$col3';
  }

  /// Formats item line for receipt
  static List<int> formatItemRow({
    required String name,
    required int qty,
    required double price,
    required double discount,
    required double lineTotal,
    int width = columns58mm,
  }) {
    final List<int> bytes = [];

    // Line 1: Item Name
    bytes.addAll(boldOn);
    bytes.addAll(textLine(name.length > width ? name.substring(0, width) : name));
    bytes.addAll(boldOff);

    // Line 2: Qty x Rs.UnitPrice (with discount note if any) and Rs.LineTotal
    String qtyPriceStr = '  $qty x Rs.${price.toStringAsFixed(2)}';
    if (discount > 0) {
      qtyPriceStr += ' (-Rs.${discount.toStringAsFixed(2)})';
    }
    final totalStr = 'Rs.${lineTotal.toStringAsFixed(2)}';
    final row = formatTwoColumns(qtyPriceStr, totalStr, width: width);
    bytes.addAll(textLine(row));

    return bytes;
  }

  /// Generates complete ESC/POS byte sequence for a Darvi Billing receipt.
  /// Supports width 32 (58mm) or 48 (80mm), safe mode rule rendering,
  /// and feed-before-cut pacing.
  static Uint8List buildDarviReceipt({
    required SaleView sale,
    required List<SaleItemView> items,
    required String businessName,
    required String gstin,
    required String address,
    required String phone,
    required String receiptSlogan,
    required String receiptTerms,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    double cgst = 0.0,
    double sgst = 0.0,
    double igst = 0.0,
    double roundOff = 0.0,
    int width = columns58mm,
    int feedBeforeCut = 4,
    bool safeMode = true,
    Uint8List? logoRasterBytes,
  }) {
    final List<int> b = [];

    // 1. Initialise printer
    b.addAll(initPrinter);

    // 2. Center-aligned Logo & Header
    b.addAll(alignCenter);
    if (logoRasterBytes != null && logoRasterBytes.isNotEmpty) {
      b.addAll(logoRasterBytes);
      b.add(0x0A);
    }
    b.addAll(boldOn);
    b.addAll(doubleHeightOn);
    b.addAll(textLine(businessName));
    b.addAll(textNormal);
    b.addAll(boldOff);

    // Deduplicate address lines so businessName/GSTIN/Phone are never printed twice
    final cleanAddressLines = address
        .split('\n')
        .map((l) => l.trim())
        .where((l) =>
            l.isNotEmpty &&
            l.toLowerCase() != businessName.trim().toLowerCase() &&
            !l.toUpperCase().startsWith('GSTIN:') &&
            !l.toUpperCase().startsWith('PH:'))
        .join(', ');

    // Multi-line address wrapping
    final addressLines = _wrapText(cleanAddressLines, width);
    for (final line in addressLines) {
      b.addAll(textLine(line));
    }

    if (gstin.isNotEmpty) {
      b.addAll(textLine('GSTIN: $gstin'));
    }
    if (phone.isNotEmpty) {
      b.addAll(textLine('Ph: $phone'));
    }

    // 3. Invoice & Customer Meta
    b.addAll(doubleDivider(width));
    b.addAll(alignLeft);
    b.addAll(textLine(formatTwoColumns('Inv: ${sale.invoiceNo}', 'Date: ${_formatDate(sale.createdAt)}', width: width)));
    if (customerName != null && customerName.isNotEmpty) {
      b.addAll(textLine('Cust: $customerName'));
    }
    if (customerPhone != null && customerPhone.trim().isNotEmpty) {
      b.addAll(textLine('Ph  : ${customerPhone.trim()}'));
    }
    if (customerAddress != null && customerAddress.trim().isNotEmpty) {
      for (final line in _wrapText('Addr: ${customerAddress.trim()}', width)) {
        b.addAll(textLine(line));
      }
    }
    b.addAll(textLine('Pay Mode: ${sale.paymentMethod.displayName.toUpperCase()}'));

    // 4. Line Items Table
    b.addAll(doubleDivider(width));
    b.addAll(boldOn);
    b.addAll(textLine(formatTwoColumns('Item Description', 'Total (Rs.)', width: width)));
    b.addAll(boldOff);
    b.addAll(divider('-', width));

    for (final item in items) {
      b.addAll(
        formatItemRow(
          name: item.nameSnapshot,
          qty: item.qty,
          price: item.priceSnapshot,
          discount: item.discount,
          lineTotal: item.lineTotal,
          width: width,
        ),
      );
    }

    // 5. Totals & Tax Breakdown
    final int totalQty = items.fold<int>(0, (sum, item) => sum + item.qty);
    b.addAll(divider('-', width));
    b.addAll(boldOn);
    b.addAll(textLine(formatTwoColumns('Total Items: ${items.length}', 'Total Qty: $totalQty', width: width)));
    b.addAll(boldOff);
    b.addAll(divider('-', width));
    b.addAll(textLine(formatTwoColumns('Subtotal:', 'Rs.${sale.subtotal.toStringAsFixed(2)}', width: width)));

    if (sale.discountTotal > 0) {
      b.addAll(textLine(formatTwoColumns('Discount:', '-Rs.${sale.discountTotal.toStringAsFixed(2)}', width: width)));
    }

    if (cgst > 0) {
      b.addAll(textLine(formatTwoColumns('CGST:', 'Rs.${cgst.toStringAsFixed(2)}', width: width)));
    }
    if (sgst > 0) {
      b.addAll(textLine(formatTwoColumns('SGST:', 'Rs.${sgst.toStringAsFixed(2)}', width: width)));
    }
    if (igst > 0) {
      b.addAll(textLine(formatTwoColumns('IGST:', 'Rs.${igst.toStringAsFixed(2)}', width: width)));
    }
    if (sale.taxTotal > 0 && cgst == 0 && sgst == 0 && igst == 0) {
      b.addAll(textLine(formatTwoColumns('Tax Total:', 'Rs.${sale.taxTotal.toStringAsFixed(2)}', width: width)));
    }

    if (roundOff != 0) {
      b.addAll(textLine(formatTwoColumns('Round Off:', 'Rs.${roundOff.toStringAsFixed(2)}', width: width)));
    }

    b.addAll(doubleDivider(width));
    b.addAll(boldOn);
    b.addAll(doubleHeightOn);
    b.addAll(textLine(formatTwoColumns('GRAND TOTAL:', 'Rs.${sale.total.toStringAsFixed(2)}', width: width)));
    b.addAll(textNormal);
    b.addAll(boldOn);
    b.addAll(textLine(formatTwoColumns('PAID AMOUNT:', 'Rs.${sale.paid.toStringAsFixed(2)}', width: width)));

    if (sale.changeAmount > 0) {
      b.addAll(textLine(formatTwoColumns('CHANGE RETURN:', 'Rs.${sale.changeAmount.toStringAsFixed(2)}', width: width)));
    }

    final double due = sale.total - sale.paid;
    if (due > 0) {
      b.addAll(textLine(formatTwoColumns('BALANCE DUE:', 'Rs.${due.toStringAsFixed(2)}', width: width)));
    }
    b.addAll(boldOff);

    // 6. Footer & Terms
    b.addAll(doubleDivider(width));
    b.addAll(alignCenter);
    if (receiptSlogan.isNotEmpty) {
      final sloganLines = _wrapText(receiptSlogan, width);
      for (final line in sloganLines) {
        b.addAll(textLine(line));
      }
    }
    if (receiptTerms.isNotEmpty) {
      final cleanTerms = receiptTerms
          .split('\n')
          .map((l) => l.trim())
          .where((l) =>
              l.isNotEmpty &&
              l.toLowerCase() != receiptSlogan.trim().toLowerCase())
          .join('\n');
      if (cleanTerms.isNotEmpty) {
        final termLines = _wrapText(cleanTerms, width);
        for (final line in termLines) {
          b.addAll(textLine(line));
        }
      }
    }
    b.addAll(textLine('Thank You! Visit Again.'));
    b.addAll(textLine('www.darvigroup.in'));
    b.addAll(_qrCodeBytes('https://darvigroup.in'));

    // 7. Feed lines & Cut (Feed-before-cut technique)
    b.addAll(feedLines(feedBeforeCut));
    b.addAll(partialCut);

    return Uint8List.fromList(b);
  }

  /// Converts a PNG image into ESC/POS GS v 0 monochrome raster bytes for 58mm/80mm printers.
  /// Splits into 24-row horizontal bands so low-buffer 58mm printers (e.g. SSEZNIK2POS)
  /// print the logo reliably without serial buffer overflow.
  static Future<Uint8List?> rasterizePngForEscPos(
    Uint8List pngBytes, {
    int maxWidth = 368,
    int maxHeight = 160,
  }) async {
    try {
      final probeCodec = await ui.instantiateImageCodec(pngBytes);
      final probeFrame = await probeCodec.getNextFrame();
      final srcW = probeFrame.image.width;
      final srcH = probeFrame.image.height;
      probeFrame.image.dispose();
      if (srcW <= 0 || srcH <= 0) return null;

      final scaleW = maxWidth / srcW;
      final scaleH = maxHeight / srcH;
      final scale = scaleW < scaleH ? scaleW : scaleH;
      final targetW = ((srcW * scale).round().clamp(16, maxWidth) ~/ 8) * 8;
      final targetH = (srcH * scale).round().clamp(16, maxHeight);

      final codec = await ui.instantiateImageCodec(
        pngBytes,
        targetWidth: targetW,
        targetHeight: targetH,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) return null;

      final width = image.width;
      final height = image.height;
      final rgba = byteData.buffer.asUint8List();
      final widthBytes = (width + 7) ~/ 8;
      final raster = <int>[];

      const int bandHeight = 24;
      for (int bandStart = 0; bandStart < height; bandStart += bandHeight) {
        final int bandRows =
            (bandStart + bandHeight <= height) ? bandHeight : (height - bandStart);
        raster.addAll([
          gs, 0x76, 0x30, 0x00, // GS v 0 m=0 (normal)
          widthBytes & 0xFF,
          (widthBytes >> 8) & 0xFF,
          bandRows & 0xFF,
          (bandRows >> 8) & 0xFF,
        ]);

        for (int y = bandStart; y < bandStart + bandRows; y++) {
          for (int xb = 0; xb < widthBytes; xb++) {
            int slice = 0;
            for (int bit = 0; bit < 8; bit++) {
              final x = xb * 8 + bit;
              if (x < width) {
                final idx = (y * width + x) * 4;
                final r = rgba[idx];
                final g = rgba[idx + 1];
                final bl = rgba[idx + 2];
                final a = rgba[idx + 3];
                final alpha = a / 255.0;
                final er = (r * alpha + 255.0 * (1.0 - alpha)).round();
                final eg = (g * alpha + 255.0 * (1.0 - alpha)).round();
                final eb = (bl * alpha + 255.0 * (1.0 - alpha)).round();
                final effectiveLum = 0.299 * er + 0.587 * eg + 0.114 * eb;
                final maxC = er > eg ? (er > eb ? er : eb) : (eg > eb ? eg : eb);
                final minC = er < eg ? (er < eb ? er : eb) : (eg < eb ? eg : eb);
                if (effectiveLum < 225 || (maxC - minC) > 30) {
                  slice |= (1 << (7 - bit));
                }
              }
            }
            raster.add(slice);
          }
        }
      }
      image.dispose();
      return Uint8List.fromList(raster);
    } catch (_) {
      return null;
    }
  }

  /// Standard ESC/POS QR Code generator (GS ( k)
  static List<int> _qrCodeBytes(String data, {int moduleSize = 5}) {
    final encoded = utf8.encode(data);
    final len = encoded.length + 3;
    final pL = len & 0xFF;
    final pH = (len >> 8) & 0xFF;
    return [
      0x0A,
      // Select model 2
      gs, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00,
      // Set module size
      gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, moduleSize,
      // Set error correction level M (49)
      gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31,
      // Store data
      gs, 0x28, 0x6B, pL, pH, 0x31, 0x50, 0x30,
      ...encoded,
      // Print QR
      gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30,
      0x0A,
    ];
  }

  /// Self-test diagnostic print payload to verify thermal hardware & companion connectivity
  static Uint8List buildDiagnosticTestPrint({int width = columns58mm, int feedBeforeCut = 4}) {
    final List<int> b = [];
    b.addAll(initPrinter);
    b.addAll(alignCenter);
    b.addAll(boldOn);
    b.addAll(doubleHeightOn);
    b.addAll(textLine('DARVI BILLING'));
    b.addAll(textNormal);
    b.addAll(textLine('PRINTER SELF-TEST'));
    b.addAll(boldOff);
    b.addAll(doubleDivider(width));
    b.addAll(alignLeft);
    if (width == columns80mm) {
      b.addAll(textLine('Hardware: Thermal (80mm)'));
      b.addAll(textLine('Font: Font A (48 Columns)'));
    } else {
      b.addAll(textLine('Hardware: SSEZNIK2POS (58mm)'));
      b.addAll(textLine('Font: Font A (32 Columns)'));
    }
    b.addAll(textLine('Driver: Safe Mode ESC/POS'));
    b.addAll(textLine('Engine: web-escpos-printer compliant'));
    b.addAll(textLine('Status: Transmission OK'));
    b.addAll(divider('-', width));
    if (width == columns80mm) {
      b.addAll(textLine('012345678901234567890123456789012345678901234567'));
    } else {
      b.addAll(textLine('01234567890123456789012345678901'));
    }
    b.addAll(textLine('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdef'));
    b.addAll(divider('-', width));
    b.addAll(alignCenter);
    b.addAll(textLine('Improving Agriculture,'));
    b.addAll(textLine('Improving lives.'));
    b.addAll(feedLines(feedBeforeCut));
    b.addAll(partialCut);
    return Uint8List.fromList(b);
  }

  static List<String> _wrapText(String text, int maxWidth) {
    final List<String> result = [];
    final lines = text.split('\n');
    for (final rawLine in lines) {
      if (rawLine.length <= maxWidth) {
        result.add(rawLine);
      } else {
        var remaining = rawLine;
        while (remaining.length > maxWidth) {
          result.add(remaining.substring(0, maxWidth));
          remaining = remaining.substring(maxWidth);
        }
        if (remaining.isNotEmpty) {
          result.add(remaining);
        }
      }
    }
    return result;
  }

  static String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }
}
