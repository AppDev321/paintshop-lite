import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../database/database_provider.dart';
import '../../features/activation/data/shop_setup_service.dart';
import '../theme/app_spacing.dart';
import '../widgets/app_feedback.dart';
import 'bill_sync_service.dart';
import 'sync_status_provider.dart';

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
      final details = await ref.read(shopSetupProvider).details();
      if (!mounted) return;
      final rows = await ref.read(databaseProvider).customSelect(
        "SELECT o.id,o.operation_type,o.entity_id,o.status,o.last_error,o.attempt_count,o.created_at FROM sync_outbox o WHERE o.shop_id=? AND o.status IN ('failed','conflict') ORDER BY o.rowid LIMIT 30 OFFSET ?",
        variables: [Variable(details.shopId), Variable(_rows.length)],
      ).get();
      if (!mounted) return;
      setState(() {
        _rows.addAll(rows.map((r) => r.data));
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
      final details = await ref.read(shopSetupProvider).details();
      if (!mounted) return;
      final db = ref.read(databaseProvider);
      await db.customStatement(
        "UPDATE sync_outbox SET next_retry_at=NULL WHERE shop_id=? AND id=? AND status='failed'",
        [details.shopId,row['id']],
      );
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

  String _reason(Map<String, Object?> row) {
    final error = row['last_error']?.toString() ?? '';
    if (error.contains('VERSION_CONFLICT')) return 'Record doosri device par badal chuka hai.';
    if (error.contains('BALANCE_CONFLICT')) return 'Baqaya raqam cloud se match nahi karti.';
    if (error.contains('DUPLICATE')) return 'Is jaisa record pehle se mojood hai.';
    if (row['status'] == 'failed') {
      final diagnostic = RegExp(r'^(SERVER|PAYLOAD|REQUEST|RESPONSE)_[A-Za-z0-9_]{1,30}
    return 'Record ko admin se check karwayein.';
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
              child: Text('Local data mehfooz hai. Conflict record ko delete ya overwrite na karein. Admin se rabta karein.'),
            );
          }
          if (index == _rows.length + 1) {
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (_error) return TextButton(onPressed: () => _load(reset: true), child: const Text('Dobara koshish karein'));
            if (_rows.isEmpty) return const Center(child: Text('Koi sync masla nahi.'));
            return _more
              ? TextButton(onPressed: _load, child: const Text('Mazeed dekhein'))
              : TextButton(onPressed: () => _load(reset: true), child: const Text('Dobara load karein'));
          }
          final row = _rows[index - 1];
          return Card(
            child: ListTile(
              title: Text(row['operation_type'].toString().replaceAll('_', ' ')),
              subtitle: Text("${_reason(row)}\n${row['created_at']}\nRef: ${row['entity_id']}"),
              isThreeLine: true,
              trailing: row['status'] == 'failed'
                ? TextButton(onPressed: _loading ? null : () => _retry(row), child: const Text('Retry'))
                : null,
            ),
          );
        },
      ),
    ),
  );
}
)
          .hasMatch(error) ? ' ($error)' : '';
      return 'Sync request fail hui.$diagnostic';
    }
    return 'Record ko admin se check karwayein.';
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
              child: Text('Local data mehfooz hai. Conflict record ko delete ya overwrite na karein. Admin se rabta karein.'),
            );
          }
          if (index == _rows.length + 1) {
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (_error) return TextButton(onPressed: () => _load(reset: true), child: const Text('Dobara koshish karein'));
            if (_rows.isEmpty) return const Center(child: Text('Koi sync masla nahi.'));
            return _more
              ? TextButton(onPressed: _load, child: const Text('Mazeed dekhein'))
              : TextButton(onPressed: () => _load(reset: true), child: const Text('Dobara load karein'));
          }
          final row = _rows[index - 1];
          return Card(
            child: ListTile(
              title: Text(row['operation_type'].toString().replaceAll('_', ' ')),
              subtitle: Text("${_reason(row)}\n${row['created_at']}\nRef: ${row['entity_id']}"),
              isThreeLine: true,
              trailing: row['status'] == 'failed'
                ? TextButton(onPressed: _loading ? null : () => _retry(row), child: const Text('Retry'))
                : null,
            ),
          );
        },
      ),
    ),
  );
}
