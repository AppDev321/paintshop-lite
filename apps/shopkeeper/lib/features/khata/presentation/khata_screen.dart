import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/sync/bill_sync_service.dart'
    show syncDataRevisionProvider;
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../models/khata.dart';
import '../controllers/khata_controller.dart';
import 'khata_error.dart';
import 'khata_details_screen.dart';
import 'widgets/khata_people_list.dart';
import 'widgets/khata_person_form.dart';

class KhataScreen extends ConsumerStatefulWidget {
  const KhataScreen({super.key});
  @override
  ConsumerState<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends ConsumerState<KhataScreen> {
  bool _painter = false;
  final _search = TextEditingController();
  Timer? _timer;
  late Future<List<KhataPerson>> _future;
  KhataController get _repo => ref.read(khataControllerProvider);

  @override
  void initState() {
    super.initState();
    _future = _repo.people(false, '');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    final future = _repo.people(_painter, _search.text);
    setState(() {
      _future = future;
    });
  }

  Future<void> _add() async {
    final painter = _painter;
    final input = await showAppBottomSheet<List<String>>(
      context,
      title: painter ? 'Naya Painter' : 'Naya Customer',
      builder: (_) => KhataPersonForm(painter: painter),
    );
    if (input == null || !mounted) {
      return;
    }
    try {
      await _repo.savePerson(painter, input[0], input[1]);
      if (mounted) {
        _reload();
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, khataErrorMessage(error), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(syncDataRevisionProvider, (_, _) => _reload());
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                icon: Icon(LucideIcons.users),
                label: Text('Customers'),
              ),
              ButtonSegment(
                value: true,
                icon: Icon(LucideIcons.paintbrush),
                label: Text('Painters'),
              ),
            ],
            showSelectedIcon: false,
            selected: {_painter},
            onSelectionChanged: (v) {
              _timer?.cancel();
              _painter = v.first;
              _search.clear();
              _reload();
            },
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Naam ya mobile',
            controller: _search,
            prefixIcon: LucideIcons.search,
            onChanged: (_) {
              _timer?.cancel();
              _timer = Timer(const Duration(milliseconds: 250), () {
                if (mounted) {
                  _reload();
                }
              });
            },
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: _painter ? 'Naya Painter' : 'Naya Customer',
            icon: LucideIcons.plus,
            onPressed: _add,
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: FutureBuilder<List<KhataPerson>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const AppLoading();
                }
                if (snapshot.hasError) {
                  return AppErrorState(
                    message: 'Khata load nahi hua.',
                    onRetry: _reload,
                  );
                }
                final people = snapshot.data ?? [];
                if (people.isEmpty) {
                  return const AppEmptyState(message: 'Koi record nahi mila.');
                }
                return KhataPeopleList(
                  key: ObjectKey(people),
                  initial: people,
                  painter: _painter,
                  load: (offset) =>
                      _repo.people(_painter, _search.text, offset: offset),
                  open: (person) async {
                    await Navigator.of(context, rootNavigator: true).push<void>(
                      MaterialPageRoute(
                        builder: (_) => KhataDetailsScreen(
                          painter: _painter,
                          person: person,
                        ),
                      ),
                    );
                    if (mounted) {
                      _reload();
                    }
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
