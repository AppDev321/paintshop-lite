BEGIN;

-- Shops
CREATE TABLE public.shops (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    owner_name TEXT NOT NULL,
    phone TEXT NOT NULL,
    address TEXT,

    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended', 'inactive')),

    connectivity_mode TEXT NOT NULL DEFAULT 'offline_only'
        CHECK (connectivity_mode IN ('offline_only', 'online_offline')),

    max_devices INTEGER NOT NULL DEFAULT 1
        CHECK (max_devices > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1
);

-- Registered devices
CREATE TABLE public.shop_devices (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id UUID NOT NULL REFERENCES public.shops(id),
    auth_user_id UUID UNIQUE REFERENCES auth.users(id),

    device_name TEXT NOT NULL,
    device_code TEXT NOT NULL,
    installation_id UUID NOT NULL UNIQUE,

    platform TEXT NOT NULL
        CHECK (platform IN ('android', 'windows')),

    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'revoked')),

    app_version TEXT,
    activated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_seen_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,

    UNIQUE (shop_id, device_code),
    UNIQUE (shop_id, id)
);

-- Subscription history
CREATE TABLE public.shop_subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id UUID NOT NULL REFERENCES public.shops(id),

    amount BIGINT NOT NULL DEFAULT 0
        CHECK (amount >= 0),

    starts_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,

    grace_period_days INTEGER NOT NULL DEFAULT 7
        CHECK (grace_period_days >= 0),

    payment_method TEXT,
    payment_reference TEXT,
    notes TEXT,

    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'cancelled')),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CHECK (expires_at > starts_at)
);

-- Shop settings
CREATE TABLE public.shop_settings (
    shop_id UUID PRIMARY KEY REFERENCES public.shops(id),

    bill_footer TEXT,
    show_shop_address BOOLEAN NOT NULL DEFAULT true,
    show_shop_phone BOOLEAN NOT NULL DEFAULT true,
    auto_print_bill BOOLEAN NOT NULL DEFAULT false,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1
);

-- One-time activation codes
CREATE TABLE public.device_activation_codes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id UUID NOT NULL REFERENCES public.shops(id),

    code_hash TEXT NOT NULL UNIQUE,
    expires_at TIMESTAMPTZ NOT NULL,
    used_at TIMESTAMPTZ,

    used_by_device_id UUID,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    FOREIGN KEY (shop_id, used_by_device_id)
        REFERENCES public.shop_devices(shop_id, id)
);

-- Indexes
CREATE INDEX idx_shop_devices_shop
    ON public.shop_devices(shop_id, status);

CREATE INDEX idx_shop_subscriptions_shop
    ON public.shop_subscriptions(shop_id, expires_at DESC);

CREATE INDEX idx_activation_codes_shop
    ON public.device_activation_codes(shop_id);

-- Enable row-level security
ALTER TABLE public.shops
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.shop_devices
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.shop_subscriptions
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.shop_settings
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.device_activation_codes
    ENABLE ROW LEVEL SECURITY;

-- Deny client access until authorization is implemented
REVOKE ALL ON TABLE
    public.shops,
    public.shop_devices,
    public.shop_subscriptions,
    public.shop_settings,
    public.device_activation_codes
FROM anon, authenticated;

COMMIT;