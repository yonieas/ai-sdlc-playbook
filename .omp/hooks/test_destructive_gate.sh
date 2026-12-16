#!/usr/bin/env bash
# test_destructive_gate.sh — end-to-end test for the destructive-command gate.
#
# The gate is a shell guard, not a sandbox. These cases pin:
#   - the direct destructive shapes deny (exit 2, reason on stderr)
#   - every pre-authorized workflow command still passes (exit 0)
#   - quoted mentions in readers / commit messages pass; wrapped mentions deny
#
# Run: bash .omp/hooks/test_destructive_gate.sh

set -uo pipefail

HOOKS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATE="$HOOKS_DIR/destructive-gate.sh"
FAILED=0

pass() { printf 'PASS  %-40s %s\n' "$1" "$2"; }
fail() { printf 'FAIL  %-40s %s\n' "$1" "$2"; FAILED=1; }

run_gate() {
  local cmd="$1"
  (bash "$GATE" "$cmd" >/dev/null 2>&1)
  printf '%s' "$?"
}

expect_allow() {
  local r; r="$(run_gate "$1")"
  [[ "$r" == "0" ]] && pass "allows-$(printf '%s' "$1" | tr ' /="\n' '-----' | cut -c1-40)" "$r" \
    || fail "allows-$(printf '%s' "$1" | tr ' /="\n' '-----' | cut -c1-40)" "$r — false deny"
}

expect_deny() {
  local r; r="$(run_gate "$1")"
  [[ "$r" == "2" ]] && pass "denies-$(printf '%s' "$1" | tr ' /="\n' '-----' | cut -c1-40)" "$r" \
    || fail "denies-$(printf '%s' "$1" | tr ' /="\n' '-----' | cut -c1-40)" "$r — missed deny"
}

# --- 1. ordinary commands pass ----------------------------------------------
for cmd in 'pnpm test'   'git status' 'git -P status' 'git push -u origin feat/x' '' \
  'git push -u origin "$INTEGRATION_BRANCH"' \
  'git push -u origin "$RELEASE_BRANCH"' \
  'git push origin --delete old-branch' \
  'gh label create ready-for-agent --force 2>/dev/null' \
  'gh pr merge "$PR" --squash --delete-branch' \
  'gh issue close "$n" --comment "Merged into $BASE"' \
  'gh pr merge "$PR" --merge' \
  'gh pr merge "$PR" --squash' \
  'git log --grep "force push"' \
  'rm -f foo' 'docker compose down' \
  'docker compose up -d' \
  'psql -c "SELECT 1"'; do
  expect_allow "$cmd"
done

# --- 2. direct destructive commands deny ------------------------------------
for cmd in 'git push --force' \
  'git push -f origin main' \
  'git push --force-with-lease origin feat/x' \
  'git push origin +main' \
  'git -C repo push --force origin main' \
  'git -P push --force origin main' \
  'git --no-replace-objects push -f origin main' \
  'git push -uf origin main' \
  'rm -rf /tmp/x' \
  'rm -fr build' \
  'rm -Rf /tmp/x' \
  'rm -R -f dist' \
  'rm -r -f dist' \
  'rm --recursive --force dir' \
  'docker compose down -v' \
  'docker compose down --volumes=true' \
  'docker-compose down -v' \
  'psql -c "DROP TABLE users"' \
  'psql -c '\''DROP/**/TABLE users'\''' \
  'psql -c "DROP MATERIALIZED VIEW v"' \
  'mysql -e "DROP TEMPORARY TABLE t"' \
  'mysql -e "TRUNCATE TABLE users"' \
  'pgcli -c "DROP TABLE users"' \
  'sqlite3 app.db "DELETE FROM users"' \
  'echo ok && rm -rf build' \
  'sh -c "rm -rf /"' \
  'env -S "git push --force"' \
  'eval "rm -rf /"'; do
  expect_deny "$cmd"
done

# --- 3. quoted mentions pass, substitutions and wrappers deny ---------------
for cmd in 'echo "git push --force"' \
  'grep -r "rm -rf" docs' \
  'grep -r "DROP TABLE" docs' \
  'echo "rm -rf /"' \
  'git commit -m "rm -rf"'; do
  expect_allow "$cmd"
done
for cmd in 'echo "$(rm -rf /)"' 'echo "`rm -rf /`"' \
  'echo $(git push --force)' \
  'echo $(psql -c "DROP TABLE users")' \
  'echo "rm -rf" && rm -rf x' \
  'echo "rm -rf" | sh' \
  'sh -c "git push --force"'; do
  expect_deny "$cmd"
done

# --- 4. missing helper and failing sed fail closed -------------------------
TMP="$(mktemp -d)"
cp "$GATE" "$TMP/destructive-gate.sh"
(bash "$TMP/destructive-gate.sh" 'echo ok' >/dev/null 2>&1); r=$?
rm -rf "$TMP"
[[ "$r" == "2" ]] && pass "missing-helper-fails-closed" "$r" \
  || fail "missing-helper-fails-closed" "$r — gate failed open without lib/command-text.sh"

FAKE="$(mktemp -d)"
printf '#!/usr/bin/env bash\nexit 1\n' > "$FAKE/sed"
chmod +x "$FAKE/sed"
PATH="$FAKE:$PATH" bash "$GATE" 'psql -c "DROP/**/TABLE users"' >/dev/null 2>&1; r=$?
rm -rf "$FAKE"
[[ "$r" == "2" ]] && pass "sed-failure-fails-closed" "$r" \
  || fail "sed-failure-fails-closed" "$r — obfuscated SQL passed when sed failed"

if [[ $FAILED -eq 0 ]]; then
  printf 'PASS  destructive-gate\n      direct destructive commands deny; pre-authorized flows pass\n'
  exit 0
fi
printf 'FAIL  destructive-gate\n      do not trust the destructive gate until this is green\n'
exit 1
