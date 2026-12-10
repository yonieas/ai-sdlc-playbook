#!/usr/bin/env bash
# new-tests.selftest.sh — prove new-tests.sh follows test_globs, not a
# hardcoded tests/ pattern.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$HERE/new-tests.sh"
FAILED=0

pass() { printf 'PASS  %-28s %s\n' "$1" "$2"; }
fail() { printf 'FAIL  %-28s %s\n' "$1" "$2"; FAILED=1; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
git -C "$T" init -q
git -C "$T" config user.email t@t
git -C "$T" config user.name t
mkdir -p "$T/web/src" "$T/api/tests" "$T/pkg"

cat >"$T/profile.md" <<'EOF'
# profile

```yaml
test_globs:
  - "web/**/*.test.ts"
  - "api/tests/**"
```
EOF

printf 'old\n' >"$T/web/src/old.test.ts"
printf 'old\n' >"$T/pkg/old.go"
git -C "$T" add -A && git -C "$T" commit -qm seed

printf 'new\n' >"$T/web/src/untracked.test.ts"
printf 'new\n' >"$T/api/tests/test_x.py"
printf 'new\n' >"$T/pkg/foo_test.go"
printf 'new\n' >"$T/web/src/staged.test.ts"; git -C "$T" add web/src/staged.test.ts
printf 'changed\n' >>"$T/web/src/old.test.ts"

OUT="$(cd "$T/web" && bash "$SELF" "$T/profile.md")"
for f in web/src/untracked.test.ts api/tests/test_x.py web/src/staged.test.ts; do
  printf '%s\n' "$OUT" | grep -qxF "$f" \
    && pass "includes $f" "" || fail "includes $f" "missing"
done
for f in pkg/foo_test.go web/src/old.test.ts; do
  if printf '%s\n' "$OUT" | grep -qxF "$f"; then fail "excludes $f" "listed"; else pass "excludes $f" ""; fi
done

cat >"$T/go-profile.md" <<'EOF'
test_globs:
  - "**/*_test.go"
EOF
OUT="$(cd "$T" && bash "$SELF" "$T/go-profile.md")"
printf '%s\n' "$OUT" | grep -qxF "pkg/foo_test.go" \
  && pass "custom glob" "pkg/foo_test.go" || fail "custom glob" "not listed"

: >"$T/empty-profile.md"
(cd "$T" && bash "$SELF" "$T/empty-profile.md" >/dev/null 2>&1)
[[ $? -eq 3 ]] && pass "missing globs fails closed" "exit 3" \
  || fail "missing globs fails closed" "not exit 3"

if [[ $FAILED -eq 0 ]]; then
  printf 'PASS  new-tests selftest\n'
  exit 0
fi
printf 'FAIL  new-tests selftest\n'
exit 1
