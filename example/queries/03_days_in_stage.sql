-- How long do deals spend in each stage?
-- Add up every visit a deal made to the stage first, then average across deals.
-- Deals sitting in the stage today haven't finished, so they get their own columns.
WITH per_deal AS (
  SELECT h.deal_id, h.stage_id,
         SUM(julianday(COALESCE(h.left_at, :as_of)) - julianday(h.entered_at)) AS days,
         MAX(h.left_at IS NULL)                                                AS still_there
  FROM deal_stage_history h
  JOIN deals d ON d.id = h.deal_id AND d.deleted_at IS NULL
  GROUP BY h.deal_id, h.stage_id
)
SELECT p.name AS pipeline, s.name AS stage,
       COALESCE(SUM(t.still_there = 0), 0)                          AS deals_finished,
       ROUND(AVG(CASE WHEN t.still_there = 0 THEN t.days END), 1)   AS avg_days,
       COALESCE(SUM(t.still_there = 1), 0)                          AS deals_there_now,
       ROUND(AVG(CASE WHEN t.still_there = 1 THEN t.days END), 1)   AS avg_days_so_far
FROM stages s
JOIN pipelines p ON p.id = s.pipeline_id
LEFT JOIN per_deal t ON t.stage_id = s.id
GROUP BY s.id
ORDER BY p.id, s.position;
