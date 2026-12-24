#!/usr/bin/env bash
# Send a prompt to Gemini on Vertex AI and append the answer to the job summary.
#
# Usage: gemini-report.sh PROMPT_FILE MAX_OUTPUT_TOKENS REPORT_TITLE
#
# Requires google-github-actions/auth to have run earlier in the job
# (it sets GOOGLE_APPLICATION_CREDENTIALS).
#
# Optional environment variables:
#   GEMINI_MODEL    model name (default: gemini-3.8-flash)
#   GEMINI_TIMEOUT  seconds allowed for each attempt (default: 120)
set -euo pipefail

fail() {
  printf '::error::Gemini: %s\n' "$1" >&2
  exit 1
}

[[ $# -eq 3 ]] || fail "usage: gemini-report.sh PROMPT_FILE MAX_OUTPUT_TOKENS REPORT_TITLE"
prompt_file=$1
max_tokens=$2
title=$3
model=${GEMINI_MODEL:-gemini-3.8-flash}
timeout=${GEMINI_TIMEOUT:-120}

[[ -s "$prompt_file" ]] || fail "prompt file '$prompt_file' is missing or empty"
[[ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ]] || fail "not authenticated to Google Cloud"
project_id=$(jq -r '.project_id // empty' "$GOOGLE_APPLICATION_CREDENTIALS")
[[ -n "$project_id" ]] || fail "project_id missing from the service account credentials"
token=$(gcloud auth application-default print-access-token) || fail "cannot get an access token"

workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT

# Thinking tokens count against maxOutputTokens, so keep the limit generous.
jq -n --rawfile prompt "$prompt_file" --argjson limit "$max_tokens" '{
  contents: [{role: "user", parts: [{text: $prompt}]}],
  generationConfig: {maxOutputTokens: $limit}
}' > "$workdir/request.json"

# curl retries only transient failures (timeouts, 408, 429, 5xx), never 400/401/403/404.
curl_rc=0
status=$(curl --silent --show-error \
  --connect-timeout 10 --max-time "$timeout" \
  --retry 2 --retry-delay 15 \
  --header "Authorization: Bearer $token" \
  --header "Content-Type: application/json" \
  --data-binary "@$workdir/request.json" \
  --output "$workdir/response.json" --write-out '%{http_code}' \
  "https://aiplatform.googleapis.com/v1/projects/${project_id}/locations/global/publishers/google/models/${model}:generateContent") \
  || curl_rc=$?
[[ $curl_rc -eq 0 ]] || fail "request failed (curl exit $curl_rc)"

response="$workdir/response.json"
if [[ "$status" != 200 ]]; then
  # Log only the API error, never an HTML gateway page.
  jq -c '(if type == "array" then .[0] else . end) | .error | select(type == "object") | {code, status, message}' \
    "$response" >&2 2>/dev/null || true
  case "$status" in
    429) fail "HTTP 429: rate limit or quota exceeded" ;;
    503) fail "HTTP 503: service unavailable" ;;
    504) fail "HTTP 504: gateway timeout" ;;
    *)   fail "HTTP $status" ;;
  esac
fi

# Token usage, useful to follow quota consumption.
jq -c '.usageMetadata // empty' "$response" 2>/dev/null || true

reason=$(jq -er '.candidates[0].finishReason // .promptFeedback.blockReason // "missing finishReason"' "$response" 2>/dev/null) \
  || fail "invalid JSON response"
[[ "$reason" == STOP ]] || fail "generation did not complete ($reason)"

report=$(jq -er '[.candidates[0].content.parts[]? | select(.thought != true) | .text | strings]
  | join("") | select(test("\\S"))' "$response") || fail "empty report"

printf '## %s\n\n%s\n' "$title" "$report" >> "$GITHUB_STEP_SUMMARY"
