#!/usr/bin/env bash
# test.sh — verify this playbook's own machinery.
#
# The playbook ships machinery that is supposed to be machine-enforced: a
# verification wrapper with an output contract, and a commit gate that can
# refuse a tool call. Machinery that fails open looks identical to machinery
# that works, so the playbook's own behaviour is tested rather than assumed.
#
# Run after changing anything in scripts/verify/ or .omp/hooks/.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
FAILED=0

run() {
  local name="$1"; shift
  printf '\n--- %s ---\n' "$name"
  if "$@"; then
    return 0
  fi
  printf '>>> %s FAILED\n' "$name"
  FAILED=1
}

run "verification wrapper contract" bash scripts/verify/run.sh --selftest
run "new-test file selection"        bash scripts/verify/new-tests.sh --selftest
run "commit gate behaviour"          bash .omp/hooks/test_gate.sh
run "destructive gate behaviour"     bash .omp/hooks/test_destructive_gate.sh
run "progress tracking"              bash .omp/hooks/session-start.sh --selftest
run "skill shell snippets"           bash scripts/test-skill-snippets.sh
run "CI is in sync with layers.conf" python3 scripts/verify/generate-ci.py --check
run "CI generator behaviour"         python3 scripts/verify/generate-ci.py --selftest

printf '\n==========================\n'
if [[ $FAILED -eq 0 ]]; then
  printf 'PASS  playbook self-check\n'
  printf '      the machinery does what it claims\n'
  exit 0
fi
printf 'FAIL  playbook self-check\n      do not trust the gates until this is green\n'
exit 1
