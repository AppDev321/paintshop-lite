import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../core/utils/money.dart';
import '../data/returns_repository.dart';
import '../models/return_record.dart';
import '../models/return_quantity.dart';

class ReturnReceipt {
  ReturnReceipt(this._repo);
  final ReturnsRepository _repo;

  Future<void> printReceipt(ReturnRecord record) async {
      final items = await _repo.receiptItems(record.id);
      final doc = pw.Document();
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a5,
          build: (_) => [
            pw.Text(
              'MAAL WAPSI RECEIPT',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(record.date),
            pw.Text(
              'Wapsi Reference: ${record.displayReference}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            if (record.number.isNotEmpty)
              pw.Text('Original bill: ${record.number}'),
            if (record.reason.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text(
                'Wapsi ki wajah:',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.Text(record.reason),
            ],
            pw.Divider(),
            for (final item in items)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 5),
                child: pw.Text(
                  '${item.name} - ${formatReturnQuantity(item.quantity)} ${item.unit} - Rs. ${Money.format(item.amount)}',
                ),
              ),
            pw.Divider(),
            pw.Text('Total: Rs. ${Money.format(record.total)}'),
            pw.Text('Adjusted: Rs. ${Money.format(record.offset)}'),
            pw.Text('Refund: Rs. ${Money.format(record.refund)}'),
            pw.Text('Pending: Rs. ${Money.format(record.pending)}'),
          ],
        ),
      );
      await Printing.layoutPdf(
        name: 'Return-${record.id}.pdf',
        format: PdfPageFormat.a5,
        onLayout: (_) => doc.save(),
      );
  }
}
