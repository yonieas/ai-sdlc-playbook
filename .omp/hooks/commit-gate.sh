#!/usr/bin/env bash
# commit-gate.sh — refuses a command that could be a `git commit` without a
# passing validator verdict for the CURRENT diff. Called by pre/workflow.ts on
# omp's `tool_call` event.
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
# `git commit --amend` follows the same rule, with no exemption: an amend that
# adds nothing re-hashes the same diff and passes; an amend carrying new content
# has a new hash and must be validated. An earlier `--amend` exemption (anywhere
# in the command string) waved unvalidated content through — reproduced.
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

# Could this command be a commit? Inverted containment, chosen in issue #5.
#
# WHY not "find the commit at command position": a wrapper can consume the
# command as an option value or argument before it reaches that position, and
# the wrappers are open-ended — `env -S "git commit …"`, `sh -c "…"`,
# `xargs git commit`, `sudo -u root …`, `nice -n 5 …`, `timeout 5 …`,
# `stdbuf -o0 …` all escaped the old matcher. Every rule is a race against
# shell grammar, and the loser is an agent that commits unreviewed code. So the
# gate asks the weaker question that cannot be evaded: does the command name
# git, and could it be committing?
#
# Answer: a `git` token AND a commit indicator (`commit`, `--amend`, or a
# `-m`/`-F` flag) anywhere in the command, in any order, wrapped or quoted or
# not. Quote characters are deleted first, so `git "commit"` and
# `git 'co''mmit'` read as the words bash would run.
#
# LIMIT, accepted on purpose: false denies. `git log --grep commit`,
# `git diff -m`, `grep -r "git commit" docs` and `echo "git commit"` are
# refused like a commit. That is the price of catching every wrapper, and it is
# recoverable: rewrite the command, or commit normally once gate 4 passed. A
# false ALLOW is not recoverable, so the gate errs shut. The trade-off is pinned
# by the "accepted false denies" tests in test_gate.sh — if one of them starts
# passing as allowed, re-read this note before touching the matcher.
# Word boundaries treat `-` as part of the word: `commit-gate.sh` and
# `git commit-graph` are names, not commits. `git commit-tree` still trips on
# `-m`; on its own it only writes an object and moves no ref.
# Backslashes go too, so `g\it` and `comm\it` read as the words bash runs.
# Residual, out of reach of a text test: ANSI-C quoting (`$'\x67it'`) and a
# command assembled at run time — the same class as the `eval` limit in
# docs/SDLC.md.
TEXT="${CMD//\\/}"; TEXT="${TEXT//\"/}"; TEXT="${TEXT//\'/}"
printf '%s' "$TEXT" | grep -qE '(^|[^[:alnum:]_-])git([^[:alnum:]_-]|$)' || exit 0
printf '%s' "$TEXT" | grep -qE '(^|[^[:alnum:]_-])(commit|--amend|-m|-F)([^[:alnum:]_-]|$)' || exit 0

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
