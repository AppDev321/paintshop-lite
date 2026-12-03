import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'money.dart';

class PdfStyle {
  static const teal = PdfColor.fromInt(0xFF00695C);
  static const green = PdfColor.fromInt(0xFF166534);
  static const red = PdfColor.fromInt(0xFFB91C1C);
  static const pale = PdfColor.fromInt(0xFFE8F3EF);

  static pw.Widget heading(String title) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 10, bottom: 5),
    child: pw.Text(
      title,
      style: pw.TextStyle(
        fontSize: 13,
        color: teal,
        fontWeight: pw.FontWeight.bold,
      ),
    ),
  );

  static pw.Widget amount(
    String label,
    int value, {
    PdfColor? color,
    bool bold = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(label, style: const pw.TextStyle(fontSize: 10)),
        ),
        pw.Text(
          'Rs. ${Money.format(value)}',
          style: pw.TextStyle(
            fontSize: 10,
            color: color,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      ],
    ),
  );

  static pw.Widget total(String label, int value) => pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.all(10),
    decoration: const pw.BoxDecoration(color: pale),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(label, style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 3),
        pw.Text(
          'Rs. ${Money.format(value)}',
          style: pw.TextStyle(
            fontSize: 21,
            color: value < 0 ? red : teal,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      ],
    ),
  );

  static pw.Widget footer(pw.Context context) => pw.Align(
    alignment: pw.Alignment.centerRight,
    child: pw.Text(
      'Page ${context.pageNumber} / ${context.pagesCount}',
      style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
    ),
  );
}
