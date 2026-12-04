DateTime pakistanDay(DateTime time) {
  final d = time.toUtc().add(const Duration(hours: 5));
  return DateTime.utc(d.year, d.month, d.day);
}

String billingDate(Object? value) {
  final raw = value?.toString() ?? '';
  final date = DateTime.tryParse(raw);
  if (date == null) return 'Not recorded';
  final d = raw.length == 10 ? date : pakistanDay(date);
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

String rupees(Object? amount) {
  final paisa = (amount as num?)?.toInt() ?? 0;
  final magnitude = paisa.abs();
  final fraction = (magnitude % 100).toString().padLeft(2, '0');
  return 'Rs. ${paisa < 0 ? '-' : ''}${magnitude ~/ 100}.$fraction';
}

class SubscriptionSummary {
  SubscriptionSummary(this.shop, this.subscription, this.today);
  final Map<String, dynamic> shop;
  final Map<String, dynamic>? subscription;
  final DateTime today;
  bool get isLifetime => subscription?['plan_type'] == 'lifetime';
  int? get daysRemaining {
    if (isLifetime) return null;
    final expiry = DateTime.tryParse(
      subscription?['expires_at']?.toString() ?? '',
    );
    return expiry == null ? null : pakistanDay(expiry).difference(today).inDays;
  }

  String get status {
    if (shop['status'] != 'active') return 'Suspended';
    if (isLifetime) return 'Lifetime';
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
    final previous = latest[id];
    if (previous == null) {
      latest[id] = row;
      continue;
    }
    final dateOrder = DateTime.parse(row['created_at'].toString())
        .compareTo(DateTime.parse(previous['created_at'].toString()));
    if (dateOrder > 0 ||
        (dateOrder == 0 &&
            row['id'].toString().compareTo(previous['id'].toString()) > 0)) {
      latest[id] = row;
    }
  }
  final result = shops
      .map((s) => SubscriptionSummary(s, latest[s['id']], pakistanDay(now)))
      .toList();
  result.sort(
    (a, b) => (a.daysRemaining ?? (a.isLifetime ? 999999 : -999999)).compareTo(
      b.daysRemaining ?? (b.isLifetime ? 999999 : -999999),
    ),
  );
  return result;
}
