-- Rollback-only checks after all prerequisite drafts are installed.
BEGIN;
DO $$
BEGIN
 IF has_function_privilege('anon','public.sync_product(uuid,uuid,uuid,text,uuid,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','private.sync_catalogue_lookup(uuid,uuid,text,uuid,text)','EXECUTE')
 OR has_table_privilege('authenticated','public.product_variants','INSERT')
 THEN RAISE EXCEPTION 'Unsafe catalogue privileges'; END IF;
 IF EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='product_variants'
 AND column_name='sale_rate' AND is_nullable<>'YES') THEN RAISE EXCEPTION 'Nullable rate mismatch'; END IF;
END;
$$;
ROLLBACK;
-- Fixture tests still required: nullable rate, positive rate, same ID replay,
-- duplicate lookup/variant, cross-tenant ID, stale version, inactive actor,
-- concurrent lookup IDs, and atomic rollback. Excel import dispatch must be
-- verified against its actual operation recorder before declaring support.
