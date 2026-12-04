import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../controllers/dashboard_controller.dart';

class DashboardSummary extends StatelessWidget {
  const DashboardSummary({super.key,required this.data,required this.onDetails});
  final DashboardData data;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context);
    final colors=theme.colorScheme;
    final r=data.report;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(data.shopName,style:theme.textTheme.titleMedium),
      const SizedBox(height:AppSpacing.xs),
      Text(MaterialLocalizations.of(context).formatFullDate(DateTime.parse(data.date)),
        style:theme.textTheme.bodySmall),
      const SizedBox(height:AppSpacing.md),
      Card(margin:EdgeInsets.zero,child:Padding(
        padding:const EdgeInsets.all(AppSpacing.md),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Aaj ki sale',style:theme.textTheme.titleMedium),
          const SizedBox(height:AppSpacing.md),
          ReportMetrics(items:[
            ReportMetric('Kul sale',r.sales),
            ReportMetric('Kul bills',r.billCount,isCount:true),
            ReportMetric('Naya udhar',r.newDue,color:colors.error),
            ReportMetric('Udhar ki wasooli',r.recovery,color:colors.primary),
            ReportMetric('Kharchay',r.expenses,color:colors.error),
            ReportMetric('Maal wapsi',r.returns),
          ]),
          if(r.correctionAdjustment!=0) ...[
            const SizedBox(height:AppSpacing.sm),
            AppAmountRow(label:'Sale correction (+/-)',amount:r.correctionAdjustment),
            Text('Kul sale mein correction ka farq shamil hai.',style:theme.textTheme.bodySmall),
          ],
        ]),
      )),
      const SizedBox(height:AppSpacing.md),
      Card(margin:EdgeInsets.zero,child:Padding(
        padding:const EdgeInsets.all(AppSpacing.md),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Aaj ka len den',style:theme.textTheme.titleMedium),
          const SizedBox(height:AppSpacing.sm),
          AppAmountRow(label:'Cash wasool',amount:r.cashReceived),
          AppAmountRow(label:'Online wasool',amount:r.onlineReceived),
          AppAmountRow(label:'Kul wasool',amount:r.received,strong:true,color:colors.primary),
          const Divider(),
          AppAmountRow(label:'Kharchay',amount:r.expenses),
          AppAmountRow(label:'Painter payment',amount:r.commissionPaid),
          AppAmountRow(label:'Refunds',amount:r.refunds),
          AppAmountRow(label:'Kul adaigi',amount:r.paid,strong:true,color:colors.error),
          const SizedBox(height:AppSpacing.md),
          AppButton(label:'Mukammal hisaab dekhein',icon:LucideIcons.calendarDays,
            style:AppButtonStyle.secondary,fullWidth:true,onPressed:onDetails),
        ]),
      )),
    ]);
  }
}
