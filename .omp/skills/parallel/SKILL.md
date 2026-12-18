---
name: parallel
description: Run N independent features in parallel herdr worktrees under one coordinator. Freeze the contracts, one worker per feature, serial merges.
hide: true
---

# /skill:parallel — N features, one coordinator

Optional path: fan independent features out to herdr worktrees, merge one at a time.

## 1. Gate — inside herdr
```bash
test "${HERDR_ENV:-}" = 1
```

If that fails, or the Herdr skill is missing, stop with one line. Read
`skill://herdr` for CLI semantics; this file does not restate them.

## 2. Refuse
- fewer than 2 slugs, or duplicate slugs;
- a feature whose owned paths or modules the human cannot name, or two features
  naming an overlapping path — say: run `/skill:feature` for one first.
- a feature whose owned paths omit the executable contracts it writes — its
  `openapi.yaml` (or equivalent), schema, or migration — or two features claiming
  the same one; SDLC.md counts any shared source file as a collision, so these
  are refused exactly like an overlapping path.

Dependencies are refused, not ordered: one blocked feature stalls the fan-out.

## 3. Freeze the contracts
Gate 1 already happened: `/skill:grilling` and `/skill:domain-modeling` ran once
per feature in this session; do not interview again.

Write one `## <slug>` section per feature into `docs/Requirements.md`. AC
numbers are globally unique, append-only, every AC keeping its `verify:` line.
The heading is the slug because `/skill:ship` gives the spec reviewer the slug,
and a named section that does not exist is `SPEC: FAIL`, never an empty scope.

This is the freeze. No worker edits `docs/Requirements.md`, `CONTEXT.md`,
`docs/adr/`, or `.omp/project-profile.md` — the contract and the global
vocabulary; a moving contract cannot merge serially. `docs/Architecture.md`,
`docs/DESIGN.md`, and `docs/PRD.md` are appended per feature — a worker writes
only its own `## <slug>` section and never another feature's — and the serial
merge is where a section-level clash is resolved.

## 4. Prep commit and PR
Dispatch the `validator` agent on the docs diff — the commit gate refuses a
commit without a PASS. Commit `chore(contracts): freeze <n> feature contracts`
on `chore/contracts-<first-slug>`, open the PR against the release branch when
one is set (otherwise the integration branch), merge when CI is green. This
contract PR skips gate 5's reviewer fan-out, gate 7, and the plan check: the
human reviewed the contract at gate 1, and a spec review of unimplemented
criteria can only fail, so CI green plus that validator PASS is the whole merge
condition. Workers start only from the merged base branch, one contract they all
read.

## 5. Spawn, cap 3
```bash
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
BASE="${RELEASE_BRANCH:-${INTEGRATION_BRANCH:-main}}"
git fetch origin
herdr worktree create --branch feat/<slug> --base "origin/$BASE" --no-focus
herdr agent start w-<short> --kind omp --pane <pane-id>
```

Base on `origin/$BASE`, not the local ref: the merge is a remote event, so the
local branch is stale until fetched.

Workers inherit the project `.omp/config.yml` caps automatically: the main
session at 150k total tokens and task subagents at 100k. The worker runs
`/skill/plan` first under the main cap; keep the frozen contract read within
that budget and let the plan hand plan lines to each implementer. If the project
config lacks the cap block (an older adopter), pass the matching overlay when
starting or restarting the worker:
`--config "<worktree>/.omp/context-budget.yml"`.

Take the pane id from the JSON response. Never create a 4th when one parks — no
backfill in this version. A failed create after the human verified the repo may
need `--trust-repository`; never retry blindly.

## 6. Worker brief — the prompt MUST say:
- Work in that worktree.
- The contract is frozen; your scope is only your own `## <slug>` section. If it
  is incomplete, stop and report (the ambiguity gate) — never edit the contract.
- Gate 1 is closed: do not write `docs/Requirements.md` — the coordinator owns
  it. In `docs/PRD.md` and `docs/DESIGN.md` write only your own `## <slug>`
  section.
- Run `/skill:plan` (no plan file exists yet, so it writes one; plan step 9
  skips the switch when the session is already on `feat/<slug>`), then
  `/skill:build`, then
  `/skill:ship` gates 5–6 only: stop when the DRAFT PR is open and CI is green;
  never merge, never mark ready.
- A subtask failing three times stops that feature; end with a short report: PR
  number, plan path, AC ids, four verdicts, GAPs.

## 7. Coordinator loop
Disk is truth; herdr state is only a liveness probe. Poll on a bounded interval,
never busy-loop; per feature, read the plan's first box that is neither ticked
nor deferred, then:

```bash
(cd "<worktree>" && bash .omp/hooks/session-start.sh --check)   # script resolves the project from its own path
gh pr view <n> --json state,isDraft
gh pr checks <n>
```

Use `herdr agent get` / `agent read` only to detect a blocked or dead pane. A
stopped worker is PARKED: record the reason, keep its worktree, keep the rest
running.

A stop caused by the context budget is the one restart, not a park. A stopped
worker is still an idle omp process, and `herdr agent start` needs a shell at its
interactive prompt: end that process first, then start a capped agent for the
remaining work. Tell it where it is — `/skill:build` while the plan has an
unticked box, `/skill:ship` gates 5–6 once the checklist is done — not the full
§6 brief, which would re-plan a plan that already exists:

```bash
herdr agent start w-<short> --kind omp --pane <pane-id> -- \
  --config "<worktree>/.omp/context-budget.yml"
```

This session is post-plan, so the cap is safe here: it reads the plan, not the
contract. With the project cap block present, the overlay passed below mirrors
the same caps and is harmless; on an older adopter it supplies them. Never
`omp -c`, `--resume`, or `--restore` it: they bring the old context back and
defeat the restart. The plan holds the position.

## 8. Merge — gate 7, one PR at a time
The coordinator's, in fan-out order, following `.omp/skills/ship/SKILL.md` gate 7
verbatim: GAP dispositions, body, ready, squash merge into the release branch,
issue closes. No deploy here: with a release branch, promotion and deploy belong
to `/skill:release`, on the human's command. When no release branch is set, gate
7 merges into the integration branch and deploys as written.

Look the PR up from the branch:

```bash
PR_BRANCH="feat/<slug>"
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
BASE="${RELEASE_BRANCH:-${INTEGRATION_BRANCH:-main}}"
PR="$(gh pr list --head "$PR_BRANCH" --base "$BASE" --state open \
      --json number,isCrossRepository \
      --jq '[.[] | select(.isCrossRepository == false)][0].number // ""')"
```

Take the number from the worker report instead if it is there. Never read
`/tmp/pr-number`, which is machine-global. Run ship's gate 7 §2 inside that
feature's worktree with `PR_BRANCH="feat/<slug>"`: `session-start.sh --check`
refuses on the integration and release branches, so the coordinator's own tree
cannot pass it.
`--delete-branch` may exit non-zero there and still have merged: the block checks
the PR state and treats that as cleanup. Run §3 (deploy) from the primary
checkout, and only when no release branch is set — a linked worktree cannot
switch to a branch the primary tree holds.

After each merge, bring the next PR's branch up to date by merging the base
branch into it — `git fetch origin && git merge origin/<base> && git push`
inside that worktree, then wait for checks again; this never force-pushes,
honouring `ship`'s rule for a branch under review. Remove a
worktree with `herdr worktree remove` only after its merge is verified; keep a
parked one.

## 9. Smoke checklist
The only verification: fan out 2 tiny features. Expect 2 draft PRs with green CI,
merges one at a time, `session-start.sh --check` green in each worktree, and no
worker commit touching the contract files (`docs/Requirements.md`, `CONTEXT.md`,
`docs/adr/`, `.omp/project-profile.md`).

## 10. Rules
- No state file — a stale copy would lie; position is derived from disk.
- Never `--admin`, never a direct push, never merge on red or pending.
- Keep focus in the coordinator pane (`--no-focus`).
- The default single-feature path (`/skill:feature`) is unchanged.
- Promotion is never part of the fan-out: `/skill:release` runs once, after the
  coordinator has merged every feature, and only on the human's command.
- A budget stop restarts fresh from the plan; every other stop keeps §7's park
  rule.

## Gotchas
