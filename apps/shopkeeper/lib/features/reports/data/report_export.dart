import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute, defaultTargetPlatform, TargetPlatform;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/utils/pdf_style.dart';
import '../models/lite_report.dart';

typedef _ReportInput = ({
  LiteReport report,
  String shopName,
  String start,
  String end,
  PdfPageFormat format,
});

class ReportExport {
  static Future<bool> run(
    LiteReport report, {
    required String shopName,
    required String start,
    required String end,
    required String action,
  }) async {
    final name='Report-$start-$end.pdf';
    Future<Uint8List> build(PdfPageFormat format)=>compute(
      _buildReportPdf,
      (report:report,shopName:shopName,start:start,end:end,format:format),
    );

    if(action=='share'){
      await Printing.sharePdf(bytes:await build(PdfPageFormat.a4),filename:name);
      return false;
    }
    if(action=='print' || (action=='save' && defaultTargetPlatform==TargetPlatform.android)){
      await Printing.layoutPdf(
        name:name,format:PdfPageFormat.a4,onLayout:build,
      );
      return false;
    }
    if(action!='save')throw ArgumentError.value(action);
    final location=await getSaveLocation(suggestedName:name);
    if(location==null)return false;
    final bytes=await build(PdfPageFormat.a4);
    await XFile.fromData(bytes,name:name,mimeType:'application/pdf').saveTo(location.path);
    return true;
  }
}

Future<Uint8List> _buildReportPdf(_ReportInput input) async {
  final r=input.report;
  final doc=pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat:input.format,
    margin:const pw.EdgeInsets.all(24),
    footer:PdfStyle.footer,
    build:(_)=>[
      pw.Text(input.shopName,style:pw.TextStyle(
        fontSize:20,color:PdfStyle.teal,fontWeight:pw.FontWeight.bold)),
      pw.Text('Karobar ka hisaab',style:pw.TextStyle(fontSize:16,fontWeight:pw.FontWeight.bold)),
      pw.Text('${input.start} to ${input.end}'),
      pw.Divider(),
      PdfStyle.heading('Sales'),
      pw.Text('Kul bills: ${r.billCount}'),
      if(r.correctionAdjustment!=0) ...[
        PdfStyle.amount('Naye bills ki sale', r.originalSales),
        PdfStyle.amount(
          r.correctionAdjustment > 0 ? 'Bills mein izafa' : 'Bills mein kami',
          r.correctionAdjustment,
        ),
      ],
      PdfStyle.amount('Kul sale', r.sales, bold: true),
      if (r.correctionAdjustment != 0)
        pw.Text(
          'Bill ki tabdeeli ka farq kul sale mein shamil hai.',
          style: const pw.TextStyle(fontSize: 9),
        ),
      PdfStyle.amount('Maal wapsi',r.returns),
      if(r.returnDeduction>0) PdfStyle.amount('Refund mein katoti',r.returnDeduction),
      PdfStyle.amount('Wapsi ke baad sale',r.netSales),
      PdfStyle.amount('Naya udhar',r.newDue),
      PdfStyle.amount('Purana udhar darj',r.previousDueAdded),
      PdfStyle.amount('Udhar mein wapsi adjust',r.returnCredit),
      PdfStyle.heading('Raqam aayi'),
      PdfStyle.amount('Bill payments',r.billReceived),
      PdfStyle.amount('Udhar ki wasooli',r.recovery),
      PdfStyle.amount('Cash',r.cashReceived),
      PdfStyle.amount('Online',r.onlineReceived),
      PdfStyle.amount('Kul wasool',r.received,bold:true,color:PdfStyle.green),
      PdfStyle.heading('Raqam gayi'),
      PdfStyle.amount('Kharchay',r.expenses),
      PdfStyle.amount('Painter payments',r.commissionPaid),
      PdfStyle.amount('Refunds',r.refunds),
      PdfStyle.amount('Cash',r.cashPaid),
      PdfStyle.amount('Online',r.onlinePaid),
      PdfStyle.amount('Kul adaigi',r.paid,bold:true,color:PdfStyle.red),
      PdfStyle.heading('Commission'),
      PdfStyle.amount('Commission bani',r.commissionEarned),
      PdfStyle.amount('Commission ada ki',r.commissionPaid),
      pw.SizedBox(height:12),
      pw.Text('Report is based on the records available on this device.',
        style:const pw.TextStyle(fontSize:9)),
    ],
  ));
  return doc.save();
}
