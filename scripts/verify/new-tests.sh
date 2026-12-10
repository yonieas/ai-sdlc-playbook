#!/usr/bin/env bash
# new-tests.sh — list new test files (staged, intent-to-add, or untracked),
# filtered by `test_globs` in .omp/project-profile.md.
#
# WHY: the revert check must know which files are tests. A hardcoded
# `tests/` or `*.test.*` pattern selects nothing in a project that keeps tests
# beside the code (`*_test.go`, `test_*.py`), and a selection that finds nothing
# looks like a check that passed.
#
# Run from anywhere inside the repo. One path per line on stdout.
# Exit 3 when the profile or its test_globs cannot be read — callers must treat
# that as a GAP, not as "no tests".

set -uo pipefail

if [[ "${1:-}" == "--selftest" ]]; then
  exec "$(dirname "${BASH_SOURCE[0]}")/new-tests.selftest.sh"
fi

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "FAIL new-tests: not a git repository" >&2
  exit 3
}
cd "$ROOT" || exit 3

PROFILE="${1:-$ROOT/.omp/project-profile.md}"
[[ -r "$PROFILE" ]] || {
  echo "FAIL new-tests: profile not readable: $PROFILE" >&2
  exit 3
}

# Block-style `test_globs:` only. A flow list (`test_globs: ["a", "b"]`) exits
# 3 below, so the caller records a GAP instead of guessing a pattern.
GLOBS=()
while IFS= read -r g; do
  [[ -n "$g" ]] && GLOBS+=("$g")
done < <(
  awk '
    /^test_globs:[[:space:]]*$/ { inb = 1; next }
    inb && /^[[:space:]]+-[[:space:]]+/ {
      sub(/^[[:space:]]+-[[:space:]]+/, "")
      sub(/[[:space:]]+#.*$/, "")
      gsub(/^"|"$/, "")
      print
      next
    }
    inb { exit }
  ' "$PROFILE"
)

if [[ ${#GLOBS[@]} -eq 0 ]]; then
  echo "FAIL new-tests: no test_globs in $PROFILE" >&2
  exit 3
fi

SPECS=()
for g in "${GLOBS[@]}"; do SPECS+=(":(glob)$g"); done

# Three sources: staged additions, intent-to-add/unstaged additions, untracked.
# A staged new file is in neither of the other two, which is why all three are
# listed rather than trusting one.
{
  git diff --cached --name-only --diff-filter=A -- "${SPECS[@]}" 2>/dev/null
  git diff --name-only --diff-filter=A -- "${SPECS[@]}" 2>/dev/null
  git ls-files -o --exclude-standard -- "${SPECS[@]}" 2>/dev/null
} | sort -u
