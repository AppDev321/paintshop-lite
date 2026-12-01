BEGIN;

CREATE TABLE public.customer_payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    customer_id uuid NOT NULL,
    account_id uuid,
    payment_type text NOT NULL CHECK (payment_type IN ('recovery', 'advance', 'advance_refund', 'return_refund', 'advance_offset', 'return_offset', 'write_off', 'opening_due', 'opening_advance')),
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
    FOREIGN KEY (shop_id, customer_id) REFERENCES public.customers(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id),
    CHECK (payment_type NOT IN ('recovery','advance','advance_refund','return_refund') OR account_id IS NOT NULL)
);
ALTER TABLE public.customer_payments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.customer_payments FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.customer_payments (shop_id);

CREATE TABLE public.customer_payment_allocations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    payment_id uuid NOT NULL,
    purchase_id uuid NOT NULL,
    amount bigint NOT NULL CHECK (amount > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, payment_id) REFERENCES public.customer_payments(shop_id, id),
    FOREIGN KEY (shop_id, purchase_id) REFERENCES public.bill_purchases(shop_id, id),
    UNIQUE (shop_id,payment_id,purchase_id)
);
ALTER TABLE public.customer_payment_allocations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.customer_payment_allocations FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.customer_payment_allocations (shop_id);

CREATE TABLE public.painter_commissions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    bill_painter_id uuid NOT NULL,
    purchase_id uuid NOT NULL,
    bill_item_id uuid,
    amount bigint NOT NULL DEFAULT 0 CHECK (amount >= 0),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, bill_painter_id) REFERENCES public.bill_painters(shop_id, id),
    FOREIGN KEY (shop_id, purchase_id) REFERENCES public.bill_purchases(shop_id, id),
    FOREIGN KEY (shop_id, bill_item_id) REFERENCES public.bill_items(shop_id, id)
);
ALTER TABLE public.painter_commissions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.painter_commissions FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.painter_commissions (shop_id);

CREATE TABLE public.painter_payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    painter_id uuid NOT NULL,
    account_id uuid,
    payment_type text NOT NULL CHECK (payment_type IN ('payment', 'advance', 'recovery', 'offset', 'opening_payable', 'opening_advance', 'write_off')),
    amount bigint NOT NULL CHECK (amount > 0),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    notes text,
    reference_number text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, painter_id) REFERENCES public.painters(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id),
    CHECK (payment_type NOT IN ('payment','advance','recovery') OR account_id IS NOT NULL)
);
ALTER TABLE public.painter_payments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.painter_payments FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.painter_payments (shop_id);

CREATE TABLE public.painter_payment_allocations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    payment_id uuid NOT NULL,
    commission_id uuid NOT NULL,
    amount bigint NOT NULL CHECK (amount > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, payment_id) REFERENCES public.painter_payments(shop_id, id),
    FOREIGN KEY (shop_id, commission_id) REFERENCES public.painter_commissions(shop_id, id),
    UNIQUE (shop_id,payment_id,commission_id)
);
ALTER TABLE public.painter_payment_allocations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.painter_payment_allocations FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.painter_payment_allocations (shop_id);

COMMIT;
