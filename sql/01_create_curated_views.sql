-- 01_create_curated_views.sql
-- This creates the two views that Claude and n8n read. Run it as the project OWNER, after the CSV is loaded.
-- It can be run again at any time, for example after changing a threshold.
--
-- user_pseudo_id and session_id are only used in here to identify sessions. They must never be output columns.
-- Remember to authorise analytics_reporting on analytics_raw as well (docs/setup.md, step 5).
-- =====================================================================

-- View 1: vw_journey_daily_baselines
-- Question it answers: if a metric is unusual, where is it coming from?
-- One row per date, device, channel and consent state, with plain daily counts.
CREATE OR REPLACE VIEW analytics_reporting.vw_journey_daily_baselines AS

-- Step 1: number the rows of each session, oldest first.
-- In real GA4 data a session can have rows on two dates or with two channels. Only row 1 is counted as the session,
-- so it lands on one date and in one segment.
WITH numbered AS (
  SELECT
    *,
    CONCAT(CAST(user_pseudo_id AS STRING), '-', CAST(session_id AS STRING)) AS session_key,
    ROW_NUMBER() OVER (
      PARTITION BY user_pseudo_id, session_id
      ORDER BY event_date, session_start_hour
    ) AS row_num
  FROM analytics_raw.ga4_sessions
)

-- Step 2: daily counts per segment.
-- Consent-denied rows have no ids, so session_key is NULL. They are not sessions, but their purchases still count.
-- Purchases and revenue use all rows, not only row 1, because the purchase often comes later in the session.
-- Sessions can be added up across segments because of row 1. Users can't: the same user comes back on other days and devices.
SELECT
  event_date,
  device_category,
  default_channel_group,
  analytics_consent_state,
  COUNTIF(session_key IS NOT NULL AND row_num = 1) AS sessions,
  COUNTIF(session_key IS NULL) AS cookieless_pings,
  SUM(purchases) AS purchases,
  CAST(SUM(revenue) AS FLOAT64) AS total_revenue
FROM numbered
GROUP BY event_date, device_category, default_channel_group, analytics_consent_state;


-- View 2: vw_daily_metric_checks
-- Question it answers: is anything unusual on this day, for the whole site?
-- One row per day, with one check per metric. This is what the 08:30 query reads.
CREATE OR REPLACE VIEW analytics_reporting.vw_daily_metric_checks AS

-- Step 1: how much of each day has arrived.
WITH load_check AS (
  SELECT
    event_date,
    COUNT(*) AS records_loaded,
    COUNT(DISTINCT session_start_hour) AS hours_loaded
  FROM analytics_raw.ga4_sessions
  GROUP BY event_date
),

-- Step 2: daily totals for the whole site. View 1 counts every session once, so its segments can be added up.
daily AS (
  SELECT
    event_date,
    SUM(sessions) AS sessions,
    SUM(purchases) AS purchases,
    SUM(total_revenue) AS total_revenue
  FROM analytics_reporting.vw_journey_daily_baselines
  GROUP BY event_date
),

-- Step 3: put the day next to the 7 days before it. Example: 12 December is joined to 5 to 11 December.
-- Sessions and purchases are daily averages. The two rates are summed first and then divided.
last_7_days AS (
  SELECT
    today.event_date,
    today.sessions,
    AVG(past.sessions) AS sessions_7d,
    SAFE_DIVIDE(today.purchases, today.sessions) AS conversion_rate,
    SAFE_DIVIDE(SUM(past.purchases), SUM(past.sessions)) AS conversion_rate_7d,
    SAFE_DIVIDE(today.total_revenue, today.purchases) AS average_order_value,
    SAFE_DIVIDE(SUM(past.total_revenue), SUM(past.purchases)) AS average_order_value_7d,
    AVG(past.purchases) AS purchases_7d,
    COUNT(past.event_date) AS days_found
  FROM daily AS today
  LEFT JOIN daily AS past
    ON past.event_date BETWEEN DATE_SUB(today.event_date, INTERVAL 7 DAY) AND DATE_SUB(today.event_date, INTERVAL 1 DAY)
  GROUP BY today.event_date, today.sessions, today.purchases, today.total_revenue
),

-- Step 4: one check per metric. To add a metric, add its columns in step 3, a check here, and the check to step 5.
checks AS (
  SELECT
    *,
    CASE
      WHEN sessions < sessions_7d * 0.75 THEN 'Sessions dropped more than 25% vs the last 7 days'
      WHEN sessions > sessions_7d * 1.25 THEN 'Sessions rose more than 25% vs the last 7 days'
      ELSE 'OK'
    END AS sessions_check,
    CASE
      WHEN conversion_rate < conversion_rate_7d * 0.65 THEN 'Conversion rate dropped more than 35% vs the last 7 days'
      WHEN conversion_rate > conversion_rate_7d * 1.35 THEN 'Conversion rate rose more than 35% vs the last 7 days'
      ELSE 'OK'
    END AS conversion_rate_check,
    CASE
      WHEN purchases_7d < 30 THEN 'OK'   -- too few purchases to judge
      WHEN average_order_value < average_order_value_7d * 0.70 THEN 'Average order value dropped more than 30% vs the last 7 days'
      WHEN average_order_value > average_order_value_7d * 1.30 THEN 'Average order value rose more than 30% vs the last 7 days'
      ELSE 'OK'
    END AS average_order_value_check
  FROM last_7_days
)

-- Step 5: one status for the day.
SELECT
  *,
  CASE
    WHEN days_found < 5 THEN 'INSUFFICIENT_HISTORY'   -- one or two missing days are fine
    WHEN sessions_7d < 500 THEN 'LOW_VOLUME'             -- too little traffic to judge
    WHEN sessions_check != 'OK' OR conversion_rate_check != 'OK' OR average_order_value_check != 'OK' THEN 'ANOMALY'
    ELSE 'OK'
  END AS status
FROM checks
JOIN load_check USING (event_date);
