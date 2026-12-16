#!/usr/bin/env bash
# validator-sentinel.sh — records the validator's PASS for the current diff.
# Called by pre/workflow.ts from the validator session's `assistant_message`
# event, and with an empty message at validator session start to clear a stale
# token.
#
# WHY: this is the other half of the gate. commit-gate.sh can only know that
# *a* verdict exists, not that it came from the validator — this script is what
# ties the token to the validator's own final message, and to the exact diff it
# reviewed.
#
# USAGE: validator-sentinel.sh "<the validator's final assistant message>"
# Exits 0 either way. A non-PASS verdict removes the sentinel: a validator that
# crashed without a verdict must not leave a stale token.
#
# The rule is one line, the first one, end-anchored: a PASS is recorded ONLY
# when the first line of the final message is exactly `VERDICT: PASS` (leading
# and trailing blanks allowed). There is no pre-filtering and no prefix match:
# `VERDICT: PASSING`, a PASS on any later line, and `VERDICT: FAIL` followed by
# anything are all non-PASS and delete the token.

set -uo pipefail

PROJECT_DIR="${OMP_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
cd "$PROJECT_DIR" || exit 0

MSG="${1:-}"

git rev-parse --git-dir >/dev/null 2>&1 || exit 0
GIT_DIR="$(git rev-parse --git-dir 2>/dev/null)"
SENTINEL="$GIT_DIR/workflow-validator-pass"

# Shared with commit-gate.sh — see lib/diff-hash.sh for what is hashed and why.
# shellcheck source=lib/diff-hash.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/diff-hash.sh" || {
  printf 'Blocked: missing hook helper lib/diff-hash.sh.\n' >&2
  exit 2
}

# The verdict contract the validator must emit. Read this exact phrasing in
# .omp/agents/validator.md — keep the two in sync.
FIRST="${MSG%%$'\n'*}"
if [[ "$FIRST" =~ ^[[:space:]]*VERDICT:[[:space:]]*PASS[[:space:]]*$ ]]; then
  HASH="$(diff_hash)"
  if [[ -z "$HASH" ]]; then
    # Nothing to certify: the gate allows an empty diff without a verdict.
    rm -f "$SENTINEL" 2>/dev/null
    printf 'Validator PASS on an empty diff; no sentinel needed.\n'
    exit 0
  fi
  printf '%s\n' "$HASH" > "$SENTINEL"
  printf 'Validator PASS recorded for diff %s. Commit gate open.\n' "${HASH:0:12}"
  exit 0
fi

rm -f "$SENTINEL" 2>/dev/null
exit 0
