-- Weights with 3 decimals in the places where the database itself rounded
-- them to 2 before sending them to the app:
--   get_pricing_analytics        kg totals
--   get_profitability_breakdown  total_kg
--   fn_ledger_on_invoice_approve the "18.125kg @ ₹145" text of NEW entries
-- Amounts, rates and percentages are not touched. Stored weights were never
-- rounded. Safe to run twice.

DO $patch$
DECLARE
  d text;
  p record;
  n int;
  cur text := '';
BEGIN
  FOR p IN
    SELECT * FROM (VALUES
      ('get_pricing_analytics', 'ROUND(SUM(weight_kg)::numeric,2)', 1),
      ('get_pricing_analytics', 'ROUND(COALESCE(SUM(weight_kg),0)::numeric,2)', 1),
      ('get_pricing_analytics', 'ROUND(SUM(wt)::numeric,2)', 6),
      ('get_pricing_analytics', 'ROUND(COALESCE(SUM(wt),0)::numeric,2)', 2),
      ('get_pricing_analytics', 'ROUND((SELECT kg_sold FROM rev_total)::numeric,2)', 1),
      ('get_pricing_analytics', 'ROUND((SELECT kg_purchased FROM cost_total)::numeric,2)', 1),
      ('get_profitability_breakdown', 'ROUND(SUM(g.weight_kg)::numeric, 2)', 1),
      ('fn_ledger_on_invoice_approve', 'ROUND(ii.weight_kg, 2) || ''kg @', 1)
    ) v(fn, old_txt, cnt)
  LOOP
    SELECT replace(pg_get_functiondef(x.oid), chr(13), '') INTO STRICT d
    FROM pg_proc x JOIN pg_namespace s ON s.oid = x.pronamespace
    WHERE s.nspname = 'public' AND x.proname = p.fn;

    n := (length(d) - length(replace(d, p.old_txt, ''))) / length(p.old_txt);
    IF n = 0 AND position(regexp_replace(p.old_txt, '2\)', '3)') in d) > 0 THEN
      RAISE NOTICE '%: already patched', p.fn;
      CONTINUE;
    END IF;
    IF n <> p.cnt THEN
      RAISE EXCEPTION '%: expected % match(es) of %, found %', p.fn, p.cnt, p.old_txt, n;
    END IF;
    EXECUTE replace(d, p.old_txt, regexp_replace(p.old_txt, '2\)', '3)'));
  END LOOP;
END
$patch$;
