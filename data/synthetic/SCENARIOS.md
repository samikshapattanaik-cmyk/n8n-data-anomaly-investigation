# Synthetic data and planted scenarios

`ga4_sessions_synthetic.csv` is 100% synthetic. No real person, device or company is in it. `user_pseudo_id` and
`session_id` are random numbers.

**This is not an exact replica of the raw GA4 export.** The real export is nested, with one row per event. I use an
unnested sample with one row per session, and only the fields needed for the demo:

| | Raw GA4 export | This sample |
|---|---|---|
| One row is | one event, such as `page_view` or `purchase` | one session, or one cookieless ping |
| Structure | nested, for example `event_params` and `items` | flat columns |
| Session id | inside `event_params` as `ga_session_id` | its own column, `session_id` |
| Consent | `privacy_info.analytics_storage`, `Yes`, `No` or `Unset` | `analytics_consent_state`, `granted` or `denied` |
| Purchases | `purchase` events | a count and the revenue per row |

| Property | Value |
|---|---|
| Dates | 2026-11-23 to 2026-12-20 (28 days) |
| Rows | 93,956: 83,400 sessions and 10,556 cookieless pings |
| One row is | one session, or one consent-denied cookieless ping (ids are empty) |
| Currency | SEK |

## Planted scenarios

| | Check date | What was planted | What the gate sees | Expected verdict |
|---|---|---|---|---|
| (a) | **2026-12-20** | The morning load stopped after hour 06 | `sessions` −93.7% | **Likely Late / Partial Data.** 7 of 24 hours, 215 records, 0.06x baseline |
| (b) | **2026-12-04** | Consent-denied share jumps from 10.1% to 44.9% | `sessions` −38.9%, `conversion_rate` +71.3% | **Consent Mix Shift.** Records per day are flat (3,468 vs 3,480). Granted-only conversion is 3.8% vs 3.4%, inside the threshold |
| (c) | **2026-12-12** | Mobile purchases collapse, worst in Paid Social | `conversion_rate` −40.1% | **Anomaly Confirmed: Cause Undetermined.** Mobile 0.4% vs 2.9%, desktop 5.1% vs 4.9%. Mobile Paid Social: 0 purchases from 487 sessions |

Every other day with a full baseline is healthy (for example 2026-12-19). The first five days report
`INSUFFICIENT_HISTORY`, because a baseline needs at least 5 of the 7 days before it.

To replay a scenario, change the date in `run_config` in `sql/02_n8n_0830_gate.sql`, or in the n8n BigQuery node.
Scenario (c) is the most interesting demo, because Claude has to say it doesn't know the cause.
