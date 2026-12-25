-- Daily Report totals (daily_report_summary): leave out undone deliveries.
--
-- An undone delivery keeps status = 'delivered' and its 'delivered' stock row;
-- the undo is recorded as is_undone = true. The totals still counted it in
-- Birds Delivered, Kg Delivered and Cash Collected.
--
-- Patched in place; stops with an error if the function doesn't look as
-- expected. Safe to run twice.
DO $patch$
DECLARE
  d text;
  v_fn regprocedure := 'public.daily_report_summary(uuid,date)'::regprocedure;
  v_live text := ' AND NOT EXISTS (SELECT 1 FROM deliveries ud WHERE ud.id = stock_ledger.reference_id AND ud.is_undone = true)';
  r text[][];
  i int;
  n int;
BEGIN
  d := replace(pg_get_functiondef(v_fn), chr(13), '');
  IF position('ud.is_undone' in d) > 0 THEN
    RAISE NOTICE 'daily_report_summary already patched';
    RETURN;
  END IF;

  r := ARRAY[
    ARRAY['SUM(quantity_birds),0) FROM stock_ledger WHERE trader_id=p_trader_id AND entry_date=p_date AND movement_type=''delivered''',
          'SUM(quantity_birds),0) FROM stock_ledger WHERE trader_id=p_trader_id AND entry_date=p_date AND movement_type=''delivered''' || v_live],
    ARRAY['SUM(quantity_kg),0) FROM stock_ledger WHERE trader_id=p_trader_id AND entry_date=p_date AND movement_type=''delivered''',
          'SUM(quantity_kg),0) FROM stock_ledger WHERE trader_id=p_trader_id AND entry_date=p_date AND movement_type=''delivered''' || v_live],
    ARRAY['AND DATE(d.delivered_at)=p_date)',
          'AND DATE(d.delivered_at)=p_date AND d.is_undone IS NOT TRUE)']
  ];

  FOR i IN 1 .. array_length(r, 1) LOOP
    n := (length(d) - length(replace(d, r[i][1], ''))) / length(r[i][1]);
    IF n <> 1 THEN
      RAISE EXCEPTION 'daily_report_summary: part % expected 1 match, found %', i, n;
    END IF;
    d := replace(d, r[i][1], r[i][2]);
  END LOOP;

  EXECUTE d;
END
$patch$;
