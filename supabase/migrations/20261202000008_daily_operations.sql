BEGIN;

CREATE TABLE public.daily_openings (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    account_id uuid NOT NULL,
    actual_amount bigint NOT NULL DEFAULT 0 CHECK (actual_amount >= 0),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id),
    UNIQUE (shop_id,account_id,business_date)
);
ALTER TABLE public.daily_openings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.daily_openings FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.daily_openings (shop_id);

CREATE TABLE public.daily_closings (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    account_id uuid NOT NULL,
    expected_amount bigint NOT NULL,
    actual_amount bigint NOT NULL DEFAULT 0 CHECK (actual_amount >= 0),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id),
    UNIQUE (shop_id,account_id,business_date)
);
ALTER TABLE public.daily_closings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.daily_closings FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.daily_closings (shop_id);

COMMIT;
