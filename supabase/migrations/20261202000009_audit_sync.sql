BEGIN;

CREATE TABLE public.audit_history (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid,
    device_id uuid,
    admin_user_id uuid REFERENCES auth.users(id),
    entity_type text NOT NULL CHECK (btrim(entity_type) <> ''),
    entity_id uuid NOT NULL,
    action text NOT NULL CHECK (btrim(action) <> ''),
    before_data jsonb,
    after_data jsonb,
    reason text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id)
);
ALTER TABLE public.audit_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.audit_history FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.audit_history (shop_id);

CREATE TABLE public.processed_operations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    device_id uuid NOT NULL,
    operation_id uuid NOT NULL,
    request_hash text NOT NULL,
    response jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    UNIQUE (shop_id,operation_id)
);
ALTER TABLE public.processed_operations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.processed_operations FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.processed_operations (shop_id);

CREATE TABLE public.change_log (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    cursor bigint NOT NULL CHECK (cursor > 0),
    entity_type text NOT NULL CHECK (btrim(entity_type) <> ''),
    entity_id uuid NOT NULL,
    action text NOT NULL CHECK (action IN ('upsert', 'delete')),
    record_data jsonb,
    operation_id uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    UNIQUE (shop_id,cursor)
);
ALTER TABLE public.change_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.change_log FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.change_log (shop_id);

CREATE TABLE public.shop_sync_cursors (
    shop_id uuid PRIMARY KEY REFERENCES public.shops(id),
    last_cursor bigint NOT NULL DEFAULT 0 CHECK (last_cursor >= 0)
);
ALTER TABLE public.shop_sync_cursors ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.shop_sync_cursors FROM PUBLIC, anon, authenticated;

COMMIT;
