BEGIN;

CREATE TABLE public.bills (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    bill_number text,
    customer_id uuid,
    customer_name text,
    customer_phone text,
    status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'held', 'confirmed', 'cancelled', 'deleted')),
    confirmed_at timestamptz,
    cancelled_at timestamptz,
    cancelled_by uuid,
    cancellation_reason text,
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, customer_id) REFERENCES public.customers(shop_id, id),
    FOREIGN KEY (shop_id, cancelled_by) REFERENCES public.workers(shop_id, id),
    CHECK (status NOT IN ('confirmed','cancelled') OR bill_number IS NOT NULL)
);
ALTER TABLE public.bills ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bills FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.bills (shop_id);

CREATE UNIQUE INDEX ON public.bills (shop_id, bill_number) WHERE bill_number IS NOT NULL;
CREATE INDEX ON public.bills (shop_id, business_date, status);
CREATE TABLE public.bill_purchases (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    bill_id uuid NOT NULL,
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    subtotal bigint NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
    discount_type text NOT NULL DEFAULT 'none' CHECK (discount_type IN ('none', 'fixed', 'percent')),
    discount_value bigint NOT NULL DEFAULT 0 CHECK (discount_value >= 0),
    discount_amount bigint NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
    total_amount bigint NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, bill_id) REFERENCES public.bills(shop_id, id),
    CHECK (discount_amount <= subtotal),
    CHECK (total_amount = subtotal - discount_amount),
    CHECK (discount_type <> 'percent' OR discount_value <= 10000)
);
ALTER TABLE public.bill_purchases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bill_purchases FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.bill_purchases (shop_id);

CREATE TABLE public.bill_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    purchase_id uuid NOT NULL,
    product_variant_id uuid,
    product_name text NOT NULL CHECK (btrim(product_name) <> ''),
    brand_name text,
    size text,
    color text,
    grade text,
    packing_description text,
    packing_value_milli bigint CHECK (packing_value_milli > 0),
    packing_unit_name text,
    unit_name text NOT NULL CHECK (btrim(unit_name) <> ''),
    quantity_milli bigint NOT NULL CHECK (quantity_milli > 0),
    sale_rate bigint NOT NULL CHECK (sale_rate > 0),
    total_amount bigint NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    sort_order integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, purchase_id) REFERENCES public.bill_purchases(shop_id, id),
    FOREIGN KEY (shop_id, product_variant_id) REFERENCES public.product_variants(shop_id, id),
    CHECK (total_amount = round(quantity_milli::numeric * sale_rate / 1000))
);
ALTER TABLE public.bill_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bill_items FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.bill_items (shop_id);

CREATE INDEX ON public.bill_items (shop_id, purchase_id);
CREATE INDEX ON public.bill_items (shop_id, product_variant_id);
CREATE TABLE public.bill_painters (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    bill_id uuid NOT NULL,
    painter_id uuid NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, bill_id) REFERENCES public.bills(shop_id, id),
    FOREIGN KEY (shop_id, painter_id) REFERENCES public.painters(shop_id, id),
    UNIQUE (shop_id,bill_id,painter_id)
);
ALTER TABLE public.bill_painters ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bill_painters FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.bill_painters (shop_id);

CREATE TABLE public.bill_payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    bill_id uuid NOT NULL,
    account_id uuid NOT NULL,
    amount bigint NOT NULL CHECK (amount > 0),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('pending', 'confirmed', 'rejected', 'cancelled')),
    verified_at timestamptz,
    reference_number text,
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, bill_id) REFERENCES public.bills(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id)
);
ALTER TABLE public.bill_payments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bill_payments FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.bill_payments (shop_id);

COMMIT;
