-- Proposed Lite SQLite contract; not wired to live Drift yet.
-- UUIDs and UTC ISO timestamps supplied by application; amounts integer paisa, quantities integer milliunits.
CREATE TABLE shops (
 id TEXT NOT NULL PRIMARY KEY,
 name TEXT NOT NULL, owner_name TEXT NOT NULL, phone TEXT NOT NULL, address TEXT,
 status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','inactive')),
 connectivity_mode TEXT NOT NULL DEFAULT 'offline_only' CHECK (connectivity_mode IN ('offline_only','online_offline')),
 max_devices INTEGER NOT NULL DEFAULT 1 CHECK (max_devices > 0),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL, version INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE shop_devices (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 auth_user_id TEXT UNIQUE, device_name TEXT NOT NULL, device_code TEXT NOT NULL,
 installation_id TEXT NOT NULL UNIQUE, platform TEXT NOT NULL CHECK (platform IN ('android','windows')),
 status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked')),
 app_version TEXT, activated_at TEXT NOT NULL, last_seen_at TEXT, revoked_at TEXT,
 license_revision INTEGER NOT NULL DEFAULT 0 CHECK (license_revision >= 0),
 UNIQUE (shop_id,device_code), UNIQUE (shop_id,id)
);

CREATE TABLE shop_subscriptions (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 amount INTEGER NOT NULL DEFAULT 0 CHECK (amount >= 0), starts_at TEXT NOT NULL, expires_at TEXT NOT NULL,
 grace_period_days INTEGER NOT NULL DEFAULT 7 CHECK (grace_period_days >= 0),
 payment_method TEXT, payment_reference TEXT, notes TEXT,
 status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','cancelled')),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL, renewal_operation_id TEXT UNIQUE,
 CHECK (expires_at > starts_at)
);

CREATE TABLE shop_settings (
 shop_id TEXT NOT NULL PRIMARY KEY REFERENCES shops(id), bill_footer TEXT,
 show_shop_address BOOLEAN NOT NULL DEFAULT true, show_shop_phone BOOLEAN NOT NULL DEFAULT true,
 auto_print_bill BOOLEAN NOT NULL DEFAULT false, updated_at TEXT NOT NULL, version INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE workers (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 name TEXT NOT NULL CHECK (length(trim(name)) > 0), phone TEXT,
 role TEXT NOT NULL DEFAULT 'worker' CHECK (role IN ('owner','worker')),
 status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','inactive')),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deactivated_at TEXT,
 version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0), UNIQUE (shop_id,id),
 CHECK (role <> 'owner' OR status = 'active'),
 CHECK ((status = 'active' AND deactivated_at IS NULL) OR (status = 'inactive' AND deactivated_at IS NOT NULL))
);

CREATE TABLE product_categories (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    name TEXT NOT NULL CHECK (trim(name) <> ''),
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id)
);

CREATE TABLE product_brands (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    name TEXT NOT NULL CHECK (trim(name) <> ''),
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id)
);

CREATE TABLE product_units (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    name TEXT NOT NULL CHECK (trim(name) <> ''),
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id)
);

CREATE TABLE products (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    name TEXT NOT NULL CHECK (trim(name) <> ''),
    brand_id TEXT,
    category_id TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, brand_id) REFERENCES product_brands(shop_id, id),
    FOREIGN KEY (shop_id, category_id) REFERENCES product_categories(shop_id, id)
);

CREATE TABLE product_variants (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    product_id TEXT NOT NULL,
    unit_id TEXT NOT NULL,
    size TEXT,
    color TEXT,
    grade TEXT,
    packing_value_milli INTEGER CHECK (packing_value_milli > 0),
    packing_unit_id TEXT,
    sale_rate INTEGER CHECK (sale_rate > 0),
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, product_id) REFERENCES products(shop_id, id),
    FOREIGN KEY (shop_id, unit_id) REFERENCES product_units(shop_id, id),
    FOREIGN KEY (shop_id, packing_unit_id) REFERENCES product_units(shop_id, id),
    CHECK ((packing_value_milli IS NULL) = (packing_unit_id IS NULL))
);

CREATE TABLE customers (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    name TEXT NOT NULL CHECK (trim(name) <> ''),
    phone TEXT NOT NULL CHECK (trim(phone) <> ''),
    address TEXT,
    notes TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    merged_into_id TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, merged_into_id) REFERENCES customers(shop_id, id),
    CHECK (merged_into_id IS NULL OR merged_into_id <> id)
);

CREATE TABLE painters (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    name TEXT NOT NULL CHECK (trim(name) <> ''),
    phone TEXT,
    address TEXT,
    notes TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    personal_customer_id TEXT,
    merged_into_id TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, personal_customer_id) REFERENCES customers(shop_id, id),
    FOREIGN KEY (shop_id, merged_into_id) REFERENCES painters(shop_id, id),
    CHECK (merged_into_id IS NULL OR merged_into_id <> id)
);

CREATE TABLE bills (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    worker_id TEXT NOT NULL,
    device_id TEXT NOT NULL,
    business_date TEXT NOT NULL,
    bill_number TEXT,
    customer_id TEXT,
    customer_name TEXT,
    customer_phone TEXT,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'held', 'confirmed', 'cancelled', 'deleted')),
    confirmed_at TEXT,
    cancelled_at TEXT,
    cancellation_reason TEXT,
    notes TEXT,
    subtotal INTEGER NOT NULL DEFAULT 0 CHECK(subtotal >= 0),
    discount INTEGER NOT NULL DEFAULT 0 CHECK(discount >= 0),
    total INTEGER NOT NULL DEFAULT 0 CHECK(total = subtotal - discount AND total >= 0),
    worker_name TEXT NOT NULL,
    previous_due INTEGER NOT NULL DEFAULT 0 CHECK(previous_due >= 0),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, customer_id) REFERENCES customers(shop_id, id),
    CHECK (status NOT IN ('confirmed','cancelled') OR bill_number IS NOT NULL)
);

CREATE TABLE bill_items (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    bill_id TEXT NOT NULL,
    product_variant_id TEXT,
    product_name TEXT NOT NULL CHECK (trim(product_name) <> ''),
    brand_name TEXT,
    size TEXT,
    color TEXT,
    grade TEXT,
    packing_description TEXT,
    packing_value_milli INTEGER CHECK (packing_value_milli > 0),
    packing_unit_name TEXT,
    unit_name TEXT NOT NULL CHECK (trim(unit_name) <> ''),
    quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
    sale_rate INTEGER NOT NULL CHECK (sale_rate > 0),
    total_amount INTEGER NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    UNIQUE (shop_id, id, bill_id),
    FOREIGN KEY (shop_id, bill_id) REFERENCES bills(shop_id, id),
    FOREIGN KEY (shop_id, product_variant_id) REFERENCES product_variants(shop_id, id),
    CHECK (quantity_milli <= (9223372036854775807 - 500) / sale_rate),
    CHECK (total_amount = ((quantity_milli * sale_rate + 500) / 1000))
);

CREATE TABLE bill_payments (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 bill_id TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount > 0), payment_method TEXT NOT NULL DEFAULT 'cash' CHECK(payment_method IN ('cash','online')), notes TEXT,
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,bill_id) REFERENCES bills(shop_id,id),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE customer_previous_dues (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 customer_id TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount > 0), notes TEXT,
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,customer_id) REFERENCES customers(shop_id,id),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE customer_payments (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 customer_id TEXT NOT NULL, source_bill_id TEXT, amount INTEGER NOT NULL CHECK(amount > 0), payment_method TEXT NOT NULL DEFAULT 'cash' CHECK(payment_method IN ('cash','online')), notes TEXT,
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,customer_id) REFERENCES customers(shop_id,id),
 FOREIGN KEY(shop_id,source_bill_id) REFERENCES bills(shop_id,id),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE painter_commissions (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 bill_id TEXT NOT NULL, painter_id TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount >= 0), notes TEXT,
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,bill_id) REFERENCES bills(shop_id,id),
 FOREIGN KEY(shop_id,painter_id) REFERENCES painters(shop_id,id),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE painter_payments (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 painter_id TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount > 0), payment_method TEXT NOT NULL DEFAULT 'cash' CHECK(payment_method IN ('cash','online')), notes TEXT,
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,painter_id) REFERENCES painters(shop_id,id),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE expenses (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 amount INTEGER NOT NULL CHECK(amount > 0), description TEXT NOT NULL CHECK(trim(description) <> ''), payment_method TEXT NOT NULL DEFAULT 'cash' CHECK(payment_method IN ('cash','online')),
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE returns (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 bill_id TEXT NOT NULL, total INTEGER NOT NULL CHECK(total >= 0), credit_offset INTEGER NOT NULL DEFAULT 0 CHECK(credit_offset >= 0 AND credit_offset <= total), notes TEXT,
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,bill_id) REFERENCES bills(shop_id,id),
 UNIQUE(shop_id,id,bill_id),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE return_items (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 return_id TEXT NOT NULL, bill_id TEXT NOT NULL, bill_item_id TEXT NOT NULL, quantity_milli INTEGER NOT NULL CHECK(quantity_milli > 0), amount INTEGER NOT NULL CHECK(amount >= 0),
 FOREIGN KEY(shop_id,return_id,bill_id) REFERENCES returns(shop_id,id,bill_id),
 FOREIGN KEY(shop_id,bill_item_id,bill_id) REFERENCES bill_items(shop_id,id,bill_id)
);

CREATE TABLE refunds (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 version INTEGER NOT NULL DEFAULT 1 CHECK(version > 0), UNIQUE(shop_id,id),
 bill_id TEXT NOT NULL, return_id TEXT, amount INTEGER NOT NULL CHECK(amount > 0), payment_method TEXT NOT NULL DEFAULT 'cash' CHECK(payment_method IN ('cash','online')), notes TEXT,
 device_id TEXT NOT NULL, business_date TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed','cancelled')),
 FOREIGN KEY(shop_id,bill_id) REFERENCES bills(shop_id,id),
 FOREIGN KEY(shop_id,return_id,bill_id) REFERENCES returns(shop_id,id,bill_id),
 FOREIGN KEY(shop_id,device_id) REFERENCES shop_devices(shop_id,id)
);

CREATE TABLE audit_history (
    id TEXT NOT NULL PRIMARY KEY,
    shop_id TEXT NOT NULL REFERENCES shops(id),
    device_id TEXT,
    admin_user_id TEXT,
    entity_type TEXT NOT NULL CHECK (trim(entity_type) <> ''),
    entity_id TEXT NOT NULL,
    action TEXT NOT NULL CHECK (trim(action) <> ''),
    before_data TEXT,
    after_data TEXT,
    reason TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES shop_devices(shop_id, id)
);

CREATE TABLE sync_outbox (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 operation_type TEXT NOT NULL, entity_id TEXT NOT NULL, payload TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','synced','failed','conflict')),
 attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
 last_error TEXT, next_retry_at TEXT, created_at TEXT NOT NULL
);

CREATE TABLE sync_state (
 shop_id TEXT NOT NULL PRIMARY KEY REFERENCES shops(id),
 last_cursor INTEGER NOT NULL DEFAULT 0 CHECK (last_cursor >= 0), last_synced_at TEXT
);

CREATE TABLE sync_conflicts (
 id TEXT NOT NULL PRIMARY KEY, shop_id TEXT NOT NULL REFERENCES shops(id),
 operation_id TEXT NOT NULL REFERENCES sync_outbox(id),
 local_payload TEXT NOT NULL, server_payload TEXT, reason TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','resolved')),
 created_at TEXT NOT NULL, resolved_at TEXT
);

CREATE TABLE local_device_state (
 device_id TEXT NOT NULL PRIMARY KEY REFERENCES shop_devices(id),
 next_bill_sequence INTEGER NOT NULL DEFAULT 1 CHECK (next_bill_sequence > 0),
 last_selected_worker_id TEXT REFERENCES workers(id),
 signed_license TEXT, last_verified_server_at TEXT, last_observed_at TEXT
);

CREATE UNIQUE INDEX lite_bill_number ON bills(shop_id,bill_number) WHERE bill_number IS NOT NULL;
CREATE INDEX lite_bills_date ON bills(shop_id,business_date,status);
CREATE INDEX lite_bills_customer ON bills(shop_id,customer_id,status);
CREATE INDEX lite_bill_items_bill ON bill_items(shop_id,bill_id);
CREATE INDEX lite_bill_payments_bill ON bill_payments(shop_id,bill_id,status);
CREATE INDEX lite_customer_payments_customer ON customer_payments(shop_id,customer_id,status);
CREATE INDEX lite_customer_dues_customer ON customer_previous_dues(shop_id,customer_id,status);
CREATE INDEX lite_commissions_painter ON painter_commissions(shop_id,painter_id,status);
CREATE INDEX lite_painter_payments_painter ON painter_payments(shop_id,painter_id,status);
CREATE INDEX lite_returns_bill ON returns(shop_id,bill_id,status);
CREATE INDEX lite_refunds_bill ON refunds(shop_id,bill_id,status);
CREATE INDEX lite_expenses_date ON expenses(shop_id,business_date,status);
CREATE INDEX lite_outbox_pending ON sync_outbox(shop_id,status,created_at);
CREATE UNIQUE INDEX lite_worker_owner ON workers(shop_id) WHERE role='owner';

CREATE INDEX lite_bill_payments_date ON bill_payments(shop_id,business_date,status);
CREATE INDEX lite_customer_payments_date ON customer_payments(shop_id,business_date,status);
CREATE INDEX lite_customer_previous_dues_date ON customer_previous_dues(shop_id,business_date,status);
CREATE INDEX lite_painter_commissions_date ON painter_commissions(shop_id,business_date,status);
CREATE INDEX lite_painter_payments_date ON painter_payments(shop_id,business_date,status);
CREATE INDEX lite_returns_date ON returns(shop_id,business_date,status);
CREATE INDEX lite_refunds_date ON refunds(shop_id,business_date,status);
