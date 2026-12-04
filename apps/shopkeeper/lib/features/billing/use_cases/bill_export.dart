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
    if (bill.corrections.isNotEmpty || bill.returns.isNotEmpty) {
      if (bill.originalTotal != null) text.writeln('Original bill: Rs. ${Money.format(bill.originalTotal!)}');
      text.writeln('Correction ke baad bill: Rs. ${Money.format(s.total)}');
      if (bill.returns.isNotEmpty) {
        text
          ..writeln('Maal wapsi: Rs. ${Money.format(bill.returnedValue)}')
          ..writeln('Refund diya: Rs. ${Money.format(bill.returnRefund)}')
          ..writeln('Refund mein katoti: Rs. ${Money.format(bill.returnDeduction)}')
          ..writeln('Udhar adjust: Rs. ${Money.format(bill.returnCredit)}')
          ..writeln('Refund ke baad wasool: Rs. ${Money.format(bill.netBillReceived)}')
          ..writeln('Wapsi ke baad bill udhar: Rs. ${Money.format(bill.billDueAfterReturn)}');
        for (final returned in bill.returns) {
          text.writeln('${returned.reference}: Rs. ${Money.format(returned.total)}');
        }
      }
      text.writeln('Final sale: Rs. ${Money.format(bill.finalSale)}');
    }
    await Clipboard.setData(ClipboardData(text: text.toString()));
  }
}
