# Setup

How to build the project from scratch: BigQuery first, then the read-only key and Claude. n8n and the emails are in
[n8n-setup.md](n8n-setup.md).

**Run all commands from the project folder,** the one with `CLAUDE.md` in it. The easiest way is to open that folder in VS Code and use its Git Bash
terminal. To check, run `ls CLAUDE.md`. If it says "No such file", you are in the wrong folder. This also matters when you unzip or copy files.

## BigQuery and Claude

You need a Google account, the [`bq` command-line tool](https://cloud.google.com/bigquery/docs/bq-command-line-tool),
Docker, Node.js and `jq`. On Windows, follow [Windows setup](#windows-setup) for step 6.

1. Create a [BigQuery Sandbox](https://docs.cloud.google.com/bigquery/docs/sandbox) project. No billing is needed.
2. Run `sql/00_setup_datasets.sql` in the BigQuery console.
   If you see *"Location specified in query EU is not consistent with current execution region US"*, check that
   `SET @@location = 'EU';` is the first statement you run, or choose EU under **More > Query settings > Data location**.
3. Load the data:
   ```bash
   bq load --location=EU --source_format=CSV --skip_leading_rows=1 \
     analytics_raw.ga4_sessions \
     data/synthetic/ga4_sessions_synthetic.csv \
     data/synthetic/ga4_sessions_schema.json
   ```
   Or upload it in the BigQuery console:
   1. Open the menu next to `analytics_raw` and choose **Create table**.
   2. Set **Create table from** to **Upload**, pick `ga4_sessions_synthetic.csv` and set the format to **CSV**.
   3. Name the table `ga4_sessions`.
   4. Under **Schema**, turn on **Edit as text** and paste everything from `ga4_sessions_schema.json`.
   5. Under **Advanced options**, set **Header rows to skip** to `1`. If the table already exists, set
      **Write preference** to **Overwrite table**.

   `user_pseudo_id` and `session_id` must be **NULLABLE**, as they are in the schema file. Consent-denied rows have no ids,
   so if these columns are REQUIRED the load fails with *"Required column value is missing"*.
4. Run `sql/01_create_curated_views.sql`, then try `sql/02_n8n_0830_gate.sql`. The date in it is fixed, because the demo data
   ends on 2026-12-20. For live data, see [Switching to live data](#switching-to-live-data).
5. On `analytics_raw`, open **Sharing > Authorize datasets** and add `analytics_reporting`. The views can then read the raw data,
   while users with access to `analytics_reporting` can't.
6. Create the [read-only key for Claude](#read-only-key-for-claude). Then try an investigation locally, before setting up n8n:
   ```bash
   export BQ_PROJECT_ID=<your-project>
   export GOOGLE_APPLICATION_CREDENTIALS=~/.gcp-keys/bq-viewer.json
   claude
   ```
   Approve the `bigquery` server, then type:
   `Investigate this breach: {"run_id":"local","check_date":"2026-12-12","status":"ANOMALY"}`.
   Claude prints the brief instead of sending it.
7. Set up n8n and the emails with [n8n-setup.md](n8n-setup.md).

Claude can't edit files or run general shell commands in this repository. That is intentional. Make changes in your own editor.

## Read-only key for Claude

Claude never uses my own Google login. It gets a separate Google identity, called a service account, that can only read the two
reporting views. If the key is missing, or if it is a personal login, the BigQuery connection doesn't start.

1. In the Google Cloud console, open **IAM & Admin > Service Accounts** and choose **Create service account**. Name it `bq-viewer`.
2. Give it one project role: **BigQuery Job User**. It lets the account run queries, but not see any data yet. Then choose **Done**.
3. In BigQuery, open the dataset `analytics_reporting` and choose **Sharing > Permissions > Add principal**. Paste the service
   account's email address, choose the role **BigQuery Data Viewer** and save. Don't do this on `analytics_raw`.
4. Back in **Service Accounts**, open `bq-viewer` and choose **Keys > Add key > Create new key > JSON**. A file is downloaded.

The key file works like a password. Keep it outside the project folder, and never put it in Git, a chat or an email. If it gets out,
delete the key on the same **Keys** page, and it stops working.

## Windows setup

1. In Command Prompt, install what is missing. Claude Code in the terminal is a separate install from the desktop app. The Google
   Cloud CLI is not needed.
   ```bat
   winget install Git.Git
   winget install jqlang.jq
   winget install Anthropic.ClaudeCode
   ```
2. If you have signed in with `gcloud` before, remove that sign-in. Skip this if you never did.
   ```bat
   gcloud auth application-default revoke
   gcloud auth revoke --all
   ```
3. Move the key to its own folder. Replace `<downloaded-file>` with the name of the file you downloaded.
   ```bat
   mkdir "%USERPROFILE%\.gcp-keys"
   move "%USERPROFILE%\Downloads\<downloaded-file>.json" "%USERPROFILE%\.gcp-keys\bq-viewer.json"
   ```
4. Tell Claude's BigQuery connection which project and key file to use. This saves only the location of the key, not the key itself.
   ```bat
   setx BQ_PROJECT_ID "<your-project>"
   setx GOOGLE_APPLICATION_CREDENTIALS "%USERPROFILE%\.gcp-keys\bq-viewer.json"
   ```
5. Download the BigQuery connection once (about 320 MB). Without this, the first start of Claude can time out.
   ```bat
   npx -y @toolbox-sdk/server@1.21.0 --version
   ```
6. Close VS Code completely and open the project folder again. Choose **Terminal > New Terminal**, then **Git Bash** in the
   arrow menu next to the **+**.
7. Check the setup, then start Claude:
   ```bash
   jq --version && echo "$BQ_PROJECT_ID"
   grep client_email "$GOOGLE_APPLICATION_CREDENTIALS"     # must show bq-viewer@..., not your own address
   claude
   ```
   Approve the `bigquery` server and type `/mcp`. Only `bigquery` should be connected, and no Gmail or Drive. Then continue with the
   test in step 6 above.

Start Claude from Git Bash, not from the desktop app or Command Prompt. The BigQuery connection is started with `bash`, and outside
Git Bash, Windows may pick another `bash` (the one for WSL) or find none. The desktop app also ignores the project setting that turns
connectors off.

## Switching to live data

The 08:30 query checks one date. For the demo I set it by hand:

```sql
SELECT DATE '2026-12-20' AS check_date
```

With live data it should always be yesterday, the last full day:

```sql
SELECT DATE_SUB(CURRENT_DATE('Europe/Stockholm'), INTERVAL 1 DAY) AS check_date
```

Change it in `run_config` in two places: `sql/02_n8n_0830_gate.sql` and the **Query metric checks** node of the 08:30 flow. The time zone
matters, because without it BigQuery uses UTC. Don't make this change with the demo data. It has no rows for yesterday, so
every run would report missing data.

The daily GA4 export can arrive after 08:30. The check then reports missing data, so the schedule may have to move to a later time.

## Permissions and 403 errors

- Claude and n8n need `roles/bigquery.jobUser` on the project and `roles/bigquery.dataViewer` on `analytics_reporting`.
- **403 about quota or a quota project:** quota is counted on the project in `BQ_PROJECT_ID`, so check that it is the project where
  the service account was created. If you use the `gcloud` sign-in for your own work, set the project there with
  `gcloud auth application-default set-quota-project <your-project>`. In n8n, check the project ID in the Settings node.
- **403 access denied on `analytics_raw`:** the authorised dataset (step 5) is missing.

## What Claude can and can't reach

| | Claude's access |
|---|---|
| Reporting views (daily totals, no ids) | Yes, read-only |
| `CLAUDE.md`, the SQL files and other notes in this project | Yes, read-only |
| Raw data, including the CSV file | No |
| My Google account | No. It uses its own read-only service account |
| Gmail, Drive and other connectors | No. They are turned off, and the hook blocks them |
| Password for sending the alert, and the owner's address | No. Only n8n has them |
| Browser, web search, other files on the computer | No. The hook blocks them |
| Key file | Claude can't open it. The BigQuery connection uses it on Claude's behalf |

Three things to know:

- What Claude reads (these notes and the query results) is sent to Anthropic, because that is where the model runs.
- Claude Code itself is signed in with a Claude account, so it knows that account's email address.
- These rules apply when Claude is started in this folder. They don't protect other folders or chats. Anything I paste into the
  chat, I share.

Try the hook:

```bash
echo '{"tool_name":"mcp__bigquery__execute_sql","tool_input":{"sql":"DELETE FROM analytics_reporting.x"}}' \
  | bash .claude/hooks/sql-guardrail.sh; echo "exit code: $?"      # BLOCKED ..., exit code: 2
```
