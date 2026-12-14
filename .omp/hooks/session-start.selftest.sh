#!/usr/bin/env bash
# session-start.selftest.sh — proves the progress read-out is correct.
#
# Worth testing because a *wrong* progress line is worse than no line: it is
# trusted, it is automatic, and nobody double-checks a number that looks
# plausible. The counting rules (which lines are boxes, what a tick looks like)
# are the whole risk.

set -uo pipefail

HOOKS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HOOKS_DIR/session-start.sh"
FAILED=0

check() { # check <name> <expected-substring> <actual>
  local name="$1" want="$2" got="$3"
  if [[ "$got" == *"$want"* ]]; then
    printf 'PASS  %-30s %s\n' "$name" "$want"
  else
    printf 'FAIL  %-30s wanted %q, got %q\n' "$name" "$want" "$got"; FAILED=1
  fi
}

REPO="$(mktemp -d)"; trap 'rm -rf "$REPO"' EXIT
git -C "$REPO" init -q
git -C "$REPO" config user.email t@t.t; git -C "$REPO" config user.name t
mkdir -p "$REPO/docs/plans"
git -C "$REPO" checkout -q -b feat/checkout
run() { (cd "$REPO" && OMP_PROJECT_DIR="$REPO" bash "$HOOK" 2>&1); }

# no plan -> silent, and must not error
out="$(run)"; code=$?
[[ "$out" == "" && "$code" == "0" ]] && printf 'PASS  %-30s silent\n' "no-plan-is-silent" \
  || { printf 'FAIL  %-30s out=%q code=%s\n' "no-plan-is-silent" "$out" "$code"; FAILED=1; }

# partial progress
cat >"$REPO/docs/plans/checkout.md" <<'MD'
# feat-checkout
- [x] T1  endpoint POST /orders      AC-1, AC-2
- [x] T2  form checkout              AC-3
- [ ] T3  halaman konfirmasi         AC-4
- [ ] T4  email receipt              AC-5
MD
out="$(run)"
check "counts-progress"        "2/4 subtasks done" "$out"
check "names-next-subtask"     "next: T3"          "$out"
check "offers-resume"          "resume: /skill:build"    "$out"

# a nested/inline checklist in a task description must not be counted
cat >>"$REPO/docs/plans/checkout.md" <<'MD'
- [ ] T5  notes
      - [ ] not a task
MD
out="$(run)"
check "ignores-nested-boxes"   "2/5 subtasks done" "$out"

# completion
sed -i 's/^- \[ \]/- [x]/' "$REPO/docs/plans/checkout.md"
out="$(run)"
check "detects-complete"       "5/5 subtasks done" "$out"
check "points-at-ship"         "run /skill:ship"         "$out"

# a deferred box is not the next task, and does not block the ship message
cat >"$REPO/docs/plans/checkout.md" <<'MD'
# feat-checkout
- [ ] T1  work  · deferred: #42
- [ ] T2  polish
MD
out="$(run)"
check "next-skips-deferred"    "next: T2"            "$out"
sed -i 's/^- \[ \] T2/- [x] T2/' "$REPO/docs/plans/checkout.md"
out="$(run)"
check "deferred-not-blocking"  "all subtasks done or deferred" "$out"
[[ "$out" != *"next:"* ]] && printf 'PASS  %-30s yes\n' "deferred-has-no-next" \
  || { printf 'FAIL  %-30s printed a next task\n' "deferred-has-no-next"; FAILED=1; }

# dirty tree, ignoring the branch's plan file
printf 'x\n' >"$REPO/src.js"
cat >"$REPO/docs/plans/checkout.md" <<'MD'
# feat-checkout
- [ ] T1  work
MD
out="$(run)"
check "warns-dirty-tree"       "1 uncommitted file" "$out"

# the plan file alone is not "dirty" — it is expected to change as boxes get ticked
git -C "$REPO" add -A >/dev/null 2>&1 && git -C "$REPO" commit -qm init
sed -i 's/^- \[ \]/- [x]/' "$REPO/docs/plans/checkout.md"
out="$(run)"
check "plan-edit-not-dirty"    "1/1 subtasks done" "$out"
[[ "$out" != *"dirty tree"* ]] && printf 'PASS  %-30s yes\n' "plan-edit-not-dirty-tree" \
  || { printf 'FAIL  %-30s plan counted as dirty\n' "plan-edit-not-dirty-tree"; FAILED=1; }

# the plan path comes from the branch: another feature's plan is invisible
cat >"$REPO/docs/plans/other.md" <<'MD'
# other
- [x] T1 hijacked
MD
out="$(run)"
check "ignores-other-branch-plan" "1/1 subtasks done" "$out"
rm -f "$REPO/docs/plans/other.md"

# a non-feature branch has no plan path, even when a plan file exists
git -C "$REPO" checkout -q -b scratch
out="$(run)"
[[ "$out" == "" ]] && printf 'PASS  %-30s silent\n' "non-feature-branch-is-silent" \
  || { printf 'FAIL  %-30s out=%q\n' "non-feature-branch-is-silent" "$out"; FAILED=1; }
git -C "$REPO" checkout -q feat/checkout

# fix/ and chore/ share the slug space, so they resolve the same plan path
git -C "$REPO" checkout -q -b fix/checkout
out="$(run)"
check "fix-branch-plan-path"   "1/1 subtasks done" "$out"
git -C "$REPO" checkout -q -b chore/checkout
out="$(run)"
check "chore-branch-plan-path" "1/1 subtasks done" "$out"
git -C "$REPO" checkout -q feat/checkout

# --- --check: a ticked box must have a commit naming it --------------------
# The fixture needs a real integration branch AND a feature branch: the check is
# scoped to <integration_branch>..HEAD and refuses to run on the integration
# branch itself, so a bare repo on main tests nothing.
CR="$(mktemp -d)"; git -C "$CR" init -q -b main
git -C "$CR" config user.email t@t.t; git -C "$CR" config user.name t
mkdir -p "$CR/docs/plans" "$CR/.omp"
printf 'integration_branch: main\n' >"$CR/.omp/project-profile.md"
printf 'x\n' >"$CR/base.js"; git -C "$CR" add -A; git -C "$CR" commit -qm 'chore: base'
git -C "$CR" checkout -q -b feat/x
cat >"$CR/docs/plans/x.md" <<'MD'
# feat-x
- [x] **T1** done thing
- [ ] **T2** pending thing
MD
rcheck() { (cd "$CR" && OMP_PROJECT_DIR="$CR" bash "$HOOK" --check 2>&1); }

# ticked, but no commit at all -> must fail
out="$(rcheck)"; code=$?
[[ "$code" == "1" && "$out" == *"T1"* ]] \
  && printf 'PASS  %-30s %s\n' "check-catches-unearned-tick" "T1 flagged" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-catches-unearned-tick" "$code" "$out"; FAILED=1; }

# commit that names T1 -> passes
printf 'x\n' >"$CR/f.js"; git -C "$CR" add -A >/dev/null
git -C "$CR" commit -qm 'feat(x): **T1** do the thing'
out="$(rcheck)"; code=$?
[[ "$code" == "0" && "$out" == *"PASS"* ]] \
  && printf 'PASS  %-30s yes\n' "check-accepts-earned-tick" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-accepts-earned-tick" "$code" "$out"; FAILED=1; }

# a commit naming the WRONG task must not satisfy the tick
sed -i 's/^- \[ \] \*\*T2\*\*/- [x] **T2**/' "$CR/docs/plans/x.md"
git -C "$CR" commit -qam 'docs: tick T2' 2>/dev/null
out="$(rcheck)"; code=$?
[[ "$code" == "1" && "$out" == *"T2"* ]] \
  && printf 'PASS  %-30s %s\n' "check-requires-right-task-id" "T2 flagged" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-requires-right-task-id" "$code" "$out"; FAILED=1; }

# --- regression: a tick must be earned on THIS branch ----------------------
# Every feature numbers its subtasks from T1. A PREVIOUS feature's `**T1**`
# commit used to satisfy this feature's tick for free, so the check passed on
# work that did not exist. The scenario needs feature one MERGED into the
# integration branch first — otherwise its commits are still ahead of main and
# the fixture proves nothing.
CR2="$(mktemp -d)"; git -C "$CR2" init -q -b main
git -C "$CR2" config user.email t@t.t; git -C "$CR2" config user.name t
mkdir -p "$CR2/docs/plans" "$CR2/.omp"
printf 'integration_branch: main\n' >"$CR2/.omp/project-profile.md"
printf 'x\n' >"$CR2/base.js"; git -C "$CR2" add -A; git -C "$CR2" commit -qm 'chore: base'

# feature one: a real T1, merged into main
git -C "$CR2" checkout -q -b feat/one
printf 'one\n' >"$CR2/one.js"; git -C "$CR2" add -A
git -C "$CR2" commit -qm 'feat(one): **T1** ship feature one'
git -C "$CR2" checkout -q main
git -C "$CR2" merge -q --no-ff feat/one -m 'Merge feat/one'

# feature two starts from the merged main and ticks T1 without doing it
git -C "$CR2" checkout -q -b feat/two
printf '# feature-two\n- [x] **T1** not actually done\n' >"$CR2/docs/plans/two.md"
git -C "$CR2" add -A; git -C "$CR2" commit -qm 'docs: start feature two'

rcheck2() { (cd "$CR2" && OMP_PROJECT_DIR="$CR2" bash "$HOOK" --check 2>&1); }
out="$(rcheck2)"; code=$?
[[ "$code" == "1" && "$out" == *"T1"* ]] \
  && printf 'PASS  %-30s %s\n' "check-borrowed-tick-rejected" "T1 flagged" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-borrowed-tick-rejected" "$code" "$out"; FAILED=1; }

# ...and a tick genuinely earned on this branch still passes, so the scoping
# did not simply break the check
printf 'two\n' >"$CR2/two.js"; git -C "$CR2" add -A
git -C "$CR2" commit -qm 'feat(two): **T1** now really do it'
out="$(rcheck2)"; code=$?
[[ "$code" == "0" && "$out" == *"PASS"* ]] \
  && printf 'PASS  %-30s %s\n' "check-earned-tick-still-passes" "exit 0" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-earned-tick-still-passes" "$code" "$out"; FAILED=1; }

# --- --check fails CLOSED on everything it cannot verify -------------------
# A pre-push gate that reports PASS because it could not look is worse than no
# gate, so each of these must exit 1 rather than silently passing.

# on the integration branch itself — checked BEFORE the plan file, because there
# is no active plan there and "not found" would hide the real problem
git -C "$CR2" checkout -q main
out="$(rcheck2)"; code=$?
[[ "$code" == "1" && "$out" == *"ON main"* ]] \
  && printf 'PASS  %-30s %s\n' "check-refuses-on-integration" "exit 1" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-refuses-on-integration" "$code" "$out"; FAILED=1; }
git -C "$CR2" checkout -q feat/two

# no plan at the branch path -> fail closed
mv "$CR2/docs/plans/two.md" "$CR2/docs/plans/two.md.bak"
out="$(rcheck2)"; code=$?
[[ "$code" == "1" && "$out" == *"not found"* ]] \
  && printf 'PASS  %-30s %s\n' "check-fails-without-plan" "exit 1" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-fails-without-plan" "$code" "$out"; FAILED=1; }
mv "$CR2/docs/plans/two.md.bak" "$CR2/docs/plans/two.md"

# unresolvable integration branch -> fail, do not guess
printf 'integration_branch: trunk\n' >"$CR2/.omp/project-profile.md"
out="$(rcheck2)"; code=$?
[[ "$code" == "1" && "$out" == *"cannot resolve"* ]] \
  && printf 'PASS  %-30s %s\n' "check-fails-on-bad-branch" "exit 1" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-fails-on-bad-branch" "$code" "$out"; FAILED=1; }

# missing profile -> WARN and assume main, rather than killing the pipeline
# before /skill:init-project has had a chance to write one. The assertion is that it
# WARNED and still produced a verdict — not what the verdict was, which depends
# on the fixture's commits.
rm -f "$CR2/.omp/project-profile.md"
out="$(rcheck2)"; code=$?
if [[ "$out" == *"WARN"* && ( "$out" == *"PASS"* || "$out" == *"FAIL"* ) && "$out" != *"cannot resolve"* ]]; then
  printf 'PASS  %-30s %s\n' "check-warns-without-profile" "WARN, then a real verdict"
else
  printf 'FAIL  %-30s code=%s out=%q\n' "check-warns-without-profile" "$code" "$out"; FAILED=1
fi

# integration_branch is READ from the profile, not hardcoded to main. Proven by
# making the two give opposite answers: develop sits at HEAD (empty range, so
# the tick has no commit behind it -> FAIL), while main is one merge behind and
# DOES contain the **T1** commit (-> PASS). A hardcoded main would pass both.
printf 'integration_branch: develop\n' >"$CR2/.omp/project-profile.md"
git -C "$CR2" branch -qf develop HEAD
out="$(rcheck2)"; code=$?
if [[ "$code" == "1" && "$out" == *"T1"* && "$out" != *"cannot resolve"* ]]; then
  printf 'PASS  %-30s %s\n' "check-honours-profile-branch" "develop scopes to empty range"
else
  printf 'FAIL  %-30s code=%s out=%q\n' "check-honours-profile-branch" "$code" "$out"; FAILED=1
fi

printf 'integration_branch: main\n' >"$CR2/.omp/project-profile.md"
out="$(rcheck2)"; code=$?
if [[ "$code" == "0" && "$out" == *"PASS"* ]]; then
  printf 'PASS  %-30s %s\n' "check-main-still-passes-same-tree" "main sees the commit"
else
  printf 'FAIL  %-30s code=%s out=%q\n' "check-main-still-passes-same-tree" "$code" "$out"; FAILED=1
fi

# --- release flow: ticks scope to release_branch, not to main --------------
# With a release branch configured, a feature is cut from it. A previous
# feature's **T1** is already IN the release branch, so the range must start
# there; measured from main it would hand this feature a free tick.
CR3="$(mktemp -d)"; git -C "$CR3" init -q -b main
git -C "$CR3" config user.email t@t.t; git -C "$CR3" config user.name t
mkdir -p "$CR3/docs/plans" "$CR3/.omp"
printf 'integration_branch: main\nrelease_branch: release/1.0.0\n' >"$CR3/.omp/project-profile.md"
printf 'x\n' >"$CR3/base.js"; git -C "$CR3" add -A; git -C "$CR3" commit -qm 'chore: base'

# main gets feature one; release/1.0.0 is cut from it and gets feature two
git -C "$CR3" checkout -q -b feat/one
printf 'one\n' >"$CR3/one.js"; git -C "$CR3" add -A
git -C "$CR3" commit -qm 'feat(one): **T1** feature one'
git -C "$CR3" checkout -q main
git -C "$CR3" merge -q --no-ff feat/one -m 'Merge feat/one'
git -C "$CR3" branch release/1.0.0 main
git -C "$CR3" checkout -q release/1.0.0
git -C "$CR3" checkout -q -b feat/two
printf 'two\n' >"$CR3/two.js"; git -C "$CR3" add -A
git -C "$CR3" commit -qm 'feat(two): **T1** feature two'
git -C "$CR3" checkout -q release/1.0.0
git -C "$CR3" merge -q --no-ff feat/two -m 'Merge feat/two'

# feature three starts from the release branch and ticks T1 with no commit
git -C "$CR3" checkout -q -b feat/three
printf '# feature-three\n- [x] **T1** not actually done\n' >"$CR3/docs/plans/three.md"
git -C "$CR3" add -A; git -C "$CR3" commit -qm 'docs: start feature three'

# A stale LOCAL release branch must not win over origin: the feature was cut
# from the remote tip, so the range must start there. Reset the local branch
# below feature two and point the remote-tracking ref at the true tip.
RELEASE_TIP="$(git -C "$CR3" rev-parse release/1.0.0)"
git -C "$CR3" branch -f release/1.0.0 main
git -C "$CR3" update-ref refs/remotes/origin/release/1.0.0 "$RELEASE_TIP"

rcheck3() { (cd "$CR3" && OMP_PROJECT_DIR="$CR3" bash "$HOOK" --check 2>&1); }
out="$(rcheck3)"; code=$?
[[ "$code" == "1" && "$out" == *"T1"* ]] \
  && printf 'PASS  %-30s %s\n' "check-release-scopes-tick" "release T1 not borrowed" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-release-scopes-tick" "$code" "$out"; FAILED=1; }

# a tick earned on this branch still passes
printf 'three\n' >"$CR3/three.js"; git -C "$CR3" add -A
git -C "$CR3" commit -qm 'feat(three): **T1** now really do it'
out="$(rcheck3)"; code=$?
[[ "$code" == "0" && "$out" == *"PASS"* ]] \
  && printf 'PASS  %-30s %s\n' "check-release-earned-tick" "exit 0" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-release-earned-tick" "$code" "$out"; FAILED=1; }

# the release branch is a merge target, not a work branch
git -C "$CR3" checkout -q release/1.0.0
out="$(rcheck3)"; code=$?
[[ "$code" == "1" && "$out" == *"ON release/1.0.0"* ]] \
  && printf 'PASS  %-30s %s\n' "check-refuses-on-release" "exit 1" \
  || { printf 'FAIL  %-30s code=%s out=%q\n' "check-refuses-on-release" "$code" "$out"; FAILED=1; }

rm -rf "$CR3" "$CR2" "$CR"

exit "$FAILED"
