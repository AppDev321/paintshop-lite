class Money {
  Money._();

  static int parse(String input) {
    final value = input.trim();
    if (value.contains(',')) {
      if (!RegExp(r'^\d{1,3}(,\d{3})+(\.\d{1,2})?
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
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',',
    );
    final fraction = amount % 100;
    return '${value < 0 ? '-' : ''}$grouped'
        '${fraction == 0 ? '' : '.${fraction.toString().padLeft(2, '0')}'}';
  }
}
