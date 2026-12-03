import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/utils/money.dart';
import '../../../core/utils/pdf_style.dart';
import '../models/daily_report.dart';
import '../data/reports_repository.dart';

class ReportPdf {
  ReportPdf(this._repository);
  final ReportsRepository _repository;

  List<pw.Widget> _summary(DailyReport r) => [
    PdfStyle.total('Muddat ke akhir mein shop ki kul raqam', r.businessBalance),
    PdfStyle.amount('Shuru ki raqam (Opening)', r.businessOpening),
    PdfStyle.amount('Raqam aayi', r.cashIn, color: PdfStyle.green),
    PdfStyle.amount('Raqam gayi', r.cashOut, color: PdfStyle.red),
    if (r.openingChange != 0)
      PdfStyle.amount('Opening ka farq', r.openingChange),
    PdfStyle.heading('Raqam kahan hai?'),
    for (final a in r.accounts) PdfStyle.amount(a.name, a.ledgerBalance),
    for (final w in r.workers) PdfStyle.amount('${w.name} (Worker)', w.balance),
    pw.Text(
      r.hasClosing
          ? 'Closing darj ho gayi.'
          : 'Closing tamam accounts mein darj nahi hui.',
      style: const pw.TextStyle(fontSize: 9),
    ),
    PdfStyle.heading('Sale ka Hisaab'),
    pw.Text(
      'Kul bills: ${r.billCount}',
      style: const pw.TextStyle(fontSize: 10),
    ),
    PdfStyle.amount('Kul sale', r.sales),
    if (r.returnTotal != 0)
      PdfStyle.amount('Maal wapsi', r.returnTotal, color: PdfStyle.red),
    PdfStyle.amount('Wapsi ke baad sale', r.sales - r.returnTotal, bold: true),
    PdfStyle.amount('Bills se wasool', r.billReceived, color: PdfStyle.green),
    if (r.customerRecovery != 0)
      PdfStyle.amount(
        'Purana udhaar wasool',
        r.customerRecovery,
        color: PdfStyle.green,
      ),
    if (r.customerAdvance != 0)
      PdfStyle.amount(
        'Customer advance',
        r.customerAdvance,
        color: PdfStyle.green,
      ),
    if (r.customerRefund != 0)
      PdfStyle.amount('Customer refund', r.customerRefund, color: PdfStyle.red),
    if (r.refundPaid != 0)
      PdfStyle.amount('Wapsi ki adaigi', r.refundPaid, color: PdfStyle.red),
    if (r.returnOffset != 0)
      PdfStyle.amount('Udhaar mein wapsi adjust', r.returnOffset),
    PdfStyle.heading('Kharchay aur Painter'),
    PdfStyle.amount('Naya kharcha', r.expenses),
    PdfStyle.amount('Kharcha ada kiya', r.expensesPaid, color: PdfStyle.red),
    PdfStyle.amount(
      'Kharcha baqi',
      r.expensesPending,
      color: r.expensesPending > 0 ? PdfStyle.red : null,
    ),
    if (r.painterCommission != 0)
      PdfStyle.amount('Painter commission bana', r.painterCommission),
    if (r.painterPaid != 0)
      PdfStyle.amount(
        'Painter ko ada kiya',
        r.painterPaid,
        color: PdfStyle.red,
      ),
    if (r.painterRecovery != 0)
      PdfStyle.amount(
        'Painter se wasool',
        r.painterRecovery,
        color: PdfStyle.green,
      ),
    if (r.ownerContribution != 0 ||
        r.ownerWithdrawal != 0 ||
        r.otherPayments != 0) ...[
      PdfStyle.heading('Malik aur doosri payments'),
      if (r.ownerContribution != 0)
        PdfStyle.amount(
          'Malik ne raqam dali',
          r.ownerContribution,
          color: PdfStyle.green,
        ),
      if (r.ownerWithdrawal != 0)
        PdfStyle.amount(
          'Malik ne raqam nikali',
          r.ownerWithdrawal,
          color: PdfStyle.red,
        ),
      if (r.otherPayments != 0)
        PdfStyle.amount('Doosri payment', r.otherPayments, color: PdfStyle.red),
    ],
    if (r.sync.incomplete)
      pw.Text(
        'Sync: ${r.sync.pending} baqi, ${r.sync.failed} failed, ${r.sync.conflicts} conflicts.',
        style: const pw.TextStyle(fontSize: 9, color: PdfStyle.red),
      ),
  ];

  Future<Uint8List> _pdf(DailyReport report, {required bool detailed}) async {
    final shop = (await _repository.setup.details()).shopName;
    final expenses = detailed
        ? await _repository.expenseDetails(report.startDate, report.endDate)
        : <ExpenseLineReport>[];
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        maxPages: 100,
        footer: PdfStyle.footer,
        build: (_) => [
          pw.Text(
            shop,
            style: pw.TextStyle(
              fontSize: 22,
              color: PdfStyle.teal,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.Text(
            detailed ? 'Mukammal Hisaab' : 'Mukhtasar Hisaab',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            report.startDate == report.endDate
                ? report.startDate
                : '${report.startDate} se ${report.endDate}',
          ),
          pw.SizedBox(height: 12),
          ..._summary(report),
          if (detailed) ...[
            PdfStyle.heading('Raqam aane aur jane ki tafseel'),
            for (final entry in report.incomingGroups.entries)
              PdfStyle.amount(entry.key, entry.value, color: PdfStyle.green),
            for (final entry in report.outgoingGroups.entries)
              PdfStyle.amount(entry.key, -entry.value, color: PdfStyle.red),
            PdfStyle.amount(
              'Accounts ke darmiyan transfer (sale nahi)',
              report.transfers,
            ),
            PdfStyle.amount(
              'Worker len den (transfer mein shamil)',
              report.workerSettlements,
            ),
            pw.Text(
              'Accounts ka Hisaab',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.TableHelper.fromTextArray(
              headers: [
                'Account',
                'Opening',
                'Aayi',
                'Gayi',
                'Hisaab',
                'Asal',
                'Farq',
              ],
              data: report.accounts
                  .map(
                    (a) => [
                      a.name,
                      Money.format(a.opening),
                      Money.format(a.incoming),
                      Money.format(a.outgoing),
                      Money.format(a.expected),
                      a.hasClosing ? Money.format(a.actualClosing) : '-',
                      a.hasClosing ? Money.format(a.difference) : '-',
                    ],
                  )
                  .toList(),
              headerDecoration: const pw.BoxDecoration(color: PdfStyle.pale),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              cellStyle: const pw.TextStyle(fontSize: 10),
            ),
            for (final account in report.accounts) ...[
              pw.SizedBox(height: 8),
              pw.Text(
                account.name,
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              PdfStyle.amount('Akhir mein raqam', account.ledgerBalance),
              PdfStyle.amount('Kul aayi raqam', account.fullIncoming),
              PdfStyle.amount('Kul gayi raqam', account.fullOutgoing),
              if (account.hasOpening)
                PdfStyle.amount(
                  'Darj raqam ka farq',
                  account.ledgerBalance - account.expected,
                ),
              if (!account.hasOpening) pw.Text('Opening darj nahi hui'),
            ],
            if (expenses.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Text(
                'Kharchay ki tafseel',
                style: pw.TextStyle(
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.TableHelper.fromTextArray(
                headers: ['Tareekh', 'Kharcha', 'Kul', 'Ada', 'Baqi', 'Status'],
                data: expenses
                    .map(
                      (e) => [
                        e.date,
                        e.name,
                        Money.format(e.accrued),
                        Money.format(e.paid),
                        Money.format(e.pending),
                        e.cancelled
                            ? 'Cancel'
                            : e.pending == 0
                            ? 'Ada'
                            : 'Baqi',
                      ],
                    )
                    .toList(),
                cellStyle: const pw.TextStyle(fontSize: 10),
              ),
            ],
            if (report.painters.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Text(
                'Painter ka Hisaab',
                style: pw.TextStyle(
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.TableHelper.fromTextArray(
                headers: [
                  'Painter',
                  'Bills',
                  'Commission',
                  'Ada',
                  'Wasooli',
                  'Baqi',
                ],
                data: report.painters
                    .map(
                      (p) => [
                        p.name,
                        '${p.billCount}',
                        Money.format(p.commission),
                        Money.format(p.paid),
                        Money.format(p.recovery),
                        Money.format(p.balance),
                      ],
                    )
                    .toList(),
                headerDecoration: const pw.BoxDecoration(color: PdfStyle.pale),
                headerStyle: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10,
                ),
                cellStyle: const pw.TextStyle(fontSize: 10),
              ),
            ],
            if (report.workers.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Text(
                'Worker ke paas shop ki raqam',
                style: pw.TextStyle(
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              for (final worker in report.workers) ...[
                pw.Text(
                  worker.name,
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
                PdfStyle.amount('Kul aayi', worker.incoming),
                PdfStyle.amount('Kul gayi', worker.outgoing),
                PdfStyle.amount('Mojood raqam', worker.balance),
              ],
            ],
          ],
          if (detailed && report.sync.incomplete)
            pw.Text(
              'SYNC WARNING: ${report.sync.pending} pending, ${report.sync.failed} failed, ${report.sync.conflicts} conflicts. ${report.sync.stale ? 'Last successful sync is older than 24 hours.' : ''}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Sale, udhaar wasooli aur advance alag hain. Accounts ke darmiyan transfer sale ya kharcha nahi hai.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    return document.save();
  }

  Future<void> printReport(DailyReport report, {bool detailed = false}) async {
    final bytes = await _pdf(report, detailed: detailed);
    await Printing.layoutPdf(
      format: PdfPageFormat.a4,
      onLayout: (_) async => bytes,
    );
  }

  Future<void> shareReport(DailyReport report, {bool detailed = false}) async {
    final bytes = await _pdf(report, detailed: detailed);
    await Printing.sharePdf(
      bytes: bytes,
      filename:
          'paint-shop-${detailed ? 'full' : 'summary'}-${report.startDate}-${report.endDate}.pdf',
    );
  }
}
