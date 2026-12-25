-- Customer expense (Ledger > customer > Expense button).
--
-- An expense paid on behalf of a customer. Saved as a ledger debit with
-- source_type 'customer_expense', so it adds to the customer's outstanding.
-- It is not a sale and not the trader's own expense: it never touches
-- invoices, stock, collections or P&L.
--
-- 1. record_customer_expense(): saves the entry (trader admin / accountant of
--    that customer's trader only).
-- 2. fn_update_retailer_outstanding / get_retailer_dashboard: "total
--    purchases" leaves customer expenses out. Outstanding is unchanged there
--    (it already sums every ledger entry).
--
-- Safe to run twice.

CREATE OR REPLACE FUNCTION public.record_customer_expense(
  p_retailer_id uuid,
  p_amount      numeric,
  p_reason      text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  v_uid    uuid := auth.uid();
  v_trader uuid;
  v_reason text := btrim(COALESCE(p_reason, ''));
  v_id     uuid;
BEGIN
  SELECT trader_id INTO v_trader FROM retailers WHERE id = p_retailer_id;
  IF v_trader IS NULL THEN
    RAISE EXCEPTION 'Customer not found.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM user_roles
    WHERE user_id = v_uid AND trader_id = v_trader AND is_active = true
      AND role IN ('trader_admin', 'accountant')
  ) THEN
    RAISE EXCEPTION 'You do not have access to this customer.';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Expense amount must be more than 0.';
  END IF;
  IF v_reason = '' THEN
    RAISE EXCEPTION 'Please enter a reason.';
  END IF;

  INSERT INTO ledger_entries(
    trader_id, retailer_id, entry_type, amount, payment_mode,
    source_type, description, entry_date, recorded_by
  ) VALUES (
    v_trader, p_retailer_id, 'debit', p_amount, 'adjustment',
    'customer_expense', 'Expense: ' || v_reason,
    (now() AT TIME ZONE 'Asia/Kolkata')::date, v_uid
  ) RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'success', true,
    'entry_id', v_id,
    'outstanding', get_retailer_outstanding(p_retailer_id)
  );
END;
$fn$;

REVOKE ALL ON FUNCTION public.record_customer_expense(uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_customer_expense(uuid, numeric, text) TO authenticated;

DO $patch$
DECLARE
  d text;
  p record;
  n int;
BEGIN
  FOR p IN
    SELECT * FROM (VALUES
      ('fn_update_retailer_outstanding',
       'source_type NOT IN (''opening_balance'', ''payment_reversal'',',
       'source_type NOT IN (''opening_balance'', ''payment_reversal'', ''customer_expense'','),
      ('get_retailer_dashboard',
       'entry_type=''debit'' AND source_type != ''opening_balance''',
       'entry_type=''debit'' AND source_type NOT IN (''opening_balance'', ''customer_expense'')')
    ) v(fn, old_txt, new_txt)
  LOOP
    SELECT replace(pg_get_functiondef(x.oid), chr(13), '') INTO STRICT d
    FROM pg_proc x JOIN pg_namespace s ON s.oid = x.pronamespace
    WHERE s.nspname = 'public' AND x.proname = p.fn;

    IF position('customer_expense' in d) > 0 THEN
      RAISE NOTICE '% already patched', p.fn;
      CONTINUE;
    END IF;
    n := (length(d) - length(replace(d, p.old_txt, ''))) / length(p.old_txt);
    IF n <> 1 THEN
      RAISE EXCEPTION '%: expected 1 match, found %', p.fn, n;
    END IF;
    EXECUTE replace(d, p.old_txt, p.new_txt);
  END LOOP;
END
$patch$;
