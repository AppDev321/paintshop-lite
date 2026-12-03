-- Draft migration: generate a CLI migration and copy this file before applying.
BEGIN;
-- Self-only membership lookup; no client can modify membership.
GRANT SELECT (user_id,is_active) ON public.super_admins TO authenticated;
CREATE POLICY admin_self_read ON public.super_admins FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()) AND coalesce((SELECT auth.jwt()->>'is_anonymous'),'true') = 'false');
CREATE FUNCTION public.admin_access() RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
SELECT jsonb_build_object('status', CASE
WHEN auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','true') <> 'false' THEN 'denied'
WHEN NOT EXISTS (SELECT 1 FROM public.super_admins WHERE user_id = auth.uid() AND is_active) THEN 'denied'
WHEN coalesce(auth.jwt()->>'aal','') <> 'aal2' THEN 'mfa_required'
ELSE 'authorized' END);
$$;
REVOKE ALL ON FUNCTION public.admin_access() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_access() TO authenticated;
GRANT SELECT ON public.shops, public.shop_subscriptions TO authenticated;
CREATE POLICY admin_shop_read ON public.shops FOR SELECT TO authenticated
USING ((SELECT public.admin_access()->>'status') = 'authorized');
CREATE POLICY admin_subscription_read ON public.shop_subscriptions FOR SELECT TO authenticated
USING ((SELECT public.admin_access()->>'status') = 'authorized');
-- Only safe shop fields are writable; activation and mode transitions are separate.
GRANT INSERT (name,owner_name,phone,address,connectivity_mode,max_devices) ON public.shops TO authenticated;
GRANT UPDATE (name,owner_name,phone,address) ON public.shops TO authenticated;
CREATE POLICY admin_shop_insert ON public.shops FOR INSERT TO authenticated
WITH CHECK ((SELECT public.admin_access()->>'status') = 'authorized'
AND length(trim(name)) > 0 AND length(trim(owner_name)) > 0 AND length(trim(phone)) > 0
AND (connectivity_mode <> 'offline_only' OR max_devices = 1));
CREATE POLICY admin_shop_update ON public.shops FOR UPDATE TO authenticated
USING ((SELECT public.admin_access()->>'status') = 'authorized')
WITH CHECK ((SELECT public.admin_access()->>'status') = 'authorized'
AND length(trim(name)) > 0 AND length(trim(owner_name)) > 0 AND length(trim(phone)) > 0);
CREATE FUNCTION public.touch_admin_shop() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN NEW.updated_at := now(); NEW.version := OLD.version + 1; RETURN NEW; END;
$$;
CREATE TRIGGER admin_shop_touch BEFORE UPDATE ON public.shops
FOR EACH ROW EXECUTE FUNCTION public.touch_admin_shop();
REVOKE ALL ON FUNCTION public.touch_admin_shop() FROM PUBLIC, anon, authenticated;
COMMIT;
