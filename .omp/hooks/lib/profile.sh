#!/usr/bin/env bash
# lib/profile.sh — read a scalar out of .omp/project-profile.md.
#
# WHY: the hooks need `integration_branch` (to scope the plan check to this
# feature's commits). Hardcoding `main` there would quietly stop working the
# moment a project picks a different integration branch — and it would stop
# working by *passing*, which is the failure mode this whole playbook exists to
# avoid.
#
# The profile is markdown with ```yaml blocks. A real YAML parser is neither
# needed nor wanted here: every value the hooks read is a plain top-level scalar
# on its own line (`integration_branch: main`). This reads exactly that, and
# nothing else — if the profile grows a nested structure the hooks need, this
# should be replaced rather than extended.
#
# Callers must set PROJECT_DIR.

profile_get() {
  local key="$1"
  local file="${2:-$PROJECT_DIR/.omp/project-profile.md}"
  [[ -r "$file" ]] || return 0
  sed -n "s/^${key}:[[:space:]]*//p" "$file" \
    | head -1 \
    | sed 's/[[:space:]]*#.*$//' \
    | tr -d '"' \
    | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}
