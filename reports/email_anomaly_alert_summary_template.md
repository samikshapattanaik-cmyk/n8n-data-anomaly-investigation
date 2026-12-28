# Email templates

There are two emails. Both go to the **metric owner only**, who decides who else sees them. On healthy days there is no email.

| Email | When it is sent |
|---|---|
| 1. Anomaly Alert Summary | Claude found a likely cause: late or partial data, or a consent mix shift |
| 2. Human investigation needed | Claude could not find the cause, or did not return a usable brief |

The fixed text is in the two Send Email nodes in n8n. Claude only writes the brief that goes inside it. Everything is plain text, with totals
only and no personal data.

The texts below are from the 08:30 flow. In the Power Automate flow, only the first sentence differs: "Power Automate sent an alert for {check_date}.
n8n checked the data again and also found a change."

## Email 1: Anomaly Alert Summary

**Subject:** written by Claude, for example `[Anomaly Alert] sessions -39% on 2026-12-04: Consent Mix Shift`

```text
Hi,

The 08:30 check found a change in the data for {check_date}. Claude looked into it and found a likely cause.

WHAT THE CHECK FOUND
- Sessions: {OK, or for example "dropped more than 25% vs the last 7 days"}
- Conversion rate: {OK, or what happened}
- Average order value: {OK, or what happened}

CLAUDE'S BRIEF
{Claude's brief}

WHAT TO DO NOW
Read the brief and check that you agree. If you do, decide who else needs to know. Only you have received this email.
Then open the run log in n8n (Data tables) and fill in person_agreed with Yes or No.

Run: n8n-{execution id}
```

## Email 2: Human investigation needed

**Subject:** `[Anomaly Alert] {check_date}: human investigation needed`

```text
Hi,

The 08:30 check found a problem in the data for {check_date}. The cause is not known. An analyst needs to investigate.

WHAT THE CHECK FOUND
- Sessions: {OK, or what happened}
- Conversion rate: {OK, or what happened}
- Average order value: {OK, or what happened}

WHAT CLAUDE FOUND
{Claude's brief. If there is none: "Claude did not return a usable brief", and three checks to start with}

WHAT TO DO NOW
Ask an analyst to investigate before anyone acts on these numbers. Only you have received this email.
Then open the run log in n8n (Data tables) and fill in person_agreed with Yes or No.

Claude session: {link}
Run: n8n-{execution id}
```

## Claude's brief

This is the text Claude returns as `brief_text`. No greeting and no sign-off, because the emails already have them.
No Markdown tables or bold. Every number comes from a query.

**`email_subject`:** `[Anomaly Alert] {metric} {±x%} on {check_date}: {verdict in words}`

```text
VERDICT: {Likely Late / Partial Data | Consent Mix Shift | Anomaly Confirmed - Cause Undetermined (Human Investigation Required)}

{One or two sentences: what happened, and whether it is a measurement issue or a possible business issue.}

THE NUMBERS
- {metric}: {value} vs {baseline} baseline ({±x%}, threshold {±t%})

WHAT WAS CHECKED
1. Completeness: {hours}/24 hours loaded, {records} records, {ratio}x baseline. {OK | Problem}
2. Consent mix: denied share {x%} vs {y%} baseline. Granted-only {metric} {value} vs {baseline}. {OK | Shifted | Not run}
3. Segments: {spread evenly | concentrated in segment}: {value} vs {baseline}. Least affected: {segment}, {value} vs {baseline}. {Not run}

SUGGESTED NEXT CHECK
{One practical action, e.g. "Check the site release log for mobile changes on 11-12 December."}

Baseline = previous 7 days. Figures are observed BigQuery export numbers, not GA4 UI modelled numbers.
```

### Example brief (planted scenario, 2026-12-12, sent in email 2)

Written by hand from the real query results, to show the intended style.

```text
VERDICT: Anomaly Confirmed - Cause Undetermined (Human Investigation Required)

Conversion rate fell on 12 December. The drop is concentrated on mobile. The data can show where it happened, but not why.

THE NUMBERS
- conversion_rate: 2.4% vs 4.1% baseline (-40%, threshold 35%)

WHAT WAS CHECKED
1. Completeness: 24/24 hours loaded, 3,612 records, 1.05x baseline. OK
2. Consent mix: denied share 10.4% vs 9.9% baseline. Granted-only conversion rate 2.2% vs 3.7%. OK, does not explain the drop
3. Segments: concentrated in mobile: 0.4% vs 2.9%. Least affected: desktop, 5.1% vs 4.9%. Mobile fell in every channel. Mobile Paid Social had 0 purchases from 487 sessions.

SUGGESTED NEXT CHECK
Check the site release log for mobile checkout changes on 11-12 December.

Baseline = previous 7 days. Figures are observed BigQuery export numbers, not GA4 UI modelled numbers.
```
