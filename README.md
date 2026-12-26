# Data Anomaly Investigation with n8n

When conversion rate drops overnight, the first question is usually not "what happened to the business?" but "can I trust this
number?" I built this project around that question.

Every morning, n8n checks three e-commerce metrics in BigQuery. If one of them is far off its 7-day baseline, Claude Code
investigates with read-only queries and writes a short brief. The brief is emailed to one person, who decides what happens next.
On a normal day, nobody gets an email.

![The n8n flow after a run: the check found an anomaly, Claude investigated it and the alert email was sent](docs/images/n8n-flow.png)

*A run for 20 December, where only 7 of 24 hours of data had loaded. Claude found the cause, so the Anomaly Alert Summary was sent.*

**Built with** n8n (Docker), BigQuery Sandbox, SQL and Claude Code. All data is synthetic.

## How it works

```text
n8n, 08:30 ──> BigQuery: is any metric off?
                 ├─ no  ──> no email
                 └─ yes ──> Claude investigates (read-only)
                              ├─ cause found   ──> email: Anomaly Alert Summary
                              └─ cause unknown ──> email: human investigation needed
                                                   (both go to the metric owner only)
```

n8n owns the schedule, the check and the mailbox. Claude only investigates, always in the same order:

1. **Is the data complete?** If the day hasn't fully loaded, stop there.
2. **Did the consent mix change?** More visitors saying no to cookies can look like a drop in traffic.
3. **Where is the drop?** Is it spread evenly, or sitting in one device or channel?
4. **Still no explanation? Don't guess.** Say so, list what was ruled out and suggest one thing to check outside BigQuery, such as the
   release log or ad spend.

These checks are a starting point. An analytics team would add its own, for example bot traffic, campaign calendars or price changes.

## The metrics

| Metric | How it is calculated | Alert when it moves |
|---|---|---|
| Sessions | unique `user_pseudo_id` + `session_id` | more than 25% |
| Conversion rate | purchases / sessions | more than 35% |
| Average order value | revenue / purchases | more than 30% |

Each day is compared with the 7 days before it. For the two rates, I add up the 7 days first and then divide, because an average of
daily percentages gives a small day the same weight as a big one. Days with too little traffic or history don't trigger an alert.

All three checks sit in one view, `vw_daily_metric_checks`, with one row per day. A new metric means a new check in that view, not a new
n8n flow.

## What I had to get right in the data

The SQL is short. Most of the thinking went into what can be counted, and what can be added up:

| | Can I add it up across devices, channels and days? |
|---|---|
| Purchases and revenue | Yes |
| Sessions | Only if each session is counted once. Otherwise one that runs past midnight or changes channel is counted twice |
| Users | No. The same person on mobile and desktop would be counted twice, so I don't report users |
| Conversion rate, average order value | No. Add up both sides first, then divide |

**Consent Mode** needs extra care. When a visitor says no to analytics cookies, GA4 still sends cookieless pings, but without a user or
session id. In the BigQuery export I can't count those visits as sessions, while their purchases are still there. So when more
people say no, sessions fall and conversion rate *seems to rise*, although nothing changed for the business. The GA4 interface can
fill that gap with modelled data. The export doesn't, so the two won't match exactly.

The sample data is a simplified, unnested version of the GA4 export with only the fields I needed. The real export is nested, with one row
per event, and would have to be flattened first. The differences are in [SCENARIOS.md](data/synthetic/SCENARIOS.md).

**The same setup works for other business data**, such as orders, ad spend or support tickets. The flow stays the same. The views and the
checks change, and that takes someone who knows the data and the business: what one row means, what can be added up, what a normal day
looks like, and which harmless explanations to rule out first.

## Try it

The data has three problems planted in it, plus normal days:

| Date | What I planted | What Claude should conclude |
|---|---|---|
| 2026-12-20 | Only 7 of 24 hours loaded | Late or partial data |
| 2026-12-04 | Consent-denied share jumps from 10% to 45% | Consent mix shift |
| 2026-12-12 | Mobile purchases collapse | Cause unknown, human investigation needed |
| 2026-12-19 | Nothing, a normal day | No email |

1. Set up BigQuery and Claude with [docs/setup.md](docs/setup.md), and n8n and the email with [docs/n8n-setup.md](docs/n8n-setup.md).
2. Start the local demo from Git Bash, in the project folder: `node demo/local-demo.js`
3. Pick a date in the n8n query and press **Execute**. The email arrives a few minutes later.

The demo runs on one computer. For daily runs, the same flow can call a Claude Code routine in the cloud. With live data, the date in the
query should always be yesterday:

```sql
DATE_SUB(CURRENT_DATE('Europe/Stockholm'), INTERVAL 1 DAY)
```

## Privacy and access

- **Claude sees daily totals only.** The views contain no user or session ids, and the raw data is off-limits.
- **It has its own read-only key.** A separate Google service account with Viewer access to the reporting views, not my login.
- **A small script checks every action.** It blocks anything that isn't a `SELECT`, any personal data field, and tools such as Gmail,
  Drive and the browser. Claude can't change files either.
- **A person always reviews.** Emails go to the metric owner, never straight to stakeholders.
- **With real data,** ids such as `user_pseudo_id` can be personal data under GDPR, and what Claude reads is sent to Anthropic. Involve your data
  protection officer first.

## Good to know

- **BigQuery Sandbox deletes tables and views after 60 days.** The data and SQL are here, so everything can be rebuilt with the setup guide.
- **403 errors** are usually about the project or missing Viewer access. See
  [Permissions and 403 errors](docs/setup.md#permissions-and-403-errors).
- **An anomaly stays in the baseline** for the next 7 days. With real data, I would leave flagged days out.
- **Fixed limits ignore weekdays and holidays.** Comparing with the same weekday would be my next step.
- **In a Microsoft-heavy company,** Power Automate Premium or a scheduled SQL job can do what n8n does here.

## What's in the repository

| | |
|---|---|
| [`sql/`](sql) | Datasets, the two views and the 08:30 query |
| [`data/synthetic/`](data/synthetic) | 28 days of synthetic data and the planted scenarios |
| [`CLAUDE.md`](CLAUDE.md) | Metric definitions and the investigation playbook |
| [`.claude/`](.claude), [`.mcp.json`](.mcp.json) | The safety script, settings and read-only BigQuery connection |
| [`n8n/`](n8n) | The flow to import and the Docker file |
| [`demo/`](demo) | Runs the whole flow on one computer |
| [`reports/`](reports) | The two email templates |
| [`docs/`](docs) | Setup guides |
