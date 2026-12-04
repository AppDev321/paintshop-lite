import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/models/lite_payment.dart';
import '../models/lite_report.dart';
import '../../activation/data/shop_setup_service.dart';
import '../data/report_export.dart';
import 'widgets/lite_report_summary.dart';
import 'widgets/lite_transaction_history.dart';

class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key,this.history=false});
  final bool history;

  @override
  ConsumerState<DailyReportScreen> createState()=>_DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  late HistoryDates _dates=HistoryDates.period(widget.history?'Kal':'Aaj');
  bool _showHistory=false;
  bool _exporting=false;
  LiteTransactionType? _type;
  PaymentMethod? _method;
  Future<LiteReport>? _report;
  Future<List<LiteTransaction>>? _history;

  String get _start=>_dates.start.isEmpty?'2000-01-01':_dates.start;
  String get _end=>_dates.end.isEmpty?HistoryDates.date(HistoryDates.today()):_dates.end;

  Future<LiteReport> _load()=>ref.read(liteReportsRepositoryProvider).summary(_start,_end);

  Future<List<LiteTransaction>> _loadHistory({int offset=0})=>
      ref.read(liteReportsRepositoryProvider).history(_start,_end,
        type:_type,method:_method,offset:offset);

  void _reload()=>setState((){
    _report = null;
    _history = null;
  });

  Future<void> _export(String action) async {
    if (_exporting) return;
    final start=_start, end=_end;
    final reportFuture = _report ??= _load();
    final setup=ref.read(shopSetupProvider);
    setState(()=>_exporting=true);
    try {
      final report=await reportFuture;
      final shop=await setup.details();
      if(!mounted)return;
      final saved=await ReportExport.run(
        report,shopName:shop.shopName,start:start,end:end,action:action,
      );
      if(mounted && saved)showAppMessage(context,'Report PDF save ho gayi.');
    }catch(error){
      if(mounted)showAppMessage(context,
        'Report export nahi hui. (${error.runtimeType})',isError:true);
    }finally{
      if(mounted)setState(()=>_exporting=false);
    }
  }

  @override
  Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.all(AppSpacing.lg),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text('Karobar ka hisaab',style:Theme.of(context).textTheme.titleLarge)),
        IconButton(tooltip:'Dobara load karein',icon:const Icon(LucideIcons.refreshCw),onPressed:_reload),
      ]),
      AppHistoryDates(value:_dates,onChanged:(value){
        _dates=value;
        _reload();
      }),
      const SizedBox(height:AppSpacing.md),
      SegmentedButton<bool>(segments:const[
        ButtonSegment(value:false,label:Text('Report'),icon:Icon(LucideIcons.chartColumn)),
        ButtonSegment(value:true,label:Text('Len den'),icon:Icon(LucideIcons.history)),
      ],selected:{_showHistory},showSelectedIcon:false,
        onSelectionChanged:(value)=>setState(()=>_showHistory=value.first)),
      const SizedBox(height:AppSpacing.md),
      if(!_showHistory) ...[
        Align(
          alignment:Alignment.centerRight,
          child:PopupMenuButton<String>(
            enabled:!_exporting,
            tooltip:'Report PDF, print aur share',
            onSelected:_export,
            itemBuilder:(context)=>const [
              PopupMenuItem(value:'save',child:Text('PDF save karein')),
              PopupMenuItem(value:'print',child:Text('Print karein')),
              PopupMenuItem(value:'share',child:Text('PDF share karein')),
            ],
            child:Padding(
              padding:const EdgeInsets.all(AppSpacing.sm),
              child:Row(mainAxisSize:MainAxisSize.min,children:[
                Icon(LucideIcons.download,color:Theme.of(context).colorScheme.primary),
                const SizedBox(width:AppSpacing.sm),
                Text(_exporting?'Report tayyar ho rahi hai...':'PDF / Print / Share'),
              ]),
            ),
          ),
        ),
        const SizedBox(height:AppSpacing.sm),
      ],
      if(_showHistory) ...[
        LayoutBuilder(builder: (context, constraints) {
          final stacked = constraints.maxWidth <
              320 * MediaQuery.textScalerOf(context).scale(14) / 14;
          final width = stacked ? constraints.maxWidth :
              (constraints.maxWidth - AppSpacing.sm) / 2;
          return Wrap(spacing:AppSpacing.sm,runSpacing:AppSpacing.sm,children:[
          SizedBox(width: width, child: DropdownButton<LiteTransactionType>(
            isExpanded: true,
            value:_type,hint:const Text('Sab qisam'),
            items:[
              const DropdownMenuItem<LiteTransactionType>(value:null,child:Text('Sab qisam')),
              for(final type in LiteTransactionType.values)
                DropdownMenuItem(value:type,child:Text(liteTransactionLabel(type))),
            ],
            onChanged:(value)=>setState((){
              _type=value;
              _history=_loadHistory();
            }),
          )),
          SizedBox(width: width, child: DropdownButton<PaymentMethod>(
            isExpanded: true,
            value:_method,hint:const Text('Sab payments'),
            items:const[
              DropdownMenuItem<PaymentMethod>(value:null,child:Text('Sab payments')),
              DropdownMenuItem(value:PaymentMethod.cash,child:Text('Cash')),
              DropdownMenuItem(value:PaymentMethod.online,child:Text('Online')),
            ],
            onChanged:(value)=>setState((){
              _method=value;
              _history=_loadHistory();
            }),
          )),
        ]);
        }),
        Expanded(child:FutureBuilder<List<LiteTransaction>>(future:_history ??= _loadHistory(),builder:(context,snapshot){
          if(snapshot.hasError)return AppErrorState(message:'Len den load nahi hua.',onRetry:_reload);
          if(snapshot.connectionState!=ConnectionState.done)return const AppLoading();
          return LiteTransactionHistory(key:ObjectKey(snapshot.data),
            initial:snapshot.data??[],load:(offset)=>_loadHistory(offset:offset));
        })),
      ]else
        Expanded(child:FutureBuilder<LiteReport>(future:_report ??= _load(),builder:(context,snapshot){
          if(snapshot.hasError)return AppErrorState(message:'Report load nahi hui.',onRetry:_reload);
          if(!snapshot.hasData)return const AppLoading();
          return ListView(children:[LiteReportSummary(report:snapshot.data!)]);
        })),
    ]),
  );
}
