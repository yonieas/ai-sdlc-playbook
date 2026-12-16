#!/usr/bin/env bash
# test_gate.sh — end-to-end native test for the commit gate.
#
# The gate is the one place the pipeline claims to be *machine*-enforced. A gate
# that fails open looks identical to a gate that works, so this test proves the
# denials actually happen rather than trusting the docs.
#
# Builds a throwaway repo, runs the gate script with realistic command strings,
# and asserts on its exit code:
#   2 = deny
#   0 = allow
#
# Run: bash .omp/hooks/test_gate.sh
#
# NOTE: this tests the shell gate and the sentinel. That omp itself invokes the
# extension on `tool_call` and `assistant_message` is harness behaviour this cannot
# reach; verify that separately by making a real commit with no sentinel and
# watching it be refused.

set -uo pipefail

HOOKS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATE="$HOOKS_DIR/commit-gate.sh"
SENTINEL_WRITER="$HOOKS_DIR/validator-sentinel.sh"
FAILED=0

pass() { printf 'PASS  %-34s %s\n' "$1" "$2"; }
fail() { printf 'FAIL  %-34s %s\n' "$1" "$2"; FAILED=1; }

REPO="$(mktemp -d)"; trap 'rm -rf "$REPO"' EXIT
git -C "$REPO" init -q
git -C "$REPO" config user.email t@t.t
git -C "$REPO" config user.name t
mkdir -p "$REPO/src"
printf 'seed\n' >"$REPO/README.md"
printf 'export const a = 1\n' >"$REPO/src/code.js"
git -C "$REPO" add -A && git -C "$REPO" commit -qm seed

# NOTE: mutable fixture is a NON-markdown file on purpose. The gate excludes
# *.md from the validated diff so that ticking a plan checkbox cannot
# invalidate a passing verdict — see the boundary note in commit-gate.sh.
CODE="$REPO/src/code.js"

# run_gate <command> -> exit code
run_gate() {
  local cmd="$1"
  (cd "$REPO" && OMP_PROJECT_DIR="$REPO" bash "$GATE" "$cmd" >/dev/null 2>&1)
  printf '%s' "$?"
}

# run_sentinel <validator-final-message>
run_sentinel() {
  local msg="$1"
  (cd "$REPO" && OMP_PROJECT_DIR="$REPO" bash "$SENTINEL_WRITER" "$msg" >/dev/null 2>&1)
}

cd "$REPO" || exit 1

# --- 1. not a commit: gate must stay out of the way --------------------------
r="$(run_gate 'pnpm test')"
[[ "$r" == "0" ]] && pass "ignores-non-commit" "$r" || fail "ignores-non-commit" "$r"

# Reading and searching that only MENTION a commit must pass: a log with a
# `--grep commit`, a diff with `-m`, a quoted search phrase, a quoted echo.
# These are the allowances documented in commit-gate.sh (safe subcommands; a
# reader command whose quotes hold the pair).
for cmd in 'git log --grep commit' 'git diff -m' 'git -C . log --grep commit' \
           'git --no-pager log --grep commit' 'git grep "git commit"' \
           'grep -r "git commit" docs' 'echo "git commit"' 'echo "; git commit"' \
           'git status --short'; do
  r="$(run_gate "$cmd")"
  [[ "$r" == "0" ]] && pass "allows-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r" \
    || fail "allows-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r — a mention was read as a commit"
done

# `-` is part of a word: a path or command starting `commit-` is not a commit
r="$(run_gate 'git diff --stat .omp/hooks/commit-gate.sh')"
[[ "$r" == "0" ]] && pass "ignores-commit-named-path" "$r" || fail "ignores-commit-named-path" "$r"

# --- 2. commit with NO sentinel: must DENY ----------------------------------
printf 'const b = 2\n' >>"$CODE"
out="$(cd "$REPO" && OMP_PROJECT_DIR="$REPO" bash "$GATE" 'git commit -m "feat: thing"' 2>&1)"; code=$?
[[ "$code" == "2" && "$out" == *"Blocked:"* ]] \
  && pass "denies-commit-without-verdict" "exit 2, reason printed" \
  || fail "denies-commit-without-verdict" "exit $code, out=$out"

r="$(run_gate 'cd . && git commit -am "x"')"
[[ "$r" == "2" ]] && pass "matches-after-&&" "$r" || fail "matches-after-&&" "$r"

# --- 3. after a PASSING verdict for the current diff: must ALLOW ------------
run_sentinel "VERDICT: PASS
some evidence"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "0" ]] && pass "allows-commit-after-pass" "$r" || fail "allows-commit-after-pass" "$r"

# --- 4. code changes AFTER the verdict: must DENY (the stale-tree trap) -----
printf 'const c = 3\n' >>"$CODE"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "denies-stale-verdict" "$r" || fail "denies-stale-verdict" "$r"

# --- 5. a FAILING verdict must not open the gate ----------------------------
run_sentinel "VERDICT: FAIL
because reasons"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "fail-verdict-keeps-gate-shut" "$r" || fail "fail-verdict-keeps-gate-shut" "$r"

# --- 6. sentinel does not survive into the next subtask ---------------------
run_sentinel "VERDICT: PASS"
git -C "$REPO" add -A && git -C "$REPO" commit -qm "feat: thing" 2>/dev/null
printf 'const d = 4\n' >>"$CODE"
r="$(run_gate 'git commit -m "feat: next"')"
[[ "$r" == "2" ]] && pass "self-clears-after-commit" "$r" || fail "self-clears-after-commit" "$r"

# --- 7. --amend is gated like any commit (fixed bypass) --------------------
# The gate used to exempt any command containing `--amend`. An amend that adds
# nothing re-hashes the same diff and passes; one carrying unvalidated content
# must not — the exemption waved both through.
r="$(run_gate 'git commit --amend -m "x"')"
[[ "$r" == "2" ]] && pass "denies-amend-without-verdict" "$r" \
  || fail "denies-amend-without-verdict" "$r"
run_sentinel "VERDICT: PASS"
r="$(run_gate 'git commit --amend -m "x"')"
[[ "$r" == "0" ]] && pass "allows-amend-after-pass" "$r" \
  || fail "allows-amend-after-pass" "$r"

# --- 7b. NEW untracked files are part of the validated diff (fixed bug) -----
# diff_hash() used to be `git diff HEAD` alone, which does not see untracked
# files: a subtask that ADDS a file was certified against an empty hash and the
# gate allowed the commit. These four cases pin the fix.

# (a) a verdict taken on a clean tree must NOT authorise a file added after it
git -C "$REPO" add -A >/dev/null 2>&1 && git -C "$REPO" commit -qm checkpoint 2>/dev/null
rm -f "$REPO/.git/workflow-validator-pass"
run_sentinel "VERDICT: PASS"                      # hash of a CLEAN tree
printf 'export const e = 5\n' >"$REPO/src/brand-new.js"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "denies-new-file-after-pass" "$r" \
  || fail "denies-new-file-after-pass" "$r — untracked files are invisible again"

# (b) once the validator has seen the new file, the commit is allowed
run_sentinel "VERDICT: PASS"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "0" ]] && pass "allows-when-new-file-validated" "$r" \
  || fail "allows-when-new-file-validated" "$r"

# (c) editing it afterwards must invalidate that verdict
printf 'export const e = 6\n' >"$REPO/src/brand-new.js"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "denies-edit-after-untracked-pass" "$r" \
  || fail "denies-edit-after-untracked-pass" "$r"

# (d) ignored files must NOT invalidate a verdict. Build output and caches churn
#     on every run; a gate that re-arms on them is a gate people work around.
printf 'dist/\n' >>"$REPO/.gitignore"
run_sentinel "VERDICT: PASS"
mkdir -p "$REPO/dist" && printf 'bundled\n' >"$REPO/dist/bundle.js"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "0" ]] && pass "ignores-gitignored-churn" "$r" \
  || fail "ignores-gitignored-churn" "$r — build output invalidates verdicts"

# --- 7c. git's global flags must not smuggle a commit past the gate ---------
# `git -C <path> commit` and `git -c k=v commit` were not matched at all before.
for cmd in 'git -C /tmp/repo commit -m x' 'git -c user.name=x commit -m y' \
           'git -C /tmp -c x=y commit -m z' 'git --no-pager commit -m x'; do
  rm -f "$REPO/.git/workflow-validator-pass"
  r="$(run_gate "$cmd")"
  [[ "$r" == "2" ]] && pass "gates-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r" \
    || fail "gates-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r — gate never inspected this"
done

# ...but a bare subcommand mentioning "commit" is now an accepted false deny —
# see section 15.

# --- 8. empty command must not open or block anything ----------------------
r="$(run_gate '')"
[[ "$r" == "0" ]] && pass "ignores-empty-command" "$r" || fail "ignores-empty-command" "$r"

# --- 9. KNOWN BOUNDARY, documented not accidental --------------------------
# In a cwd that is not a git repo the gate fails OPEN: it exits 0 without
# denying, because it cannot inspect a diff it cannot find. The omp extension
# always runs it with the session's cwd, so this should not trigger in
# practice — but it is the gate's one fail-open path and is asserted here so
# nobody discovers it by accident.
NONGIT="$(mktemp -d)"
(cd "$NONGIT" && OMP_PROJECT_DIR="$NONGIT" bash "$GATE" 'git commit -m x' >/dev/null 2>&1); code=$?
rmdir "$NONGIT" 2>/dev/null
[[ "$code" == "0" ]] && pass "fails-open-outside-git" "exit 0 (known boundary)" \
  || fail "fails-open-outside-git" "exit $code — behaviour changed, re-read the hook"

# --- 10. the two hooks must agree on the hash, byte for byte ----------------
# This is the failure that would be hardest to diagnose in the wild: the
# sentinel records a hash the gate can never match, so EVERY commit is refused
# with a message that names a hash mismatch and nothing about the cause. The
# lib is shared precisely to prevent it; this asserts the sharing still holds.
diff_hash_from_lib() { (cd "$REPO" && bash -c '
  source "'"$HOOKS_DIR"'/lib/diff-hash.sh"; diff_hash'); }
printf 'const z = 9\n' >>"$CODE"
printf 'export const fresh = 1\n' >"$REPO/src/fresh.js"
run_sentinel "VERDICT: PASS"
RECORDED="$(tr -d '[:space:]' < "$REPO/.git/workflow-validator-pass" 2>/dev/null || true)"
DIRECT="$(diff_hash_from_lib)"
[[ -n "$RECORDED" && "$RECORDED" == "$DIRECT" ]] \
  && pass "hooks-agree-on-hash" "${RECORDED:0:12}" \
  || fail "hooks-agree-on-hash" "sentinel=${RECORDED:0:12} lib=${DIRECT:0:12} — commits will be refused forever"

# --- 11. reproduced bypasses: message text, env prefixes, verdict shape ----
# (a) a MESSAGE that merely mentions --amend is a commit like any other
rm -f "$REPO/.git/workflow-validator-pass"
r="$(run_gate 'git commit -m "fix --amend handling"')"
[[ "$r" == "2" ]] && pass "gates-message-mentioning-amend" "$r" \
  || fail "gates-message-mentioning-amend" "$r"
run_sentinel "VERDICT: PASS"
r="$(run_gate 'git commit -m "fix --amend handling"')"
[[ "$r" == "0" ]] && pass "allows-message-mentioning-amend" "$r" \
  || fail "allows-message-mentioning-amend" "$r"

# (b) an env assignment in front of the command must not hide it
rm -f "$REPO/.git/workflow-validator-pass"
r="$(run_gate 'CI=1 git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "gates-env-prefixed-commit" "$r" \
  || fail "gates-env-prefixed-commit" "$r"
run_sentinel "VERDICT: PASS"
r="$(run_gate 'CI=1 git commit -m "feat: thing"')"
[[ "$r" == "0" ]] && pass "allows-env-prefixed-after-pass" "$r" \
  || fail "allows-env-prefixed-after-pass" "$r"

# (c) the sentinel records only an exact first-line verdict
rm -f "$REPO/.git/workflow-validator-pass"
run_sentinel $'VERDICT: FAIL\nVERDICT: PASS'
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "ignores-pass-after-fail" "$r" \
  || fail "ignores-pass-after-fail" "$r"

run_sentinel "VERDICT: PASSING"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "rejects-prefix-verdict" "$r" \
  || fail "rejects-prefix-verdict" "$r"

run_sentinel $'findings\nVERDICT: PASS'
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "2" ]] && pass "rejects-later-verdict" "$r" \
  || fail "rejects-later-verdict" "$r"

run_sentinel "VERDICT: PASS"
r="$(run_gate 'git commit -m "feat: thing"')"
[[ "$r" == "0" ]] && pass "accepts-first-line-verdict" "$r" \
  || fail "accepts-first-line-verdict" "$r"

# --- 12. quotes around the COMMAND WORD must not hide a commit --------------
# Stripping whole quoted segments turned `git "commit" -m x` into `git ` and
# waved it through. Quote characters are deleted for token identity instead, so
# the word is whole again. A mention that lives ONLY inside quotes is separate
# (see the reader allowance in commit-gate.sh); here the words are outside.
rm -f "$REPO/.git/workflow-validator-pass"
r="$(run_gate 'git "commit" -m x')"
[[ "$r" == "2" ]] && pass "gates-quoted-command-word" "$r" \
  || fail "gates-quoted-command-word" "$r — quotes hide the commit again"

r="$(run_gate "git 'co''mmit' -m x")"
[[ "$r" == "2" ]] && pass "gates-split-quoted-command-word" "$r" \
  || fail "gates-split-quoted-command-word" "$r — quotes hide the commit again"

# no -m/-F here: quote deletion is what makes this read as a commit
r="$(run_gate 'GIT_EDITOR=true git "co""mmit"')"
[[ "$r" == "2" ]] && pass "gates-split-word-without-flag" "$r" \
  || fail "gates-split-word-without-flag" "$r — only the mode flags catch a split word"

# a backslash inside the word still runs as git commit
r="$(run_gate 'g\it commit -m x')"
[[ "$r" == "2" ]] && pass "gates-escaped-git-token" "$r" \
  || fail "gates-escaped-git-token" "$r — backslash hides the word"
r="$(run_gate 'git comm\it')"
[[ "$r" == "2" ]] && pass "gates-escaped-commit-token" "$r" \
  || fail "gates-escaped-commit-token" "$r — backslash hides the word"

run_sentinel "VERDICT: PASS"
r="$(run_gate 'git "commit" -m x')"
[[ "$r" == "0" ]] && pass "allows-quoted-command-word-after-pass" "$r" \
  || fail "allows-quoted-command-word-after-pass" "$r"

# --- 13. prefixes in front of the command word must not hide a commit ------
# `!`, a reserved word after a separator (`then`), and `env` with its own
# options were all missed by the old normalisation, which only stripped bare
# wrappers and assignments at a command position.
for cmd in '! git commit -m x' 'if true; then git commit -m x; fi' \
           'env -u HOME git commit -m x'; do
  rm -f "$REPO/.git/workflow-validator-pass"
  r="$(run_gate "$cmd")"
  [[ "$r" == "2" ]] && pass "gates-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r" \
    || fail "gates-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r — prefix hid the commit"
done

run_sentinel "VERDICT: PASS"
for cmd in '! git commit -m x' 'if true; then git commit -m x; fi' \
           'env -u HOME git commit -m x'; do
  r="$(run_gate "$cmd")"
  [[ "$r" == "0" ]] && pass "allows-$(printf '%s' "$cmd" | tr ' /=' '---')-after-pass" "$r" \
    || fail "allows-$(printf '%s' "$cmd" | tr ' /=' '---')-after-pass" "$r"
done

# --- 14. wrapper evasions from issue #5 must not hide a commit -------------
# Each wrapper consumes the commit as an option value or an argument, which the
# old command-position matcher never inspected. The gate is a containment test
# now, so the wrapper is irrelevant: all seven deny, then allow after a verdict.
EVASIONS=(
  'env -S "git commit -m x"'
  'sh -c "git commit -m x"'
  'xargs git commit'
  'sudo -u root git commit -m x'
  'nice -n 5 git commit -m x'
  'timeout 5 git commit -m x'
  'stdbuf -o0 git commit -m x'
)
for cmd in "${EVASIONS[@]}"; do
  rm -f "$REPO/.git/workflow-validator-pass"
  r="$(run_gate "$cmd")"
  [[ "$r" == "2" ]] && pass "gates-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r" \
    || fail "gates-$(printf '%s' "$cmd" | tr ' /=' '---')" "$r — wrapper hid the commit"
done
run_sentinel "VERDICT: PASS"
for cmd in "${EVASIONS[@]}"; do
  r="$(run_gate "$cmd")"
  [[ "$r" == "0" ]] && pass "allows-$(printf '%s' "$cmd" | tr ' /=' '---')-after-pass" "$r" \
    || fail "allows-$(printf '%s' "$cmd" | tr ' /=' '---')-after-pass" "$r"
done

# --- 15. the mention allowances must fail closed ---------------------------
# A mention is allowed only in the shapes commit-gate.sh documents. Each case
# here is that shape with a wrapper or a second command added: they must deny,
# or the allowance has reopened a hole.
rm -f "$REPO/.git/workflow-validator-pass"
for cmd in 'echo "git commit" && git commit' \
           'grep -r "git commit" . | sh' \
           'git log --grep commit; git commit -m x' \
           'git commit -m "mentions git commit"' \
           'git ci -m x' \
           "\$'git' commit -m x" \
           'bash -c "git commit"' \
           "sh -c 'git commit -m x'" \
           'xargs -I{} git commit' \
           'echo "git commit" git commit' \
           "git -c alias.log='!git commit' log" \
           'echo "$(git commit -m x)"' \
           'echo $(git commit -m x)' \
           'cat <(git commit -m x)' \
           'echo "`git commit -m x`"' \
           'eval ${X:-git commit -m x}' \
           'eval "${X:-git commit -m x}"' \
           'man -P "git commit -m x" ls > /dev/tty' \
           'git config alias.pwn "!git commit -m bypass"' \
           'git grep -O"git commit -m x" foo' \
           'git grep --open-files-in-pager="git commit -m x" foo' \
           "git fetch --upload-pack='git commit -m x' ." \
           "git push --receive-pack='git commit -m x' ." \
           $'echo "git commit"\ngit commit -m x' \
           $'echo "git commit"\nsh -c \'git commit\''; do
  r="$(run_gate "$cmd")"
  [[ "$r" == "2" ]] && pass "no-hole-$(printf '%s' "$cmd" | tr ' /="\n' '-----')" "$r" \
    || fail "no-hole-$(printf '%s' "$cmd" | tr ' /="\n' '-----')" "$r — an allowance became a hole"
done

# --- 16. accepted false denies, pinned so the trade-off stays visible ------
# An UNQUOTED mention is refused: telling it apart from a wrapped commit needs
# the wrapper grammar this gate deleted. Quote the text instead. A heredoc body
# behaves the same way — the words are unquoted there too.
rm -f "$REPO/.git/workflow-validator-pass"
r="$(run_gate 'echo git commit')"
[[ "$r" == "2" ]] && pass "false-deny-unquoted-mention" "$r" \
  || fail "false-deny-unquoted-mention" "$r — trade-off changed, re-read the gate"

# --- 17. clean tree: nothing to commit, so no verdict is needed ------------
# diff_hash used to hash the empty stream, yielding sha256("") — a value no
# verdict ever holds. A clean tree therefore read as "the code changed after
# the validator ran". It now returns nothing, and the gate checks that BEFORE
# the sentinel.
git -C "$REPO" add -A >/dev/null 2>&1 && git -C "$REPO" commit -qm checkpoint 2>/dev/null
rm -f "$REPO/.git/workflow-validator-pass"
EMPTY="$(diff_hash_from_lib)"
[[ -z "$EMPTY" ]] && pass "empty-diff-hashes-nothing" "empty" \
  || fail "empty-diff-hashes-nothing" "got ${EMPTY:0:12} — an empty diff still hashed"

r="$(run_gate 'git commit -m x')"
[[ "$r" == "0" ]] && pass "allows-commit-on-clean-tree" "$r" \
  || fail "allows-commit-on-clean-tree" "$r — a clean tree was refused as a stale verdict"

printf 'deadbeef\n' >"$REPO/.git/workflow-validator-pass"
r="$(run_gate 'git commit -m x')"
[[ "$r" == "0" ]] && pass "clean-tree-ignores-stale-sentinel" "$r" \
  || fail "clean-tree-ignores-stale-sentinel" "$r"

# a PASS on an empty diff writes no sentinel: there is nothing to certify
rm -f "$REPO/.git/workflow-validator-pass"
run_sentinel "VERDICT: PASS"
[[ ! -f "$REPO/.git/workflow-validator-pass" ]] && pass "no-sentinel-for-empty-diff" "absent" \
  || fail "no-sentinel-for-empty-diff" "a sentinel was written for an empty diff"

# ...while a dirty tree without a verdict is still refused
printf 'const tail = 1\n' >>"$CODE"
r="$(run_gate 'git commit -m x')"
[[ "$r" == "2" ]] && pass "still-denies-dirty-without-verdict" "$r" \
  || fail "still-denies-dirty-without-verdict" "$r"

# --- 18. missing shared helpers fail closed ---------------------------------
MISS="$(mktemp -d)"
cp "$GATE" "$MISS/commit-gate.sh"
(bash "$MISS/commit-gate.sh" 'git commit -m x' >/dev/null 2>&1); rc=$?
rm -rf "$MISS"
[[ "$rc" == "2" ]] && pass "missing-command-text-fails-closed" "$rc" \
  || fail "missing-command-text-fails-closed" "$rc — gate failed open without lib/command-text.sh"

MISS="$(mktemp -d)"
mkdir -p "$MISS/lib"
cp "$GATE" "$MISS/commit-gate.sh"
cp "$HOOKS_DIR/lib/command-text.sh" "$MISS/lib/"
(OMP_PROJECT_DIR="$REPO" bash "$MISS/commit-gate.sh" 'git commit -m x' >/dev/null 2>&1); rc=$?
rm -rf "$MISS"
[[ "$rc" == "2" ]] && pass "missing-diff-hash-fails-closed" "$rc" \
  || fail "missing-diff-hash-fails-closed" "$rc — gate failed open without lib/diff-hash.sh"

if [[ $FAILED -eq 0 ]]; then
  printf 'PASS  commit-gate\n      the gate denies without a verdict and allows with one\n'
  exit 0
fi
printf 'FAIL  commit-gate\n      the gate does not hold — do not trust gate 4\n'
exit 1
