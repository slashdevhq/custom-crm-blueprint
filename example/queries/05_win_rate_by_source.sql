-- Which sources turn into customers?
-- Win rate = won / (won + lost). Open deals are shown, and left out of the rate.
SELECT p.name                                      AS pipeline,
       COALESCE(s.name, 'Not recorded')            AS source,
       SUM(d.status = 'won')                       AS won,
       SUM(d.status = 'lost')                      AS lost,
       SUM(d.status = 'open')                      AS still_open,
       ROUND(100.0 * SUM(d.status = 'won') / NULLIF(SUM(d.status <> 'open'), 0), 1) AS win_rate_pct
FROM deals d
JOIN pipelines p ON p.id = d.pipeline_id
LEFT JOIN sources s ON s.id = d.source_id
WHERE d.deleted_at IS NULL
GROUP BY p.id, d.source_id
ORDER BY p.id, win_rate_pct IS NULL, win_rate_pct DESC, won DESC;
