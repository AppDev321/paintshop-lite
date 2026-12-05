import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/money.dart';
import '../../billing/models/bill.dart';
import '../../billing/models/bill_date_time.dart';

/// A single narrow, monochrome receipt layout for preview, PDF and ESC/POS.
class ThermalReceipt {
  static int columns(int widthMm) => widthMm == 58 ? 32 : 48;

  static List<String> _wrap(String value, int width) {
    // The basic printer character set is ASCII. Remove control characters
    // and replace unsupported characters; never send user text as commands.
    final clean = String.fromCharCodes(value.runes.map((c) =>
        c < 32 || c == 127 ? 32 : c > 126 ? 63 : c)).trim();
    final result = <String>[];
    var rest = clean;
    while (rest.length > width) {
      var split = rest.lastIndexOf(' ', width);
      if (split <= 0) split = width;
      result.add(rest.substring(0, split));
      rest = rest.substring(split).trimLeft();
    }
    if (rest.isNotEmpty) result.add(rest);
    return result;
  }

  static List<String> lines(BillReceipt bill, int widthMm) {
    final width = columns(widthMm);
    final result = <String>[];
    void text(String value) => result.addAll(_wrap(value, width));
    void rule() => result.add(List.filled(width, '-').join());
    void center(String value) {
      for (final line in _wrap(value, width)) {
        result.add(line.padLeft((width + line.length) ~/ 2));
      }
    }
    void amount(String label, int value) {
      label = _wrap(label, 100000).join(' ');
      final money = 'Rs. ${Money.format(value)}';
      final available = width - money.length - 1;
      if (label.length <= available) {
        result.add(label.padRight(width - money.length) + money);
      } else {
        text(label);
        result.add(money.padLeft(width));
      }
    }

    final s = bill.summary;
    center(bill.shop);
    if (bill.phone.isNotEmpty) center(bill.phone);
    center(s.cancelled ? 'CANCELLED BILL' : 'SALE RECEIPT');
    rule();
    text('Bill: ${s.number}');
    text(billDateTime(s));
    if (s.customer.isNotEmpty) text('Customer: ${s.customer}');
    if (s.customerPhone.isNotEmpty) text(s.customerPhone);
    if (bill.worker.isNotEmpty) text('Worker: ${bill.worker}');
    rule();
    for (final line in bill.lines) {
      text([line.product.name, line.product.brand, line.product.size,
        line.product.color, line.product.grade]
          .where((v) => v.isNotEmpty).join(' / '));
      amount('${line.quantityText} ${line.product.unit} x ${Money.format(line.rate)}',
          line.total);
    }
    rule();
    if (bill.discount > 0) {
      amount('Subtotal', bill.subtotal);
      amount('Discount', bill.discount);
    }
    amount('Kul bill', s.total);
    amount('Wasool', s.paid);
    amount('Is sale ka baqi', s.due);
    if (s.previousDue != null) {
      amount('Purana udhar', s.previousDue!);
      amount('Purani wasooli', s.oldRecovery);
      amount('Total wasool', s.totalReceived);
      if (s.customerDue != null) amount('Kul baqi udhar', s.customerDue!);
    }
    if (bill.corrections.isNotEmpty || bill.returns.isNotEmpty) {
      rule();
      text('Updated sale');
      if (bill.originalTotal != null) amount('Original bill', bill.originalTotal!);
      if (bill.returns.isNotEmpty) {
        amount('Maal wapsi', bill.returnedValue);
        amount('Refund diya', bill.returnRefund);
        amount('Refund mein katoti', bill.returnDeduction);
        amount('Udhar adjust', bill.returnCredit);
        amount('Refund ke baad wasool', bill.netBillReceived);
        amount('Wapsi ke baad udhar', bill.billDueAfterReturn);
      }
      amount('Final sale', bill.finalSale);
    }
    rule();
    center(s.cancelled ? 'Bill cancel ho gaya' : 'Shukriya!');
    return result;
  }

  static List<String> testLines(int widthMm) {
    final width = columns(widthMm);
    return [
      'Paint Shop Lite',
      'Printer test - ${widthMm}mm',
      List.filled(width, '-').join(),
      'Qty  Rate  Raqam',
      '1    100   100',
      List.filled(width, '-').join(),
      '0123456789 ABC xyz',
      'Test mukammal',
    ];
  }

  /// Plain ESC/POS text, no cutter command: many 58mm printers have no cutter.
  static Uint8List escPos(List<String> lines) => Uint8List.fromList([
    0x1b, 0x40, // Initialize.
    0x1b, 0x61, 0x00, // Left aligned.
    ...ascii.encode(lines.join('\n').replaceAll(RegExp(r'[^\x20-\x7e\n]'), '?')),
    0x0a, 0x0a, 0x0a,
  ]);

  static PdfPageFormat format(int widthMm, int lineCount) => PdfPageFormat(
    widthMm * PdfPageFormat.mm,
    (lineCount.clamp(1, 100) * 10 + 20).toDouble(),
  );

  static Future<Uint8List> pdf(List<String> lines, int widthMm) =>
      compute(_pdf, (lines, widthMm));

  static Future<Uint8List> _pdf((List<String>, int) input) async {
    final (lines, widthMm) = input;
    final doc = pw.Document();
    final font = pw.Font.courier();
    // Finite pages are necessary for native print systems. Limit each
    // page to 100 lines to avoid unbounded page heights on long receipts.
    for (var offset = 0; offset < lines.length; offset += 100) {
      final page = lines.skip(offset).take(100).toList(growable: false);
      doc.addPage(pw.Page(
        pageFormat: format(widthMm, page.length),
        margin: pw.EdgeInsets.symmetric(
          horizontal: (widthMm == 58 ? 5 : 4) * PdfPageFormat.mm,
          vertical: 10,
        ),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final line in page)
              pw.SizedBox(height: 10, child: pw.Text(line,
                style: pw.TextStyle(font: font, fontSize: 7))),
          ],
        ),
      ));
    }
    return doc.save();
  }
}
