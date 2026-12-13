#!/usr/bin/env bash
# lib/diff-hash.sh — the ONE definition of "the diff a validator certified".
#
# WHY THIS IS A SHARED FILE, not two copies: commit-gate.sh and
# validator-sentinel.sh must agree on this hash to the byte. If they drift, the
# sentinel writes a hash the gate will never match and every commit is refused
# forever — with no message naming the cause. test_gate.sh asserts they agree.
#
# WHAT IS HASHED, and why — this is a fixed bug, not a design guess:
#
#   tracked diff      `git diff HEAD` on its own MISSES untracked files. A
#                     subtask that adds a new source file was certified against
#                     an EMPTY hash and the gate waved it through. Reproduced
#                     before the fix: record a PASS on a clean tree, write
#                     src/newfile.js, and `git commit` was still allowed.
#
#   untracked files   included via `git ls-files -o --exclude-standard`, which
#                     honours .gitignore for free — so build output, caches and
#                     .env churn do NOT invalidate a passing verdict.
#
#   *.md EXCLUDED     deliberately. Ticking a plan checkbox is bookkeeping, and
#                     /skill:build does it in the same commit as the code. If markdown
#                     counted, every tick would invalidate the verdict it exists
#                     to record.
#
# Reads the working tree only. Never touches the index: a hook that runs
# `git add` would mutate the user's staged state as a side effect, breaking
# `git add -p` and partial commits.
#
# RETURNS NOTHING when there is nothing to commit. Hashing the empty stream
# would yield sha256("") = e3b0c442…, a value that never equals a recorded
# verdict — so a clean tree would read as "the code changed after the validator
# ran" and refuse commits that have nothing to add (`--amend` with no change,
# `--allow-empty`). The gate treats empty as "nothing to commit" and stays open.
#
# Callers must cd to the repo root first. No python3 here on purpose: the hooks
# deliberately stay fast, and this needs nothing beyond git, cat and sha256sum.

diff_hash() {
  local payload
  payload="$(
    {
      if git rev-parse --verify HEAD >/dev/null 2>&1; then
        git diff HEAD -- . ':(exclude)*.md'
      else
        git diff --cached -- . ':(exclude)*.md'
      fi
      # -z + read -d '' so filenames with spaces or newlines cannot splice the
      # stream and produce a hash for a different set of files than git listed.
      git ls-files -o --exclude-standard -z 2>/dev/null \
        | while IFS= read -r -d '' f; do
            case "$f" in *.md) continue ;; esac
            printf 'untracked %s\n' "$f"
            cat -- "$f" 2>/dev/null
          done
    } 2>/dev/null
  )"
  [[ -n "$payload" ]] || return 0
  printf '%s' "$payload" | sha256sum | cut -d' ' -f1
}
