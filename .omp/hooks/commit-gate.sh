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

# Could this command be a commit? Containment first, then two narrow
# allowances for commands that only *mention* a commit.
#
# WHY containment: a wrapper can consume the command as an option value or
# argument — `env -S "git commit …"`, `sh -c "…"`, `xargs git commit`,
# `sudo -u root …`, `nice -n 5 …`, `timeout 5 …`, `stdbuf -o0 …` all escaped a
# command-position matcher. Every such rule is a race against shell grammar,
# and the loser commits unreviewed code. So the default is: a `git` token AND a
# commit indicator (`commit`, `--amend`, `-m`, `-F`) anywhere → refuse unless
# the verdict matches.
#
# Both allowances fail closed — an input they do not recognise is a deny, so a
# missed case costs a rewrite, never a verdict:
#
#   1. Every `git` token runs a subcommand that cannot commit (is_safe_sub).
#      Global flags in front of the subcommand (`-C <path>`, `-c <k=v>`,
#      `--no-pager`, …) are skipped, so `git -C repo log --grep commit` is a
#      log. An unknown subcommand is not safe: `git ci -m x` (an alias) stays
#      refused. A bare `git` prints usage.
#   2. The pair appears only inside quotes and the text outside the quotes is
#      one simple command whose first word only reads (READERS: echo, grep, rg,
#      cat, … — never a tool whose option runs its value as a command line).
#      `grep -r "git commit" docs` and `echo "git commit"` pass;
#      `sh -c "git commit"`, `env -S "…"`, and anything with `;`, `|` or `&`
#      outside the quotes stay refused. `git grep "git commit"` passes by
#      rule 1.
#
# Token identity normalisation: quote characters, backslashes and `$` are
# deleted, so `git "commit"`, `git 'co''mmit'`, `g\it comm\it` and
# `$'git' commit` read as the words bash runs. `-` is part of a word, so
# `commit-gate.sh` is a name, not a commit.
#
# Remaining false denies, accepted: an unquoted mention (`echo git commit`) and
# a mention in a heredoc body. Residual, out of a text matcher's reach: a
# command assembled at run time (`eval "$A"`), `$'\x67it'`, and any non-shell
# caller. A false ALLOW is not recoverable; a false deny is — rewrite the
# command. Both classes are pinned in test_gate.sh.
strip_noise() {
  local s="$1"
  s="${s//\\/}"; s="${s//\"/}"; s="${s//\'/}"; s="${s//\$/}"
  printf '%s' "${s//$'\n'/ }"
}

# Subcommands that cannot create a commit. Conservative on purpose: unknown
# means "refuse". commit, merge, rebase, cherry-pick, am and bisect are absent.
# So is config: `git config alias.x '!git commit'` only writes a value, but it
# arms a later command, so it is treated as unsafe.
is_safe_sub() {
  case "$1" in
    add|blame|branch|cat-file|check-attr|check-ignore|checkout|clean|\
    count-objects|describe|diff|diff-files|diff-index|diff-tree|fetch|\
    for-each-ref|fsck|gc|grep|hash-object|log|ls-files|ls-tree|merge-base|mv|\
    name-rev|prune|pull|push|reflog|remote|reset|restore|rev-list|rev-parse|rm|\
    shortlog|show|stash|status|switch|symbolic-ref|tag|var|version|worktree)
      return 0 ;;
  esac
  return 1
}

# scan_git <text>: true when every `git` token in it runs a safe subcommand.
# The token test matches inside punctuation (`$(git`, `<(git`, `` `git ``): a
# substituted or process-substituted commit is still a commit.
scan_git() {
  local -a w
  read -r -a w <<< "$1"
  local i j x
  # `git grep -O<cmd>` and friends run their value through a shell, so a safe
  # subcommand stops being safe. Refuse the option wherever it appears.
  for x in "${w[@]}"; do
    case "$x" in
      -O*|--open-files-in-pager*|--exec|--exec=*|--upload-pack*|--receive-pack*)
        return 1 ;;
    esac
  done
  for ((i = 0; i < ${#w[@]}; i++)); do
    [[ "${w[i]}" =~ (^|[^[:alnum:]_])git([^[:alnum:]_-]|$) ]] || continue
    j=$((i + 1))
    while ((j < ${#w[@]})); do
      case "${w[j]}" in
        -C|-c|--git-dir|--work-tree|--exec-path) j=$((j + 2)) ;;
        --git-dir=*|--work-tree=*|--exec-path=*|--no-pager|--bare|\
        --no-optional-locks|--paginate|-p) j=$((j + 1)) ;;
        *) break ;;
      esac
    done
    is_safe_sub "${w[j]:-}" || return 1
  done
  return 0
}

# Readers that only read. `man`, `less` and `more` are NOT here: `man -P
# "cmd"`, and `less`'s `!cmd`, run a command — a reader with an exec option
# becomes a wrapper.
READERS=" cat column cut diff echo file fold grep head jq ls printf rg sort stat tail tr tree uniq wc yq "
is_reader() { [[ "$READERS" == *" $1 "* ]]; }

TEXT="$(strip_noise "$CMD")"
# `-git` is a token too: `${X:-git commit}` splits to git+commit when evaluated.
printf '%s' "$TEXT" | grep -qE '(^|[^[:alnum:]_])git([^[:alnum:]_-]|$)' || exit 0
printf '%s' "$TEXT" | grep -qE '(^|[^[:alnum:]_-])(commit|--amend|-m|-F)([^[:alnum:]_-]|$)' || exit 0

# Split the command at quote boundaries: QUOTED holds the inside of every
# quoted segment, one per line; UNQUOTED holds the rest with each segment
# replaced by a space. Pure bash: sed's `\n` replacement is not portable.
split_quotes() {
  local rest="$1" acc=""
  while [[ "$rest" =~ ^([^\"]*)\"([^\"]*)\"(.*)$ ]]; do
    acc+="${BASH_REMATCH[2]}"$'\n'
    rest="${BASH_REMATCH[1]} ${BASH_REMATCH[3]}"
  done
  QUOTED="$acc"
  acc=""
  while [[ "$rest" =~ ^([^\']*)\'([^\']*)\'(.*)$ ]]; do
    acc+="${BASH_REMATCH[2]}"$'\n'
    rest="${BASH_REMATCH[1]} ${BASH_REMATCH[3]}"
  done
  QUOTED+="$acc"
  UNQUOTED="$rest"
}

split_quotes "$CMD"
if printf '%s\n' "$QUOTED" \
   | grep -qE '(^|[^[:alnum:]_-])git([[:space:]].*)?(^|[^[:alnum:]_-])(commit|--amend|-m|-F)([^[:alnum:]_-]|$)'; then
  # Newlines are command separators, and strip_noise flattens them. A strict
  # path over a multiline command would compare only first words — refuse.
  RAW="$UNQUOTED"
  OUT="$(strip_noise "$RAW")"
  # A quoted segment can hide a command substitution: `echo "$(git commit …)"`
  # runs a commit while the reader sees only `echo`. Refuse those outright.
  if ! printf '%s' "$CMD" | grep -qE '[$`]|<\(|>\(' \
     && [[ "$RAW" != *$'\n'* && -n "$OUT" ]] \
     && ! printf '%s' "$OUT" | grep -qE '[;|&()`]'; then
    read -r -a OW <<< "$OUT"
    FIRST="${OW[0]:-}"
    # A reader may print or search the phrase, but only while the unquoted
    # text holds NO git token: `echo "git commit" git commit` is still a commit.
    if is_reader "$FIRST" \
       && ! printf '%s' "$OUT" | grep -qE '(^|[^[:alnum:]_-])git([^[:alnum:]_-]|$)'; then
      exit 0
    fi
    if [[ "$FIRST" == git || "$FIRST" == */git ]]; then
      # `-c alias.log='!git commit'` runs a commit while the subcommand reads
      # as safe. No config injection through the strict path.
      if ! printf '%s' "$OUT" | grep -qE '(^|[^[:alnum:]_-])(-c|--config-env)([^[:alnum:]_-]|$)'; then
        scan_git "$OUT" && exit 0
      fi
    fi
  fi
else
  scan_git "$TEXT" && exit 0
fi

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

CURRENT="$(diff_hash)"

# Nothing to commit (empty diff, or markdown only): no verdict is needed, and
# no verdict could exist for it — diff_hash returns nothing. Checked BEFORE the
# sentinel, so a clean tree after a commit is not read as a stale verdict.
if [[ -z "$CURRENT" ]]; then
  exit 0
fi

[[ -f "$SENTINEL" ]] || deny "Blocked: no passing validator verdict for this change. Gate 4 must run and PASS before a subtask is committed. Spawn the validator task agent (see .omp/agents/validator.md), then commit."

RECORDED="$(tr -d '[:space:]' < "$SENTINEL" 2>/dev/null || true)"

if [[ "$RECORDED" != "$CURRENT" ]]; then
  deny "Blocked: the code changed after the validator ran. The passing verdict was for hash ${RECORDED:0:12}, current diff is ${CURRENT:0:12}. Re-run gate 4 on the current tree, then commit."
fi

exit 0
