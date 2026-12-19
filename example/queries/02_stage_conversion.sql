-- Of the deals that got as far as each stage, how many went further?
-- A deal counts as reaching a stage if it was ever in it or in a later one, so
-- skipped stages and moves backwards don't distort the numbers.
-- Deals still open at their furthest stage are undecided. They are shown, and left out of the rate.
WITH furthest AS (  -- one row per deal, however many times it moved
  SELECT d.id, d.pipeline_id, d.status, MAX(s.position) AS position
  FROM deals d
  JOIN deal_stage_history h ON h.deal_id = d.id
  JOIN stages s ON s.id = h.stage_id AND s.pipeline_id = d.pipeline_id
  WHERE d.deleted_at IS NULL
  GROUP BY d.id
),
counted AS (
  SELECT s.id, s.pipeline_id, s.name, s.position,
         COUNT(f.id)                                                         AS reached,
         COALESCE(SUM(f.position > s.position OR f.status = 'won'), 0)       AS moved_on,
         COALESCE(SUM(f.position = s.position AND f.status = 'lost'), 0)     AS lost_here,
         COALESCE(SUM(f.position = s.position AND f.status = 'open'), 0)     AS undecided
  FROM stages s
  LEFT JOIN furthest f ON f.pipeline_id = s.pipeline_id AND f.position >= s.position
  GROUP BY s.id
)
SELECT p.name AS pipeline, c.name AS stage, c.reached, c.moved_on, c.lost_here, c.undecided,
       ROUND(100.0 * c.moved_on / NULLIF(c.moved_on + c.lost_here, 0), 1) AS moved_on_pct
FROM counted c
JOIN pipelines p ON p.id = c.pipeline_id
ORDER BY p.id, c.position;
