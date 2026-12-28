#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# sql-guardrail.sh: Claude Code PreToolUse hook. Plain shell + grep, no AI.
# Exit 0 = allow. Exit 2 = block, and the message on stderr is shown to Claude.
#
# BigQuery MCP calls: one SELECT / WITH statement, no mutating keywords,
#                     no raw identifier fields, no raw dataset. At most 15 queries
#                     per investigation.
# Bash calls:         only the curl POST that returns the brief to n8n.
# Read calls:         only CLAUDE.md, the email template and the business notes.
# Everything else:    blocked. That includes connectors such as Gmail and Drive,
#                     the browser, web search, PowerShell and file edits.
#
# Strict on purpose: keywords are matched everywhere, comments and strings
# included, so nothing can be hidden in them. The hard boundary is still IAM.
# Needs jq. Anything it can't parse is blocked.
# ---------------------------------------------------------------------------
set -uo pipefail

block() { echo "BLOCKED by sql-guardrail: $1" >&2; exit 2; }

command -v jq >/dev/null 2>&1 || block "jq is not installed, so the call can't be checked."
# On Windows, jq ends its lines with CRLF. Remove the CR so the comparisons below still match.
jq() { command jq "$@" | sed $'s/\r$//'; }

payload="$(cat)"
tool="$(jq -er '.tool_name' <<<"$payload" 2>/dev/null)" || block "unreadable hook input."

has_word() { grep -Eiq "(^|[^A-Za-z0-9_])($1)([^A-Za-z0-9_]|\$)" <<<"$2"; }

# --- Bash: the brief POST and nothing else ---------------------------------
if [[ "$tool" == "Bash" ]]; then
  cmd="$(jq -r '.tool_input.command // ""' <<<"$payload")"
  base="${N8N_BASE_URL:-}"; base="${base%/}"
  [[ -n "$base" ]] || block "Bash is off (N8N_BASE_URL is not set). Print the brief instead."
  first="$(head -n 1 <<<"$cmd")"
  shape="^curl -sS --fail-with-body -X POST -H 'Content-Type: application/json' --data-binary @- '([A-Za-z0-9._~:/?=&%-]+)' <<'JSON'\$"
  [[ "$first" =~ $shape ]] || block "Bash may only run the brief POST exactly as written in CLAUDE.md section 6."
  [[ "${BASH_REMATCH[1]}" == "$base/webhook-waiting/"* ]] || block "the brief may only go to $base/webhook-waiting/."
  # The heredoc must end on the last line, so no second command can follow it.
  [[ "$(grep -c '^JSON$' <<<"$cmd")" == 1 && "$(tail -n 1 <<<"$cmd")" == "JSON" ]] \
    || block "nothing may follow the JSON body."
  sed '1d;$d' <<<"$cmd" | jq -e 'type == "object"' >/dev/null 2>&1 || block "the brief is not a valid JSON object."
  sed '1d;$d' <<<"$cmd" | jq -r '.. | strings' | grep -Eq '[^[:space:]]@[^[:space:]]+\.[A-Za-z]{2,}' \
    && block "the brief contains an email address. Leave personal data out."
  exit 0
fi

# --- Read: three files only -------------------------------------------------
# Not keys, .env files or the CSV with raw ids. Also not the README, SCENARIOS.md or the SQL files,
# because they hold the expected answers for the test dates.
if [[ "$tool" == "Read" ]]; then
  # Same form for C:\x, C:/x and /c/x, in lower case because Windows ignores case.
  plain_path() { tr '\\' '/' <<<"$1" | tr '[:upper:]' '[:lower:]' | sed -E 's#^/([a-z])/#\1:/#; s#/+$##'; }
  file="$(plain_path "$(jq -r '.tool_input.file_path // ""' <<<"$payload")")"
  root="$(plain_path "${CLAUDE_PROJECT_DIR:-}")"
  [[ -n "$root" && "$file" == "$root"/* && "$file" != *..* ]] || block "only files inside this project may be read."
  case "${file#"$root"/}" in
    claude.md|reports/email_anomaly_alert_summary_template.md|context/business_notes.md) ;;
    *) block "only CLAUDE.md, reports/email_anomaly_alert_summary_template.md and context/business_notes.md may be read." ;;
  esac
  exit 0
fi

# --- Everything else -------------------------------------------------------
case "$tool" in
  ToolSearch|WaitForMcpServers|AskUserQuestion|TodoWrite|TaskCreate|TaskGet|TaskList|TaskUpdate|EndConversation) exit 0 ;;
  mcp__bigquery__execute_sql|mcp__bigquery__get_table_info|mcp__bigquery__list_table_ids) ;;
  *) block "$tool is off in this project. Claude may only use the BigQuery tools." ;;
esac

# --- BigQuery MCP ----------------------------------------------------------
# Every string in the tool input, whatever the argument is called.
text="$(jq -r '[.tool_input | .. | strings] | join("\n")' <<<"$payload")"
# 'Email' is a real channel name. Only that exact literal is exempt from the PII check.
text="$(sed -e "s/'Email'/''/g" -e 's/"Email"/""/g' <<<"$text")"

if [[ "$tool" == *execute_sql* ]]; then
  sql="$(jq -r '.tool_input.sql // .tool_input.query // ""' <<<"$payload")"
  first_word="$(sed 's/--.*$//' <<<"$sql" | grep -Eo '[A-Za-z_]+' | head -n 1 | tr '[:lower:]' '[:upper:]')"
  [[ "$first_word" == "SELECT" || "$first_word" == "WITH" ]] \
    || block "only SELECT or WITH queries are allowed (got '${first_word:-nothing}')."
  tr '\n' ' ' <<<"$sql" | grep -Eq ';[[:space:]]*[^[:space:]]' \
    && block "send one statement only (no ';' in the middle, comments included)."
fi

[[ "$text" == *\\* ]] && block "backslashes are not allowed (they can disguise a column name)."

has_word 'DROP|DELETE|UPDATE|INSERT|ALTER|TRUNCATE|MERGE|CREATE|GRANT|REVOKE|CALL|EXECUTE|EXPORT|LOAD' "$text" \
  && block "mutating keyword found (also checked in comments). The investigation is read-only."

has_word 'email|e_mail|ip_address|user_id|client_id|user_pseudo_id|session_id|phone|phone_number' "$text" \
  && block "raw identifier field found. Use the aggregated columns in the reporting views."

has_word 'analytics_raw' "$text" \
  && block "the raw dataset is off-limits. Query analytics_reporting.vw_daily_metric_checks or analytics_reporting.vw_journey_daily_baselines."

# --- Query limit ------------------------------------------------------------
# The playbook needs 6 fixed queries and allows 6 of Claude's own. The other 3 are for retries after an SQL error.
# Every allowed query makes one numbered folder in the temp folder, per Claude session. mkdir works only once
# per number, so two queries at the same time can't share one. Blocked queries are not counted.
MAX_QUERIES=15
if [[ "$tool" == *execute_sql* ]]; then
  session="$(jq -r '.session_id // "" | gsub("[^A-Za-z0-9-]"; "")' <<<"$payload")"
  [[ -n "$session" ]] || block "no session id, so the queries can't be counted."
  count="${TMPDIR:-/tmp}/anomaly-queries-$session"
  mkdir -p "$count" 2>/dev/null || block "the queries can't be counted, because the temp folder can't be written to."
  for (( n = 1; n <= MAX_QUERIES; n++ )); do
    mkdir "$count/$n" 2>/dev/null && exit 0
  done
  block "query limit reached ($MAX_QUERIES in this investigation). Send no more queries. Write the brief with the results you have, and say in it that the query limit was reached and what was not checked."
fi

exit 0
