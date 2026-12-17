# project-profile

The one file that knows this repo's stack. Every skill reads it.

**What is actually machine-read, and what is prose for the agent** — the
distinction matters, because a field nobody reads looks like configuration and
is not:

| Field | Read by |
|---|---|
| `integration_branch` | `session-start.sh --check`, `/skill:plan`, `/skill:ship`, `/skill:release`, `standards-reviewer`, `generate-ci.py` |
| `release_branch` | `session-start.sh --check`, `/skill:plan`, `/skill:ship`, `/skill:release`, `standards-reviewer` |
| `commit_attribution` | `/skill:build`, `standards-reviewer`, `/skill:init-project` |
| `initialized` | `/skill:init-project`, `/skill:adopt-skill` — setup state, set by the setup commit |
| `test_globs` | `verify/new-tests.sh` — the revert check selects test files with it |
| `deploy_command` | `/skill:ship` when there is no release branch; `/skill:release` at promotion |
| `frontend_dir`, `backend_dir`, `package_manager`, `runtime`, `infra`, `ports` | prose only — context for the agents; no script reads them |

Commands are **not** read from this file. `scripts/verify/layers.conf` is the
single source for those — gate 4 and gate 6 both read it, so they cannot drift.
The table in *Commands* below is an index for humans.

The CI workflow is **generated**, and its scaffold is not generic: pnpm, Node and
Postgres are hardcoded in `scripts/verify/generate-ci.py`. If this project uses a
different stack, change that script — the generated `.github/workflows/ci.yml` is
overwritten every time, so editing it is wasted work.

Fill this in with `/skill:init-project`. Keep it **filled**: an empty command
makes `run.sh` fail as an unknown layer, and a layer with no command becomes a
GAP that blocks merge.

---

## Repo

```yaml
integration_branch: main          # the trunk. A release branch merges here.
release_branch:                   # changes merge here FIRST. Empty = straight to integration_branch.
commit_attribution: none          # none | co-authored-by
initialized: false                # setup state: /skill:init-project sets true in the setup commit
```

`initialized` is state, not a choice. A fresh copy starts `false`; the setup
commit carries `true`. `/skill:init-project` and `/skill:adopt-skill` use it to
tell a configured repo from a fresh copy.


`release_branch` is a branch name, by convention `release/<semantic-version>`
(e.g. `release/0.1.0`). When it is set, `feat|fix|chore/<slug>` branches merge
into it, and `/skill:release` promotes it to `integration_branch` and deploys —
only when the human commands the promotion. Empty means main-only: PRs target
`integration_branch`, and `/skill:ship` deploys after each merge.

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
prints the verdict in at most four lines on a pass (fifteen on a failure), and
the real exit code. Raw tool output in context causes false failures and
repeated runs.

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

A change PR merges only when every box is true. `/skill:ship` checks these; the
promotion PR belongs to `/skill:release` and its own command.

- [ ] Every relevant layer passed, with a real exit code printed by `run.sh`
- [ ] Every GAP fixed, or filed as a linked `follow-up` issue — none waived
- [ ] CI green
- [ ] `SPEC`, `STANDARDS`, `SECURITY` PASS; ponytail findings acted on or recorded
- [ ] `A1` spec review: every `AC-n` in this feature's `## <slug>` section of `Requirements.md` is implemented (the whole file when it has no sections)
- [ ] Plan checklist has no unticked box that is not deferred to a filed issue

## After merge

- [ ] `deploy_command` exited 0, or is `none` (CI only). With a `release_branch`,
      this is checked at promotion (`/skill:release`), not at the feature merge.
