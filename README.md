# ai-sdlc-playbook

An agentic software-development workflow for **Oh My Pi** (omp): seven gates,
one of them yours, and the machinery that carries the other six from the
interview to a merged, deployed change.

This repo is the **source** of that workflow. It is not a project you run the
pipeline in. To use it, copy it into the project repo you want the pipeline to
run in; the files land at that project's root. Process and rationale:
**`docs/SDLC.md`** — read that first.

One human step per feature: the interview. After that the agent plans, files
GitHub issues, builds, reviews, merges, and deploys — or reports CI-only.

---

## Use it in another repo

### 1. Copy it to the project root

Do this **in the project's repo root**, before `/skill:init-project`:

```bash
PLAYBOOK="$(mktemp -d)/ai-sdlc-playbook"
git clone https://github.com/yonieas/ai-sdlc-playbook.git "$PLAYBOOK"
rsync -a --ignore-existing --exclude .git "$PLAYBOOK/" /path/to/your-project/
cd /path/to/your-project && omp
```

Or, with an existing local checkout:

```bash
rsync -a --ignore-existing --exclude .git /path/to/ai-sdlc-playbook/ /path/to/your-project/
```

`--ignore-existing` means the copy never overwrites a file the project already
has: its `README.md`, `.gitignore`, `.env.example`, docs, and any existing CI
stay yours. Preview what will land before running it for real:

```bash
rsync -an --ignore-existing --exclude .git /path/to/ai-sdlc-playbook/ /path/to/your-project/
```

Then merge by hand what the playbook would have added: `.env` into the target's
`.gitignore`, and the workflow into an existing `.github/workflows/`.
**`/skill:init-project` regenerates `.github/workflows/ci.yml` and overwrites
it** — `--ignore-existing` does not protect it, because the generator writes it
later. If the project already has a `ci.yml`, rename it or merge its steps into
`scripts/verify/generate-ci.py` before running that skill.

**Drive the copy from the directory, not from a hand-maintained file list, and
never copy `.git`.** The exclude keeps the target project's history. An explicit
list is how `.github/` went missing once: it was never named, so `ci.yml` never
arrived and gate 6 had nothing to run. A list has to be updated every time the
playbook grows a file, and the failure is silent until CI is expected to exist.

Launch omp from the project root. The workflow extension and project config are
discovered from `.omp/` at the current directory and do not walk up, so a
session started in `web/` still finds the skills, agents, and rules but does not
load the commit gate or the project config.

### 2. Commit the copy — from your own terminal

The commit gate refuses agent-run commits until a validator has passed, and
`session-start.sh --check` cannot verify a plan in a repo with no commits. So
make the adoption commit yourself, in a normal terminal, not through omp:

```bash
git rev-parse --git-dir >/dev/null 2>&1 || git init -b main
git add -A && git commit -m "chore: adopt ai-sdlc-playbook"
```

Use your `integration_branch` name instead of `main` if you already chose one;
`/skill:init-project` creates it later if the commit is on `main`.

If the project already has an `origin`, `/skill:init-project` will not create a
second repo; it pushes this branch and protects it. If it has no remote, the
skill creates one. Either way, the push needs this commit.

**Copy once, before setup.** Do not treat a later re-copy as an update
mechanism: `--ignore-existing` means new playbook files will not replace your
project's, and forced copies would overwrite `.omp/project-profile.md`,
`CONTEXT.md`, and `.omp/RULES.md`, which by then hold your project's values. To
adopt a later playbook change, copy that file and merge it by hand.

### Updating a repo that has already adopted it

Run this from the target repo root. The update is a copy of the playbook-owned
files plus a hand merge of the project-owned ones.

**1. Branch from the integration branch, not `main`.**

```bash
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
git switch "$INTEGRATION_BRANCH" && git pull
git switch -c chore/adopt-feature-flow
```

**2. Diff anything that may have been localized, then copy.**

```bash
PLAYBOOK=/path/to/ai-sdlc-playbook
diff -ru .omp/skills "$PLAYBOOK/.omp/skills"
diff -u .omp/agents/validator.md "$PLAYBOOK/.omp/agents/validator.md"
diff -u .omp/agents/standards-reviewer.md "$PLAYBOOK/.omp/agents/standards-reviewer.md"
diff -u .omp/agents/spec-reviewer.md "$PLAYBOOK/.omp/agents/spec-reviewer.md"
diff -u docs/SDLC.md "$PLAYBOOK/docs/SDLC.md"

rsync -an "$PLAYBOOK/.omp/skills/" .omp/skills/        # preview
rsync -a  "$PLAYBOOK/.omp/skills/" .omp/skills/
rsync -a  "$PLAYBOOK/.omp/agents/validator.md" \
          "$PLAYBOOK/.omp/agents/standards-reviewer.md" \
          "$PLAYBOOK/.omp/agents/spec-reviewer.md" .omp/agents/
rsync -a  "$PLAYBOOK/docs/SDLC.md" docs/SDLC.md        # only if not localized
```

**3. Merge the project-owned files by hand.** Never copy `.omp/RULES.md`,
`.omp/project-profile.md`, `CONTEXT.md`, or `README.md`: they hold this
project's words.

Replace the `## Process` section in `.omp/RULES.md` with:

```markdown
## Process

Seven gates, one of them human: requirements (grilling) → architecture + GitHub
issues → implement → validate → commit, looping per subtask → 4-agent review →
CI → merge → deploy or CI only. The human answers at grilling, and stops only
when the contract is ambiguous, a subtask fails three times, or a merge
condition cannot be met. Full process: `docs/SDLC.md`.
```

Replace the destructive-actions and `Never push to main` bullets in
`.omp/RULES.md` with:

```markdown
- **Destructive actions need explicit human confirmation** — force-push, branch
  delete, `DROP`/`DELETE`/`TRUNCATE`, `docker compose down -v`, `rm -rf`,
  merging, closing issues. A question is not an authorization. **Exceptions:**
  `/skill:init-project` may make the single initial push that publishes the
  adoption commit before protection exists; `/skill:ship` may merge its own PR,
  delete its feature branch, and close the issues its PR body names, once the
  definition of ready in `project-profile.md` holds; in parallel mode the
  coordinator merges the prep PR on CI green plus the validator PASS, and each
  feature PR through ship's gate 7. Nothing else is pre-authorized.
- **Never push to the integration branch** — `integration_branch` in the
  profile, `main` by default. Protected. Open a PR.
```

Add a Deploy section to `.omp/project-profile.md` under *Commands*:

````markdown
## Deploy

```yaml
# Run after a merge, from the repo root. `none` = CI only, no deploy step.
deploy_command: none
```
````

Replace the readiness checklist in `.omp/project-profile.md` with:

```markdown
- [ ] Every relevant layer passed, with a real exit code printed by `run.sh`
- [ ] Every GAP fixed, or filed as a linked `follow-up` issue — none waived
- [ ] CI green
- [ ] `SPEC`, `STANDARDS`, `SECURITY` PASS; ponytail findings acted on or recorded
- [ ] `A1` spec review: every `AC-n` in this feature's `## <slug>` section of `Requirements.md` is implemented (the whole file when it has no sections)
- [ ] Plan checklist has no unticked box that is not deferred to a filed issue

## After merge

- [ ] `deploy_command` exited 0, or is `none` (CI only)
```

**4. Commit from your own terminal.** The commit gate refuses agent commits
without a validator verdict, and this update has no subtask:

```bash
git add .omp docs/SDLC.md
git commit -m "chore(workflow): adopt autonomous feature flow"
```

**5. Open the PR against the integration branch.**

```bash
git push -u origin chore/adopt-feature-flow
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
gh pr create --base "${INTEGRATION_BRANCH:-main}" --fill
```

**6. Verify after the merge.**

```bash
bash scripts/test.sh
ls .omp/skills/feature/SKILL.md
```

Then start `omp` from the repo root (the hooks and project config are
cwd-scoped) and run `/skill:grilling`, `/skill:domain-modeling`, then
`/skill:feature`.

### 3. Check the prerequisites

```bash
gh auth status                 # init-project creates the repo and branch protection
omp config get skills.enableSkillCommands   # must print true
omp skill list --json | jq -r '.skills[].name'
```

`/skill:init-project` checks these and offers the install command for whatever
is missing, so you do not have to get this right by hand. What the workflow
uses:

| Thing | Scope | Why |
|---|---|---|
| `grilling` + `domain-modeling` | **user skills** | gate 1. Not vendored — a copy would drift |
| `create-design-md` | project | reconciles `DESIGN.md` at gate 6 |
| `emil-design-eng` | project | handed to the implementer for UI subtasks |
| Playwright (Node) | project dev dependency | L4 `playwright test`. **Not** the agent's browser tool |
| Playwright (Python) | project dev dependency | L5 `ui_audit.py` imports `playwright.sync_api` |
| `git`, `python3`, `jq` | machine | hooks, CI generator, and the checks above |

The two UI skills can be installed with `npx skills add`; it writes to the
project's `.claude/skills/`, which omp discovers as a compatibility source. Move
them to `.omp/skills/` if you prefer the native layout.

### 4. Run `/skill:init-project`

It asks about the profile **field by field**. Answer each one — the values it
ships are a house default (pnpm + Next.js `web/` + FastAPI `api/` + Postgres),
not a guess about your project.

Four fields matter more than the rest:

| Field | Why |
|---|---|
| `test_globs` | gate 4's revert check cannot tell a test from a source file without it, and silently stops verifying test integrity |
| `commit_attribution` | `none` = no AI trailer. The agent's own default is the opposite, so silence here produces the wrong commit |
| `integration_branch` | `main` is the default; PRs target this |
| `deploy_command` | `none` = CI only. Anything else runs after every merge. |

Then it fills `scripts/verify/layers.conf` from your stack. **Every layer needs a
real command** — `run.sh` fails an empty layer as an unknown layer, and a layer
with no command becomes a GAP that blocks the merge. It also asks you to run one
commit yourself for the profile, layers, CI, and `.nvmrc`. The commit gate
refuses agent commits until a validator PASS exists, so that commit must come
from your terminal.

It then asks permission — one action at a time — to create or reuse the GitHub
repo and protect the integration branch. Approve each. **Read what it reports
about branch protection.** If protection did not apply (plan limitation, missing
token scope), say so and fix it: it is the only machine enforcement behind the
autonomous merge.

### 5. Verify the commit gate actually fires

This is the one thing the playbook's tests cannot check for you — that omp
really does load `.omp/hooks/pre/workflow.ts` and emit `tool_call`. Do it once,
by asking the agent to run the commit (the extension sees the agent's `bash`
tool, not a command you type in your own terminal):

```
Run `git add -A && git commit -m "test"` for me.
```

**Expected: refused**, with `Blocked: no passing validator verdict for this
change`. That refusal is gate 4 working.

If the commit **succeeds**, the extension is not being loaded. Check that you
launched omp from the repo root (the hooks and project config are cwd-scoped)
and that `.omp/hooks/pre/workflow.ts` is present. Nothing else in the workflow
is machine-enforced until you fix that, and there will be no error message to
tell you.

### 6. Confirm the machinery is intact

```bash
bash scripts/test.sh
```

Green means the wrapper honors its output contract, the commit gate denies and
allows correctly, and CI matches `layers.conf`. Run it again after any change to
`scripts/verify/` or `.omp/hooks/`.

You are set up. That was once per project repo.

---

## Per feature

`/skill:parallel` is an optional sixth workflow skill: it runs several
independent features in one run through herdr worktrees. Contracts are frozen in
a prep PR first, each feature gets its own worktree and omp session (three at
most), and merges stay serial. It needs herdr and `HERDR_ENV=1`; without them the
default `/skill:feature` path is unchanged. Reasoning: `docs/SDLC.md`.

### 1. Grill the requirement — you

```
/skill:grilling
/skill:domain-modeling
```

The interview. Expect this to take most of your time on the feature; that is the
point, not an overhead. It ends with the domain terms pinned down and recorded.

`grilling` asks the questions; `domain-modeling` keeps `CONTEXT.md` honest. If
either is missing, `/skill:init-project` will say so before you start.

### 2. `/skill:feature` — everything after the interview

```
/skill:feature
```

It runs the three gate skills in order: **plan** (contract, ambiguity gate,
GitHub issues, checklist), **build** (implement, validate, commit — per
subtask), and **ship** (four reviews, CI, merge, deploy or CI only).

- **The ambiguity gate is the last human input.** If the contract hides an
  unmade decision, it stops with numbered questions. Answer them; it continues.
- **It files one feature issue and one issue per subtask**, idempotently. A
  resumed plan reuses them.
- **It merges its own PR** when the definition of ready in
  `.omp/project-profile.md` holds: reviews PASS, CI green, no unticked box unless
  deferred to a filed issue, every GAP fixed or filed as a `follow-up` issue,
  branch protection allows it.
- **Then it deploys** if `deploy_command` is set. Otherwise it reports CI-only.
- **It stops or revises.** Three failures on one subtask revise the plan and
  resume. A contract-level failure, a protection refusal, a CI failure outside
  the diff, or a failed deploy stops the run.

**Context budget.** `/skill:feature` keeps every gate in one window. For a 20%
cap on the orchestrator, run `/skill:plan` first, then start a fresh session
with the overlay and run `/skill:build`:

```bash
omp --config .omp/context-budget.yml
```

The overlay sets a 20% compaction threshold with a smaller recent window, and
exempts the implementer and reviewer agents at 90%. A compaction summary in the
build session means the budget is spent: it commits the current subtask and
stops, and the next `/skill:build` resumes from the plan.

**A three-failure stop is not a bug.** Three consecutive failures on one subtask
means the plan is wrong, not the attempt. If the contract holds, it revises the
plan checklist and resumes; if the contract itself is wrong, it stops and hands
you the evidence.

**If your session dies**, run `/skill:feature` again. There is no state file —
it reads the first box that is neither ticked nor deferred and reuses the filed
issues. If the tree is dirty, `/skill:build` asks whether to continue or
discard.

Want one gate alone? `/skill:plan`, `/skill:build`, and `/skill:ship` remain
runnable.

### 3. Read the report

The report names the merge commit, the issues closed, every GAP disposition, and
each layer's real exit code. The PR body keeps that record after the merge, and
`docs/plans/<slug>.md` stays in place.

---

## When something goes wrong

| Symptom | What it means |
|---|---|
| a commit is refused | the validator did not PASS, or the code changed after it ran. Re-run gate 4 — do not look for a way past the extension |
| `/skill:plan` is not a command | `skills.enableSkillCommands` is off, or omp was started outside the repo root. `.omp/config.yml` sets it per project |
| a subtask fails 3× | the plan is wrong. The run revises the checklist and resumes, or stops if the contract is wrong |
| `/skill:build` sees a dirty tree | a previous session died mid-subtask. It will ask; it will not discard work |
| CI is red, and you think it is not your change | reproduce it on the integration branch first, then report with evidence |
| a GAP blocks merge | that is the gate working. Fix it, or let gate 7 file a `follow-up` issue; it never merges a GAP that is neither fixed nor filed |
| `--check` says a ticked task has no commit | the work is missing, or the commit subject lacks `**T<n>**`. Do not untick it to make the check pass |
| `/skill:ship` says branch protection is missing | the autonomous merge has no machine enforcement. Fix it before merging anything |
| `/skill:ship` refuses to merge | the definition of ready is not met, or protection requires approvals the agent cannot give. Fix the cause; do not admin-merge |
| the deploy fails | the merge stands, the deploy did not. Fix forward; there is no auto-rollback |

---

## What is in here

```text
.github/
  workflows/ci.yml       generated from layers.conf; gate 6 runs it in a project
  workflows/playbook.yml runs scripts/test.sh in this source repo

.omp/
  RULES.md               invariants + pointers, sticky; carried on every request
  config.yml             project settings (skill commands)
  context-budget.yml     opt-in 20% orchestrator cap, launched with --config
  project-profile.md     the stack seam — commands, ports, globs, conventions
  skills/                feature · init-project · parallel · plan · build · ship
  agents/                implementer · validator · spec/standards/security/ponytail-reviewer
  hooks/pre/workflow.ts  maps session_start / tool_call / assistant_message to the scripts
  hooks/*.sh             session-start (progress) · commit gate · validator sentinel
  hooks/lib/             shared hash and profile readers

docs/
  SDLC.md                the process, and why it is shaped this way
  plans/<slug>.md        one plan per feature branch — created by /skill:plan, ticked by /skill:build
  adr/                   decisions

scripts/
  verify/layers.conf     the ONLY place verification commands are defined
  verify/run.sh          prints PASS/FAIL + exit code in <=4 lines on a pass
  verify/selftest.sh     proves run.sh obeys its own contract
  verify/new-tests.sh    lists new tests from test_globs, for the revert check
  verify/generate-ci.py  generates ci.yml from layers.conf, so CI cannot drift
  verify/ui_audit.py     L5 — contrast, overflow, console errors, screenshots
  test.sh                verifies this playbook's own machinery
```

There is no `CLAUDE.md`. omp's sticky rule file is `.omp/RULES.md`; task agents
receive it, which is exactly what the invariants need. `AGENTS.md` would be
project context for main sessions only, so it is the wrong home for rules the
implementer and validator must follow.

The six workflow skills carry `hide: true`, so they stay out of the model's
skill catalog but remain runnable as `/skill:<name>`. The agents are discovered
from `.omp/agents/`; the reviewers and validator have no `edit`/`write` tools and
run with `memory: false`, so their independence is structural rather than a
request.

## Known boundaries

- `e2e` and `ui` are wired into CI but commented out. Turning them on needs a
  step that starts the app and waits for it. A browser test that never opens a
  browser is worse than no browser test, so they are left off rather than faked.
- The commit gate fails open outside a git repository. Asserted in
  `.omp/hooks/test_gate.sh` so it stays known. It also only inspects the `bash`
  tool; a commit run through `eval` or a custom tool is out of scope.
- `run.sh` is a single point of failure — if it breaks, all six layers break.
  That is why `run.sh --selftest` is the first step of CI.
- omp's extension dispatch is harness behaviour the shell tests cannot reach.
  Verify it once, by making a real commit with no sentinel and watching it be
  refused.
- Worktree-parallel builds no longer collide on the plan path, but they still
  share the spec documents and any source file two features touch. A
  coordinator must serialize merges or resolve those conflicts.
- The merge is autonomous only where branch protection allows it:
  `required_approving_review_count=0`, and the agent's token can read the
  protection state. A repo that requires approving reviews, or an org plan
  without protection, stops the run at gate 7. That stop is the gate, not a bug
  — `--admin` is not the fix.
- A GAP that means the contract or the plan is wrong still stops the run. It is
  the one judgement no written condition replaces.
- `Closes #N` only auto-closes on the default branch. When `integration_branch`
  is not the default, gate 7 closes the issues explicitly; if the token lacks
  permission, the report must say which issues stayed open.
