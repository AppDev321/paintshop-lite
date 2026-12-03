import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/utils/money.dart';
import '../models/daily_report.dart';
import '../data/reports_repository.dart';
import '../models/report_cash_label.dart';

class ReportPdf {
  ReportPdf(this._repository);
  final ReportsRepository _repository;

  pw.Widget _pdfRow(String label, int amount) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 4),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Expanded(child: pw.Text(label)),
        pw.Text('Rs. ${Money.format(amount)}'),
      ],
    ),
  );

  Future<Uint8List> _pdf(DailyReport report) async {
    final expenses = await _repository.expenseDetails(
      report.startDate,
      report.endDate,
    );
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        build: (_) => [
          pw.Text(
            'Paint Shop - Business Report',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text('${report.startDate}  to  ${report.endDate}'),
          pw.SizedBox(height: 18),
          pw.Text(
            'Sales & Bills',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Sales ki tadaad'),
                pw.Text('${report.billCount}'),
              ],
            ),
          ),
          _pdfRow('Business opening balance', report.businessOpening),
          _pdfRow('Total money in', report.cashIn),
          _pdfRow('Total money out', report.cashOut),
          if (report.openingChange != 0)
            _pdfRow('Opening balance difference', report.openingChange),
          _pdfRow('Business balance at period end', report.businessBalance),
          for (final movement in report.cashMovements)
            _pdfRow(
              '${reportCashLabel(movement.type)} ${movement.person}',
              movement.amount,
            ),
          _pdfRow('Total sales', report.sales),
          _pdfRow('Received against bills', report.billReceived),
          _pdfRow('Net sales after returns', report.sales - report.returnTotal),
          pw.SizedBox(height: 10),
          pw.Text(
            'Customer & Returns',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          _pdfRow('Customer recovery', report.customerRecovery),
          _pdfRow('Customer advances', report.customerAdvance),
          _pdfRow('Customer refunds', report.customerRefund),
          _pdfRow('Returns total', report.returnTotal),
          _pdfRow('Returns adjusted against dues', report.returnOffset),
          _pdfRow('Return refunds paid', report.refundPaid),
          pw.SizedBox(height: 10),
          pw.Text(
            'Expenses & Painter',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          _pdfRow('Expenses accrued', report.expenses),
          _pdfRow('Expenses paid', report.expensesPaid),
          _pdfRow('Expenses pending', report.expensesPending),
          ...report.expenseCategories.map(
            (e) =>
                _pdfRow('${e.name} (paid ${Money.format(e.paid)})', e.amount),
          ),
          _pdfRow('Painter commission', report.painterCommission),
          _pdfRow('Painter payments', report.painterPaid),
          _pdfRow('Painter recovery', report.painterRecovery),
          pw.SizedBox(height: 10),
          pw.Text(
            'Owner & Transfers',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          _pdfRow('Owner contribution', report.ownerContribution),
          _pdfRow('Owner withdrawal', report.ownerWithdrawal),
          _pdfRow('Doosri payment', report.otherPayments),
          _pdfRow('Account transfers (not income)', report.transfers),
          _pdfRow(
            'Worker settlements (included in transfers)',
            report.workerSettlements,
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Account Balances',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.TableHelper.fromTextArray(
            headers: [
              'Account',
              'Opening',
              'In',
              'Out',
              'Expected',
              'Actual',
              'Difference',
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
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 8),
          ),
          for (final account in report.accounts) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              account.name,
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            _pdfRow('Balance at period end', account.ledgerBalance),
            _pdfRow('Full period incoming', account.fullIncoming),
            _pdfRow('Full period outgoing', account.fullOutgoing),
            if (account.hasOpening)
              _pdfRow(
                'Recorded balance difference',
                account.ledgerBalance - account.expected,
              ),
            if (!account.hasOpening) pw.Text('Opening not recorded'),
          ],
          if (expenses.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Individual Expenses',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.TableHelper.fromTextArray(
              headers: [
                'Date',
                'Expense',
                'Total',
                'Paid',
                'Pending',
                'Status',
              ],
              data: expenses
                  .map(
                    (e) => [
                      e.date,
                      e.name,
                      Money.format(e.accrued),
                      Money.format(e.paid),
                      Money.format(e.pending),
                      e.cancelled
                          ? 'Cancelled'
                          : e.pending == 0
                          ? 'Paid'
                          : 'Pending',
                    ],
                  )
                  .toList(),
              cellStyle: const pw.TextStyle(fontSize: 8),
            ),
          ],
          if (report.expenseCategories.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Expense Categories',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.TableHelper.fromTextArray(
              headers: ['Category', 'Total', 'Paid', 'Pending'],
              data: report.expenseCategories
                  .map(
                    (e) => [
                      e.name,
                      Money.format(e.amount),
                      Money.format(e.paid),
                      Money.format(e.pending),
                    ],
                  )
                  .toList(),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 8),
            ),
          ],
          if (report.painters.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Painter-wise Performance',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.TableHelper.fromTextArray(
              headers: [
                'Painter',
                'Sales',
                'Commission',
                'Paid',
                'Recovery',
                'Balance',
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
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 8),
            ),
          ],
          if (report.workers.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'Worker-held Business Funds (separate from shop cash)',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            for (final worker in report.workers) ...[
              pw.Text(
                worker.name,
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              _pdfRow('Total incoming', worker.incoming),
              _pdfRow('Total outgoing', worker.outgoing),
              _pdfRow('Current balance', worker.balance),
            ],
          ],
          if (report.sync.incomplete)
            pw.Text(
              'SYNC WARNING: ${report.sync.pending} pending, ${report.sync.failed} failed, ${report.sync.conflicts} conflicts. ${report.sync.stale ? 'Last successful sync is older than 24 hours.' : ''}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Sales, recoveries, advances and actual receipts are separate figures. Transfers are not income or expenses.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    return document.save();
  }

  Future<void> printReport(DailyReport report) async {
    final bytes = await _pdf(report);
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  Future<void> shareReport(DailyReport report) async {
    final bytes = await _pdf(report);
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'paint-shop-report-${report.startDate}.pdf',
    );
  }
}
