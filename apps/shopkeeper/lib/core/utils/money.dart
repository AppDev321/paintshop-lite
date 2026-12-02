class Money {
  Money._();

  static int parse(String input) {
    var value = input.trim();
    if (value.contains(',')) {
      if (!RegExp(r'^\d{1,3}(,\d{3})+(\.\d{1,2})?$').hasMatch(value)) {
        throw const FormatException('Sahi raqam likhein.');
      }
      value = value.replaceAll(',', '');
    }
    if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(value)) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final parts = value.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  }

  static String format(int value) {
    final amount = value.abs();
    final digits = (amount ~/ 100).toString();
    final grouped = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final sign = value < 0 ? '-' : '';
    final fraction = amount % 100;
    if (fraction == 0) {
      return '$sign$grouped';
    }
    final decimals = fraction.toString().padLeft(2, '0');
    return '$sign$grouped.$decimals';
  }
}
