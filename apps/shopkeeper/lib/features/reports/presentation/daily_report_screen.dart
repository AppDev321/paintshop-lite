import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/history_day_summary.dart';
import '../../../core/widgets/history_period_card.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/models/lite_payment.dart';
import '../models/lite_report.dart';
import '../../activation/data/shop_setup_service.dart';
import '../data/report_export.dart';
import 'widgets/lite_report_summary.dart';
import 'widgets/report_period_history.dart';
import 'report_range_details_screen.dart';
import 'widgets/lite_transaction_history.dart';
import 'widgets/transaction_filters.dart';
import 'widgets/transaction_days.dart';
import 'transaction_day_screen.dart';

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
  Future<List<LiteTransactionDay>>? _days;
  Future<HistoryDaySummary>? _period;
  int _reportGeneration = 0;
  bool get _showSales => _method == null && (_type == null || _type == LiteTransactionType.sale);

  String get _start=>_dates.start.isEmpty?'2000-01-01':_dates.start;
  String get _end=>_dates.end.isEmpty?HistoryDates.date(HistoryDates.today()):_dates.end;

  Future<LiteReport> _load()=>ref.read(liteReportsRepositoryProvider).summary(_start,_end);

  Future<List<LiteTransaction>> _loadHistory({int offset=0})=>
      ref.read(liteReportsRepositoryProvider).history(_start,_end,
        type:_type,method:_method,offset:offset,limit:51);

  Future<List<LiteTransactionDay>> _loadDays({String? before}) =>
      ref.read(liteReportsRepositoryProvider).historyDays(
        _start, _end, type: _type, method: _method, before: before,
      );

  void _reload() => setState(() {
    _report = null;
    _reportGeneration++;
    _history = null;
    _days = null;
    _period = null;
  });

  void _resetHistory() {
    _history = null;
    _days = null;
    _period = null;
  }

  Future<void> _openDay(String day) async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionDayScreen(
          day: day,
          type: _type,
          method: _method,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openReport(String start, String end) async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => ReportRangeDetailsScreen(start: start, end: end),
      ),
    );
    if (mounted) _reload();
  }

  Widget _reportBody(LiteReport report) {
    final start = _start, end = _end;
    if (start == end) {
      return ListView(children: [LiteReportSummary(report: report)]);
    }
    return ReportPeriodHistory(
      key: ValueKey(_reportGeneration),
      report: report,
      heading: '${_dates.label} ka kul hisaab',
      load: (before) => ref.read(liteReportsRepositoryProvider)
          .historyDays(start, end, before: before),
      onOpenDay: (day) => _openReport(day, day),
      onOpenPeriod: () => _openReport(start, end),
    );
  }

  Widget _periodCard() => HistoryPeriodCard(
    future: _period ??= ref.read(liteReportsRepositoryProvider)
        .historyPeriod(_start, _end, type: _type, method: _method)
        .then((value) => HistoryDaySummary(
          date: value.date, count: value.count, total: value.total,
          secondary: value.secondary,
          sales: _showSales ? value.sales : null,
          billCount: _showSales ? value.billCount : null,
        )),
    title: '${_dates.label} ka kul hisaab (selected filters)',
    countLabel: 'Kul entries',
    totalLabel: 'Raqam aayi',
    secondaryLabel: 'Raqam gayi',
    totalColor: AppColors.successText,
    secondaryColor: AppColors.errorText,
    onRetry: _reload,
  );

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
    padding:const EdgeInsets.all(AppSpacing.md),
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
        TransactionFilters(
          type: _type,
          method: _method,
          onReset: () => setState(() {
            _type = null;
            _method = null;
            _resetHistory();
          }),
          onTypeChanged: (value) => setState(() {
            _type = value;
            _resetHistory();
          }),
          onMethodChanged: (value) => setState(() {
            _method = value;
            _resetHistory();
          }),
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(
          child: _start == _end
              ? FutureBuilder<List<LiteTransaction>>(
                  future: _history ??= _loadHistory(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return AppErrorState(message: 'Len den load nahi hua.', onRetry: _reload);
                    }
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const AppLoading();
                    }
                    return LiteTransactionHistory(
                      key: ObjectKey(snapshot.data),
                      initial: snapshot.data ?? [],
                      header: _periodCard(),
                      load: (offset) => _loadHistory(offset: offset),
                    );
                  },
                )
              : FutureBuilder<List<LiteTransactionDay>>(
                  future: _days ??= _loadDays(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return AppErrorState(message: 'Len den load nahi hua.', onRetry: _reload);
                    }
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const AppLoading();
                    }
                    return TransactionDays(
                      key: ObjectKey(snapshot.data),
                      initial: snapshot.data ?? [],
                      load: (before) => _loadDays(before: before),
                      onOpen: _openDay,
                      showSales: _showSales,
                      header: _periodCard(),
                    );
                  },
                ),
        ),
      ]else
        Expanded(child:FutureBuilder<LiteReport>(future:_report ??= _load(),builder:(context,snapshot){
          if(snapshot.hasError)return AppErrorState(message:'Report load nahi hui.',onRetry:_reload);
          if(snapshot.connectionState != ConnectionState.done || !snapshot.hasData) {
            return const AppLoading();
          }
          return _reportBody(snapshot.data!);
        })),
    ]),
  );
}
