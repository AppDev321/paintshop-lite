BEGIN;

CREATE TABLE public.accounts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    name text NOT NULL CHECK (btrim(name) <> ''),
    account_type text NOT NULL CHECK (account_type IN ('asset', 'liability', 'income', 'expense', 'equity')),
    account_category text NOT NULL CHECK (account_category IN ('cash', 'bank', 'wallet', 'personal', 'system')),
    worker_id uuid,
    bank_name text,
    account_number text,
    system_code text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    CHECK ((account_category = 'system') = (system_code IS NOT NULL))
);
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.accounts FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.accounts (shop_id);

CREATE UNIQUE INDEX ON public.accounts (shop_id, system_code) WHERE system_code IS NOT NULL;
CREATE UNIQUE INDEX ON public.accounts (shop_id, worker_id) WHERE account_category = 'cash' AND worker_id IS NOT NULL;
CREATE TABLE public.financial_transactions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    transaction_type text NOT NULL CHECK (btrim(transaction_type) <> ''),
    source_type text NOT NULL CHECK (btrim(source_type) <> ''),
    source_id uuid,
    operation_id uuid NOT NULL,
    description text NOT NULL,
    notes text,
    reversal_of_id uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, reversal_of_id) REFERENCES public.financial_transactions(shop_id, id),
    CHECK (reversal_of_id IS NULL OR reversal_of_id <> id)
);
ALTER TABLE public.financial_transactions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.financial_transactions FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.financial_transactions (shop_id);

CREATE UNIQUE INDEX ON public.financial_transactions (shop_id, reversal_of_id) WHERE reversal_of_id IS NOT NULL;
CREATE INDEX ON public.financial_transactions (shop_id, business_date);
CREATE INDEX ON public.financial_transactions (shop_id, source_type, source_id);
CREATE TABLE public.ledger_entries (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    transaction_id uuid NOT NULL,
    account_id uuid NOT NULL,
    customer_id uuid,
    painter_id uuid,
    debit_amount bigint NOT NULL DEFAULT 0 CHECK (debit_amount >= 0),
    credit_amount bigint NOT NULL DEFAULT 0 CHECK (credit_amount >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, transaction_id) REFERENCES public.financial_transactions(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id),
    FOREIGN KEY (shop_id, customer_id) REFERENCES public.customers(shop_id, id),
    FOREIGN KEY (shop_id, painter_id) REFERENCES public.painters(shop_id, id),
    CHECK ((debit_amount > 0 AND credit_amount = 0) OR (credit_amount > 0 AND debit_amount = 0)),
    CHECK (customer_id IS NULL OR painter_id IS NULL)
);
ALTER TABLE public.ledger_entries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.ledger_entries FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.ledger_entries (shop_id);

CREATE INDEX ON public.ledger_entries (shop_id, account_id);
CREATE INDEX ON public.ledger_entries (shop_id, transaction_id);
CREATE INDEX ON public.ledger_entries (shop_id, customer_id) WHERE customer_id IS NOT NULL;
CREATE INDEX ON public.ledger_entries (shop_id, painter_id) WHERE painter_id IS NOT NULL;
CREATE TABLE public.account_transfers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    from_account_id uuid NOT NULL,
    to_account_id uuid NOT NULL,
    amount bigint NOT NULL CHECK (amount > 0),
    notes text,
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, from_account_id) REFERENCES public.accounts(shop_id, id),
    FOREIGN KEY (shop_id, to_account_id) REFERENCES public.accounts(shop_id, id),
    CHECK (from_account_id <> to_account_id)
);
ALTER TABLE public.account_transfers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.account_transfers FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.account_transfers (shop_id);

CREATE TABLE public.account_adjustments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id),
    worker_id uuid NOT NULL,
    device_id uuid NOT NULL,
    business_date date NOT NULL,
    account_id uuid NOT NULL,
    amount bigint NOT NULL CHECK (amount <> 0),
    reason text NOT NULL CHECK (btrim(reason) <> ''),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    UNIQUE (shop_id, id),
    FOREIGN KEY (shop_id, worker_id) REFERENCES public.workers(shop_id, id),
    FOREIGN KEY (shop_id, device_id) REFERENCES public.shop_devices(shop_id, id),
    FOREIGN KEY (shop_id, account_id) REFERENCES public.accounts(shop_id, id)
);
ALTER TABLE public.account_adjustments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.account_adjustments FROM PUBLIC, anon, authenticated;
CREATE INDEX ON public.account_adjustments (shop_id);

COMMIT;
