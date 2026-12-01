BEGIN;

CREATE TABLE public.returns (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    bill_id uuid,
    customer_id uuid,
    exchange_bill_id uuid,
    reason text,
    total_amount bigint NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, bill_id) REFERENCES public.bills(shop_id, id),
    FOREIGN KEY (shop_id, customer_id) REFERENCES public.customers(shop_id, id),
    FOREIGN KEY (shop_id, exchange_bill_id) REFERENCES public.bills(shop_id, id),
    CHECK (bill_id IS NOT NULL OR nullif(btrim(reason),'') IS NOT NULL)
);
ALTER TABLE public.returns ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.returns FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.returns (shop_id);

CREATE TABLE public.return_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    return_id uuid NOT NULL,
    bill_item_id uuid,
    product_name text NOT NULL CHECK (btrim(product_name) <> ''),
    unit_name text NOT NULL CHECK (btrim(unit_name) <> ''),
    quantity_milli bigint NOT NULL CHECK (quantity_milli > 0),
    packing_type text NOT NULL DEFAULT 'full' CHECK (packing_type IN ('full', 'partial')),
    returned_pack_equivalent_milli bigint CHECK (returned_pack_equivalent_milli > 0),
    refund_amount bigint NOT NULL DEFAULT 0 CHECK (refund_amount >= 0),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, return_id) REFERENCES public.returns(shop_id, id),
    FOREIGN KEY (shop_id, bill_item_id) REFERENCES public.bill_items(shop_id, id)
);
ALTER TABLE public.return_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.return_items FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.return_items (shop_id);

CREATE INDEX ON public.return_items (shop_id, bill_item_id);
CREATE TABLE public.return_settlements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    return_id uuid NOT NULL,
    account_id uuid,
    customer_id uuid,
    settlement_type text NOT NULL CHECK (settlement_type IN ('cash_refund', 'account_refund', 'credit_offset', 'payable', 'exchange_offset')),
    amount bigint NOT NULL CHECK (amount > 0),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, return_id) REFERENCES public.returns(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id),
    FOREIGN KEY (shop_id, customer_id) REFERENCES public.customers(shop_id, id),
    CHECK (settlement_type NOT IN ('cash_refund','account_refund') OR account_id IS NOT NULL),
    CHECK (settlement_type NOT IN ('credit_offset','payable') OR customer_id IS NOT NULL)
);
ALTER TABLE public.return_settlements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.return_settlements FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.return_settlements (shop_id);

CREATE TABLE public.return_commission_adjustments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    return_id uuid NOT NULL,
    commission_id uuid NOT NULL,
    amount bigint NOT NULL CHECK (amount > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, return_id) REFERENCES public.returns(shop_id, id),
    FOREIGN KEY (shop_id, commission_id) REFERENCES public.painter_commissions(shop_id, id)
);
ALTER TABLE public.return_commission_adjustments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.return_commission_adjustments FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.return_commission_adjustments (shop_id);

COMMIT;
