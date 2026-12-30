-- Retailer Purchase report: overall weight loss %, shrinkage %, mortality %
-- and mortality weight.
--
-- Adds to get_retailer_purchase_bird_types, for "all_loss", "loss" (picked bird
-- type) and every "by_type" row:
--   mortality_kg   dead weight recorded in the shifts (delivery + Close Shift)
--   mortality_pct  mortality_kg / DC kg
--   overall_pct    (shrinkage + mortality) / DC kg
-- "loss_pct" is unchanged for "all_loss": it is the shrinkage %, the same
-- figure as the Shrinkage report.
--
-- Also corrected, per bird type only: an undone delivery no longer counts as
-- delivered when working out that bird type's loss.
--
-- Read-only report function; no stored data changes. Safe to run twice.

DO $patch$
DECLARE
  d text;
  p record;
  n int;
BEGIN
  SELECT replace(pg_get_functiondef(x.oid), chr(13), '') INTO STRICT d
  FROM pg_proc x JOIN pg_namespace s ON s.oid = x.pronamespace
  WHERE s.nspname = 'public' AND x.proname = 'get_retailer_purchase_bird_types';

  IF position('mortality_pct' in d) > 0 THEN
    RAISE NOTICE 'already patched';
    RETURN;
  END IF;

  FOR p IN
    SELECT * FROM (VALUES
      (1, 'SELECT bls.shift_id, bls.dc_total_weight_kg, bls.unaccounted_loss_kg',
          'SELECT bls.shift_id, bls.dc_total_weight_kg, bls.unaccounted_loss_kg,
           COALESCE(bls.mortality_weight_kg, 0) AS mortality_kg'),
      (2, 'THEN sl.quantity_kg ELSE 0 END) AS out_kg',
          'THEN sl.quantity_kg
                    WHEN sl.movement_type = ''delivery_reversed'' THEN -sl.quantity_kg
                    ELSE 0 END) AS out_kg,
           SUM(CASE WHEN sl.movement_type = ''mortality''
                    THEN sl.quantity_kg ELSE 0 END) AS mort_kg'),
      (3, 'THEN round(SUM(GREATEST(0, in_kg - out_kg)) / SUM(in_kg) * 100, 2) END AS loss_pct',
          'THEN round(SUM(GREATEST(0, in_kg - out_kg)) / SUM(in_kg) * 100, 2) END AS loss_pct,
           SUM(mort_kg) AS mortality_kg,
           CASE WHEN SUM(in_kg) > 0
                THEN round(SUM(mort_kg) / SUM(in_kg) * 100, 2) END AS mortality_pct,
           CASE WHEN SUM(in_kg) > 0
                THEN round((SUM(GREATEST(0, in_kg - out_kg)) + SUM(mort_kg)) / SUM(in_kg) * 100, 2) END AS overall_pct'),
      (4, 'THEN round(SUM(ls.unaccounted_loss_kg) / SUM(ls.dc_total_weight_kg) * 100, 2) END)',
          'THEN round(SUM(ls.unaccounted_loss_kg) / SUM(ls.dc_total_weight_kg) * 100, 2) END,
        ''mortality_kg'', COALESCE(SUM(ls.mortality_kg), 0),
        ''mortality_pct'', CASE WHEN SUM(ls.dc_total_weight_kg) > 0
          THEN round(SUM(ls.mortality_kg) / SUM(ls.dc_total_weight_kg) * 100, 2) END,
        ''overall_pct'', CASE WHEN SUM(ls.dc_total_weight_kg) > 0
          THEN round((SUM(ls.unaccounted_loss_kg) + SUM(ls.mortality_kg)) / SUM(ls.dc_total_weight_kg) * 100, 2) END)'),
      (5, '''loss_pct'', tl.loss_pct)',
          '''loss_pct'', tl.loss_pct,
        ''mortality_kg'', tl.mortality_kg, ''mortality_pct'', tl.mortality_pct, ''overall_pct'', tl.overall_pct)'),
      (6, 'MAX(tl.loss_pct) AS loss_pct',
          'MAX(tl.loss_pct) AS loss_pct,
               MAX(tl.mortality_kg) AS mortality_kg,
               MAX(tl.mortality_pct) AS mortality_pct,
               MAX(tl.overall_pct) AS overall_pct')
    ) v(i, old_txt, new_txt)
    ORDER BY i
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
