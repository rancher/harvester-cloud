#!/usr/bin/env bash
set -euo pipefail

# Usage: gemini-report.sh PROMPT_FILE MAX_OUTPUT_TOKENS REPORT_TITLE
fail() {
  printf '::error::Gemini: %s\n' "$1" >&2
  exit 1
}

[[ -n "${GEMINI_API_KEY:-}" ]] || fail "GEMINI_API_KEY is missing"
workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT

jq -n --rawfile prompt "$1" --argjson limit "$2" '{
  contents: [{parts: [{text: $prompt}]}],
  generationConfig: {maxOutputTokens: $limit}
}' > "$workdir/request.json"

status=$(curl --silent --show-error --connect-timeout 10 --max-time 60 \
  --header "Content-Type: application/json" \
  --header "x-goog-api-key: $GEMINI_API_KEY" \
  --data-binary "@$workdir/request.json" \
  --output "$workdir/response.json" --write-out '%{http_code}' \
  "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash:generateContent") \
  || fail "request failed (curl exit $?)"

response="$workdir/response.json"
if [[ "$status" != 200 ]]; then
  # Only log the API error, never a generated response or an HTML gateway page.
  jq -c '.error | select(type == "object") | {code, status, message}' "$response" >&2 2>/dev/null || true
  case "$status" in
    429) fail "HTTP 429: rate limit or quota exceeded" ;;
    503) fail "HTTP 503: service unavailable" ;;
    504) fail "HTTP 504: gateway timeout" ;;
    *)   fail "HTTP $status" ;;
  esac
fi

reason=$(jq -er '.candidates[0].finishReason // .promptFeedback.blockReason // "missing finishReason"' "$response" 2>/dev/null) \
  || fail "invalid JSON response"
[[ "$reason" == STOP ]] || fail "generation did not complete ($reason)"

report=$(jq -er '[.candidates[0].content.parts[]? | select(.thought != true) | .text | strings]
  | join("") | select(test("\\S"))' "$response") || fail "empty report"

printf '## %s\n\n%s\n' "$3" "$report" >> "$GITHUB_STEP_SUMMARY"
