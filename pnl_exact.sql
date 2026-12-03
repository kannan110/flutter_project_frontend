-- P&L Statement (get_pnl_statement): three fixes so the figures are exact.
--
-- 1. Purchase rate not entered yet: the batch's purchase cost is 0, which was
--    used as a real cost of ₹0 and marked final — so the whole sale showed as
--    profit. Now a cost of 0 counts as "not costed yet": COGS / Gross Profit /
--    Net Profit show as Pending (the screen already shows the orange banner)
--    until the purchase rate is entered.
-- 2. Losses were counted once per DELIVERY of a batch (batch_costing joined to
--    deliveries), so a batch with 5 deliveries had its loss counted 5 times.
--    Now each batch's loss is counted once.
-- 3. Losses are put on the batch's own date (the DC / batch date), not the
--    day the shift was closed — so a back-dated shift closed the next day
--    shows its loss on its own day (same rule as Retailer Purchase Wt Loss).
--    Only closed shifts count, as before; "final" still needs the shift to
--    be approved.
--
-- Patched in place; stops with an error if the function doesn't look as
-- expected. Safe to run twice.
DO $patch$
DECLARE
  d text;
  v_fn regprocedure := 'public.get_pnl_statement(uuid,date,date,text)'::regprocedure;
  r text[][];
  i int;
  n int;
BEGIN
  d := replace(pg_get_functiondef(v_fn), chr(13), '');
  IF position('-- P&L exact: cost of 0 = not costed yet' in d) > 0 THEN
    RAISE NOTICE 'get_pnl_statement already patched';
    RETURN;
  END IF;

  r := ARRAY[
    -- 1. cost: 0 is not a cost
    ARRAY[E'        WHEN bc.purchase_amount IS NOT NULL AND bc.delivered_kg > 0\n',
          E'        -- P&L exact: cost of 0 = not costed yet (purchase rate not entered)\n        WHEN bc.purchase_amount > 0 AND bc.delivered_kg > 0\n'],
    ARRAY[E'        WHEN bc.purchase_rate_per_kg IS NOT NULL\n',
          E'        WHEN bc.purchase_rate_per_kg > 0\n'],
    ARRAY[E'        WHEN ii.house_cost_per_kg IS NOT NULL\n',
          E'        WHEN ii.house_cost_per_kg > 0\n'],
    ARRAY[E'      CASE WHEN bc.purchase_amount IS NULL AND ii.house_cost_per_kg IS NULL THEN ''estimated'' ELSE ''final'' END AS line_status\n',
          E'      CASE WHEN COALESCE(bc.purchase_amount, 0) > 0 OR COALESCE(ii.house_cost_per_kg, 0) > 0 THEN ''final'' ELSE ''estimated'' END AS line_status\n'],
    -- 2 + 3. losses: once per batch, on the batch date
    ARRAY[E'      DATE(ds.shift_end_at)                            AS dt,\n',
          E'      db.batch_date                                    AS dt,\n'],
    ARRAY[E'    FROM batch_costing bc\n    JOIN deliveries      d  ON d.batch_id  = bc.batch_id\n    JOIN delivery_shifts ds ON ds.id       = d.delivery_shift_id\n    WHERE d.trader_id = p_trader_id\n      AND DATE(ds.shift_end_at) BETWEEN p_from_date AND p_to_date\n    GROUP BY DATE(ds.shift_end_at)\n',
          E'    FROM batch_costing bc\n    JOIN delivery_batches db ON db.id = bc.batch_id\n    JOIN delivery_shifts  ds ON ds.id = db.shift_id\n    WHERE db.trader_id = p_trader_id\n      AND ds.shift_end_at IS NOT NULL\n      AND db.batch_date BETWEEN p_from_date AND p_to_date\n    GROUP BY db.batch_date\n']
  ];

  FOR i IN 1 .. array_length(r, 1) LOOP
    n := (length(d) - length(replace(d, r[i][1], ''))) / length(r[i][1]);
    IF n <> 1 THEN
      RAISE EXCEPTION 'get_pnl_statement: part % expected 1 match, found %', i, n;
    END IF;
    d := replace(d, r[i][1], r[i][2]);
  END LOOP;

  EXECUTE d;
END
$patch$;
