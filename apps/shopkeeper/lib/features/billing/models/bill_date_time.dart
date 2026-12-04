import '../../../core/utils/shop_date_time.dart';
import 'bill.dart';

String billDateTime(BillSummary bill) => shopDateTime(
  bill.confirmedAt?.toIso8601String(),
  businessDate: bill.date,
);
