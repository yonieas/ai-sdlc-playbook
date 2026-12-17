#!/usr/bin/env bash
# test-skill-snippets.sh — exercise the jq programs embedded in the skills.
#
# The skills inline shell commands that agents copy verbatim. A typo there
# passes every other check in this repo, so the programs are extracted from the
# shipped files and run here against fixtures: the empty-list PR lookup, the
# rollup guard, and the required-check name list. Extraction is deliberate —
# the test runs the bytes that ship, and fails if the copies drift apart.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
FAILED=0

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; FAILED=1; }

expect() { # name expected actual
  if [[ "$3" == "$2" ]]; then
    pass "$1"
  else
    fail "$1 (expected $2, got $3)"
  fi
}

# Every distinct `--jq '<program>'` in the skills that contains the marker.
program_for() {
  grep -rhF -- "--jq '" .omp/skills 2>/dev/null \
    | grep -F -- "$1" \
    | sed -E "s/.*--jq '([^']*)'.*/\1/" \
    | sort -u
}

# The same program is repeated in ship (gate 6, gate 7) and release. One
# distinct value means no copy drifted.
assert_one() { # name programs
  local n
  n="$(grep -c . <<<"$2")"
  if [[ "$n" -eq 1 ]]; then
    pass "$1: one program, copies agree"
  else
    fail "$1: $n distinct copies in the skills"
  fi
}

LOOKUP="$(program_for 'select(.isCrossRepository == false)')"
ROLLUP="$(program_for '(.statusCheckRollup | length) > 0 and')"
NAMES="$(program_for '(.name // .context)')"

assert_one "lookup" "$LOOKUP"
assert_one "rollup" "$ROLLUP"
assert_one "names" "$NAMES"

[[ -n "$LOOKUP" ]] || { fail "lookup program not found"; exit 1; }
[[ -n "$ROLLUP" ]] || { fail "rollup program not found"; exit 1; }
[[ -n "$NAMES" ]] || { fail "names program not found"; exit 1; }

expect "lookup: empty list yields empty string" '""' \
  "$(printf '[]' | jq -c "$LOOKUP")"
expect "lookup: fork-only yields empty string" '""' \
  "$(printf '[{"number":9,"isCrossRepository":true}]' | jq -c "$LOOKUP")"
expect "lookup: same-repo yields its number" '7' \
  "$(printf '[{"number":7,"isCrossRepository":false}]' | jq -c "$LOOKUP")"
expect "lookup: fork before same-repo is skipped" '7' \
  "$(printf '[{"number":9,"isCrossRepository":true},{"number":7,"isCrossRepository":false}]' | jq -c "$LOOKUP")"
expect "lookup: first same-repo wins" '7' \
  "$(printf '[{"number":7,"isCrossRepository":false},{"number":9,"isCrossRepository":false}]' | jq -c "$LOOKUP")"

expect "rollup: empty is not green" 'false' \
  "$(printf '{"statusCheckRollup":[]}' | jq -c "$ROLLUP")"
expect "rollup: failure is not green" 'false' \
  "$(printf '{"statusCheckRollup":[{"conclusion":"FAILURE"}]}' | jq -c "$ROLLUP")"
expect "rollup: pending is not green" 'false' \
  "$(printf '{"statusCheckRollup":[{"state":"PENDING"}]}' | jq -c "$ROLLUP")"
expect "rollup: success is green" 'true' \
  "$(printf '{"statusCheckRollup":[{"conclusion":"SUCCESS"}]}' | jq -c "$ROLLUP")"
expect "rollup: skipped and neutral are green" 'true' \
  "$(printf '{"statusCheckRollup":[{"conclusion":"SKIPPED"},{"conclusion":"NEUTRAL"}]}' | jq -c "$ROLLUP")"

expect "names: empty rollup" '[]' \
  "$(printf '{"statusCheckRollup":[]}' | jq -c "$NAMES")"
expect "names: select verify and dedupe check run name and status context" '["CI / verify","verify"]' \
  "$(printf '{"statusCheckRollup":[{"name":"changes"},{"name":"verify"},{"context":"CI / verify"},{"name":"verify"}]}' | jq -c "$NAMES")"
expect "names: changes-only yields empty" '[]' \
  "$(printf '{"statusCheckRollup":[{"name":"changes"}]}' | jq -c "$NAMES")"

if [[ $FAILED -eq 0 ]]; then
  printf '\nPASS  skill shell snippets\n'
  exit 0
fi
printf '\nFAIL  skill shell snippets\n'
exit 1
