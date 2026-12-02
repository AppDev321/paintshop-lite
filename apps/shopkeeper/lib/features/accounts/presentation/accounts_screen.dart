import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../subscription/data/license_write_guard.dart';
import '../../../core/theme/app_colors.dart';

import '../../../core/widgets/app_widgets.dart';
import '../../../core/theme/app_spacing.dart';
import '../data/accounts_service.dart';

class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});
  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  late Future<List<QueryRow>> _rows;
  bool _busy=false;
  AccountsService get service => ref.read(accountsServiceProvider);

  @override
  void initState() {
    super.initState();
    _rows=service.list();
  }

  void _refresh() {
    final future = service.list();
    setState(() {
      _rows = future;
    });
  }

  Future<void> _run(Future<void> Function() action, {
    String success = 'Record save ho gaya.',
  }) async {
    if (_busy) return;
    setState(() { _busy = true; });
    try {
      await runAppProgress<bool>(context, message: 'Save ho raha hai...', action: () async {
        await action();
        return true;
      });
      if (!mounted) return;
      _refresh();
      showAppMessage(context, success, type: AppMessageType.success);
    } catch (error) {
      if (!mounted) return;
      final message = switch (error) {
        LicenseWriteDenied e => e.message,
        FormatException e => e.message,
        StateError e => e.message.toString(),
        _ => 'Record save nahi ho saka. Dobara koshish karein.',
      };
      showAppMessage(context, message, type: AppMessageType.error);
    } finally {
      if (mounted) setState(() { _busy = false; });
    }
  }

  Future<void> _add() async {
    final result=await showModalBottomSheet<Map<String,String>>(context:context,isScrollControlled:true,
      builder:(_)=>const _AccountForm());
    if(result==null || !mounted) return;
    await _run(()=>service.add(result['name']!,result['category']!,AccountsService.parseMoney(result['amount']!)));
  }

  Future<void> _transfer(List<QueryRow> rows) async {
    final choices=rows.where((r)=>r.read<int>('is_active')==1 && r.read<String>('account_category')!='personal').toList();
    if (choices.length < 2) {
      showAppMessage(context, 'Transfer ke liye kam az kam do accounts chahiye.', type: AppMessageType.warning);
      return;
    }
    final result=await showModalBottomSheet<Map<String,String>>(context:context,isScrollControlled:true,
      builder:(_)=>_TransferForm(rows:choices));
    if(result==null || !mounted) return;
    await _run(()=>service.transfer(result['from']!,result['to']!,AccountsService.parseMoney(result['amount']!),result['notes']!,allowNegative:result['negative']=='yes'));
  }

  Future<void> _history(QueryRow account) async {
    final future=service.history(account.read<String>('id'));
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(context)=>SafeArea(
      child:SizedBox(height:MediaQuery.sizeOf(context).height*.7,child:Column(children:[
        Padding(padding:const EdgeInsets.all(16),child:Text(account.read<String>('name'),style:Theme.of(context).textTheme.titleLarge)),
        Expanded(child:FutureBuilder<List<QueryRow>>(future:future,builder:(context,snapshot){
          if(snapshot.hasError) return const AppErrorState(message: 'Hisaab load nahi hua.');
          if(!snapshot.hasData) return const AppLoading();
          final rows=snapshot.data!;
          if(rows.isEmpty) return const Center(child:Text('Abhi koi entry nahi hai.'));
          return ListView.builder(itemCount:rows.length,itemBuilder:(context,i){
            final row=rows[i];
            return ListTile(title:Text(row.read<String>('description')),subtitle:Text(row.read<String>('business_date')),
              trailing:Text('Rs. ${AccountsService.money(row.read<int>('debit_amount')-row.read<int>('credit_amount'))}'));
          });
        }))
      ]))));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<QueryRow>>(future:_rows,builder:(context,snapshot){
    if(snapshot.hasError) return AppErrorState(message: 'Accounts load nahi huay.', onRetry: _refresh);
    if(!snapshot.hasData) return const Center(child:CircularProgressIndicator());
    final rows=snapshot.data!;
    return ListView(padding:const EdgeInsets.all(AppSpacing.lg),children:[
      Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children:[
        FilledButton(onPressed:_busy?null:()=>_run(service.initializeCashAccounts),child:const Text('Cash Accounts Tayyar Karein')),
        OutlinedButton(onPressed:_busy?null:_add,child:const Text('Naya Account')),
        OutlinedButton(onPressed:_busy?null:()=>_transfer(rows),child:const Text('Raqam Transfer')),
      ]),
      const SizedBox(height: AppSpacing.lg),
      for(final row in rows) Padding(padding: const EdgeInsets.only(bottom: AppSpacing.sm), child: Card(child:ListTile(
        title:Text(row.read<String>('name')),
        subtitle:Text(row.read<int>('is_active')==1?'Active':'Band', style: TextStyle(color: row.read<int>('is_active')==1 ? AppColors.success : AppColors.textSecondary)),
        trailing:Text('Rs. ${AccountsService.money(row.read<int>('balance'))}', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: row.read<int>('balance') < 0 ? AppColors.error : AppColors.textPrimary)),
        onTap:_busy ? null : ()=>_history(row),
        onLongPress:_busy || row.read<int>('is_active')!=1 || !['bank','wallet'].contains(row.read<String>('account_category'))?null:() async {
          final yes=await showAppConfirmation(context, title: 'Account band karein?', message: 'Sirf zero balance wala account band ho sakta hai.', destructive: true);
          if(yes==true && mounted) await _run(()=>service.deactivate(row.read<String>('id')));
        },
      ))),
    ]);
  });
}

class _AccountForm extends StatefulWidget {
  const _AccountForm();
  @override
  State<_AccountForm> createState()=>_AccountFormState();
}
class _AccountFormState extends State<_AccountForm> {
  final name=TextEditingController();
  final amount=TextEditingController(text:'0');
  String category='bank';
  @override
  void dispose(){name.dispose();amount.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>SafeArea(child:Padding(
    padding:EdgeInsets.fromLTRB(16,16,16,16+MediaQuery.viewInsetsOf(context).bottom),
    child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Naya Account', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: AppSpacing.lg),
      AppTextField(controller: name, label: 'Account ka naam'),
      const SizedBox(height: AppSpacing.md),
      AppSelectionField(label: 'Account ki qisam', value: category, options: const [
        AppSelectionOption('bank', 'Bank'),
        AppSelectionOption('wallet', 'JazzCash / Easypaisa'),
      ], onChanged: (value) => setState(() => category = value)),
      const SizedBox(height: AppSpacing.md),
      AppTextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal:true), label: 'Shuru ki raqam'),
      const SizedBox(height: AppSpacing.lg),
      FilledButton(onPressed:()=>Navigator.pop(context,{'name':name.text,'category':category,'amount':amount.text}),child:const Text('Save Karein'))
    ]))));
}
class _TransferForm extends StatefulWidget {
  const _TransferForm({required this.rows});
  final List<QueryRow> rows;
  @override
  State<_TransferForm> createState()=>_TransferFormState();
}
class _TransferFormState extends State<_TransferForm> {
  String? from;
  String? to;
  final amount=TextEditingController();
  final notes=TextEditingController();
  bool negative=false;
  @override
  void dispose(){amount.dispose();notes.dispose();super.dispose();}
  List<AppSelectionOption> get items => widget.rows.map((r) => AppSelectionOption(r.read<String>('id'), r.read<String>('name'), subtitle: 'Rs. ${AccountsService.money(r.read<int>('balance'))}')).toList();
  @override
  Widget build(BuildContext context)=>SafeArea(child:Padding(
    padding:EdgeInsets.fromLTRB(16,16,16,16+MediaQuery.viewInsetsOf(context).bottom),
    child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Raqam Transfer', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: AppSpacing.lg),
      AppSelectionField(label: 'Kis account se', value: from, options: items.where((item) => item.value != to).toList(), onChanged: (value) => setState(() => from = value)),
      const SizedBox(height: AppSpacing.md),
      AppSelectionField(label: 'Kis account mein', value: to, options: items.where((item) => item.value != from).toList(), onChanged: (value) => setState(() => to = value)),
      const SizedBox(height: AppSpacing.md),
      AppTextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal:true), label: 'Raqam'),
      const SizedBox(height: AppSpacing.md),
      AppTextField(controller: notes, label: 'Note (optional)'),
      const SizedBox(height: AppSpacing.sm),
      CheckboxListTile(value:negative,onChanged:(v)=>setState(()=>negative=v??false),title:const Text('Kam balance ho to bhi transfer karein')),
      const SizedBox(height: AppSpacing.md),
      FilledButton(onPressed:from==null||to==null||from==to?null:()=>Navigator.pop(context,{'from':from!,'to':to!,'amount':amount.text,'notes':notes.text,'negative':negative?'yes':'no'}),child:const Text('Transfer Karein'))
    ]))));
}
