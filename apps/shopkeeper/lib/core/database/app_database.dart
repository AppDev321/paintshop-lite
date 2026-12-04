import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

@DriftDatabase(include: {'tables/schema.drift'})
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(
          name: 'paint_shop_lite',
          native: const DriftNativeOptions(shareAcrossIsolates: true),
        ));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _ensureAuditAction();
      for (final statement in [..._indexes, ..._reportIndexes]) {
        await customStatement(statement);
      }
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await transaction(_ensureAuditAction);
      }
      if (from < 3) {
        for (final statement in _reportIndexes) {
          await customStatement(statement);
        }
      }
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _ensureAuditAction() async {
    final columns = await customSelect('PRAGMA table_info(audit_history)')
        .get();
    if (columns.any((column) => column.read<String>('name') == 'action')) {
      return;
    }
    await customStatement(
      "ALTER TABLE audit_history ADD COLUMN action TEXT NOT NULL "
      "DEFAULT 'legacy' CHECK (trim(action) <> '')",
    );
  }
}

const _indexes = <String>[
  "CREATE UNIQUE INDEX idx_workers_unique_owner ON workers(shop_id) WHERE role = 'owner';",
  "CREATE INDEX idx_workers_shop_status ON workers(shop_id,status);",
  "CREATE INDEX idx_shop_devices_shop ON shop_devices(shop_id,status);",
  "CREATE INDEX idx_shop_subscriptions_shop ON shop_subscriptions(shop_id,expires_at DESC);",
  "CREATE INDEX idx_product_categories_4 ON product_categories (shop_id);",
  "CREATE UNIQUE INDEX idx_product_categories_5 ON product_categories (shop_id, lower(trim(name)));",
  "CREATE INDEX idx_product_brands_6 ON product_brands (shop_id);",
  "CREATE UNIQUE INDEX idx_product_brands_7 ON product_brands (shop_id, lower(trim(name)));",
  "CREATE INDEX idx_product_units_8 ON product_units (shop_id);",
  "CREATE UNIQUE INDEX idx_product_units_9 ON product_units (shop_id, lower(trim(name)));",
  "CREATE INDEX idx_products_10 ON products (shop_id);",
  "CREATE UNIQUE INDEX idx_products_11 ON products (shop_id, lower(trim(name)), coalesce(brand_id,''), coalesce(category_id,''));",
  "CREATE INDEX idx_product_variants_12 ON product_variants (shop_id);",
  "CREATE UNIQUE INDEX idx_product_variants_13 ON product_variants (shop_id, product_id, unit_id, lower(trim(coalesce(size,''))), lower(trim(coalesce(color,''))), lower(trim(coalesce(grade,''))), coalesce(packing_value_milli,-1), coalesce(packing_unit_id,''));",
  "CREATE INDEX idx_customers_14 ON customers (shop_id);",
  "CREATE INDEX idx_painters_15 ON painters (shop_id);",
  "CREATE INDEX idx_customers_16 ON customers (shop_id, phone);",
  "CREATE INDEX idx_painters_17 ON painters (shop_id, phone);",
  "CREATE INDEX idx_accounts_18 ON accounts (shop_id);",
  "CREATE UNIQUE INDEX idx_accounts_19 ON accounts (shop_id, system_code) WHERE system_code IS NOT NULL;",
  "CREATE UNIQUE INDEX idx_accounts_20 ON accounts (shop_id, worker_id) WHERE account_category = 'cash' AND worker_id IS NOT NULL;",
  "CREATE INDEX idx_financial_transactions_21 ON financial_transactions (shop_id);",
  "CREATE UNIQUE INDEX idx_financial_transactions_22 ON financial_transactions (shop_id, reversal_of_id) WHERE reversal_of_id IS NOT NULL;",
  "CREATE INDEX idx_financial_transactions_23 ON financial_transactions (shop_id, business_date);",
  "CREATE INDEX idx_financial_transactions_24 ON financial_transactions (shop_id, source_type, source_id);",
  "CREATE INDEX idx_ledger_entries_25 ON ledger_entries (shop_id);",
  "CREATE INDEX idx_ledger_entries_26 ON ledger_entries (shop_id, account_id);",
  "CREATE INDEX idx_ledger_entries_27 ON ledger_entries (shop_id, transaction_id);",
  "CREATE INDEX idx_ledger_entries_28 ON ledger_entries (shop_id, customer_id) WHERE customer_id IS NOT NULL;",
  "CREATE INDEX idx_ledger_entries_29 ON ledger_entries (shop_id, painter_id) WHERE painter_id IS NOT NULL;",
  "CREATE INDEX idx_account_transfers_30 ON account_transfers (shop_id);",
  "CREATE INDEX idx_account_adjustments_31 ON account_adjustments (shop_id);",
  "CREATE INDEX idx_bills_32 ON bills (shop_id);",
  "CREATE UNIQUE INDEX idx_bills_33 ON bills (shop_id, bill_number) WHERE bill_number IS NOT NULL;",
  "CREATE INDEX idx_bills_34 ON bills (shop_id, business_date, status);",
  "CREATE INDEX idx_bill_purchases_35 ON bill_purchases (shop_id);",
  "CREATE INDEX idx_bill_items_36 ON bill_items (shop_id);",
  "CREATE INDEX idx_bill_items_37 ON bill_items (shop_id, purchase_id);",
  "CREATE INDEX idx_bill_items_38 ON bill_items (shop_id, product_variant_id);",
  "CREATE INDEX idx_bill_painters_39 ON bill_painters (shop_id);",
  "CREATE INDEX idx_bill_payments_40 ON bill_payments (shop_id);",
  "CREATE INDEX idx_customer_payments_41 ON customer_payments (shop_id);",
  "CREATE INDEX idx_customer_payment_allocations_42 ON customer_payment_allocations (shop_id);",
  "CREATE INDEX idx_painter_commissions_43 ON painter_commissions (shop_id);",
  "CREATE INDEX idx_painter_payments_44 ON painter_payments (shop_id);",
  "CREATE INDEX idx_painter_payment_allocations_45 ON painter_payment_allocations (shop_id);",
  "CREATE INDEX idx_returns_46 ON returns (shop_id);",
  "CREATE INDEX idx_return_items_47 ON return_items (shop_id);",
  "CREATE INDEX idx_return_items_48 ON return_items (shop_id, bill_item_id);",
  "CREATE INDEX idx_return_settlements_49 ON return_settlements (shop_id);",
  "CREATE INDEX idx_return_commission_adjustments_50 ON return_commission_adjustments (shop_id);",
  "CREATE INDEX idx_expense_categories_51 ON expense_categories (shop_id);",
  "CREATE UNIQUE INDEX idx_expense_categories_52 ON expense_categories (shop_id,lower(trim(name)));",
  "CREATE INDEX idx_expenses_53 ON expenses (shop_id);",
  "CREATE INDEX idx_expense_payments_54 ON expense_payments (shop_id);",
  "CREATE INDEX idx_owner_transactions_55 ON owner_transactions (shop_id);",
  "CREATE INDEX idx_daily_openings_56 ON daily_openings (shop_id);",
  "CREATE INDEX idx_daily_closings_57 ON daily_closings (shop_id);",
  "CREATE INDEX idx_audit_history_58 ON audit_history (shop_id);",
  "CREATE INDEX idx_outbox_pending ON sync_outbox(shop_id,status,created_at);",
];

const _reportIndexes = <String>[
  'CREATE INDEX idx_bill_purchases_shop_date ON bill_purchases(shop_id,business_date);',
  'CREATE INDEX idx_bill_payments_shop_date_status ON bill_payments(shop_id,business_date,status);',
  'CREATE INDEX idx_customer_payments_shop_date_status ON customer_payments(shop_id,business_date,status);',
  'CREATE INDEX idx_returns_shop_date_status ON returns(shop_id,business_date,status);',
  'CREATE INDEX idx_return_settlements_shop_date_status ON return_settlements(shop_id,business_date,status);',
  'CREATE INDEX idx_expenses_shop_date_status ON expenses(shop_id,business_date,status);',
  'CREATE INDEX idx_expense_payments_shop_date_status ON expense_payments(shop_id,business_date,status);',
  'CREATE INDEX idx_painter_commissions_shop_date_status ON painter_commissions(shop_id,business_date,status);',
  'CREATE INDEX idx_painter_payments_shop_date_status ON painter_payments(shop_id,business_date,status);',
  'CREATE INDEX idx_daily_openings_shop_date ON daily_openings(shop_id,business_date,account_id);',
  'CREATE INDEX idx_daily_closings_shop_date ON daily_closings(shop_id,business_date,account_id);',
  'CREATE INDEX idx_audit_history_shop_created ON audit_history(shop_id,created_at);',
];
