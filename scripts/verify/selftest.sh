#!/usr/bin/env bash
# selftest.sh — proves run.sh obeys its output contract.
#
# run.sh is a single point of failure: if it breaks, all six layers break, and
# a broken gate looks identical to a passing one. Run this after touching
# run.sh or layers.conf. `run.sh --selftest` calls it.
#
# The checks encode bugs that were actually hit while building this:
#   1. a layer command calling `exit` killed the runner and printed nothing
#   2. a failure whose message missed FAILGREP printed no evidence at all
#   3. the trap deleted the output file the report pointed at

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$HERE/run.sh"
FAILED=0
KEEP="$(mktemp -d)"

probe() { # probe <conf-text> -> prints "CODE|LINES|EVIDENCE_LINES|FILE_EXISTS"
  local conf="$1"
  local tmp; tmp="$(mktemp)"
  printf '%s\n' "$conf" >"$tmp"
  local out code file
  out="$(VERIFY_CONF="$tmp" VERIFY_KEEP_DIR="$KEEP" bash "$RUN" probe 2>&1)"
  code=$?
  file="$(printf '%s\n' "$out" | sed -n 's/^ *full output: //p' | head -1)"
  local ev; ev="$(printf '%s\n' "$out" | sed -n '/--- evidence/,/full output/p' | sed '1d;$d' | wc -l)"
  local exists=no; [[ -n "$file" && -f "$file" ]] && exists=yes
  printf '%s|%s|%s|%s\n' "$code" "$(printf '%s\n' "$out" | wc -l)" "$ev" "$exists"
  rm -f "$tmp"
}

expect() { # expect <name> <want> <got>
  local name="$1" want="$2" got="$3"
  if [[ "$got" == "$want" ]]; then
    printf 'PASS  %-26s %s\n' "$name" "$got"
  else
    printf 'FAIL  %-26s got=%s want=%s\n' "$name" "$got" "$want"; FAILED=1
  fi
}

assert_cap() { # assert_cap <name> <max-lines> <actual>
  local name="$1" max="$2" n="$3"
  if [[ "$n" -le "$max" ]]; then
    printf 'PASS  %-26s %s lines (cap %s)\n' "$name" "$n" "$max"
  else
    printf 'FAIL  %-26s %s lines, cap %s\n' "$name" "$n" "$max"; FAILED=1
  fi
}

# 1. success propagates exit 0 and stays within the pass budget
r="$(probe 'LAYER_PROBE="true"')"
expect "pass-exit-code" "0" "$(printf '%s' "$r" | cut -d'|' -f1)"
assert_cap "pass-line-budget" 4 "$(printf '%s' "$r" | cut -d'|' -f2)"

# 2. a layer command that calls `exit` must not kill the runner
expect "exit-inside-command" "7|5|1|yes" \
  "$(probe 'LAYER_PROBE="echo hello; exit 7"')"

# 3. failure output that does NOT match FAILGREP still shows evidence
r="$(probe 'LAYER_PROBE="echo something-unmatched; exit 2"
LAYER_PROBE_FAILGREP="zzz-never-matches"')"
expect "silent-failure-evidence" "2|5|1|yes" "$r"

# 4. noisy failure is capped (evidence <=10) and total stays <=15 lines
r="$(probe 'LAYER_PROBE="seq 1 800; echo error: boom; exit 1"
LAYER_PROBE_FAILGREP="error:"')"
n="$(printf '%s' "$r" | cut -d'|' -f2)"
if [[ "$n" -le 15 ]]; then
  printf 'PASS  %-26s %s lines\n' "noisy-failure-cap" "$n"
else
  printf 'FAIL  %-26s %s lines, max 15\n' "noisy-failure-cap" "$n"; FAILED=1
fi

# 5. unknown layer is guarded, not silently "passing"
expect "unknown-layer-guarded" "3|1|0|no" \
  "$(probe 'LAYER_OTHER="true"')"

rm -rf "$KEEP"

if [[ $FAILED -eq 0 ]]; then
  printf 'PASS  selftest\n      run.sh obeys its contract\n'
  exit 0
fi
printf 'FAIL  selftest\n      run.sh violates its contract — fix before trusting any gate\n'
exit 1
