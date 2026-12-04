import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/app_amount_row.dart';
import '../../models/khata.dart';

class KhataTotals extends StatelessWidget {
  const KhataTotals({super.key,required this.person,required this.painter});
  final KhataPerson person;
  final bool painter;

  @override
  Widget build(BuildContext context)=>Column(children:[
    if(painter) ...[
      AppAmountRow(label:'Kul commission',amount:person.earned),
      AppAmountRow(label:'Ada kiya',amount:person.paid),
      const Divider(),
    ],
    AppAmountRow(label:painter?'Baqi commission':'Baqi udhar',
      amount:person.balance,strong:true,color:Theme.of(context).colorScheme.primary),
  ]);
}
