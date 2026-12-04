import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/sync/bill_sync_service.dart'
    show syncDataRevisionProvider;
import '../../subscription/data/license_write_guard.dart';
import '../data/products_repository.dart';
import '../models/product_item.dart';

final productsSearchProvider =
    NotifierProvider.autoDispose<ProductsSearch, String>(ProductsSearch.new);

class ProductsSearch extends Notifier<String> {
  @override
  String build() => '';

  void update(String value) => state = value;
}

final productsControllerProvider =
    AsyncNotifierProvider.autoDispose<ProductsController, List<ProductItem>>(
      ProductsController.new,
    );

class ProductsController extends AsyncNotifier<List<ProductItem>> {
  ProductsRepository get _repository => ref.read(productsRepositoryProvider);

  @override
  Future<List<ProductItem>> build() {
    ref.watch(syncDataRevisionProvider);
    return _repository.search(ref.watch(productsSearchProvider));
  }

  Future<List<ProductItem>> next(String query, int offset) =>
      _repository.search(query, offset: offset);

  Future<void> save(ProductInput input, {String? id}) async {
    await _repository.save(input, id: id);
    if (ref.mounted) {
      ref.invalidateSelf();
    }
  }

  static String errorMessage(Object error) => switch (error) {
    LicenseWriteDenied e => e.message,
    FormatException e => e.message,
    StateError e => e.message.toString(),
    _ => 'Maal save nahi ho saka (${error.runtimeType}).',
  };
}
