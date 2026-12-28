-- 02_n8n_0830_gate.sql
-- This is the query n8n runs at 08:30 (Stockholm time). It gets the check result for one date.
-- The Power Automate flow uses the same query, but gets the date from the alert.
-- If I change it here, I also need to paste it into the BigQuery node in both flows.
--
-- It always returns one row. If the date has no data, the LEFT JOIN finds nothing and the status is NO_DATA.
-- n8n starts the Claude investigation when the status is ANOMALY or NO_DATA. Anything else means no email.
-- =====================================================================

-- The demo data ends on 2026-12-20, so I set the date by hand. Dates to test with:
--   2026-12-19  normal day, no email
--   2026-12-20  data only partly loaded
--   2026-12-04  consent denied spike
--   2026-12-12  mobile conversion falls
-- With live data, use this instead: DATE_SUB(CURRENT_DATE('Europe/Stockholm'), INTERVAL 1 DAY)
WITH run_config AS (
  SELECT DATE '2026-12-20' AS check_date
)

SELECT
  run_config.check_date,
  IFNULL(checks.status, 'NO_DATA') AS status,
  checks.sessions_check,
  checks.conversion_rate_check,
  checks.average_order_value_check
FROM run_config
LEFT JOIN analytics_reporting.vw_daily_metric_checks AS checks
  ON checks.event_date = run_config.check_date;
