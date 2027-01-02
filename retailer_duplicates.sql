-- Add Retailer without duplicates, and delete an unused duplicate.
--
-- 1. create_retailer_v1(): saves the shop, its customer (cutting) rates and its
--    opening balance together. If any part fails, nothing is saved, so trying
--    again can't add the shop twice. If a shop with the same name already
--    exists it saves nothing and returns the existing one(s), unless
--    p_allow_duplicate is true.
--    Runs as the caller, so the existing access rules on retailers apply.
-- 2. delete_unused_retailer(): permanently deletes a customer that was never
--    used (no orders, invoices, ledger entries, ...), with its rates. Trader
--    admin only. Anything with history is refused; deactivate those instead.
--
-- No existing data changes. Safe to run twice.

CREATE OR REPLACE FUNCTION public.create_retailer_v1(
  p_trader_id       uuid,
  p_retailer        jsonb,
  p_pricing_type    text    DEFAULT NULL,
  p_rates           jsonb   DEFAULT '[]'::jsonb,
  p_opening_amount  numeric DEFAULT 0,
  p_opening_date    text    DEFAULT NULL,
  p_opening_note    text    DEFAULT NULL,
  p_allow_duplicate boolean DEFAULT false
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $fn$
DECLARE
  v_name  text := btrim(COALESCE(p_retailer->>'shop_name', ''));
  v_key   text := lower(regexp_replace(btrim(COALESCE(p_retailer->>'shop_name', '')), '\s+', ' ', 'g'));
  v_found jsonb;
  v_id    uuid;
  v_rate  jsonb;
  v_val   numeric;
  v_rates int := 0;
BEGIN
  IF v_name = '' THEN
    RAISE EXCEPTION 'Shop name is required.';
  END IF;

  -- Two saves of the same name wait for each other (double tap, two phones).
  PERFORM pg_advisory_xact_lock(hashtextextended(p_trader_id::text || '|' || v_key, 0));

  IF NOT COALESCE(p_allow_duplicate, false) THEN
    SELECT jsonb_agg(jsonb_build_object(
             'id', r.id, 'shop_name', r.shop_name, 'phone', r.phone,
             'is_active', r.is_active, 'zone_name', z.zone_name)
             ORDER BY r.is_active DESC, r.created_at)
    INTO v_found
    FROM retailers r
    LEFT JOIN zones z ON z.id = r.zone_id
    WHERE r.trader_id = p_trader_id
      AND lower(regexp_replace(btrim(r.shop_name), '\s+', ' ', 'g')) = v_key;
    IF v_found IS NOT NULL THEN
      RETURN jsonb_build_object('status', 'duplicate', 'existing', v_found);
    END IF;
  END IF;

  INSERT INTO retailers (
    trader_id, shop_name, shop_name_tamil, owner_name, phone, address, city,
    credit_limit, zone_id, area_id, supervisor_id, is_active
  ) VALUES (
    p_trader_id, v_name,
    NULLIF(btrim(p_retailer->>'shop_name_tamil'), ''),
    NULLIF(btrim(p_retailer->>'owner_name'), ''),
    NULLIF(btrim(p_retailer->>'phone'), ''),
    NULLIF(btrim(p_retailer->>'address'), ''),
    NULLIF(btrim(p_retailer->>'city'), ''),
    COALESCE((p_retailer->>'credit_limit')::numeric, 100000),
    (p_retailer->>'zone_id')::uuid,
    (p_retailer->>'area_id')::uuid,
    (p_retailer->>'supervisor_id')::uuid,
    true
  ) RETURNING id INTO v_id;

  FOR v_rate IN SELECT * FROM jsonb_array_elements(COALESCE(p_rates, '[]'::jsonb)) LOOP
    v_val := (v_rate->>'value')::numeric;
    PERFORM set_customer_rate(
      p_trader_id        => p_trader_id,
      p_retailer_id      => v_id,
      p_product_id       => (v_rate->>'product_id')::uuid,
      p_pricing_type     => p_pricing_type,
      p_rate_per_kg      => CASE WHEN p_pricing_type IN ('fixed', 'contract') THEN v_val END,
      p_adjustment_value => CASE WHEN p_pricing_type IN ('fixed', 'contract') THEN NULL ELSE v_val END);
    v_rates := v_rates + 1;
  END LOOP;

  IF COALESCE(p_opening_amount, 0) > 0 THEN
    PERFORM set_retailer_opening_balance(
      p_retailer_id => v_id,
      p_amount      => p_opening_amount,
      p_as_of_date  => p_opening_date,
      p_note        => p_opening_note);
  END IF;

  RETURN jsonb_build_object('status', 'created', 'id', v_id, 'rates_saved', v_rates);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.delete_unused_retailer(p_retailer_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_r   retailers%ROWTYPE;
  v_old jsonb;
BEGIN
  SELECT * INTO v_r FROM retailers WHERE id = p_retailer_id FOR UPDATE;
  IF v_r.id IS NULL OR NOT EXISTS (
    SELECT 1 FROM user_roles
    WHERE user_id = v_uid AND trader_id = v_r.trader_id
      AND is_active = true AND role = 'trader_admin'
  ) THEN
    RAISE EXCEPTION 'Customer not found, or you are not allowed to delete it.';
  END IF;

  -- Checked one by one because some of these would otherwise be deleted along
  -- with the customer instead of stopping it.
  IF EXISTS (SELECT 1 FROM orders                          WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM deliveries                      WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM invoices                        WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM ledger_entries                  WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM credit_notes                    WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM return_entries                  WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM retailer_payments               WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM retailer_complaints             WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM retailer_delivery_confirmations WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM crate_retailer_balance          WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM pricing_rules                   WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM retailer_users                  WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM retailer_otp_sessions           WHERE retailer_id = p_retailer_id)
  OR EXISTS (SELECT 1 FROM retailer_transfers
             WHERE p_retailer_id IN (from_retailer_id, to_retailer_id))
  THEN
    RAISE EXCEPTION 'This customer has orders, ledger entries or other records, so it can''t be deleted. Deactivate it instead.';
  END IF;

  SELECT to_jsonb(v_r) || jsonb_build_object('rates',
           COALESCE((SELECT jsonb_agg(to_jsonb(rr)) FROM retailer_rates rr
                     WHERE rr.retailer_id = p_retailer_id), '[]'::jsonb))
  INTO v_old;

  DELETE FROM retailer_rates WHERE retailer_id = p_retailer_id;
  DELETE FROM retailers      WHERE id = p_retailer_id;

  INSERT INTO audit_log (trader_id, user_id, action, table_name, record_id, old_values)
  VALUES (v_r.trader_id, v_uid, 'delete_unused_retailer', 'retailers', p_retailer_id, v_old);

  RETURN jsonb_build_object('success', true, 'id', p_retailer_id);
END;
$fn$;

REVOKE ALL ON FUNCTION public.create_retailer_v1(uuid, jsonb, text, jsonb, numeric, text, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delete_unused_retailer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_retailer_v1(uuid, jsonb, text, jsonb, numeric, text, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_unused_retailer(uuid) TO authenticated;
