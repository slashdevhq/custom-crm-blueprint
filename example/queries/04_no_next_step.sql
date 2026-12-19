-- Which open deals have nobody about to do anything?
-- A next step is an unfinished task due today or later. An overdue task doesn't count,
-- and neither does one without a date.
WITH open_tasks AS (  -- one row per deal
  SELECT deal_id, SUM(due_on >= date(:as_of)) AS upcoming, COUNT(*) AS unfinished
  FROM tasks
  WHERE completed_at IS NULL
  GROUP BY deal_id
),
last_touch AS (  -- one row per deal
  SELECT l.deal_id, MAX(a.occurred_at) AS occurred_at
  FROM activity_links l
  JOIN activities a ON a.id = l.activity_id
  WHERE a.deleted_at IS NULL AND a.occurred_at <= :as_of
  GROUP BY l.deal_id
)
SELECT d.name AS deal, s.name AS stage, u.full_name AS owner, d.amount, d.currency,
       CASE WHEN t.unfinished > 0 THEN 'overdue or undated task' ELSE 'no task' END   AS why,
       CAST(julianday(:as_of) - julianday(a.occurred_at) AS INTEGER)       AS days_since_contact
FROM deals d
JOIN stages s ON s.id = d.stage_id
LEFT JOIN users u ON u.id = d.owner_id
LEFT JOIN open_tasks t ON t.deal_id = d.id
LEFT JOIN last_touch a ON a.deal_id = d.id
WHERE d.status = 'open' AND d.deleted_at IS NULL AND COALESCE(t.upcoming, 0) = 0
ORDER BY d.currency, d.amount IS NULL, d.amount DESC, d.id;
