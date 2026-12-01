BEGIN;

CREATE TABLE public.product_categories (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id)
);
ALTER TABLE public.product_categories ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_categories FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.product_categories (shop_id);

CREATE UNIQUE INDEX ON public.product_categories (shop_id, lower(btrim(name)));
CREATE TABLE public.product_brands (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id)
);
ALTER TABLE public.product_brands ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_brands FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.product_brands (shop_id);

CREATE UNIQUE INDEX ON public.product_brands (shop_id, lower(btrim(name)));
CREATE TABLE public.product_units (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id)
);
ALTER TABLE public.product_units ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_units FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.product_units (shop_id);

CREATE UNIQUE INDEX ON public.product_units (shop_id, lower(btrim(name)));
CREATE TABLE public.products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    brand_id uuid,
    category_id uuid,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, brand_id) REFERENCES public.product_brands(shop_id, id),
    FOREIGN KEY (shop_id, category_id) REFERENCES public.product_categories(shop_id, id)
);
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.products FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.products (shop_id);

CREATE UNIQUE INDEX ON public.products (shop_id, lower(btrim(name)), brand_id, category_id) NULLS NOT DISTINCT;
CREATE TABLE public.product_variants (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    product_id uuid NOT NULL,
    unit_id uuid NOT NULL,
    size text,
    color text,
    grade text,
    packing_value_milli bigint CHECK (packing_value_milli > 0),
    packing_unit_id uuid,
    sale_rate bigint CHECK (sale_rate > 0),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, product_id) REFERENCES public.products(shop_id, id),
    FOREIGN KEY (shop_id, unit_id) REFERENCES public.product_units(shop_id, id),
    FOREIGN KEY (shop_id, packing_unit_id) REFERENCES public.product_units(shop_id, id),
    CHECK ((packing_value_milli IS NULL) = (packing_unit_id IS NULL))
);
ALTER TABLE public.product_variants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_variants FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.product_variants (shop_id);

CREATE UNIQUE INDEX ON public.product_variants (shop_id, product_id, unit_id, lower(btrim(coalesce(size,''))), lower(btrim(coalesce(color,''))), lower(btrim(coalesce(grade,''))), packing_value_milli, packing_unit_id) NULLS NOT DISTINCT;

COMMIT;
