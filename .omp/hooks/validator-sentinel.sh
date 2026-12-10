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
# Exits 0 either way. A non-PASS ending (FAIL, or no verdict at all) removes
# the sentinel: a validator that crashed without a verdict must not leave a
# stale token.

set -uo pipefail

PROJECT_DIR="${OMP_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
cd "$PROJECT_DIR" || exit 0

MSG="${1:-}"

git rev-parse --git-dir >/dev/null 2>&1 || exit 0
GIT_DIR="$(git rev-parse --git-dir 2>/dev/null)"
SENTINEL="$GIT_DIR/workflow-validator-pass"

# Shared with commit-gate.sh — see lib/diff-hash.sh for what is hashed and why.
# shellcheck source=lib/diff-hash.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/diff-hash.sh"

# The verdict contract the validator must emit. Read this exact phrasing in
# .omp/agents/validator.md — keep the two in sync.
if printf '%s' "$MSG" | grep -qE '^[[:space:]]*VERDICT:[[:space:]]*PASS'; then
  HASH="$(diff_hash)"
  printf '%s\n' "$HASH" > "$SENTINEL"
  printf 'Validator PASS recorded for diff %s. Commit gate open.\n' "${HASH:0:12}"
  exit 0
fi

rm -f "$SENTINEL" 2>/dev/null
exit 0
