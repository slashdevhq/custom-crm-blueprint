-- How much is in each stage right now?
-- Open deals only. One row per stage and currency: never add dollars to euros.
-- Deals without an amount are counted, so you can see how much the total leaves out.
SELECT p.name                                   AS pipeline,
       s.name                                   AS stage,
       d.currency,
       COUNT(d.id)                              AS open_deals,
       COALESCE(SUM(d.amount), 0)               AS value,
       COUNT(d.id) - COUNT(d.amount)            AS no_amount_yet
FROM stages s
JOIN pipelines p ON p.id = s.pipeline_id
LEFT JOIN deals d ON d.stage_id = s.id AND d.status = 'open' AND d.deleted_at IS NULL
GROUP BY p.id, s.id, d.currency
ORDER BY p.id, s.position, d.currency;
