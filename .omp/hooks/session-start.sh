#!/usr/bin/env bash
# session-start.sh — omp session_start handler (via pre/workflow.ts).
# Surfaces where the work stands.
#
# WHY: the pipeline is autonomous between gates 2 and 7, which means a session
# often begins with no human to say what is going on. Progress lives in
# docs/plans/<slug>.md, but nothing made a new session *look* at it — so an agent could
# start work without knowing a subtask was half-finished.
#
# Deliberately LOCAL and instant: no network, no gh call. A session-start read-out
# runs on every session, and a slow one taxes everything for one line of
# information that /skill:ship reads properly anyway.
#
# Silent when there is nothing to say. Keep output <= 4 lines.

set -uo pipefail

if [[ "${1:-}" == "--selftest" ]]; then exec "$(dirname "${BASH_SOURCE[0]}")/session-start.selftest.sh"; fi

PROJECT_DIR="${OMP_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
cd "$PROJECT_DIR" 2>/dev/null || exit 0

# shellcheck source=lib/profile.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/profile.sh"

# One plan per change branch, at a path derived from the branch. Parallel
# worktrees then add different files instead of fighting over one PLAN.md.
# `feat`, `fix`, and `chore` share the slug space: `<type>/<slug>` reads
# docs/plans/<slug>.md.
plan_for_branch() {
  case "${1:-}" in
    feat/*|fix/*|chore/*) printf 'docs/plans/%s.md\n' "${1#*/}" ;;
    *) return 0 ;;
  esac
}

# --check: does every ticked task have a commit naming it? Ticking a box without
# doing the work is the cheapest way to look finished, and nothing else would
# ever notice. /skill:ship runs this before pushing, so it FAILS CLOSED on every
# condition it cannot verify — a pre-push gate that reports PASS because it
# could not look is worse than no gate.
if [[ "${1:-}" == "--check" ]]; then
  INTEGRATION_BRANCH="$(profile_get integration_branch)"
  if [[ -z "$INTEGRATION_BRANCH" ]]; then
    INTEGRATION_BRANCH=main
    printf 'PLAN CHECK WARN — integration_branch missing from .omp/project-profile.md; assuming %q\n' "$INTEGRATION_BRANCH"
  fi
  # A feature is cut from the release branch when one is configured, so the
  # range must start there. Measured from the integration branch, a previous
  # feature's `**T1**` (already merged into the release) would satisfy this
  # feature's tick for free.
  RELEASE_BRANCH="$(profile_get release_branch)"

  git rev-parse --git-dir >/dev/null 2>&1 \
    || { printf 'PLAN CHECK FAIL — not a git repository. Cannot verify a tick has a commit.\n'; exit 1; }
  git rev-parse --verify HEAD >/dev/null 2>&1 \
    || { printf 'PLAN CHECK FAIL — repository has no commits yet. Nothing can be verified.\n'; exit 1; }

  # The range must be measured against the branch this feature was cut from,
  # not all history. Every feature numbers its subtasks from T1, so an unscoped
  # `git log` matches a PREVIOUS feature's `**T1**` and accepts this feature's
  # tick for free. That was a real bug: the check passed on a tick with no
  # commit behind it. Scoped this way, the range also empties itself on merge —
  # correct, since those commits are now part of the base branch.
  # Prefer the remote-tracking ref: a feature is cut from origin/<base>, so a
  # stale local branch would widen the range and let a previous feature's
  # `**T1**` satisfy this one. Local is the fallback for a repo with no remote.
  BASE_BRANCH="${RELEASE_BRANCH:-$INTEGRATION_BRANCH}"
  BASE=""
  for cand in "origin/$BASE_BRANCH" "$BASE_BRANCH"; do
    if git rev-parse --verify --quiet "$cand^{commit}" >/dev/null 2>&1; then BASE="$cand"; break; fi
  done
  [[ -n "$BASE" ]] || {
    printf 'PLAN CHECK FAIL — cannot resolve %q (tried it and origin/).\n' "$BASE_BRANCH"
    printf '      Fix release_branch/integration_branch in .omp/project-profile.md, or fetch the branch.\n'
    exit 1
  }

  CURRENT_BRANCH="$(git branch --show-current 2>/dev/null || true)"
  if [[ -n "$CURRENT_BRANCH" ]] \
     && { [[ "$CURRENT_BRANCH" == "$INTEGRATION_BRANCH" ]] \
          || { [[ -n "$RELEASE_BRANCH" ]] && [[ "$CURRENT_BRANCH" == "$RELEASE_BRANCH" ]]; }; }; then
    printf 'PLAN CHECK FAIL — you are ON %s. Work belongs on a feat|fix|chore branch.\n' "$CURRENT_BRANCH"
    printf '      /skill:plan creates one; see the branch convention in docs/SDLC.md.\n'
    exit 1
  fi

  # The plan path comes from the branch, so a worktree cannot read or tick
  # another feature's plan. A branch outside feat|fix|chore/<slug> has no plan
  # path.
  PLAN="$(plan_for_branch "$CURRENT_BRANCH")"
  if [[ -z "$PLAN" ]]; then
    printf 'PLAN CHECK FAIL — branch %q is not feat|fix|chore/<slug>, so it has no plan path.\n' "${CURRENT_BRANCH:-detached}"
    printf '      /skill:plan creates the branch and docs/plans/<slug>.md together.\n'
    exit 1
  fi

  # Checked after the branch, not before: on the integration branch right after
  # a merge there is no active plan, so "plan not found" would hide the actual
  # problem (you are on main).
  [[ -f "$PLAN" ]] || { printf 'PLAN CHECK FAIL — %s not found. Nothing to check.\n' "$PLAN"; exit 1; }

  LOG="$(git log --pretty=%s "$BASE..HEAD" 2>/dev/null)"
  MISSING=""
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    # grep -F is a FIXED string, so the pattern must be the literal `**T1**` —
    # escaping to `\*\*T1\*\*` would search for backslashes and never match.
    printf '%s' "$LOG" | grep -qF "**$id**" || MISSING="$MISSING $id"
  done < <(grep -E '^- \[[xX]\]' "$PLAN" | grep -oE '\*\*T[0-9]+\*\*' | tr -d '*')
  if [[ -n "$MISSING" ]]; then
    printf 'PLAN CHECK FAIL — ticked with no commit naming them:%s\n' "$MISSING"
    printf '      Either the work was not done, or the commit subject is missing **T<n>**.\n'
    exit 1
  fi
  printf 'PLAN CHECK PASS — every ticked task has a commit on this branch\n'
  exit 0
fi

[[ -n "$(git rev-parse --git-dir 2>/dev/null || true)" ]] || exit 0
BRANCH="$(git branch --show-current 2>/dev/null || true)"
PLAN="$(plan_for_branch "$BRANCH")"
[[ -n "$PLAN" && -f "$PLAN" ]] || exit 0

# Which feature, and how far along. Counts only top-level task boxes, so a
# nested checklist inside a task description cannot inflate the total.
#
# `|| true`, never `|| echo 0`: `grep -c` already prints "0" when it matches
# nothing, but exits 1 — so the echo would append a SECOND zero and the
# arithmetic below would break. It breaks precisely when everything is done.
FEATURE="$(sed -n '1s/^# *//p' "$PLAN" | head -1)"
DONE="$(grep -cE '^- \[[xX]\]' "$PLAN" 2>/dev/null || true)"; DONE="${DONE:-0}"
OPEN="$(grep -cE '^- \[ \]' "$PLAN" 2>/dev/null || true)";   OPEN="${OPEN:-0}"
TOTAL=$((DONE + OPEN))
[[ "$TOTAL" -gt 0 ]] || exit 0

printf 'PLAN  %s — %s/%s subtasks done\n' "${FEATURE:-untitled}" "$DONE" "$TOTAL"

NEXT="$(awk '/^- \[ \]/{ if ($0 !~ /deferred: #[0-9]+/) { sub(/^- \[ \] */, ""); print; exit } }' "$PLAN")"
if [[ -z "$NEXT" ]]; then
  printf '      all subtasks done or deferred — run /skill:ship\n'
  exit 0
fi

printf '  next: %s\n' "$NEXT"

# A dirty tree at session start means a previous session ended mid-subtask.
# Say so here rather than letting the next session discover it by accident.
if git rev-parse --git-dir >/dev/null 2>&1; then
  DIRTY="$(git status --porcelain -- . ":(exclude)$PLAN" 2>/dev/null | wc -l)"
  [[ "$DIRTY" -gt 0 ]] && \
    printf '  dirty tree: %s uncommitted file(s) — a previous session may have stopped mid-subtask\n' "$DIRTY"
fi

printf '  resume: /skill:build\n'
exit 0
