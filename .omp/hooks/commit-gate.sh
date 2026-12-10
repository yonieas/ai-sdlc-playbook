#!/usr/bin/env bash
# commit-gate.sh — refuses `git commit` without a passing validator verdict for
# the CURRENT diff. Called by pre/workflow.ts on omp's `tool_call` event.
#
# WHY: "the validator must PASS before commit" is worthless as prose — an agent
# that skips the check looks identical to one that ran it. omp's `tool_call`
# handler turns this script's non-zero exit into `{ block: true }`, and a
# handler error or timeout blocks too, so this is the one gate in the pipeline
# the agent cannot talk its way past.
#
# Self-clearing by design: the sentinel records the hash of the current
# non-markdown diff. Once committed, that diff becomes empty, the hash stops
# matching, and the next subtask must be validated again. No cleanup needed.
#
# USAGE: commit-gate.sh "<the bash command about to run>"
# Exit 0 = allow, 2 = deny (reason on stderr). Any other non-zero is treated as
# a denial by the omp bridge.
#
# FAIL-OPEN TRAPS this script must avoid:
#   - a timeout in the bridge is a block, not an allow -> stay fast
#   - the omp handler matches inside this script, not at the settings level

set -uo pipefail

PROJECT_DIR="${OMP_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
cd "$PROJECT_DIR" || exit 0

CMD="${1:-}"
[[ -n "$CMD" ]] || exit 0

# Is this actually a git commit? Match inside the script body.
#
# Command position only (start, or after ; & | ( ) — so `echo "git commit"`
# does not trip the gate, while `cd x && git commit -m y` does.
#
# The flag group tolerates a flag WITH ITS VALUE (`-C <path>`, `-c k=v`). An
# earlier version did not: `git -C . commit` was never inspected at all and the
# gate silently waved it through. Reproduced, then fixed here.
# The optional value may not start with `-`, which is what keeps a bare
# subcommand (`git log commit`) from being mistaken for a commit.
printf '%s' "$CMD" | grep -qE '(^|[;&|(])[[:space:]]*git([[:space:]]+(-[^[:space:]]+|--[^[:space:]]+)([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+commit([[:space:]]|$)' || exit 0

# --amend and merges are not subtask commits; don't gate them.
printf '%s' "$CMD" | grep -qE '[[:space:]]--amend([[:space:]]|$)' && exit 0

git rev-parse --git-dir >/dev/null 2>&1 || exit 0

GIT_DIR="$(git rev-parse --git-dir 2>/dev/null)"
SENTINEL="$GIT_DIR/workflow-validator-pass"

# Hash the diff the validator should have looked at. The definition lives in
# lib/diff-hash.sh and is SHARED with validator-sentinel.sh — the two must agree
# byte for byte, or the sentinel records a hash this gate will never match and
# every commit is refused with no message naming the cause.
# Resolved from the script's own location, NOT $PROJECT_DIR: the lib ships
# with the hook, and $PROJECT_DIR points at the repo being worked on.
# shellcheck source=lib/diff-hash.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/diff-hash.sh"

deny() {
  printf '%s\n' "$1" >&2
  exit 2
}

[[ -f "$SENTINEL" ]] || deny "Blocked: no passing validator verdict for this change. Gate 4 must run and PASS before a subtask is committed. Spawn the validator task agent (see .omp/agents/validator.md), then commit."

CURRENT="$(diff_hash)"
RECORDED="$(tr -d '[:space:]' < "$SENTINEL" 2>/dev/null || true)"

if [[ -z "$CURRENT" ]]; then
  # Nothing to commit (empty diff, or markdown only). Not our business to allow
  # or deny.
  exit 0
fi

if [[ "$RECORDED" != "$CURRENT" ]]; then
  deny "Blocked: the code changed after the validator ran. The passing verdict was for hash ${RECORDED:0:12}, current diff is ${CURRENT:0:12}. Re-run gate 4 on the current tree, then commit."
fi

exit 0
