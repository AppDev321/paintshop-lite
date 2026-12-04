import 'package:file_selector/file_selector.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, MissingPluginException, PlatformException;

import '../../../core/utils/money.dart';
import '../data/bill_pdf.dart';
import '../models/bill.dart';
import '../models/bill_date_time.dart';

class BillExport {
  static Future<bool> run(BillReceipt bill, String action) async {
    var stage = 'PDF generation';
    try {
      if (action == 'print') {
        stage = 'Print service';
        await Printing.layoutPdf(
          name: BillPdf.filename(bill),
          format: PdfPageFormat.a5,
          onLayout: (format) => BillPdf.build(bill, format: format),
        );
        return false;
      }
      if (action == 'share') {
        final bytes = await BillPdf.build(bill);
        stage = 'Share service';
        await Printing.sharePdf(bytes: bytes, filename: BillPdf.filename(bill));
        return false;
      }
      stage = 'File save';
      final location = await getSaveLocation(
        suggestedName: BillPdf.filename(bill),
      );
      if (location == null) return false;
      stage = 'PDF generation';
      final bytes = await BillPdf.build(bill);
      stage = 'File save';
      await XFile.fromData(
        bytes,
        mimeType: 'application/pdf',
        name: BillPdf.filename(bill),
      ).saveTo(location.path);
      return true;
    } catch (error, stack) {
      debugPrint('Bill export failed ($stage): ${error.runtimeType}');
      if (error is PlatformException) {
        debugPrint('Bill export platform error: ${error.code}');
      }
      debugPrintStack(stackTrace: stack);
      throw StateError(
        error is MissingPluginException
            ? 'Printing plugin load nahi hua. App ko full rebuild karein.'
            : '$stage mein masla hai. (${error is PlatformException ? error.code : error.runtimeType})',
      );
    }
  }

  static Future<void> copy(BillReceipt bill) async {
    final s = bill.summary;
    final text = StringBuffer()
      ..writeln(bill.shop)
      ..writeln('Receipt: ${s.number}')
      ..writeln(s.cancelled?'CANCELLED BILL':'Confirmed')
      ..writeln(billDateTime(s));
    if (s.customer.isNotEmpty) {
      text.writeln('Customer: ${s.customer}');
    }
    for (final line in bill.lines) {
      text.writeln(
        '${line.product.name} | ${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)} = Rs. ${Money.format(line.total)}',
      );
    }
    text
      ..writeln('Subtotal: Rs. ${Money.format(bill.subtotal)}')
      ..writeln('Discount: Rs. ${Money.format(bill.discount)}')
      ..writeln('Total: Rs. ${Money.format(s.total)}')
      ..writeln('Wasool: Rs. ${Money.format(s.paid)}')
      ..writeln('Baqi udhaar: Rs. ${Money.format(s.due)}');
    await Clipboard.setData(ClipboardData(text: text.toString()));
  }
}
