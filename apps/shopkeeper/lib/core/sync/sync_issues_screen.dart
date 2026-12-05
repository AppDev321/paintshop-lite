import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';
import '../utils/money.dart';
import '../widgets/app_feedback.dart';
import 'bill_sync_service.dart';
import 'sync_status_provider.dart';
import 'sync_issue_repository.dart';

class SyncIssuesScreen extends ConsumerStatefulWidget {
  const SyncIssuesScreen({super.key});

  @override
  ConsumerState<SyncIssuesScreen> createState() => _SyncIssuesScreenState();
}

class _SyncIssuesScreenState extends ConsumerState<SyncIssuesScreen> {
  final _rows = <Map<String, Object?>>[];
  bool _loading = false;
  bool _more = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = false;
      if (reset) {
        _rows.clear();
        _more = true;
      }
    });
    try {
      final rows = await ref
          .read(syncIssueRepositoryProvider)
          .list(offset: _rows.length);
      if (!mounted) return;
      setState(() {
        _rows.addAll(rows);
        _more = rows.length == 30;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _retry(Map<String, Object?> row) async {
    if (_loading || row['status'] != 'failed') return;
    setState(() => _loading = true);
    try {
      await ref.read(syncIssueRepositoryProvider).makeRetryable(row['id']);
      if (!mounted) return;
      await ref.read(billSyncServiceProvider).syncPendingBills(manual: true);
      if (mounted) ref.invalidate(syncStatusProvider);
    } catch (_) {
      if (mounted) showAppMessage(context, 'Sync nahi ho saka.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        await _load(reset: true);
      }
    }
  }

  Future<void> _receiptPreview(Map<String, Object?> row) async {
    if (_loading) return;
    setState(() => _loading = true);
    Map<String, int>? amounts;
    try {
      amounts = await ref.read(syncIssueRepositoryProvider)
          .cashReceiptComparison(row['id'] as String);
    } catch (_) {
      if (mounted) showAppMessage(context, 'Wasooli ki tafseel load nahi hui.', isError: true);
      return;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (!mounted) return;
    final data = amounts;
    if (data == null || data['local_total'] != row['bill_total'] ||
        data['cloud_total'] != row['cloud_bill_total']) {
      showAppMessage(context, 'Pehle sync karein. Yeh hisaab admin se check karwayein.',
        isError: true);
      return;
    }
    final original = data['original_receipt']!;
    final localExtra = data['local_extra']!;
    final cloudExtra = data['cloud_extra']!;
    final localTotal = data['local_total']!;
    final cloudTotal = data['cloud_total']!;
    int? selected;
    String rs(int value) => 'Rs. ${Money.format(value)}';
    String difference(int received, int total) {
      final delta = received - total;
      if (delta == 0) return 'Wasooli bill ke barabar hai.';
      return delta > 0
          ? '${rs(delta)} izafi receive hue. Refund ya entry ki tasdeeq chahiye.'
          : '${rs(-delta)} kam receive hue. Baqi hisaab check karein.';
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final choice = selected;
          final received = original +
              ((choice == 1 || choice == 3) ? cloudExtra : 0) +
              ((choice == 2 || choice == 3) ? localExtra : 0);
          return AlertDialog(
            title: const Text('Asal wasooli ka jaiza'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Asal pehli wasooli: ${rs(original)}'),
                  Text('Cloud ki izafi entry: ${rs(cloudExtra)}'),
                  Text('Is device ki izafi entry: ${rs(localExtra)}'),
                  const SizedBox(height: AppSpacing.md),
                  const Text('In izafi entries mein se asal raqam kaunsi receive hui?'),
                  for (final entry in [
                    'Dono nahi', 'Sirf cloud wali', 'Sirf is device wali', 'Dono',
                  ].asMap().entries)
                    TextButton(
                      onPressed: () => update(() => selected = entry.key),
                      child: Text('${choice == entry.key ? "✓ " : ""}${entry.value}'),
                    ),
                  if (choice != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text('Asal kul wasooli: ${rs(received)}',
                      style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.sm),
                    Text('Is device ka bill: ${rs(localTotal)}'),
                    Text(difference(received, localTotal)),
                    const SizedBox(height: AppSpacing.sm),
                    Text('Cloud ka bill: ${rs(cloudTotal)}'),
                    Text(difference(received, cloudTotal)),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  const Text('Sirf jaiza hai. Koi payment, refund ya bill save nahi hoga.'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Band karein'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _acceptCloud(Map<String, Object?> row) async {
    if (_loading) return;
    final local = row['bill_total'] as int;
    final cloud = row['cloud_bill_total'] as int;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cloud ka hisaab tasdeeq karein'),
        content: SingleChildScrollView(
          child: Text(
            'Is device ka bill Rs. ${Money.format(local)} hai. '
            'Cloud ka bill Rs. ${Money.format(cloud)} hai.\n\n'
            'Sirf tab tasdeeq karein jab cloud ke maal aur wasooli dono sahi hon '
            'aur is device ki izafi wasooli asal mein receive na hui ho. '
            'Agar raqam receive hui thi, is option ko use na karein. '
            'Is se koi nayi payment ya refund nahi banega. Purani tafseel audit mein rahegi.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Wapas')),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Haan, tasdeeq hai')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _loading = true);
    try {
      await ref.read(billSyncServiceProvider).acceptCloudCashCorrection(
        operationId: row['id'] as String,
        localTotal: local,
        cloudTotal: cloud,
        cloudVersion: row['cloud_bill_version'] as int,
      );
      if (!mounted) return;
      ref.invalidate(syncStatusProvider);
      showAppMessage(context, 'Cloud ka hisaab mehfooz ho gaya.');
    } catch (_) {
      if (mounted) showAppMessage(context,
        'Hisaab resolve nahi hua. Pehle sync karein ya admin se check karwayein.',
        isError: true);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        await _load(reset: true);
      }
    }
  }

  String _reason(Map<String, Object?> row) {
    final error = row['last_error']?.toString() ?? '';
    if (error.startsWith('PAYLOAD_')) {
      return 'Sync record ki format durust nahi. Admin se rabta karein.';
    }
    if (error.contains('VERSION_CONFLICT')) {
      return 'Record doosri device par badal chuka hai.';
    }
    if (error.contains('BALANCE_CONFLICT')) {
      return 'Baqaya raqam cloud se match nahi karti.';
    }
    if (error.contains('DUPLICATE')) {
      return 'Is jaisa record pehle se mojood hai.';
    }
    if (row['status'] == 'failed') {
      final valid =
          error.length <= 40 &&
          [
            'SERVER_',
            'PAYLOAD_',
            'REQUEST_',
            'RESPONSE_',
          ].any(error.startsWith) &&
          !RegExp(r'[^A-Za-z0-9_]').hasMatch(error);
      final diagnostic = valid ? ' ($error)' : '';
      return 'Sync request fail hui.$diagnostic';
    }
    return 'Record ko admin se check karwayein.';
  }

  String _operationLabel(Object? type) => switch (type) {
    'confirm_bill' => 'Naya bill',
    'correct_bill' => 'Bill ki correction',
    'cancel_bill' => 'Bill cancel',
    'create_return' => 'Maal wapsi',
    'create_expense' => 'Naya kharcha',
    'edit_expense' => 'Kharchay ki correction',
    'create_customer' => 'Naya customer',
    'edit_customer' => 'Customer ki tabdeeli',
    'recover_customer' => 'Customer se wasooli',
    'add_previous_due' => 'Pichla udhar',
    'create_painter' => 'Naya painter',
    'edit_painter' => 'Painter ki tabdeeli',
    'pay_painter' => 'Painter ko payment',
    'create_worker' => 'Naya worker',
    'edit_worker' => 'Worker ki tabdeeli',
    'create_product' => 'Naya product',
    'edit_product' => 'Product ki tabdeeli',
    _ => type?.toString().replaceAll('_', ' ') ?? 'Sync record',
  };

  String? _value(Map<String, Object?> row, String key) {
    final value = row[key]?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  String? _amount(Map<String, Object?> row, String key, String label) {
    final amount = row[key];
    return amount is int ? 'Rs. ${Money.format(amount)} - $label' : null;
  }

  Widget _issueCard(Map<String, Object?> row) {
    final bill = _value(row, 'bill_number');
    final name = _value(row, 'customer_name') ?? _value(row, 'record_name');
    final expense = _value(row, 'expense_description');
    final operation = _operationLabel(row['operation_type']);
    final isConflict = row['status'] == 'conflict';
    final hasCloudBill = isConflict && row['cloud_bill_total'] is int;
    final details = <String?>[
      if (bill != null) operation,
      if (name != null) 'Naam: $name',
      if (expense != null) 'Kharcha: $expense',
      _amount(row, 'record_amount', 'Is device ki raqam'),
      _amount(row, 'bill_total', 'Is device ka bill'),
      _amount(row, 'bill_discount', 'Discount'),
      _amount(row, 'bill_paid', 'Is device par wasooli'),
      _reason(row),
      if (hasCloudBill) ...[
        'Cloud se mili aakhri mehfooz bill ki tafseel:',
        _amount(row, 'cloud_bill_total', 'Cloud ka bill'),
        _amount(row, 'cloud_bill_discount', 'Cloud discount'),
        _amount(row, 'bill_difference', 'Local aur cloud bill ka farq'),
        'Local version: ${row['bill_version']} | Cloud version: ${row['cloud_bill_version']}',
        if (row['cloud_bill_status'] == 'cancelled') 'Cloud par bill cancel hai.',
        'Yeh cloud ka hold par rakha record hai. Asal wasooli ka hisaab check karna baqi hai.',
      ] else if (isConflict && bill != null)
        'Cloud ki raqam abhi available nahi. Admin se bill check karwayein.',
      shopDateTime(row['created_at']?.toString()),
    ].whereType<String>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bill == null ? operation : 'Bill #$bill',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final detail in details)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(detail),
              ),
            if (bill == null && name == null && expense == null)
              Text('Ref: ${row['entity_id']}'),
            if (hasCloudBill &&
                row['operation_type'] == 'correct_bill' &&
                row['last_error'] == 'VERSION_CONFLICT' &&
                row['bill_total'] is int &&
                row['bill_paid'] == row['bill_total'] &&
                row['cloud_bill_status'] == 'confirmed')
              TextButton(
                onPressed: _loading ? null : () => _acceptCloud(row),
                child: const Text('Cloud ka hisaab sahi hai'),
              ),
            if (hasCloudBill &&
                row['operation_type'] == 'correct_bill' &&
                row['last_error'] == 'VERSION_CONFLICT')
              TextButton(
                onPressed: _loading ? null : () => _receiptPreview(row),
                child: const Text('Asal wasooli ka jaiza'),
              ),
            if (isConflict)
              const Text('Agar asal wasooli match nahi karti to admin se check karwayein.'),
            if (!isConflict)
              TextButton(
                onPressed: _loading ? null : () => _retry(row),
                child: const Text('Dobara sync karein'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sync masail')),
    body: SafeArea(
      child: ListView.builder(
        padding: const EdgeInsets.all(AppSpacing.lg),
        itemCount: _rows.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.md),
              child: Text(
                'Local data mehfooz hai. Conflict record ko delete ya overwrite na karein. Admin se rabta karein.',
              ),
            );
          }
          if (index == _rows.length + 1) {
            if (_loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_error) {
              return TextButton(
                onPressed: () => _load(reset: true),
                child: const Text('Dobara koshish karein'),
              );
            }
            if (_rows.isEmpty) {
              return const Center(child: Text('Koi sync masla nahi.'));
            }
            return _more
                ? TextButton(
                    onPressed: _load,
                    child: const Text('Mazeed dekhein'),
                  )
                : TextButton(
                    onPressed: () => _load(reset: true),
                    child: const Text('Dobara load karein'),
                  );
          }
          final row = _rows[index - 1];
          return _issueCard(row);
        },
      ),
    ),
  );
}
