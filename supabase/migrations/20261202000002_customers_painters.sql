BEGIN;

CREATE TABLE public.customers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    phone text NOT NULL CHECK (btrim(phone) <> ''),
    address text,
    notes text,
    is_active boolean NOT NULL DEFAULT true,
    merged_into_id uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, merged_into_id) REFERENCES public.customers(shop_id, id),
    CHECK (merged_into_id IS NULL OR merged_into_id <> id)
);
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.customers FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.customers (shop_id);

CREATE TABLE public.painters (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    phone text,
    address text,
    notes text,
    is_active boolean NOT NULL DEFAULT true,
    personal_customer_id uuid,
    merged_into_id uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, personal_customer_id) REFERENCES public.customers(shop_id, id),
    FOREIGN KEY (shop_id, merged_into_id) REFERENCES public.painters(shop_id, id),
    CHECK (merged_into_id IS NULL OR merged_into_id <> id)
);
ALTER TABLE public.painters ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.painters FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.painters (shop_id);

CREATE INDEX ON public.customers (shop_id, phone);
CREATE INDEX ON public.painters (shop_id, phone);

COMMIT;
