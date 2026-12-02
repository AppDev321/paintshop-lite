import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/money.dart';
import '../models/bill.dart';

class BillPdf {
  static String filename(BillReceipt bill) =>
      'Bill-${bill.summary.number.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf';

  static Future<Uint8List> build(
    BillReceipt bill, {
    PdfPageFormat format = PdfPageFormat.a5,
  }) async {
    final doc = pw.Document();
    final s = bill.summary;
    final time = s.confirmedAt?.toUtc().add(const Duration(hours: 5));
    final date = time == null
        ? s.date
        : '${s.date} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')} PKT';
    pw.Widget amount(String label, int value, {bool bold = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 4),
          child: pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text(
                  label,
                  style: pw.TextStyle(
                    fontWeight: bold
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                  ),
                ),
              ),
              pw.Text(
                'Rs. ${Money.format(value)}',
                style: pw.TextStyle(
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
            ],
          ),
        );
    doc.addPage(
      pw.MultiPage(
        pageFormat: format,
        maxPages: 100,
        margin: const pw.EdgeInsets.all(24),
        header: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Center(
              child: pw.Text(
                bill.shop,
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.Center(
              child: pw.Text(
                'SALE RECEIPT',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
            pw.SizedBox(height: 12),
            pw.Text('Bill: ${s.number}'),
            pw.Text(date),
            if (s.customer.isNotEmpty) pw.Text('Customer: ${s.customer}'),
            if (bill.phone.isNotEmpty) pw.Text('Mobile: ${bill.phone}'),
            pw.Divider(),
          ],
        ),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        build: (_) => [
          pw.TableHelper.fromTextArray(
            headers: ['Item', 'Qty', 'Rate', 'Amount'],
            data: bill.lines
                .map(
                  (line) => [
                    [
                      line.product.name,
                      line.product.brand,
                      line.product.size,
                      line.product.color,
                    ].where((v) => v.isNotEmpty).join(' / '),
                    '${line.quantityText} ${line.product.unit}',
                    Money.format(line.rate),
                    Money.format(line.total),
                  ],
                )
                .toList(),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellPadding: const pw.EdgeInsets.all(5),
            columnWidths: {
              0: const pw.FlexColumnWidth(3),
              1: const pw.FlexColumnWidth(2),
              2: const pw.FlexColumnWidth(1.5),
              3: const pw.FlexColumnWidth(1.5),
            },
            cellAlignments: {
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
            border: const pw.TableBorder(
              horizontalInside: pw.BorderSide(color: PdfColors.grey300),
            ),
          ),
          pw.SizedBox(height: 12),
          amount('Subtotal', bill.subtotal),
          if (bill.discount > 0) amount('Discount', bill.discount),
          pw.Divider(),
          amount('Total', s.total, bold: true),
          amount('Received', s.paid),
          amount('Remaining due', s.due, bold: true),
          pw.SizedBox(height: 16),
          pw.Center(
            child: pw.Text(
              'Thank you!',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
