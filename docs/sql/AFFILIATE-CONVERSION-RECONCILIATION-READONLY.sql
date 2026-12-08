-- KAPAY Revenue OS — read-only affiliate conversion reconciliation.
-- Run only as an operator with SELECT access. No DDL/DML, no financial writes.
-- Amounts below are reported separately by currency; never sum across currencies.

WITH conversion_rollup AS (
  SELECT
    c.direction_id,
    c.offer_id,
    c.currency,
    c.status,
    count(*) AS conversion_count,
    count(*) FILTER (WHERE c.click_id IS NULL) AS conversions_without_click,
    count(*) FILTER (WHERE c.external_conversion_id IS NULL OR btrim(c.external_conversion_id) = '') AS missing_external_ids,
    min(c.occurred_at) AS first_occurred_at,
    max(c.occurred_at) AS last_occurred_at,
    sum(coalesce(c.amount, 0)) AS reported_conversion_amount
  FROM public.affiliate_conversions c
  GROUP BY c.direction_id, c.offer_id, c.currency, c.status
),
commission_rollup AS (
  SELECT
    cm.direction_id,
    cm.offer_id,
    cm.currency,
    cm.status,
    count(*) AS commission_count,
    count(*) FILTER (WHERE cm.conversion_id IS NULL) AS commissions_without_conversion,
    sum(cm.amount) AS commission_amount
  FROM public.affiliate_commissions cm
  GROUP BY cm.direction_id, cm.offer_id, cm.currency, cm.status
)
SELECT
  coalesce(cr.direction_id, mr.direction_id) AS direction_id,
  coalesce(cr.offer_id, mr.offer_id) AS offer_id,
  coalesce(cr.currency, mr.currency) AS currency,
  cr.status AS conversion_status,
  cr.conversion_count,
  cr.conversions_without_click,
  cr.missing_external_ids,
  cr.first_occurred_at,
  cr.last_occurred_at,
  cr.reported_conversion_amount,
  mr.status AS commission_status,
  mr.commission_count,
  mr.commissions_without_conversion,
  mr.commission_amount,
  CASE
    WHEN cr.direction_id IS NULL THEN 'commission_without_conversion_group'
    WHEN mr.direction_id IS NULL THEN 'conversion_without_commission_group'
    ELSE 'compare_status_and_amounts'
  END AS reconciliation_flag
FROM conversion_rollup cr
FULL OUTER JOIN commission_rollup mr
  ON mr.direction_id = cr.direction_id
 AND mr.offer_id IS NOT DISTINCT FROM cr.offer_id
 AND mr.currency = cr.currency
 AND mr.status = cr.status
ORDER BY 1, 2, 3, 4, 5;
