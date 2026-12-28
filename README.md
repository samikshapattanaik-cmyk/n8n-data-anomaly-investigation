# Data Anomaly Investigation with n8n

Conversion rate is down 40% this morning. Is the business in trouble, or is the data just late? Until someone knows, nobody should act on
that number. This project does the first checks automatically, so the person who owns the metric starts with facts instead of panic.

n8n checks three e-commerce metrics in BigQuery. If one of them is far off its 7-day baseline, Claude Code investigates with read-only
queries and writes a short brief. The brief is emailed to one person, who decides what happens next. On a normal day, nobody gets an email.

**Privacy and cost are part of the design.** Claude only sees daily totals, never user ids or raw data ([Privacy and access](#privacy-and-access)). Every
investigation has a limit on what it can spend and how much data it can read ([What an investigation can cost](#what-an-investigation-can-cost)).

**Built with** n8n (Docker), BigQuery Sandbox, SQL and Claude Code. All data is synthetic.

## Contents

- **The project:** [Why I built this](#why-i-built-this) · [Why AI, and is it worth it?](#why-ai-and-is-it-worth-it) · [How it works](#how-it-works)
- **The two versions:** [Version 1, every morning](#version-1-every-morning-at-0830) · [Version 2, started by an alert](#version-2-started-by-an-alert-with-a-run-log) · [The email](#what-the-email-looks-like)
- **The data:** [The metrics](#the-metrics) · [What I had to get right](#what-i-had-to-get-right-in-the-data)
- **Tests and limits:** [Try it, and my test results](#try-it-and-my-test-results) · [Privacy and access](#privacy-and-access) · [Cost](#what-an-investigation-can-cost)
- **Choices and ideas:** [Why n8n?](#why-n8n) · [Other AI models](#it-doesnt-have-to-be-claude) · [What else could be possible](#what-else-could-be-possible-with-this-setup)
- **About the project:** [How I used AI](#how-i-used-ai-in-this-project) · [Good to know](#good-to-know) · [Files](#whats-in-the-repository)

## Why I built this

When a KPI line suddenly drops overnight, stakeholders panic. In my previous job at NZ Herald, I built Power Automate alerts that stopped the
dashboard refresh when a number was partial or past a threshold. After that it was up to me, as the analyst, to find out whether the GA4 data
was late or something else was wrong. That was before AI was an obvious option for this kind of work. Now it is.

Here, the first round of investigation is done before I open the dashboard. I can give stakeholders an answer sooner and spend my time on the
cases that need a person.

### Why AI, and is it worth it?

**If Claude only ran fixed checks, SQL alone would be enough.** That was the weak point of my first playbook. Now Claude's real work starts where the
fixed checks stop:

| Who | What they do here |
|---|---|
| SQL view | Calculates the metrics, compares the day with the 7 days before and marks it when a limit is passed. This finds the drop, without AI |
| Analyst | **Before:** builds the semantic layer (the views and metric definitions) and decides the fixed checks and limits. **After:** checks Claude's answer, explains it to stakeholders and gets the issue resolved |
| Claude | Runs the fixed checks. If they don't explain the drop, it reads notes about releases, campaigns and past incidents, comes up with explanations and tests each one with its own query |

In a larger company, with many metrics, markets and possible causes, nobody can write all those combinations as rules in advance.

**The analyst is needed at both ends.** Before, the semantic layer has to match how the business really works: what counts as a session, a purchase or
a normal day. If that is wrong, the AI will explain a wrong number very convincingly. After, Claude can still be wrong about the cause, so it only calls
an explanation "likely, not confirmed". The analyst reads the answer, does the final checks and agrees or not. Then comes the part Claude doesn't do:
explaining it to stakeholders in plain language, answering their questions and getting the issue resolved.

**What if the analyst missed a scenario?** Claude can test explanations outside the fixed checks and suggest a new check. The analyst
decides if it is added. One gap remains: if no limit is passed, Claude never starts, so a problem that no rule covers is still missed.

**Is it worth it?** I estimate 45 minutes to check an alert by hand and 10 to review the brief. With three alerts a month that is around 20 hours a
year, before setup, maintenance and AI costs. I haven't measured this. For me the bigger gain is a first answer when stakeholders start
asking, and the same checks every time, also when the analyst is busy or away.

## How it works

Both versions do the same investigation. Only the start is different:

```text
Start ──> BigQuery: is any metric off?
            ├─ no  ──> no email
            └─ yes ──> Claude investigates (read-only)
                         ├─ cause found         ──> email: Anomaly Alert Summary
                         └─ cause not confirmed ──> email: human investigation needed
                                                    (both go to the metric owner only)
```

n8n owns the start, the check and the mailbox. Claude only investigates, in two parts.

**First, the analyst's fixed checks,** always in this order:

1. **Is the data complete?** If the day hasn't fully loaded, stop there.
2. **Did the consent mix change?** More visitors saying no to cookies can look like a drop in traffic. If that explains it, stop there.
3. **Where is the drop?** Is it spread evenly, or sitting in one device or channel?

**Then Claude's own investigation,** if the fixed checks don't explain it:

4. **What could have caused this?** Claude reads the [business notes](context/business_notes.md), a simple log with a date and a note, and writes down
   two to four possible explanations.
5. **Does the data agree?** It writes its own read-only queries to test each one, at most six, and tries to prove its favourite wrong.
6. **What is shown, and what is only likely?** The brief keeps these apart and gives one thing for a person to check. If nothing fits, it says so.

A campaign on the same day as a drop is a lead, not a cause. So the notes also contain things that look suspicious but have nothing to do with it.

**In a company,** the notes would be the log the team already keeps, or come from the release tool and campaign calendar. The analyst would add more
fixed checks to [`CLAUDE.md`](CLAUDE.md), such as bot traffic, price changes and stock levels.

## Version 1: every morning at 08:30

I started with the simplest version. n8n starts by itself at 08:30, checks the data and asks Claude only if something is off.

![Version 1 after a run: the 08:30 check found an anomaly, Claude investigated it and the alert email was sent](docs/images/n8n-flow.png)

*Version 1 in a test run. Claude found a likely cause, so the Anomaly Alert Summary was sent.*

It worked, but two things were missing. A company that already has alerts, like the ones I built in Power Automate, doesn't need a second
check on a schedule. It needs the alert itself to start the investigation. And I had no record of whether Claude had been right.

## Version 2: started by an alert, with a run log

This version starts with a **webhook**: a web address that waits for a message. When another tool sends one, the flow starts right away.

**How n8n would receive an alert from Power Automate:**

1. In n8n, the flow starts with a **Webhook** node. It has its own address and only accepts messages that carry the right secret.
2. In Power Automate, an **HTTP** action comes after the alert. It sends a POST to that address with the secret and the date to check:
   `{ "check_date": "2026-12-12" }`
3. n8n checks that date in BigQuery again, so Claude only starts if the problem is real.

Power Automate is not connected in this demo, because it can't reach n8n on my own computer. That needs a public HTTPS address, and
the HTTP action may need a paid licence. Instead, a small script, [`demo/send-test-alert.js`](demo/send-test-alert.js), sends the same kind of message. The details
are in the [setup guide](docs/n8n-setup.md#6-the-power-automate-flow).

![Version 2 after a run: the alert arrived, Claude investigated, the human investigation email was sent and the run was logged](docs/images/n8n-flow-power-automate.png)

*Version 2 in a test run for 12 December, before I gave Claude its own investigation step. It saw that the drop was on mobile but could not tell why,
so the email asked for a human investigation. The [email below](#what-the-email-looks-like) is from after.*

Only one version should be switched on, so the same problem isn't investigated twice.

### The run log

Every run adds one row to a table inside n8n: the date, what started it, the check result, Claude's conclusion and which email was sent.
The metric owner then fills in **person_agreed** with Yes or No. After a few weeks that shows how often Claude was right, and which checks give
false alarms. Healthy days are logged too, so a quiet morning can be told apart from a broken flow.

![The run log in n8n: seven test runs with the check result, Claude's conclusion, the email sent and whether I agreed](docs/images/run-log.png)

*The log after my first tests. In run n8n-20, Claude was still busy with run n8n-19, so there was no conclusion to agree with.*

n8n writes the log, not Claude. Later I added the same log to version 1, so its file here has two more nodes than the picture above.

### The nodes in version 2

There is no special Claude node. n8n calls Claude Code through a normal HTTP request, which is also why another AI could take its place.

<details>
<summary><b>All nodes, what they do and what to search for in n8n</b></summary>

| Node in the flow | Search in n8n for | What it does |
|---|---|---|
| Alert from Power Automate | Webhook | Starts the flow. Receives the date and checks the secret |
| Is there a valid date? | If | Continues only if the alert has a real date |
| Reply: investigation started / date is missing or wrong | Respond to Webhook | Tells the sender whether the alert was accepted |
| Settings | Edit Fields (Set) | Keeps the project ID, Claude's address and the email addresses in one place |
| Query metric checks | Google BigQuery | Runs the SQL that gets the check results for the date |
| Did any metric breach? | If | Yes: ask Claude. No: no email |
| All clear (no email) | Edit Fields (Set) | The end of a healthy run, before it is logged |
| Start Claude investigation | HTTP Request | Sends the date and the failed checks to Claude, with a link to reply to |
| Wait for triage brief | Wait | Pauses the flow until Claude replies, for up to 45 minutes |
| Did Claude find a cause? | If | Chooses which of the two emails to send |
| Email: Anomaly Alert Summary | Send Email | Sends Claude's brief when there is a likely cause |
| Email: human investigation needed | Send Email | Asks for an analyst when the cause is unknown or Claude didn't answer |
| Create run log if missing | Data table | Creates the log table the first time |
| Add to run log | Data table | Adds one row for the run |

Version 1 has the same nodes from **Settings** onwards. It starts with a **Schedule Trigger** instead of the first three rows.

</details>

## What the email looks like

This is from my first test run with Claude's own investigation, for 12 December, slightly shortened:

```text
Power Automate sent an alert for 2026-12-12. n8n checked the data again and also found a problem.
The cause is not known. An analyst needs to investigate.

VERDICT: Anomaly Confirmed - Cause Undetermined (Human Investigation Required)

Recorded mobile purchases almost stopped on 12 December, in all channels. Mobile traffic was normal.

THE NUMBERS
- conversion_rate: 2.44% vs 4.08% baseline (-40%, threshold 35%)

SHOWN BY THE DATA
1. Completeness: 24/24 hours loaded, 1.05x baseline. OK
2. Consent mix: denied share 10.4% vs 9.9% baseline. OK, does not explain it
3. Segments: mobile 0.37% vs 2.89%, with 7 purchases vs 53 per day. Desktop was normal, 5.07% vs 4.91%

MOST LIKELY EXPLANATION (NOT CONFIRMED)
The new address form in the mobile checkout, released 11 December at 21:40, either blocks purchases
or stopped the purchase event.
- For: the drop is on mobile only, and 12 December is the first full day after the release
- Still open: the views can't separate lost orders from lost tracking. In June, tablet purchases
  vanished in GA4 while shop orders were normal

OTHER EXPLANATIONS TESTED
- Payment maintenance: less likely, because it covered all devices and desktop was normal
- Paid Social campaign: less likely, because mobile Paid Social sessions were 487 vs 468 per day.
  Without Paid Social, mobile still fell to 0.50% vs 3.20%
- Normal variation: less likely, because the lowest mobile rate in the 19 earlier days was 2.20%

SUGGESTED NEXT CHECK
Compare 12 December mobile orders in the shop system with the 7 recorded here. If orders are also low,
test the address form on a phone. If orders are normal, check the purchase event.

IDEA FOR A NEW CHECK
Compare daily GA4 purchases with shop system orders per device.
```

The fixed checks only found *where* the drop was. Connecting it with the release and the case in June, and ruling out the campaign and the payment
maintenance, was Claude's own work. It still doesn't call the release the cause, because the data can't prove it.

<details>
<summary><b>When a fixed check already explains it:</b> the email for 20 December, where only 7 of 24 hours had loaded.</summary>

From a version 1 test run, slightly shortened:

```text
Hi,

The 08:30 check found a change in the data for 2026-12-20. Claude looked into it and found a likely cause.

WHAT THE CHECK FOUND
- Sessions: Sessions dropped more than 25% vs the last 7 days
- Conversion rate: OK
- Average order value: OK

CLAUDE'S BRIEF
VERDICT: Likely Late / Partial Data

Sessions for 20 December look very low, but only 7 of 24 hours of data are loaded. This points to a data
loading issue. The real size of any change can't be judged until the day is complete.

WHAT BREACHED
- sessions: 200 vs 3,170 baseline (-93.7%, threshold ±25%)

WHAT WAS CHECKED
1. Completeness: 7/24 hours loaded, 215 records, 0.06x baseline (3,509 records per day). Problem
2. Consent mix: Not run, because the data is incomplete
3. Segments: Not run, because the data is incomplete

SUGGESTED NEXT CHECK
Check the status of the BigQuery load for 20 December, and run this check again once all 24 hours have arrived.

WHAT TO DO NOW
Read the brief and check that you agree. If you do, decide who else needs to know. Only you have received this email.
```

</details>

<details>
<summary><b>And if Claude can't be reached?</b> The alert still goes out, and asks for a human instead.</summary>

This one is from a test where Claude was never started, so the email says that nothing has been ruled out yet.

![Fallback email: sessions dropped more than 25%, Claude did not return a usable brief, an analyst needs to investigate](docs/images/email-human-investigation.png)

</details>

## The metrics

| Metric | How it is calculated | Alert when it moves |
|---|---|---|
| Sessions | unique `user_pseudo_id` + `session_id` | more than 25% |
| Conversion rate | purchases / sessions | more than 35% |
| Average order value | revenue / purchases | more than 30% |

Each day is compared with the 7 days before it. Days with too little traffic or history don't trigger an alert. All three checks sit in one view,
`vw_daily_metric_checks`, with one row per day. A new metric means a new check in that view, not a new n8n flow.

## What I had to get right in the data

The SQL is short. Most of the thinking went into what can be counted, and what can be added up:

| | Can I add it up across devices, channels and days? | In this demo | In a company |
|---|---|---|---|
| Purchases and revenue | Yes, if each order is there once | Added up as they are | Remove duplicate orders by `transaction_id`, handle refunds and use one currency |
| Sessions | Only if each session is counted once. One that runs past midnight or changes channel can be counted twice | Each session is counted on the date, device and channel where it started | The same rule, built from the raw GA4 events and agreed with everyone who reports sessions |
| Users | No. The same person on mobile and desktop, or on two days, would be counted twice | Not reported, the three metrics don't need it | Count unique users again for each period and segment shown, never add up daily users. See below |
| Conversion rate, average order value | No. Add up both sides first, then divide | Done this way in the views | The same, with one shared definition so all dashboards show the same number |

Adding up both sides first matters because an average of daily percentages gives a small day the same weight as a big one.

**Consent Mode** needs extra care. When a visitor says no to analytics cookies, GA4 still sends cookieless pings, but without a user or
session id. In the BigQuery export I can't count those visits as sessions, while their purchases are still there. So when more
people say no, sessions fall and conversion rate *seems to rise*, although nothing changed for the business. The GA4 interface can
fill that gap with modelled data. The export doesn't, so the two won't match exactly.

<details>
<summary><b>How I would report users in a company</b></summary>

A weekly number is one unique count over the whole week, not seven daily numbers added together. For very large data, BigQuery can save a small
summary per day (a HyperLogLog sketch) and merge them into a close estimate. To recognise the same person on mobile and desktop, I would use a
login id, only where consent and the privacy rules allow it. The ids stay in the raw data, and the AI only gets the totals.

</details>

<details>
<summary><b>How the sample data differs from a real GA4 export, and using other business data</b></summary>

The sample data is a simplified, unnested version of the GA4 export with only the fields I needed. The real export is nested, with one row
per event, and would have to be flattened first. The differences are in [SCENARIOS.md](data/synthetic/SCENARIOS.md).

The same setup works for orders, ad spend or support tickets. The flow stays the same. The views and the checks change, and that takes someone who
knows the data and the business: what one row means, what can be added up, what a normal day looks like, and which harmless explanations to rule
out first.

</details>

## Try it, and my test results

The data has three problems planted in it, plus normal days. I know the right answer for each date, so I can test whether Claude finds it:

| Date | What I planted | Expected result | First playbook, fixed checks only | Now, with Claude's own investigation |
|---|---|---|---|---|
| 2026-12-20 | Only 7 of 24 hours loaded | Late or partial data | Correct, 2 of 2 runs | Not run again |
| 2026-12-04 | Consent-denied share jumps from 10% to 45% | Consent mix shift | Correct, 1 run | Not run again |
| 2026-12-12 | Mobile purchases collapse | Not confirmed, human investigation needed. Now also a likely explanation | Correct, 2 of 2 runs | Correct, 2 of 2 runs |
| 2026-12-19 | Nothing, a normal day | No email | Correct, 3 of 3 runs | Claude isn't started on a normal day |

For 20 and 4 December, the fixed checks explain the drop, so Claude's own investigation only matters for 12 December. In both runs it
found the lead that fits, tested three other explanations and left the decision to a person. I planted that lead in the notes together with misleading
ones, so a real case will be messier.

**Claude can't look up the answers.** The safety script blocks this README, the scenario file and the SQL files.

**A few runs show that it works, not how reliable it is.** An AI can answer differently from one run to the next, so before using it in a
company I would repeat each case many times.

**To run it yourself:**

1. Set up BigQuery and Claude with [docs/setup.md](docs/setup.md), and n8n and the email with [docs/n8n-setup.md](docs/n8n-setup.md).
2. Start the local demo from Git Bash, in the project folder: `node demo/local-demo.js`
3. Start a run:
   - **Version 2:** press **Execute** in n8n. Then send a test alert from a second Git Bash window: `node demo/send-test-alert.js 2026-12-12`
   - **Version 1:** set the date in the query and press **Execute** in n8n.
4. The email arrives a few minutes later, and the run is in the log.

The demo handles one investigation at a time. If a second alert comes in while Claude is busy, it isn't lost: the metric owner gets the
"human investigation needed" email instead.

For daily runs, version 1 can call a Claude Code routine in the cloud. With live data, the date in the query should always be yesterday:

```sql
DATE_SUB(CURRENT_DATE('Europe/Stockholm'), INTERVAL 1 DAY)
```

## Privacy and access

- **Claude sees daily totals only,** and the business notes. The views contain no user or session ids, and the raw data is off-limits.
- **It has its own read-only key.** A separate Google service account with Viewer access to the reporting views, not my login.
- **A small script checks every action.** It blocks anything that isn't a `SELECT`, any personal data field, and tools such as Gmail,
  Drive and the browser. Claude can't change files either.
- **A person always reviews.** Emails go to the metric owner, never straight to stakeholders.
- **With real data,** ids such as `user_pseudo_id` can be personal data under GDPR, and what Claude reads is sent to Anthropic. Involve your data
  protection officer first.

## What an investigation can cost

An AI that chooses its own queries could keep going, and on a large dataset that costs money. There are two costs: the tokens Claude uses, and the
data BigQuery reads. These are the limits for one investigation:

| Limit | Value | What enforces it |
|---|---|---|
| Claude's cost | About $3 | Claude Code stops the run (`--max-budget-usd`) |
| Claude's steps and time | 40 steps, 15 minutes | Claude Code and the demo script |
| Data read by one query | 1 GB | BigQuery refuses a larger query before it runs, so it costs nothing |
| Number of queries | 15 | The safety script blocks the next one |
| Claude's own queries | 6 of those 15 | Only an instruction in `CLAUDE.md`. Nothing blocks number 7 |

So Claude can read at most 15 GB per investigation. BigQuery Sandbox has 1 TiB free per month.

![Terminal after a run: Claude used 12 steps, worth about $0.28 at API prices, with a limit of $3](docs/images/cost-of-one-run.png)

*The first run I measured, for 12 December, the date where Claude has the most to do. $3 is more than ten times that, and I would lower it after
measuring a few more runs.*

**If a limit is reached, the alert still goes out.** At the query limit, Claude writes the brief with what it has. At the cost, step or time limit there
is no brief, so the metric owner gets the "human investigation needed" email with the reason. I tested this with a stand-in for Claude, not
in a real run yet.

**In a company with large data,** I would start with the tables. A normal view doesn't make a query cheaper, because BigQuery reads the tables
behind it every time. So I would:

- partition the tables by date, so a query for 8 days only reads 8 days
- save the daily totals in a small table once a day, and let Claude query only that
- set a [daily quota](https://docs.cloud.google.com/bigquery/docs/custom-quotas) in BigQuery, which also covers n8n's own check, and a monthly spend limit for the AI
- save the cost of each run in the run log, to see if the investigations are worth it

<details>
<summary><b>How exact the dollar amounts are, and what changes with a subscription or a cloud routine</b></summary>

Claude Code estimates the amounts from the tokens at API prices, and a run can go slightly over the limit. With a Claude subscription, I don't pay that
amount. The run counts towards the limits of my plan instead, but it is still stopped at the same point.

The cost and step limits are in the demo script, so a cloud routine doesn't have them. The query and data limits apply in both.

</details>

## Why n8n?

I have used Power Automate for alerts, and it could do much of this too. It can
[call a Copilot Studio agent](https://learn.microsoft.com/power-automate/call-copilot-studio-agent), which can run on OpenAI or
[Claude models](https://www.microsoft.com/en-us/microsoft-copilot/blog/copilot-studio/anthropic-joins-the-multi-model-lineup-in-microsoft-copilot-studio/),
or reach another AI through its API. So the question is what fits best:

| | n8n | Power Automate |
|---|---|---|
| Where it runs | On my own computer or a company server | [Microsoft's cloud only](https://learn.microsoft.com/en-us/power-automate/frequently-asked-questions) |
| Cost | Free to self-host for [internal use](https://github.com/n8n-io/n8n/blob/master/LICENSE.md). You pay for the server and the AI | Premium and custom connectors need a [paid licence](https://learn.microsoft.com/en-us/power-platform/admin/power-automate-licensing/types) |
| Choice of AI | Swap the model inside the flow, or run one locally | Easiest with Copilot Studio and Azure. Others through their API |
| Best when | You want control over the data, the model and the cost | The company already lives in Microsoft 365 and IT manages access there |

**What I like about n8n:** I can see the whole investigation in one picture, open any step to see what went in and out, and keep the flow in Git as
one file that others can import. The flow can also wait for Claude's answer and still send an alert if it never comes.

**A scheduled SQL job** can also run the check and send an email, for example with
[Database Mail](https://learn.microsoft.com/sql/relational-databases/system-stored-procedures/sp-send-dbmail-transact-sql) in SQL Server. But it only
says *that* something is off, not *why*.

**The two also work together.** In a company that already has Power Automate alerts, I would keep them and let them start version 2.

### It doesn't have to be Claude

n8n's AI Agent node works with OpenAI, Azure OpenAI, Gemini, Mistral, or a local model through Ollama. The checks, views, playbook and emails
stay the same, and the text in `CLAUDE.md` becomes the agent's instructions. The safety script does not move along, because it only works in
Claude Code. So the read-only key and the views without ids matter even more, and I would only let the agent run a few fixed queries.

### What else could be possible with this setup

These are two ideas. I have not built or tested them. If one prompt can do the job, it doesn't need n8n. These would need several
systems, agents with different access, a person's approval and days of waiting in between.

**Idea 1, release tracking guard.** A new website version renames the `purchase` event. The shop still sells, but GA4 shows no purchases, and
someone may only notice days later in a report. This flow could catch it on the test site, before customers see the new version.

*Why n8n:* the fix can take days, and n8n can remember where it was. The ticket would be closed by a passed test, not because someone says it is
fixed. Agent 1 would see only test events, agent 2 only release notes, and only n8n could write to Jira.

<details>
<summary><b>The flow for idea 1, and how each step could be done in n8n</b></summary>

```text
New version on the test site (webhook)
   └─> A script makes a test purchase  <──────────────────────────────────────┐
          └─> Agent 1: do the GA4 events match the tracking plan?             │
                ├─ yes ──> Jira: close the ticket if there is one, done       │
                └─ no  ──> Agent 2: likely cause, from the release notes      │
                              └─> a person approves                           │
                                     └─> Jira: create the ticket, or add a    │
                                         comment if it is already open        │
                                            └─> n8n waits for the fix ────────┘
                                                after 3 failed rounds: hand over to a person
```

| Step | Who could do it | How in n8n |
|---|---|---|
| Start | Release job | GitHub Actions calls a **Webhook** node when the new version is on the test site |
| Test purchase | Script | The **GitHub** node starts a Playwright script and waits for it to finish |
| Compare events | Agent 1 | **Google BigQuery** gets the test events (GA4 streaming export). An **AI Agent** node compares them with the tracking plan |
| Find the likely cause | Agent 2 | A second **AI Agent** node reads the release notes and drafts the ticket |
| Approve | Person | **Slack** or **Microsoft Teams**, "Send and wait for response" |
| Create the ticket | n8n | **Jira Software**, "Create an issue": what broke, the expected and actual event, and the likely cause. In later rounds, "Add a comment" |
| Wait for the fix | n8n | A **Wait** node continues when a Jira automation reports that the ticket is ready to test |
| Close the ticket | n8n | **Jira Software**, "Update an issue", sets the status to Done, but only after the test has passed |

</details>

**Idea 2, campaign budget guard.** Ad spend is up and purchases are down. Pausing the campaign saves money if the campaign is weak, but costs sales
if only the tracking is broken. This flow could find out which one it is before anyone acts.

*Why n8n:* two agents would look at the problem separately, so one wrong guess is easier to spot. The agents could only read. Only n8n would have the
key that can pause a campaign, and use it only after a person says yes.

<details>
<summary><b>The flow for idea 2, and how each step could be done in n8n</b></summary>

```text
Every hour: ad spend up, but purchases down?
   ├─ no  ──> stop
   └─ yes ──> Agent 1: is the tracking broken? (tags, UTM links, landing page)
              Agent 2: is the campaign weak? (audience, channel, device)
              Agent 3: compares both answers and recommends one action
                 └─> a person approves in Slack or Teams
                       ├─ tracking is broken ──> Jira: create a ticket, no pause
                       ├─ campaign is weak   ──> n8n pauses it (not the AI)
                       │                         next day: did it help?
                       └─ not approved       ──> save the reason, stop
```

| Step | Who could do it | How in n8n |
|---|---|---|
| Start | n8n | A **Schedule Trigger** every hour |
| Get spend and purchases | n8n | **Google Ads** for the spend, **Google BigQuery** for the purchases (GA4 streaming export). An **If** node compares them with a normal day at that hour |
| Check the tracking | Agent 1 | An **AI Agent** node that can open the landing page and run fixed queries on UTM tags and events |
| Check the campaign | Agent 2 | An **AI Agent** node that gets totals by audience, channel and device |
| Compare and recommend | Agent 3 | An **AI Agent** node that sees only the two answers, no data |
| Approve | Person | **Slack** or **Microsoft Teams**, "Send and wait for response" |
| Tracking is broken | n8n | **Jira Software**, "Create an issue", with the broken tag or link |
| Campaign is weak | n8n | **HTTP Request** to the Google Ads API pauses it. A **Wait** node checks again after a day |

</details>

## How I used AI in this project

Claude has two roles here. It investigates the alerts, and it helped me build the project:

- **The idea and the decisions are mine:** what to build, how the flow should work, what the AI may see and what a person has to decide.
- **Claude created the files** from that: the n8n workflows (JSON), the SQL, the synthetic data, the business notes and the scripts. Importing the JSON was
  faster than adding every node by hand. I asked for changes to the SQL until it was simple enough to follow.
- **I validated each n8n node myself** and ran the tests on my own computer.
- **This README was drafted with Claude** from my experience, ideas and feedback.

## Good to know

- **BigQuery Sandbox deletes tables and views after 60 days.** The data and SQL are here, so everything can be rebuilt with the setup guide.
- **403 errors** are usually about the project or missing Viewer access. See
  [Permissions and 403 errors](docs/setup.md#permissions-and-403-errors).
- **An anomaly stays in the baseline** for the next 7 days. With real data, I would leave flagged days out.
- **The shared steps exist in both versions,** so a change has to be made twice. In a company I would move them to one sub-workflow.
- **Fixed limits ignore weekdays and holidays.** Comparing with the same weekday would be my next step.

## What's in the repository

| | |
|---|---|
| [`sql/`](sql) | Datasets, the two views and the query n8n runs |
| [`data/synthetic/`](data/synthetic) | 28 days of synthetic data and the planted scenarios |
| [`CLAUDE.md`](CLAUDE.md) | Metric definitions and the investigation playbook |
| [`context/`](context) | Synthetic business notes, one date and note per row |
| [`.claude/`](.claude), [`.mcp.json`](.mcp.json) | The safety script, settings and read-only BigQuery connection |
| [`n8n/`](n8n) | Both versions to import, and the Docker file |
| [`demo/`](demo) | Runs everything on one computer, and sends test alerts |
| [`reports/`](reports) | The two email templates |
| [`docs/`](docs) | Setup guides |
