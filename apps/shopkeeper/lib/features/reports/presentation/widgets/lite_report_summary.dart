import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../models/lite_report.dart';

class LiteReportSummary extends StatelessWidget {
  const LiteReportSummary({super.key,required this.report});
  final LiteReport report;

  @override
  Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    final r=report;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _section(context,'Sales',[
        Text('Kul bills: ${r.billCount}'),
        if(r.correctionAdjustment!=0) ...[
          AppAmountRow(label:'Original sales',amount:r.originalSales),
          AppAmountRow(label:'Sale correction (+/-)',amount:r.correctionAdjustment),
        ],
        AppAmountRow(label:'Kul sale',amount:r.sales,strong:true),
        AppAmountRow(label:'Maal wapsi',amount:r.returns),
        if(r.returnDeduction>0) AppAmountRow(label:'Refund mein katoti',amount:r.returnDeduction),
        AppAmountRow(label:'Wapsi ke baad sale',amount:r.netSales),
        AppAmountRow(label:'Naya udhar',amount:r.newDue),
        AppAmountRow(label:'Purana udhar darj',amount:r.previousDueAdded),
        AppAmountRow(label:'Udhar mein wapsi adjust',amount:r.returnCredit),
      ]),
      _section(context,'Raqam aayi',[
        AppAmountRow(label:'Bill payments',amount:r.billReceived),
        AppAmountRow(label:'Udhar ki wasooli',amount:r.recovery),
        AppAmountRow(label:'Cash',amount:r.cashReceived),
        AppAmountRow(label:'Online',amount:r.onlineReceived),
        AppAmountRow(label:'Kul wasool',amount:r.received,strong:true,color:colors.primary),
      ]),
      _section(context,'Raqam gayi',[
        AppAmountRow(label:'Kharchay',amount:r.expenses),
        AppAmountRow(label:'Painter payments',amount:r.commissionPaid),
        AppAmountRow(label:'Refunds',amount:r.refunds),
        AppAmountRow(label:'Cash',amount:r.cashPaid),
        AppAmountRow(label:'Online',amount:r.onlinePaid),
        AppAmountRow(label:'Kul adaigi',amount:r.paid,strong:true,color:colors.error),
      ]),
      _section(context,'Commission',[
        AppAmountRow(label:'Commission bani',amount:r.commissionEarned),
        AppAmountRow(label:'Commission ada ki',amount:r.commissionPaid),
      ]),
      _section(context,'Len den ka farq',[
        AppAmountRow(label:'Wasool minus adaigi',amount:r.netMoneyMovement,strong:true),
        const Text('Yeh munafa ya shop ki mojooda raqam nahi hai.'),
      ]),
    ]);
  }

  Widget _section(BuildContext context,String title,List<Widget> children)=>Card(
    margin:const EdgeInsets.only(bottom:AppSpacing.md),
    child:Padding(padding:const EdgeInsets.all(AppSpacing.md),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(title,style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:AppSpacing.sm),
        ...children,
      ])),
  );
}
