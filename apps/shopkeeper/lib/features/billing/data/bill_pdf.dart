import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/money.dart';
import '../../../core/utils/pdf_style.dart';
import '../models/bill.dart';

class BillPdf {
  static String filename(BillReceipt bill) =>
      'Bill-${bill.summary.number.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf';

  static Future<Uint8List> build(
    BillReceipt bill, {
    PdfPageFormat format = PdfPageFormat.a5,
  }) => compute(_buildMessage, (bill, format));

  static Future<Uint8List> _buildMessage((BillReceipt, PdfPageFormat) input) =>
      _build(input.$1, input.$2);

  static Future<Uint8List> _build(
    BillReceipt bill,
    PdfPageFormat format,
  ) async {
    final doc = pw.Document();
    final s = bill.summary;
    final time = s.confirmedAt?.toUtc().add(const Duration(hours: 5));
    final date = time == null
        ? s.date
        : '${s.date} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')} PKT';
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
                  fontSize: 21,
                  color: PdfStyle.teal,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.Center(
              child: pw.Text(
                s.cancelled ? 'CANCELLED BILL' : 'Sale ka Bill',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
            pw.SizedBox(height: 12),
            pw.Text('Bill No: ${s.number}'),
            pw.Text(date),
            if (s.customer.isNotEmpty) pw.Text('Customer: ${s.customer}'),
            if (bill.phone.isNotEmpty) pw.Text('Shop mobile: ${bill.phone}'),
            pw.Text('Worker: ${bill.worker}'),
            pw.Divider(),
          ],
        ),
        footer: PdfStyle.footer,
        build: (_) => [
          pw.TableHelper.fromTextArray(
            headers: ['Maal', 'Qty', 'Rate', 'Raqam'],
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
            headerDecoration: const pw.BoxDecoration(color: PdfStyle.pale),
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 10,
            ),
            cellStyle: const pw.TextStyle(fontSize: 10),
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
          if (bill.discount > 0) ...[
            PdfStyle.amount('Maal ki kul raqam', bill.subtotal),
            PdfStyle.amount('Discount', bill.discount),
          ],
          PdfStyle.total('Kul Bill', s.total),
          PdfStyle.amount(
            'Wasool raqam',
            s.paid,
            color: PdfStyle.green,
            bold: true,
          ),
          PdfStyle.amount(
            'Baqi udhaar',
            s.due,
            color: s.due > 0 ? PdfStyle.red : null,
            bold: true,
          ),
          for (final payment in bill.payments)
            if (payment.status == 'confirmed')
              PdfStyle.amount(payment.method, payment.amount),
          if (s.previousDue != null)
            PdfStyle.amount('Purana udhar', s.previousDue!),
          if (s.oldRecovery > 0)
            PdfStyle.amount('Purani wasooli', s.oldRecovery),
          pw.SizedBox(height: 8),
          pw.Center(
            child: pw.Text(
              s.cancelled
                  ? 'Bill cancel ho gaya'
                  : s.due <= 0
                  ? 'Poora bill ada ho gaya'
                  : s.paid == 0
                  ? 'Udhaar'
                  : 'Kuch raqam baqi hai',
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: s.due > 0 ? PdfStyle.red : PdfStyle.green,
              ),
            ),
          ),
          if (bill.corrections.isNotEmpty || bill.returns.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            PdfStyle.heading('Updated sale'),
            if (bill.originalTotal != null)
              PdfStyle.amount('Original bill', bill.originalTotal!),
            if (bill.corrections.isNotEmpty)
              PdfStyle.amount('Correction ke baad bill', s.total),
            if (bill.returns.isNotEmpty) ...[
              PdfStyle.amount('Maal wapsi', -bill.returnedValue),
              PdfStyle.amount('Refund mein katoti', bill.returnDeduction),
              PdfStyle.amount('Refund diya', bill.returnRefund),
              PdfStyle.amount('Udhar adjust', bill.returnCredit),
              PdfStyle.amount('Refund ke baad wasool', bill.netBillReceived),
              PdfStyle.amount('Wapsi ke baad bill udhar', bill.billDueAfterReturn),
            ],
            PdfStyle.total('Final sale',bill.finalSale),
            if (bill.corrections.isNotEmpty) ...[
              PdfStyle.heading('Sale correction history'),
              for (final correction in bill.corrections) ...[
                pw.Text(correction.date,style:const pw.TextStyle(fontSize:9)),
                if (correction.beforeTotal!=null) PdfStyle.amount('Pehle',correction.beforeTotal!),
                if (correction.afterTotal!=null) PdfStyle.amount('Baad mein',correction.afterTotal!),
                if (correction.additional>0) PdfStyle.amount('Mazeed wasool',correction.additional),
                if (correction.refund>0) PdfStyle.amount('Correction refund',correction.refund),
              ],
            ],
            if (bill.returns.isNotEmpty) ...[
              PdfStyle.heading('Maal wapsi history'),
              for (final returned in bill.returns) ...[
                pw.Text('${returned.reference} - ${returned.date}',style:const pw.TextStyle(fontSize:9)),
                for(final item in returned.items)
                  PdfStyle.amount('${item.name} (${receiptQuantity(item.quantity)} ${item.unit})',item.amount),
                PdfStyle.amount('Kul wapsi',returned.total),
                PdfStyle.amount('Refund diya',returned.refund),
                if(returned.credit>0) PdfStyle.amount('Udhar adjust',returned.credit),
                if(returned.deduction!=0) PdfStyle.amount('Katoti',returned.deduction),
              ],
            ],
          ],
          pw.SizedBox(height: 16),
          pw.Center(
            child: pw.Text(
              'Shukriya!',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
