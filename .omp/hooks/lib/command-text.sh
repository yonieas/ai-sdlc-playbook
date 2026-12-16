#!/usr/bin/env bash
# lib/command-text.sh — command-text helpers shared by commit-gate.sh and
# destructive-gate.sh. They must classify the same command identically.

# strip_noise <text> [shell]: delete quote, escape, and `$` punctuation and
# flatten newlines. `shell` also deletes backticks and parentheses, which the
# destructive gate uses to read command-substitution bodies.
strip_noise() {
  local s="$1" extra="${2:-}"
  s="${s//\\/}"; s="${s//\"/}"; s="${s//\'/}"; s="${s//\$/}"
  if [[ "$extra" == shell ]]; then
    s="${s//\`/}"; s="${s//(/}"; s="${s//)/}"
  fi
  printf '%s' "${s//$'\n'/ }"
}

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

# Readers that only read. `man`, `less` and `more` are NOT here: `man -P
# "cmd"`, and `less`'s `!cmd`, run a command — a reader with an exec option
# becomes a wrapper.
READERS=" cat column cut diff echo file fold grep head jq ls printf rg sort stat tail tr tree uniq wc yq "
is_reader() { [[ "$READERS" == *" $1 "* ]]; }
