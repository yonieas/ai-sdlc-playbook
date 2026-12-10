#!/usr/bin/env bash
# run.sh — the single entry point for every verification layer.
#
# WHY THIS EXISTS
# Tool output is written for a human terminal. Dropping it into an agent's
# context causes truncation, parsed-wrong-lines, false failures, and repeated
# test runs. Measured elsewhere: 3,683 tests took 24s to run but 224s of agent
# time, and 2 "failures" were misread output. This wrapper prints the ANSWER
# instead of the noise, so the agent never has to reason about format.
#
# OUTPUT CONTRACT — hooks and agents depend on this. Do not break it.
#   Line 1 is always "PASS  <layer>" or "FAIL  <layer>".
#   Pass: <=4 lines. Fail: <=15 lines.
#   Exit code is the layer's own exit code.
#   On failure the full output file is KEPT and its path printed.
#
# USAGE
#   run.sh <lint|unit|integration|build|e2e|ui>
#   run.sh --list
#   run.sh --selftest

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="${VERIFY_CONF:-$HERE/layers.conf}"
KEEP="${VERIFY_KEEP_DIR:-/tmp/workflow-verify}"
FAIL_LINE_CAP=10

die() { printf 'FAIL  %s\n' "$1"; exit 3; }

[[ $# -ge 1 ]] || die "usage: run.sh <layer> | --list | --selftest"

case "$1" in
  --list)     echo "lint unit integration build e2e ui"; exit 0 ;;
  --selftest) exec "$HERE/selftest.sh" ;;
esac

LAYER="$1"
[[ -r "$CONF" ]] || die "layers.conf not readable at $CONF"
# shellcheck disable=SC1090
source "$CONF"

UPPER="$(printf '%s' "$LAYER" | tr '[:lower:]-' '[:upper:]_')"
CMD_VAR="LAYER_${UPPER}"; CMD="${!CMD_VAR:-}"
[[ -n "$CMD" ]] || die "unknown layer '$LAYER' (try --list)"

FAIL_VAR="LAYER_${UPPER}_FAILGREP"; FAILGREP="${!FAIL_VAR:-error|Error|FAIL|failed|not found}"
SUM_VAR="LAYER_${UPPER}_SUMMARY";  SUMMARY="${!SUM_VAR:-}"

mkdir -p "$KEEP" 2>/dev/null
OUTFILE="$KEEP/$(date +%Y%m%d-%H%M%S)-$LAYER.log"
export OUTFILE
START=$SECONDS

# Run in a SUBSHELL: a stray `exit` in a layer command must not kill the runner
# and swallow the report. Verified by selftest: exit-inside-command.
( eval "$CMD" ) >"$OUTFILE" 2>&1
CODE=$?
ELAPSED=$((SECONDS - START))

if [[ $CODE -eq 0 ]]; then
  printf 'PASS  %s\n' "$LAYER"
  if [[ -n "$SUMMARY" ]]; then
    s="$(eval "$SUMMARY" 2>/dev/null | head -1)"
    [[ -n "$s" ]] && printf '      %s\n' "$s"
  fi
  printf '      exit 0 · %ss · %s output lines suppressed\n' \
    "$ELAPSED" "$(wc -l <"$OUTFILE" 2>/dev/null || echo 0)"
  rm -f "$OUTFILE"
  exit 0
fi

printf 'FAIL  %s\n' "$LAYER"
printf '      exit %s · %ss\n' "$CODE" "$ELAPSED"
printf -- '      --- evidence (cap %s) ---\n' "$FAIL_LINE_CAP"

# Grep first; if it finds nothing, fall back to the tail. The fallback must be
# an `if`, not `||`, because `grep | head` exits 0 even when grep matched
# nothing — the silent-failure case that matters most (tool not installed).
EVIDENCE=""
if [[ -s "$OUTFILE" ]]; then
  EVIDENCE="$(grep -E "$FAILGREP" "$OUTFILE" 2>/dev/null | head -n "$FAIL_LINE_CAP")"
  [[ -n "$EVIDENCE" ]] || EVIDENCE="$(tail -n "$FAIL_LINE_CAP" "$OUTFILE")"
fi
if [[ -n "$EVIDENCE" ]]; then
  printf '%s\n' "$EVIDENCE" | sed 's/^/      /'
else
  printf '      (no output — command produced nothing)\n'
fi
printf '      full output: %s\n' "$OUTFILE"
exit "$CODE"
