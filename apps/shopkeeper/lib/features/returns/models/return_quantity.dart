String formatReturnQuantity(int value) {
  if (value % 1000 == 0) {
    return '${value ~/ 1000}';
  }
  return '${value ~/ 1000}.${(value % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
}
