# ai-sdlc-playbook

An agentic software-development workflow for **Oh My Pi** (omp): seven gates,
three of them yours, and the machinery that holds the other four while you are
away.

This repo is the **source** of that workflow. It is not a project you run the
pipeline in. To use it, copy it into the project repo you want the pipeline to
run in; the files land at that project's root. Process and rationale:
**`docs/SDLC.md`** — read that first.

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

**Drive the copy from the directory, not from a hand-maintained file list, and
never copy `.git`.** The exclude keeps the target project's history. An explicit
list is how `.github/` went missing once: it was never named, so `ci.yml` never
arrived and gate 6 had nothing to run. A list has to be updated every time the
playbook grows a file, and the failure is silent until CI is expected to exist.

Launch omp from the project root. Native `.omp/` discovery is cwd-only — it does
not walk up from a subdirectory — so a session started in `web/` will not see
`.omp/RULES.md`, the agents, the skills, or the hook extension.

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

Three fields matter more than the rest:

| Field | Why |
|---|---|
| `test_globs` | gate 4's revert check cannot tell a test from a source file without it, and silently stops verifying test integrity |
| `commit_attribution` | `none` = no AI trailer. The agent's own default is the opposite, so silence here produces the wrong commit |
| `integration_branch` | `main` is the default; PRs target this |

Then it fills `scripts/verify/layers.conf` from your stack. **Every layer needs a
real command** — a layer left empty is skipped, and a skipped layer becomes a
GAP that blocks your merge.

It then asks permission — one action at a time — to create or reuse the GitHub
repo and protect the integration branch. Approve each. **Read what it reports
about branch protection.** If protection did not apply (plan limitation, missing
token scope), say so and fix it: it is the only machine enforcement behind
gate 7.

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
launched omp from the repo root (native `.omp/` discovery is cwd-only) and that
`.omp/hooks/pre/workflow.ts` is present. Nothing else in the workflow is
machine-enforced until you fix that, and there will be no error message to tell
you.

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

### 1. Grill the requirement — you

```
/skill:grilling
/skill:domain-modeling
```

The interview. Expect this to take most of your time on the feature; that is the
point, not an overhead. It ends with the domain terms pinned down and recorded.

`grilling` asks the questions; `domain-modeling` keeps `CONTEXT.md` honest. If
either is missing, `/skill:init-project` will say so before you start.

### 2. `/skill:plan` — gates 1 and 2

Writes `docs/Requirements.md`: every criterion as
`AC-n: WHEN … THE SYSTEM SHALL …` with a `verify:` line, plus the **non-goals**
that fence the scope. Then it designs: architecture conventions, the API and
data contracts, and a checklist of subtasks, each declaring its `AC-n`s, its
blocking edges, and the layers it must pass.

**Then it stops and asks you to review the plan.** This is the last cheap
moment. Read the subtask list and the non-goals. Add, cut, reorder — say so
now.

### 3. `/skill:build` — gates 3 and 4, autonomous

Leave it alone. Per subtask it dispatches a fresh-context `implementer` task
agent, then an independent read-only `validator`, and commits only on
`VERDICT: PASS`. It ticks the plan checkbox in the same commit, so `git log` and
the checklist cannot disagree.

You will see it commit. That is expected — commits are local, reversible, and
not yet pushed.

**If it stops and says a subtask failed three times, that is not a bug.** Three
consecutive failures means the subtask is not understood, so the answer is the
plan, not another attempt. It will hand you the evidence and ask you to
re-decide. Go back to step 2.

**If your session dies**, just run `/skill:build` again. There is no state file
— it reads the first unticked checkbox and resumes. If the tree is dirty it will
ask whether to continue or discard, rather than guessing.

### 4. `/skill:ship` — gates 5, 6 and 7

Four reviewers run in parallel in one `task` call, blind to each other: spec,
standards, security, ponytail. Then it opens a draft PR so CI can run on a clean
machine, waits for green, fills the body, and marks it ready.

**It never merges.** Read the PR body — specifically the **GAP** list, which is
the only place the things gate 4 could not verify become visible. Each gap has a
proposed disposition: fix now, waive, or split into a follow-up.

Then you merge.

---

## When something goes wrong

| Symptom | What it means |
|---|---|
| a commit is refused | the validator did not PASS, or the code changed after it ran. Re-run gate 4 — do not look for a way past the extension |
| `/skill:plan` is not a command | `skills.enableSkillCommands` is off, or omp was started outside the repo root. `.omp/config.yml` sets it per project |
| a subtask fails 3× | the plan or the contract is wrong. Back to `/skill:plan` |
| `/skill:build` sees a dirty tree | a previous session died mid-subtask. It will ask; it will not discard work |
| CI is red, and you think it is not your change | reproduce it on the integration branch first, then report with evidence |
| a GAP blocks merge | that is the gate working. Fix it, waive it explicitly, or ticket it |
| `--check` says a ticked task has no commit | the work is missing, or the commit subject lacks `**T<n>**`. Do not untick it to make the check pass |
| `/skill:ship` says branch protection is missing | gate 7 has no machine enforcement. Fix it before merging anything |

---

## What is in here

```text
.github/
  workflows/ci.yml       generated from layers.conf; gate 6 runs it in a project
  workflows/playbook.yml runs scripts/test.sh in this source repo

.omp/
  RULES.md               invariants + pointers, sticky; carried on every request
  config.yml             project settings (skill commands)
  project-profile.md     the stack seam — commands, ports, globs, conventions
  skills/                init-project · plan · build · ship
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
  verify/run.sh          prints PASS/FAIL + exit code in <=5 lines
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

The four workflow skills carry `hide: true`, so they stay out of the model's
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
