BEGIN;

CREATE TABLE public.workers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    shop_id UUID NOT NULL
        REFERENCES public.shops(id),

    name TEXT NOT NULL
        CHECK (length(trim(name)) > 0),

    phone TEXT,

    role TEXT NOT NULL DEFAULT 'worker'
        CHECK (role IN ('owner', 'worker')),

    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'inactive')),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    deactivated_at TIMESTAMPTZ,

    version BIGINT NOT NULL DEFAULT 1
        CHECK (version > 0),

    UNIQUE (shop_id, id),

    CHECK (
        role <> 'owner' OR status = 'active'
    ),

    CHECK (
        (status = 'active' AND deactivated_at IS NULL)
        OR
        (status = 'inactive' AND deactivated_at IS NOT NULL)
    )
);

-- Only one owner per shop
CREATE UNIQUE INDEX idx_workers_unique_owner
    ON public.workers(shop_id)
    WHERE role = 'owner';

-- Worker selection and filtering
CREATE INDEX idx_workers_shop_status
    ON public.workers(shop_id, status);

ALTER TABLE public.workers
    ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.workers
    FROM anon, authenticated;

COMMIT;