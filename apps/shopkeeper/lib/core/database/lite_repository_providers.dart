import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/activation/data/shop_setup_service.dart';
import '../../features/subscription/data/license_write_guard.dart';
import '../../features/billing/data/lite_billing_repository.dart';
import '../../features/khata/data/lite_khata_repository.dart';
import '../../features/returns/data/lite_returns_repository.dart';
import '../../features/expenses/data/lite_expenses_repository.dart';
import '../../features/reports/data/lite_reports_repository.dart';
import 'database_provider.dart';

final liteBillingRepositoryProvider = Provider<LiteBillingRepository>((ref) =>
    LiteBillingRepository(ref.watch(databaseProvider), ref.watch(shopSetupProvider),
      ref.watch(licenseWriteGuardProvider)));

final liteKhataRepositoryProvider = Provider<LiteKhataRepository>((ref) =>
    LiteKhataRepository(ref.watch(databaseProvider), ref.watch(shopSetupProvider),
      ref.watch(licenseWriteGuardProvider)));

final liteReturnsRepositoryProvider = Provider<LiteReturnsRepository>((ref) =>
    LiteReturnsRepository(ref.watch(databaseProvider), ref.watch(shopSetupProvider),
      ref.watch(licenseWriteGuardProvider)));

final liteExpensesRepositoryProvider = Provider<LiteExpensesRepository>((ref) =>
    LiteExpensesRepository(ref.watch(databaseProvider), ref.watch(shopSetupProvider),
      ref.watch(licenseWriteGuardProvider)));

final liteReportsRepositoryProvider = Provider<LiteReportsRepository>((ref) =>
    LiteReportsRepository(ref.watch(databaseProvider), ref.watch(shopSetupProvider)));
