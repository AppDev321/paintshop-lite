DateTime pakistanDay(DateTime time) {
  final d = time.toUtc().add(const Duration(hours: 5));
  return DateTime.utc(d.year, d.month, d.day);
}

String billingDate(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return 'Not recorded';
  final d = pakistanDay(date);
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

String rupees(Object? amount) =>
    'Rs. ${((amount as num? ?? 0) / 100).toStringAsFixed(2)}';

class SubscriptionSummary {
  SubscriptionSummary(this.shop, this.subscription, this.today);
  final Map<String, dynamic> shop;
  final Map<String, dynamic>? subscription;
  final DateTime today;
  int? get daysRemaining {
    final expiry = DateTime.tryParse(
      subscription?['expires_at']?.toString() ?? '',
    );
    return expiry == null ? null : pakistanDay(expiry).difference(today).inDays;
  }

  String get status {
    if (shop['status'] != 'active') return 'Suspended';
    final days = daysRemaining;
    if (days == null) return 'No subscription';
    if (days <= -7) return 'Expired';
    if (days < 0) return 'Grace period';
    if (days == 0) return 'Due today';
    if (days <= 7) return 'Expiring soon';
    return 'Active';
  }
}

List<SubscriptionSummary> summarize(
  List<Map<String, dynamic>> shops,
  List<Map<String, dynamic>> subscriptions,
  DateTime now,
) {
  final latest = <String, Map<String, dynamic>>{};
  for (final row in subscriptions) {
    if (row['status'] != 'active') continue;
    final id = row['shop_id'].toString();
    final expiry = DateTime.tryParse(row['expires_at'].toString());
    if (expiry == null) continue;
    final previous = latest[id];
    if (previous == null ||
        expiry.isAfter(DateTime.parse(previous['expires_at'].toString()))) {
      latest[id] = row;
    }
  }
  final result = shops
      .map((s) => SubscriptionSummary(s, latest[s['id']], pakistanDay(now)))
      .toList();
  result.sort(
    (a, b) =>
        (a.daysRemaining ?? -999999).compareTo(b.daysRemaining ?? -999999),
  );
  return result;
}
