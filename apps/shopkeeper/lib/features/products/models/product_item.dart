class ProductItem {
  const ProductItem({
    required this.id,
    required this.name,
    required this.unit,
    required this.rate,
    required this.active,
    this.brand = '',
    this.category = '',
    this.size = '',
    this.color = '',
    this.grade = '',
  });

  final String id;
  final String name;
  final String unit;
  final int? rate;
  final bool active;
  final String brand;
  final String category;
  final String size;
  final String color;
  final String grade;

  String get details => [
    brand,
    size,
    color,
    grade,
    unit,
  ].where((value) => value.isNotEmpty).join(' · ');
}

class ProductInput {
  const ProductInput({
    required this.name,
    required this.unit,
    required this.rate,
    this.brand = '',
    this.category = '',
    this.size = '',
    this.color = '',
    this.grade = '',
    this.active = true,
  });

  final String name;
  final String unit;
  final int? rate;
  final String brand;
  final String category;
  final String size;
  final String color;
  final String grade;
  final bool active;
}
