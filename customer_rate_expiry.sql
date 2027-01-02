-- Customer (cutting) rate: saving the same amount again after it expired.
--
-- set_customer_rate() skipped a save when the type and amount matched the
-- current rate, without looking at the dates. A rate that had expired could
-- therefore not be renewed with the same amount: the app said "saved", but the
-- shop stayed on the zone rate. Now a save is skipped only when the expiry date
-- is the same too and the current rate already covers the chosen start date.
--
-- No stored rate changes. Safe to run twice.

DO $patch$
DECLARE
  d text;
  p record;
  n int;
BEGIN
  SELECT replace(pg_get_functiondef(x.oid), chr(13), '') INTO STRICT d
  FROM pg_proc x JOIN pg_namespace s ON s.oid = x.pronamespace
  WHERE s.nspname = 'public' AND x.proname = 'set_customer_rate';

  IF position('v_cur_expiry' in d) > 0 THEN
    RAISE NOTICE 'already patched';
    RETURN;
  END IF;

  FOR p IN
    SELECT * FROM (VALUES
      (1, '  v_cur_adj  numeric;',
          '  v_cur_adj  numeric;
  v_cur_start  date;
  v_cur_expiry date;'),
      (2, 'SELECT pricing_type, rate_per_kg, adjustment_value
  INTO v_cur_type, v_cur_rate, v_cur_adj',
          'SELECT pricing_type, rate_per_kg, adjustment_value, effective_date, expiry_date
  INTO v_cur_type, v_cur_rate, v_cur_adj, v_cur_start, v_cur_expiry'),
      (3, 'AND v_cur_adj = v_new_adj THEN',
          'AND v_cur_adj = v_new_adj
     AND v_cur_expiry IS NOT DISTINCT FROM p_expiry_date AND v_cur_start <= p_effective_date THEN')
    ) v(i, old_txt, new_txt) ORDER BY i
  LOOP
    n := (length(d) - length(replace(d, p.old_txt, ''))) / length(p.old_txt);
    IF n <> 1 THEN
      RAISE EXCEPTION 'part %: expected 1 match, found %', p.i, n;
    END IF;
    d := replace(d, p.old_txt, p.new_txt);
  END LOOP;

  EXECUTE d;
END
$patch$;
