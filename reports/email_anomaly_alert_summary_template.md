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

**Subject:** written by Claude, for example `[Anomaly Alert] sessions -32% on 2026-10-05: Consent Mix Shift`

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

### When the data is late or consent explains it (email 1)

```text
VERDICT: {Likely Late / Partial Data | Consent Mix Shift}

{One or two sentences: what happened, and that it is a measurement issue.}

THE NUMBERS
- {metric}: {value} vs {baseline} baseline ({±x%}, threshold {±t%})

WHAT WAS CHECKED
1. Completeness: {hours}/24 hours loaded, {records} records, {ratio}x baseline. {OK | Problem}
2. Consent mix: denied share {x%} vs {y%} baseline. Granted-only {metric} {value} vs {baseline}. {OK | Shifted | Not run}
3. Segments: Not run

SUGGESTED NEXT CHECK
{One practical action}

Baseline = previous 7 days. Figures are observed BigQuery export numbers, not GA4 UI modelled numbers.
```

### When the fixed checks don't explain it (email 2)

```text
VERDICT: Anomaly Confirmed - Cause Undetermined (Human Investigation Required)

{One or two sentences: what happened and where.}

THE NUMBERS
- {metric}: {value} vs {baseline} baseline ({±x%}, threshold {±t%})

SHOWN BY THE DATA
1. Completeness: {hours}/24 hours loaded, {ratio}x baseline. OK
2. Consent mix: denied share {x%} vs {y%} baseline. OK, does not explain it
3. Segments: {where the change is, and where it is not, with numbers}

MOST LIKELY EXPLANATION (NOT CONFIRMED)
{The explanation, or: None of the tested explanations fits.}
- For: {numbers and notes that fit}
- Still open: {what the data can't show, or what speaks against it}

OTHER EXPLANATIONS TESTED
- {explanation}: less likely, because {number}

SUGGESTED NEXT CHECK
{One action for a person that would confirm or reject the explanation}

IDEA FOR A NEW CHECK
{One check the analyst could add. Leave this part out if there is none}

Baseline = previous 7 days. Figures are observed BigQuery export numbers, not GA4 UI modelled numbers.
```

### Example for email 2 (invented, the date is not in the data)

```text
VERDICT: Anomaly Confirmed - Cause Undetermined (Human Investigation Required)

Average order value fell on 15 October. The change is in desktop Direct traffic only.

THE NUMBERS
- average_order_value: 410 SEK vs 640 SEK baseline (-36%, threshold 30%)

SHOWN BY THE DATA
1. Completeness: 24/24 hours loaded, 1.01x baseline. OK
2. Consent mix: denied share 10.2% vs 9.8% baseline. OK, does not explain it
3. Segments: desktop Direct 190 SEK vs 655 SEK, with 58 purchases vs 17 per day. All other segments are within 8% of the baseline

MOST LIKELY EXPLANATION (NOT CONFIRMED)
Staff or test orders of low value were counted as real purchases.
- For: many more orders but normal sessions, in one segment only
- Still open: the views can't show who placed the orders

OTHER EXPLANATIONS TESTED
- Discount campaign: less likely, because the other channels sold at normal prices

SUGGESTED NEXT CHECK
Look at the 15 October orders in the shop system and see if they are test orders.

Baseline = previous 7 days. Figures are observed BigQuery export numbers, not GA4 UI modelled numbers.
```
