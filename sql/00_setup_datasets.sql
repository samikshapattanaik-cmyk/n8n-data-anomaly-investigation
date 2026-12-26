-- 00_setup_datasets.sql
-- This needs to be run once (or again after the 60-day Sandbox expiry) as the project OWNER.
-- BigQuery Sandbox: tables/views/partitions expire after 60 days without billing, so this set up needs to be
-- rebuilt from Git to test. Steps are detailed in docs/setup.md.
-- =====================================================================

-- My datasets are in the EU, but BigQuery runs in the US if no location is given, and then this script fails.
-- This has to stay the first statement in the file.
SET @@location = 'EU';

-- Raw data landing area. This holds pseudonymous ids. The agent NEVER gets access to this raw data.
-- In real enterprise world, this can be raw GA4 export data, raw Google Ads or finance data.
-- My demo table is not an exact replica of the GA4 export. The real one is nested, with one row per event.
-- This is an unnested sample with one row per session and only the fields needed for the demo.
CREATE SCHEMA IF NOT EXISTS analytics_raw
OPTIONS (
  location = 'EU',
  description = 'Synthetic GA4 schema shaped demo session extract. Contains pseudonymous ids. Owner access only.'
);

-- Curated, PII-free reporting layer. The only dataset the agent / n8n can read.
CREATE SCHEMA IF NOT EXISTS analytics_reporting
OPTIONS (
  location = 'EU',
  description = 'PII-free curated views for daily metric checks and anomaly investigation by AI agent.'
);

-- Next step is loading the CSV into analytics_raw.ga4_sessions with bq load (docs/setup.md, step 3).
-- After that, run 01_create_curated_views.sql.
