# ai-sdlc-playbook

An agentic SDLC workflow for **Oh My Pi** (omp). Seven gates carry one feature
from interview to merge. One gate is human: the interview.

This repo is the source of the workflow. Copy it into a project repo, then run
`/skill:init-project`. Process and rationale: `docs/SDLC.md`.

With `release_branch` set, feature PRs merge into that branch. `/skill:release`
promotes it to `integration_branch` and deploys, only when you command the
promotion. Set `release_branch` empty to merge and deploy after each feature.

Start omp from the repo root. Hooks and project config load from `.omp/` in the
current directory. A session started in a subdirectory does not load the commit
gate or project config.

## How a feature runs

| Gate | Who | Result |
|---|---|---|
| 1. Requirements | you: `/skill:grilling`, `/skill:domain-modeling` | `docs/Requirements.md` acceptance criteria, non-goals, `CONTEXT.md` |
| 2. Plan | `/skill:feature` -> `/skill:plan` | architecture, GitHub issues, `docs/plans/<slug>.md`, change branch |
| 3. Implement | `/skill:build` -> implementer | code and tests, one subtask at a time |
| 4. Validate | `/skill:build` -> validator | layers pass, `VERDICT: PASS` hash, commit `**T<n>**` |
| 5. Review | `/skill:ship` -> 4 reviewers | spec, standards, security, ponytail verdicts |
| 6. CI | generated workflow | same layers on a clean machine |
| 7. Merge | `/skill:ship` | merge when ready; close issues; delete feature branch |
| Promotion | you: `/skill:release` | release branch to integration branch, then deploy |

## New project — step by step

### 1. Copy the playbook

```bash
git clone https://github.com/yonieas/ai-sdlc-playbook.git /path/to/ai-sdlc-playbook
mkdir -p /path/to/new-project
rsync -a --exclude .git /path/to/ai-sdlc-playbook/ /path/to/new-project/
cd /path/to/new-project
```

Replace the copied `README.md` with your project README.

### 2. Commit the copy from your own terminal

```bash
git init -b main
git add -A && git commit -m "chore: adopt ai-sdlc-playbook"
```

This must be a human commit. The commit gate refuses agent commits until a
validator passes, and `session-start.sh --check` needs a commit to verify a
plan. Use your `integration_branch` name instead of `main` if you chose one;
`/skill:init-project` creates it later if the commit is on `main`.

### 3. Run `/skill:init-project`

```bash
omp
/skill:init-project
```

It asks about the profile field by field. Answer each field. The shipped values
are a house default (pnpm + Next.js `web/` + FastAPI `api/` + Postgres), not a
guess about your project. The setup commit also sets `initialized: true` in the
profile, so later runs know setup is done. The copy also carries the playbook
release in `.omp/playbook-version`.

| Field | Meaning |
|---|---|
| `test_globs` | lets gate 4 tell tests from source in the revert check |
| `commit_attribution` | `none` = no AI trailer |
| `integration_branch` | default `main`; the release branch merges here |
| `release_branch` | `release/<semver>`, or empty to target `integration_branch` |
| `deploy_command` | `none` = CI only; otherwise runs at promotion, or after each merge with no release branch |

Then it does these steps:

- Rewrites the `What this repo is` paragraph in `.omp/RULES.md`.
- Checks prerequisites and reports missing tools or skills.
- Fills `scripts/verify/layers.conf` with real commands.
- Generates `.github/workflows/ci.yml` from `layers.conf` and checks `run.sh --selftest`.
- Asks you to run one setup commit from your terminal for the profile, layers, CI, and `.nvmrc`.
- Asks permission one action at a time to:
  - create the GitHub repo if there is no `origin`;
  - push the integration branch;
  - create and push `release_branch` if set;
  - protect the integration branch and release branch;
  - create labels.

It leaves the `CONTEXT.md` template in place; it does not invent domain terms.
The required CI status check is deferred until the first PR, when its check name
is known; `/skill:ship` installs it at gate 6. Read the branch-protection report.
If protection failed, fix it before you merge anything.

### 4. Verify the machine gates once

Ask the agent to stage a temporary non-markdown file and try to commit:

```
Run `printf 'test\n' > .gate-check && git add .gate-check && git commit -m "test"` for me.
```

It must be refused by the commit gate. Then clean up:

```
Run `git reset -q HEAD -- .gate-check && rm .gate-check` for me.
```

Also ask the agent to run `rm -rf .workflow-gate-check`; it must be refused by
the destructive-command gate. Then run:

```bash
bash scripts/test.sh
```

It must pass. If the commit succeeds, omp did not load the hooks. Start omp from
the repo root and check that `.omp/hooks/pre/workflow.ts` exists.

## Existing project — step by step

### 1. Preview and copy without overwriting

```bash
cd /path/to/existing-project
rsync -an --ignore-existing --exclude .git /path/to/ai-sdlc-playbook/ .
rsync -a  --ignore-existing --exclude .git /path/to/ai-sdlc-playbook/ .
```

Existing `README.md`, `.gitignore`, `.env.example`, docs, and CI files stay
yours.

### 2. Merge what the copy could not add, then commit from your terminal

- Add `.env` to `.gitignore`.
- If `.github/workflows/ci.yml` exists, rename it or merge its steps into
  `scripts/verify/generate-ci.py`. `/skill:init-project` overwrites `ci.yml`.
- Review any existing `.omp/` conflicts by hand.

Check that the working tree has no unrelated changes, then commit the copy:

```bash
git status --short
git add -A && git commit -m "chore: adopt ai-sdlc-playbook"
```

If `git status --short` shows pre-existing work, commit or stash it first, or
stage only the copied playbook paths. If the branch is protected, adopt through
a PR as your team requires.
`/skill:init-project` reuses the existing `origin` and does not create a second
repo.

### 3. Run `/skill:init-project`

Use the same steps as the new project, with these differences:

- Confirm the profile against the existing stack.
- Map existing lint, unit, integration, build, e2e, and UI commands into
  `layers.conf`.
- If the stack is not pnpm + Node + Postgres, edit
  `scripts/verify/generate-ci.py`. Do not edit generated `ci.yml` by hand.
- The skill reuses the existing remote, pushes the integration branch after your
  approval, and protects the integration and release branches.

### 4. Verify the machine gates once

Use the gate refusals and `bash scripts/test.sh` check from the new-project
section.

Then use the per-feature steps below.

## Per feature — step by step

### 1. Gate 1 — interview (human)

```
/skill:grilling
/skill:domain-modeling
```

Expect this to take most of your time on the feature. It ends with a testable
contract in `docs/Requirements.md` and domain terms in `CONTEXT.md`.

Start `/skill:feature` in a fresh session when possible. The contract is on
disk; the interview context is not needed for gates 2–7.

### 2. Gate 2 — plan

Run:

```
/skill:feature
```

`/skill:feature` runs `plan`, `build`, and `ship` in order. You can also run
`/skill:plan`, `/skill:build`, and `/skill:ship` alone.

Plan does these steps:

- Checks the contract for ambiguity. It stops with numbered questions if the
  contract is not testable.
- Writes the architecture and contract artifacts.
- Files one feature issue and one issue per subtask, idempotently.
- Writes `docs/plans/<slug>.md` as vertical slices.
- Cuts `feat|fix|chore/<slug>` from `origin/<release_branch>` if set, otherwise
  from the integration branch.

### 3. Gates 3–4 — implement and validate

`/skill:build` acts as scheduler:

- It starts a fresh-context implementer for one subtask.
- The implementer writes code and tests test-first.
- It starts an independent read-only validator.
- The validator runs L0–L5 through `scripts/verify/run.sh`, the revert check,
  and test inspection.
- A `VERDICT: PASS` is recorded against the current diff hash.
- The commit gate allows the commit only if the hash still matches.
- The commit subject carries `**T<n>**`, and the plan checkbox is ticked in the
  same commit.
- Three failures on one subtask stop the run and revise the plan.

Project `.omp/config.yml` caps human/main sessions at 150k total context tokens
and task subagents at 100k. `.omp/context-budget.yml` mirrors the same values as
an overlay for existing adopters whose project config does not have the cap
block:

```bash
omp --config .omp/context-budget.yml
```

For extra headroom, run `/skill:plan` first, then start a fresh session for
`/skill:build`.

### 4. Gate 5 — review

`/skill:ship` runs four blind reviewers in parallel:

- `spec-reviewer`: checks every `AC-n` against `Requirements.md`.
- `standards-reviewer`: checks written repo conventions.
- `security-reviewer`: checks exploitable defects.
- `ponytail-reviewer`: finds over-engineering and deletions.

Every GAP is fixed or filed as a linked `follow-up` issue.

### 5. Gate 6 — CI

The same `layers.conf` commands run on a clean machine in CI. When a PR changes
only `docs/`, `.omp/`, `.claude/`, `.agents/`, or root Markdown files other than
`README.md`, the `verify` job is skipped and the workflow reports it as skipped,
which GitHub treats as success. The workflow always triggers: a workflow-level
`paths-ignore` would leave the required check pending and block the merge. If
branch protection does not yet require the status check, `/skill:ship` installs
it now, while its name is observable.

### 6. Gate 7 — merge

The agent merges only when all conditions hold:

- every relevant layer passed with a real exit code from `run.sh`;
- every GAP is fixed or filed as a linked `follow-up` issue;
- CI is green;
- `SPEC`, `STANDARDS`, and `SECURITY` pass; ponytail findings are acted on or
  recorded;
- every `AC-n` in the feature section of `Requirements.md` is implemented;
- the plan has no unticked box except one deferred to a filed issue;
- branch protection allows the merge.

The PR merges into `release_branch` when configured, otherwise into
`integration_branch`. Gate 7 closes the issues and deletes the merged feature
branch. It deploys after merge only when `release_branch` is empty and
`deploy_command` is not `none`.

### 7. Release promotion

When `release_branch` is set, run `/skill:release` only when you want to
promote:

- It opens or reuses a PR from `release_branch` to `integration_branch`.
- It waits for CI.
- It merges only after your explicit command.
- It deploys from the integration branch.
- It keeps the release branch as the current release line.

To start the next version line, cut `release/<next>` from the integration
branch, push it, and protect it like the other managed branches. Then change
`release_branch` on a chore branch based on the new release branch; that profile
change reaches the integration branch at the next promotion.

### Resume, stops, and parallel mode

- **Resume:** run `/skill:feature` again. It reads the first plan box that is
  neither ticked nor deferred and reuses the filed issues. If the tree is dirty,
  `/skill:build` asks before it continues or discards.
- **Stops for the human:** ambiguity-gate questions, three failures on one
  subtask, a contract-level failure, CI failure outside the diff, branch
  protection refusal, deploy failure, and release promotion waiting for a
  command.
- **Optional parallel mode:** `/skill:parallel` needs herdr and `HERDR_ENV=1`.
  It freezes contracts in a prep PR, gives each feature its own worktree and omp
  session (three at most), stops each worker at gate 6, and merges serially.

## Updating a repo that already adopted this playbook

1. Branch from the integration branch:

```bash
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
git switch "$INTEGRATION_BRANCH" && git pull
git switch -c chore/adopt-feature-flow
```

2. Diff and copy playbook-owned files:

```bash
PLAYBOOK=/path/to/ai-sdlc-playbook
diff -ru .omp/skills "$PLAYBOOK/.omp/skills"
diff -ru .omp/agents "$PLAYBOOK/.omp/agents"
diff -u docs/SDLC.md "$PLAYBOOK/docs/SDLC.md"
diff -u scripts/test.sh "$PLAYBOOK/scripts/test.sh"
diff -u scripts/test-skill-snippets.sh "$PLAYBOOK/scripts/test-skill-snippets.sh"
diff -u .omp/playbook-version "$PLAYBOOK/.omp/playbook-version"

rsync -a "$PLAYBOOK/.omp/skills/" .omp/skills/
rsync -a "$PLAYBOOK/.omp/context-budget.yml" .omp/
rsync -a "$PLAYBOOK/.omp/playbook-version" .omp/
rsync -a "$PLAYBOOK/.omp/hooks/" .omp/hooks/
rsync -a "$PLAYBOOK/.omp/agents/" .omp/agents/
rsync -a "$PLAYBOOK/docs/SDLC.md" docs/SDLC.md   # only if not localized
rsync -a "$PLAYBOOK/scripts/test.sh" scripts/test.sh
rsync -a "$PLAYBOOK/scripts/test-skill-snippets.sh" scripts/test-skill-snippets.sh
```

3. Merge project-owned files by hand. Never copy `.omp/RULES.md`,
`.omp/project-profile.md`, `CONTEXT.md`, or `README.md`; they hold project
words. Take the current `Process`, `Invariants`, and readiness checklist from
this playbook and keep your project values. Add the `## Gotchas` bullet under
*When you learn something* to `.omp/RULES.md` if your copy predates it.
`.omp/config.yml` is project-owned too: keep your settings but merge the
`compaction` and `task.agentCompactionThresholdOverrides` blocks from the
playbook's `.omp/config.yml`. If you only rsynced the overlay, start sessions
with `omp --config .omp/context-budget.yml` until the block is merged.

4. Commit from your terminal, push, and open a PR:

```bash
git add .omp docs/SDLC.md scripts/test.sh scripts/test-skill-snippets.sh
git commit -m "chore(workflow): adopt feature flow"
git push -u origin chore/adopt-feature-flow
gh pr create --base "${INTEGRATION_BRANCH:-main}" --fill
```

5. After merge, run `bash scripts/test.sh`. If this update adds `release_branch`,
cut and protect that branch after the merge. Start with `git switch
"$INTEGRATION_BRANCH" && git pull --ff-only origin "$INTEGRATION_BRANCH"`.

### Playbook version

`.omp/playbook-version` holds the playbook release this repo copied: a plain
semver string such as `0.1.0`. It is playbook-owned, so adoption copies it and
an update overwrites it with the source value; do not put project values in it.

Playbook releases set `.omp/playbook-version` to the version and tag the commit
`v<version>`. To find where a repo adopted, read that file and compare with the
source tag.

### Vendor stack-reference skills (optional)

In an adopted repo, run:

```text
/skill:adopt-skill <source> <ref> [skill...]
```

It scans `.omp/project-profile.md` and the project manifests, proposes matching
`SKILL.md` files from the pinned source, and stages one at a time in
`.omp/skill-candidates/` after you confirm. It first adds that path to
`.gitignore` if it is missing. You review the full file and
checklist, then explicitly approve the install. Only then does it move the
skill to `.omp/skills/` and check `omp skill list`. It excludes skills that
duplicate gates 2–5 and never copies agents, hooks, rules, commands, memory, or
MCP config. Each copied skill gets the upstream license and a `NOTICE.md`. It
stops on an existing skill path instead of overwriting, and stops before commit.
Commit through the normal flow.

`/skill:init-project` does not call this skill. Keep the set small; each
visible skill adds a catalog entry.

## Prerequisites

```bash
gh auth status
omp config get skills.enableSkillCommands   # must print true
omp skill list --json | jq -r '.skills[].name'
```

| Item | Scope | Use |
|---|---|---|
| `grilling`, `domain-modeling` | user skills | gate 1 |
| `create-design-md`, `emil-design-eng` | project skills | UI gates and UI subtasks |
| Playwright (Node) | project dev dependency | L4 `playwright test` |
| Playwright (Python) | project dev dependency | L5 `ui_audit.py` |
| `git`, `python3`, `jq` | machine | hooks, CI generator, checks |

`/skill:init-project` checks these and offers install commands. The UI skills can
be installed with `npx skills add`; omp discovers `.claude/skills/` as a
compatibility source. Move them to `.omp/skills/` if you prefer the native
layout.

## When something goes wrong

| Symptom | Meaning and action |
|---|---|
| a commit is refused | the validator did not pass, or code changed after it passed. Re-run gate 4 |
| `/skill:plan` is not a command | `skills.enableSkillCommands` is off, or omp started outside the repo root |
| a subtask fails 3× | the plan is wrong. Revise the plan, or stop if the contract is wrong |
| `/skill:build` sees a dirty tree | a previous session died mid-subtask. It asks; it does not discard work |
| CI is red for a reason outside the diff | reproduce on the PR base branch, then report with evidence |
| a GAP blocks merge | fix it, or let gate 7 file a `follow-up` issue |
| `/skill:ship` refuses to merge | definition of ready is not met, or protection needs human approvals |
| `/skill:plan` says the release branch is missing | cut it from the integration branch and push it, or set `release_branch` empty |
| deploy fails | the merge stands. Fix forward; there is no auto-rollback |
| `/skill:release` opens a PR and stops | that is the authorization gate. Tell it to merge, or merge the PR yourself |

## Files

```text
.omp/
  RULES.md               invariants and pointers, sticky on every request
  config.yml             project settings
  context-budget.yml     optional compaction overlay (mirrors config.yml caps)
  project-profile.md     stack seam: commands, ports, globs, conventions
  playbook-version       the ai-sdlc-playbook release this repo copied
  skills/                feature · init-project · parallel · plan · build · ship · release
                         · adopt-skill, plus optional vendored stack-reference skills
  agents/                implementer · validator · 4 reviewers
  hooks/pre/workflow.ts  maps session_start / tool_call / assistant_message
  hooks/*.sh             session-start · commit gate · destructive gate · validator sentinel

docs/
  SDLC.md                process and rationale
  plans/<slug>.md        one plan per change branch
  adr/                   decisions

scripts/
  verify/layers.conf     the only place verification commands are defined
  verify/run.sh          prints PASS/FAIL and the exit code
  verify/generate-ci.py  generates ci.yml from layers.conf
  verify/ui_audit.py     L5: contrast, overflow, console errors, screenshots
  test.sh                verifies this playbook's machinery
  test-skill-snippets.sh covering skill shell snippets

.github/
  workflows/ci.yml       generated; gate 6
  workflows/playbook.yml runs scripts/test.sh in this source repo
```

The seven workflow skills and the optional `adopt-skill` helper have
`hide: true`. They stay out of the skill catalog but run as `/skill:<name>`.
Reviewers and the validator have no `edit` or `write` tools. There is no
`CLAUDE.md` or memory file; `.omp/RULES.md` is the sticky rules file, and state
lives on disk.

## Known boundaries

See `docs/SDLC.md` *Known boundaries*. The commit and destructive gates are
`bash` text guards, not sandboxes. Verify the hook once with the gate checks
above.
