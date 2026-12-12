# project-profile

The one file that knows this repo's stack. Every skill reads it.

**What is actually machine-read, and what is prose for the agent** — the
distinction matters, because a field nobody reads looks like configuration and
is not:

| Field | Read by |
|---|---|
| `integration_branch` | `session-start.sh --check`, `/skill:plan`, `standards-reviewer`, `generate-ci.py` |
| `commit_attribution` | `/skill:build`, `standards-reviewer`, `/skill:init-project` |
| `source_globs`, `test_globs` | the validator and implementer agents, as prose |
| `deploy_command` | `/skill:ship`, after the merge |
| `frontend_dir`, `backend_dir`, `package_manager`, `runtime` | the agents, as context (where code goes, `pnpm` vs `npm`) |
| `infra`, `ports` | prose only |

Commands are **not** read from this file. `scripts/verify/layers.conf` is the
single source for those — gate 4 and gate 6 both read it, so they cannot drift.
The table in *Commands* below is an index for humans.

The CI workflow is **generated**, and its scaffold is not generic: pnpm, Node and
Postgres are hardcoded in `scripts/verify/generate-ci.py`. If this project uses a
different stack, change that script — the generated `.github/workflows/ci.yml` is
overwritten every time, so editing it is wasted work.

Fill this in with `/skill:init-project`. Keep it **filled**: an empty field makes
the layer it feeds get skipped, and a skipped layer becomes a GAP that blocks
merge.

---

## Repo

```yaml
integration_branch: main          # branch PRs target. "main" is the house default.
commit_attribution: none          # none | co-authored-by
```

`commit_attribution: none` means commits carry no AI trailer — they read as a
human team member's. Set it to `co-authored-by` if you want the trailer.

## Stack

```yaml
package_manager: pnpm
frontend_dir: web
backend_dir: api
runtime: node22
```

## Layout

```yaml
# Files whose change REQUIRES verification. Used to decide which layers are
# relevant, and to detect "source changed but no test touched" (a GAP).
source_globs:
  - "web/src/**"
  - "api/app/**"

# Test files. Used by the revert-check: new tests must FAIL when source changes
# are reverted, or they are tautological.
test_globs:
  - "web/**/*.test.ts"
  - "web/**/*.test.tsx"
  - "web/e2e/**"
  - "api/tests/**"
```

## Commands

**All of these are the commands in `scripts/verify/layers.conf`, not a second
copy.** If you change one there, change it here — or better, only change
`layers.conf` and leave this table as the human-readable index.

| Layer | Command | Blocker? |
|---|---|---|
| L0 lint | `scripts/verify/run.sh lint` | yes |
| L1 unit | `scripts/verify/run.sh unit` | yes |
| L2 integration | `scripts/verify/run.sh integration` | if the diff touches queries/aggregation |
| L3 build | `scripts/verify/run.sh build` | yes |
| L4 e2e | `scripts/verify/run.sh e2e` | if the diff touches a UI flow |
| L5 ui | `scripts/verify/run.sh ui` | if the diff touches layout/styling |

Never invoke a tool directly during verification. Always via `run.sh` — it
prints the verdict in ≤5 lines and the real exit code. Raw tool output in
context causes false failures and repeated runs.

## Deploy

```yaml
# Run after a merge, from the repo root. `none` = CI only, no deploy step.
deploy_command: none
```

## Diff → layer mapping

Which layers a change must pass. `always` layers run on every diff.

```yaml
always: [lint, build]

if_changed:
  "api/app/**":            [unit, integration]
  "api/migrations/**":     [integration]
  "web/src/app/**":        [unit, e2e]
  "web/src/components/**": [unit, ui]
  "web/e2e/**":            [e2e]
```

## Services

```yaml
infra:                      # docker compose services this repo needs
  - postgres
  - redis
ports:
  web: 3000
  api: 8000
  postgres: 5432
```

## Definition of ready to merge

A PR merges only when every box is true. `/skill:ship` checks these.

- [ ] Every relevant layer passed, with a real exit code printed by `run.sh`
- [ ] Every GAP fixed, or filed as a linked `follow-up` issue — none waived
- [ ] CI green
- [ ] `SPEC`, `STANDARDS`, `SECURITY` PASS; ponytail findings acted on or recorded
- [ ] `A1` spec review: every `AC-n` in this feature's `## <feature>` section of `Requirements.md` is implemented (the whole file when it has no sections)
- [ ] Plan checklist has no unticked box

## After merge

- [ ] `deploy_command` exited 0, or is `none` (CI only)
