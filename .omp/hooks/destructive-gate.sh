#!/usr/bin/env bash
# destructive-gate.sh — refuses direct destructive commands without a human.
# Called by pre/workflow.ts on omp's `tool_call` event, beside commit-gate.sh.
#
# WHY: "destructive actions need explicit human confirmation" is a rule in
# .omp/RULES.md. A rule is not a mechanism. This gate blocks the four direct
# destructive shapes the workflow never pre-authorizes:
#
#   - `git push` with --force / -f / --force-with-lease / a `+ref` refspec
#   - recursive forced `rm` (`-r`/`-R` plus `-f`, long forms too)
#   - `docker compose down -v` / `docker-compose down -v` (and `=true` forms)
#   - a recognized DB client carrying DROP TABLE/DATABASE/SCHEMA/INDEX/VIEW/
#     USER/ROLE (including TEMPORARY/MATERIALIZED forms), TRUNCATE, or DELETE
#     FROM; SQL comments are ignored before matching
#
# Pre-authorized flows pass by construction and are pinned as allow cases in
# test_destructive_gate.sh:
#
#   - `gh pr merge ... --squash --delete-branch` and `gh issue close` (ship)
#   - `gh pr merge ... --merge|--squash` (release)
#   - non-force `git push -u origin <branch>` (init-project, ship, plan, release)
#   - `gh label create ... --force` (not a git push)
#   - branch deletion via `git push origin --delete` is deliberately NOT blocked:
#     a text matcher cannot tell a merged change branch from an arbitrary one.
#   - `deploy_command` may run through a variable, so its contents are not
#     inspected when expanded that way; a literal run that matches a blocked
#     shape is refused.
#   - scripts are not inspected: the hook sees the wrapper command, not contents.
#
# Mention allowance mirrors commit-gate.sh: a dangerous phrase that lives only
# inside quotes passes when the unquoted shape is a simple reader or a git
# commit. Everything else that matches is refused. This gate is a best-effort
# shell text guard, not a sandbox: a runtime-assembled command, an unrecognized
# option spelling, or an unrecognized DB client can still evade it.
#
# USAGE: destructive-gate.sh "<the bash command about to run>"
# Exit 0 = allow, 2 = deny (reason on stderr).

set -uo pipefail

CMD="${1:-}"
[[ -n "$CMD" ]] || exit 0

strip_noise() {
  local s="$1"
  s="${s//\\/}"; s="${s//\"/}"; s="${s//\'/}"; s="${s//\$/}"
  s="${s//\`/}"; s="${s//(/}"; s="${s//)/}"
  printf '%s' "${s//$'\n'/ }"
}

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

READERS=" cat column cut diff echo file fold grep head jq ls printf rg sort stat tail tr tree uniq wc yq "
is_reader() { [[ "$READERS" == *" $1 "* ]]; }

is_sep() {
  case "$1" in
    ';'|'&&'|'||'|'|'|'&'|*';') return 0 ;;
  esac
  return 1
}

git_subcommand_index() {
  local -a w; read -r -a w <<< "$1" || true
  local i="$2" n=${#w[@]} j
  j=$((i + 1))
  while ((j < n)); do
    case "${w[j]}" in
      -C|-c|--git-dir|--work-tree|--exec-path|--namespace|\
      --config-env|--super-prefix|--attr-source) j=$((j + 2)) ;;
      -*) j=$((j + 1)) ;;
      *) printf '%s' "$j"; return 0 ;;
    esac
  done
  return 1
}

has_force_push() {
  local -a w; read -r -a w <<< "$1" || true
  local i j n=${#w[@]} tok base
  for ((i = 0; i < n; i++)); do
    base="${w[i]##*/}"
    base="${base##*[^[:alnum:]_-]}"
    [[ "$base" == git ]] || continue
    j="$(git_subcommand_index "$1" "$i")" || continue
    [[ "${w[j]:-}" == push ]] || continue
    j=$((j + 1))
    while ((j < n)); do
      tok="${w[j]}"
      is_sep "$tok" && break
      case "$tok" in
        --force|--force-with-lease|--force-with-lease=*|\
        --force-if-includes) return 0 ;;
      esac
      if [[ "$tok" == -* && "$tok" != --* && "$tok" == *f* ]]; then return 0; fi
      if [[ "$tok" == +?* ]]; then return 0; fi
      j=$((j + 1))
    done
  done
  return 1
}

has_rm_rf() {
  local -a w; read -r -a w <<< "$1" || true
  local i j n=${#w[@]} tok rec force
  for ((i = 0; i < n; i++)); do
    tok="${w[i]##*/}"
    if [[ "$tok" != rm ]]; then continue; fi
    rec=0; force=0; j=$((i + 1))
    while ((j < n)); do
      tok="${w[j]}"
      is_sep "$tok" && break
      if [[ "$tok" == --recursive || ( "$tok" == -* && "$tok" != --* && ( "$tok" == *r* || "$tok" == *R* ) ) ]]; then rec=1; fi
      if [[ "$tok" == --force || ( "$tok" == -* && "$tok" != --* && "$tok" == *f* ) ]]; then force=1; fi
      j=$((j + 1))
    done
    if ((rec && force)); then return 0; fi
  done
  return 1
}

has_compose_down_v() {
  local -a w; read -r -a w <<< "$1" || true
  local i j n=${#w[@]} tok base compose down
  for ((i = 0; i < n; i++)); do
    base="${w[i]##*/}"
    base="${base##*[^[:alnum:]_-]}"
    compose=0; down=0
    if [[ "$base" == docker-compose ]]; then
      compose=1
    elif [[ "$base" == docker ]]; then
      j=$((i + 1))
      while ((j < n)); do
        is_sep "${w[j]}" && break
        if [[ "${w[j]}" == compose ]]; then compose=1; break; fi
        j=$((j + 1))
      done
    fi
    ((compose)) || continue
    j=$((i + 1))
    while ((j < n)); do
      tok="${w[j]}"
      is_sep "$tok" && break
      if [[ "$tok" == down ]]; then down=1; fi
      if ((down)) && [[ "$tok" == -v || "$tok" == -v=* || "$tok" == --volumes || "$tok" == --volumes=* ]]; then return 0; fi
      j=$((j + 1))
    done
  done
  return 1
}

has_sql_destructive() {
  local -a w; read -r -a w <<< "$1" || true
  local client=0 tok sql="$1"
  for tok in "${w[@]}"; do
    tok="${tok##*/}"
    tok="${tok##*[^[:alnum:]_-]}"
    case "$tok" in
      psql|pgcli|mysql|mariadb|sqlite3|sqlite|duckdb|cockroach|sqlcmd|clickhouse-client)
        client=1 ;;
    esac
  done
  ((client)) || return 1
  while [[ "$sql" =~ /\*([^*]|\*+[^*/])*\*/ ]]; do
    sql="${sql/"${BASH_REMATCH[0]}"/ }"
  done
  printf '%s' "$sql" \
    | grep -qiE '(^|[^[:alnum:]_])(drop[[:space:]]+((temporary|materialized)[[:space:]]+)*(table|database|schema|index|view|user|role)|truncate([[:space:]]|$)|delete[[:space:]]+from)'
}

# detect_danger <text>: sets DANGER when the text carries a blocked shape.
detect_danger() {
  DANGER=""
  if has_force_push "$1"; then DANGER="force-push"; return 0; fi
  if has_rm_rf "$1"; then DANGER="recursive rm"; return 0; fi
  if has_compose_down_v "$1"; then DANGER="docker compose down -v"; return 0; fi
  if has_sql_destructive "$1"; then DANGER="destructive SQL"; return 0; fi
  return 1
}

is_git_commit() {
  local -a w; read -r -a w <<< "$1" || true
  local i j n=${#w[@]}
  for ((i = 0; i < n; i++)); do
    local base="${w[i]##*/}"
    base="${base##*[^[:alnum:]_-]}"
    [[ "$base" == git ]] || continue
    j="$(git_subcommand_index "$1" "$i")" || return 1
    [[ "${w[j]:-}" == commit ]] && return 0
    return 1
  done
  return 1
}

deny() {
  printf 'Blocked: destructive command needs explicit human confirmation (%s). A question is not an authorization; run it in your own terminal if you mean it.\n' "$1" >&2
  exit 2
}

TEXT="$(strip_noise "$CMD")"
detect_danger "$TEXT" || exit 0
WHY="$DANGER"

# A dangerous phrase that is entirely inside quoted segments is a mention unless
# the surrounding command can execute it or is not a plain single command.
split_quotes "$CMD"
RAW="$UNQUOTED"
OUT="$(strip_noise "$RAW")"

if detect_danger "$OUT"; then
  deny "$WHY"
fi

if printf '%s' "$CMD" | grep -qE '[$`]|<\(|>\('; then
  deny "$WHY"
fi
if [[ "$RAW" == *$'\n'* || -z "$OUT" ]] \
   || printf '%s' "$OUT" | grep -qE '[;|&()`]'; then
  deny "$WHY"
fi

read -r -a OW <<< "$OUT" || true
FIRST="${OW[0]:-}"
if is_reader "$FIRST"; then
  exit 0
fi
if [[ ( "$FIRST" == git || "$FIRST" == */git ) ]] && is_git_commit "$OUT"; then
  exit 0
fi

deny "$WHY"
