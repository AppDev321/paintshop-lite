import '../../models/lite_report.dart';

String liteTransactionLabel(LiteTransactionType type) => switch (type) {
  LiteTransactionType.sale => 'Sale',
  LiteTransactionType.billPayment => 'Bill payment',
  LiteTransactionType.recovery => 'Wasooli',
  LiteTransactionType.previousDue => 'Purana udhar',
  LiteTransactionType.commission => 'Commission',
  LiteTransactionType.painterPayment => 'Painter payment',
  LiteTransactionType.expense => 'Kharcha',
  LiteTransactionType.returned => 'Maal wapsi',
  LiteTransactionType.refund => 'Refund',
};

