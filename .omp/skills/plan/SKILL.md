---
name: plan
description: Turn an idea into a contract, architecture, GitHub issues and a checklist. Gates 1 and 2. Continues to build once the contract is unambiguous.
hide: true
---

# /skill:plan — gates 1 and 2

Turns an idea into a written contract, an architecture, GitHub issues, and a
checklist of subtasks. Ends by continuing to `/skill:build`. The human review
that used to be here is replaced by the ambiguity gate below.

## Gate 1 — the contract (human-led)

If `docs/Requirements.md` does not exist yet, gate 1 has not happened. Tell the
user to run the interview first:

```
/skill:grilling
/skill:domain-modeling
```

`grilling` interrogates the requirement; `domain-modeling` records the terms as
they resolve. Do not interview them yourself — those two skills are the interview
engine, and a second, weaker interviewer in this file would drift from them. If
either skill is not available, say so and stop; `/skill:init-project` checks for
both.

When the interview is done, write **`docs/Requirements.md`**. This is the
contract every later gate reads, so it has rules:

- **One criterion per line**, in EARS form:
  `AC-1: WHEN <condition> THE SYSTEM SHALL <observable behaviour>`
  The sentence must be testable as written.
- **`verify:` on each** — how it will be exercised: a command, a URL, a UI flow.
  Without this, gate 4 has nothing to assert and invents its own standard.
- **A non-goals section. Mandatory.** No exceptions. Explicitly excluded scope is
  what stops gate 2 from quietly adding work, and it is what the ponytail
  reviewer checks against.
- **Number every criterion `AC-n`.** That number is the thread: it appears on the
  subtask in gate 2, in the validator's report, and in the spec review. Break it
  and spec review can only say "this looks odd", never "AC-3 is missing".

**Scope is decided here and nowhere else.** Gate 2 may not add scope; if it
finds the contract incomplete it returns here.

Also write, if the interview produced material for them: `docs/PRD.md` — the
problem and the shape of the solution.

### Ambiguity gate — the only stop left

The interview is done. This gate replaces the human plan review, so it must be
strict. Check all of these against `docs/Requirements.md`:

- every `AC-n` is testable as written and has a real `verify:` line
- at least one non-goal exists, and it excludes something plausible
- no two criteria contradict each other
- no criterion hides an unmade decision — framework, provider, auth model, data
  retention, error copy, limit values
- `CONTEXT.md` has no unresolved term the plan must use
- the repo has a remote and `gh auth status` succeeds, because step 8 files the
  issues

**All hold → continue.** Do not ask "shall I proceed?". The human answered at
grilling, and a second approval question is the checkpoint this design removes.

**Any fails → stop.** Ask a numbered list of only the unresolved points, with
your recommended answer for each. Do not invent an answer to a decision the
human did not make, and do not design around a gap.

### `docs/DESIGN.md` — intent now, evidence later

Write it in the schema `create-design-md` expects (`version` / `name` /
`description` frontmatter, then canonical token groups), so it never has to be
rewritten. But fill it with **intent**: the visual direction, the palette you
are aiming at, the typographic choices — not tokens harvested from code that
does not exist yet.

`create-design-md` **cannot run at gate 1.** Both of its modes need evidence
that already exists — repository mode needs source, URL mode needs a rendered
page — and at gate 1 there is neither. It runs at gate 6, against the built UI,
where it fills the document from real tokens and reconciles it with what you
intended. Getting the schema right now is what makes that pass a fill-in
instead of a rewrite.

If the project has no UI, skip this file.

## Gate 2 — architecture and subtasks (agent-led)

### 1. Check the branch before writing anything

Read the current branch, the integration branch, and the release branch first:

```bash
git branch --show-current
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
```

- On the integration branch (`main` by default) or the release branch: a new
  plan starts here, and step 9 cuts the change branch from the base branch.
- On `feat/<slug>`, `fix/<slug>`, or `chore/<slug>`: the plan path is
  `docs/plans/<slug>.md`. If that file exists it is a resumed plan; if it does
  not, write it (a small chore may be cut by hand). If a plan for a different
  feature exists on this branch, stop and ask — do not write a new plan onto
  another feature's branch.
- On any other branch: stop. Work belongs on `feat|fix|chore/<slug>`.

Do this before the checklist is written, so a wrong branch never receives a
plan file.

### 2. Read the contract

`docs/Requirements.md` in full, plus `CONTEXT.md` for vocabulary, `.omp/RULES.md`
for invariants, and any relevant ADRs. Use the domain's words, not new ones.

### 3. Challenge scope before designing — the ponytail gate

For each thing the requirements imply building, walk the ladder and stop at the
first rung that holds:

1. does it need to exist at all · 2. is it already in this repo (search) ·
3. does the stdlib do it · 4. does the platform do it · 5. does an installed
dependency do it · 6. can it be one line · 7. only then, write it

Record what you cut and why. A subtask is easiest to delete before it exists.

### 4. Check every library against current docs

**If the plan touches a library, or adds a dependency, look it up.** Do not
design against remembered APIs; that is how a plan ends up confident and wrong.

Use the `find-docs` skill if it resolves. If the project has a Context7 MCP
server configured, its tools are an acceptable second source. If neither is
available, say so and stop: do not design against remembered APIs.

**If this plan adds a dependency to `package.json` / `requirements.txt` / etc.,
the lookup is mandatory and its result must appear in your report.** An added
dependency with no lookup is an unverified guess about an API.

### 5. Write the contracts

Per `docs/Requirements.md`'s `verify:` lines and the conventions you set here,
write the feature's contracts **before** the code that must satisfy them:

- `openapi.yaml` (or equivalent) for the API surface
- the schema / migration for the data model

Agreed conventions — naming, error shape, pagination, auth — go in
`docs/Architecture.md` so each subtask writes a consistent contract rather than
inventing one.

A contract written first is a spec that code is checked against. One written
afterwards is a description of whatever got built.

### 6. Cut subtasks as vertical slices

Each subtask is a **tracer bullet**: a thin cut that goes end to end — its
contract, its backend, its UI, its test. Not "the database layer", then "the API
layer" — those cannot be verified alone.

Each subtask declares:

- **`id`** — `T1`, `T2`, …
- **ACs satisfied** — the `AC-n` numbers it covers
- **blocking edges** — which subtasks must land first
- **seam** — where it is tested. Prefer an existing seam; the fewer across the
  codebase the better
- **layers** — which verification layers apply

### 7. Write the checklist — `docs/plans/<slug>.md`

**One plan per change branch, path derived from the branch.** A
`feat|fix|chore/<slug>` branch reads `docs/plans/<slug>.md`; the `session_start`
handler derives it, so no session ever guesses which file is current. Two
worktrees on two features add two different files, so parallel builds do not
fight over one `PLAN.md`.

`<slug>` is the name lowercased with spaces replaced by hyphens, after the
`feat/`, `fix/`, or `chore/` prefix. On the integration or release branch, step
9 creates the change branch. On an existing change branch, that branch's slug is
the only path you may write.

**If `docs/plans/<slug>.md` already exists**, read it first:

- fully ticked → its feature shipped. Do not overwrite it — it is the record.
  Tell the user to choose a new feature slug and start a new plan
- partly ticked → a feature is in flight. Do not start a second plan for the
  same slug, refile its issues, or rewrite the checklist. Continue to
  `/skill:build`, which resumes at the first box that is neither ticked nor
  deferred
- partly ticked **after a three-failure stop** → the plan is what failed, not
  the attempt. Revise the failing subtask line (slice, seam, layers, blocking
  edges) and any contract mismatch the failures exposed, then continue to
  `/skill:build`. If the contract itself is wrong, stop: that is gate 1

Use this shape exactly. The workflow's `session_start` handler parses it —
counts `- [x]` against `- [ ]`, names the next task, and warns about a dirty
tree — so a creative format means a session starts blind.

```markdown
# <feature>

Contract: docs/Requirements.md
Branch: <type>/<slug>

- [ ] **T1** <slice> — AC-1, AC-2 · blocked by: — · layers: lint, unit, integration
- [ ] **T2** <slice> — AC-3 · blocked by: T1 · layers: lint, unit, e2e

## Notes

Anything a fresh session needs that the task lines cannot carry.
```

Rules the parser depends on:

- **One task per top-level `- [ ]` line.** Nested boxes are ignored on purpose,
  so you may use them inside a task for detail.
- **The `**Tn**` id is the commit anchor** — `/skill:build` includes it in the
  commit subject, and `bash .omp/hooks/session-start.sh --check` verifies every
  ticked id exists in `git log`. A tick without a commit is caught rather than
  believed.
- **Line 1 is `# <feature>`** — the handler prints it as the feature name.

### 8. File the GitHub issues

The issues are the tracker's copy of the plan. `docs/plans/<slug>.md` stays the
source of truth — do not move the checklist into an issue.

Create two levels:

- **one feature issue** — title `<feature>`; body: the full `AC-n` list,
  `Contract: docs/Requirements.md`, `Plan: docs/plans/<slug>.md`, the subtask
  lines, and the non-goals
- **one issue per subtask** — title `T<n>: <slice>`; body: its `AC-n`, its
  `verify:` lines, `blocked by`, `layers`, and `Plan: docs/plans/<slug>.md`.
  Label it `ready-for-agent`.

Create with `gh issue create --title "<title>" --body-file <file>`, and add
`--label ready-for-agent` on subtask issues. If the label is missing, create it
first: `gh label create ready-for-agent --force 2>/dev/null`.

**Idempotent — list before create.** A resumed plan must not file a second copy
of every issue:

```bash
gh issue list --state all --search 'T1: <slice> in:title' --json number,title
```

Reuse an exact title match. If `gh` is not authenticated or the repo has no
remote, stop and report — `/skill:init-project` should have fixed that.

Record the numbers in the plan's `## Notes` section, never on the task lines
(the parser reads those):

```text
Feature issue: #12
Sub-issues: T1 #13, T2 #14
```

Gate 7 writes `Closes #12, closes #13, closes #14` into the PR body, and closes
them explicitly when the PR base is not the default branch (a release branch, or
an `integration_branch` such as `develop`). Do not close or edit them by hand.

### 9. Create the change branch

Nothing is committed on the integration or release branch, so the branch has to
exist before `/skill:build` starts. Create it here — the plan file is the only
uncommitted change, and `git switch -c` carries it onto the new branch unchanged.

Pick the type: `feat` for a new capability, `fix` for a defect, `chore` for
maintenance or tooling. The prefix is what `standards-reviewer` cites, and the
plan header must carry the same one; when unsure, ask.

The base is the release branch when set, otherwise the integration branch. A
release branch the profile names but the remote does not have is a **stop**, not
a place to guess — cut it first, from your own terminal:

```bash
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
BASE="${RELEASE_BRANCH:-$INTEGRATION_BRANCH}"
git fetch origin "$BASE"
git rev-parse --verify --quiet "origin/$BASE^{commit}" >/dev/null \
  || { echo "origin/$BASE does not resolve — stop, and report the block below"; exit 1; }
git switch -c "<type>/<slug>" "origin/$BASE"
```

If `origin/$RELEASE_BRANCH` does not resolve, stop and report:

```text
release_branch 'release/1.0.0' is not on origin. Cut it from main, or set
release_branch empty:
  git switch -c 'release/1.0.0' 'origin/main' && git push -u origin 'release/1.0.0'
```

That is the human's command, not yours: report it and stop.

The branch and the plan path must agree: `<type>/<slug>` selects
`docs/plans/<slug>.md`. **Idempotent:** if step 1 found you already on the
change branch for this plan, do nothing. If you are on a *different* change
branch, step 1 must have stopped you before any plan file was written — that is
a resumed session, not a new plan.

The convention is written in `docs/SDLC.md`, which is the source
`standards-reviewer` cites at gate 5. A convention that only exists as a habit
gives the reviewer nothing to quote, and it will invent one instead.

## Then continue — no review stop

Print one short block: subtasks, AC coverage, what you cut and why, dependency
edges, and the issue numbers from step 8.

Then read `.omp/skills/build/SKILL.md` and start gate 3. Do not ask for approval
of the plan. The ambiguity gate is where a wrong plan is caught now; a second
human checkpoint here is the cost this workflow removes.

`.omp/config.yml` applies context caps to every session automatically (150k
main, 100k task subagents). If the prompt asks for a fresh build scheduler (for
example, "the build session is budgeted"), stop here instead: report the plan
path and subtasks. The next session runs `/skill:build`; the plan is the
position. The overlay `.omp/context-budget.yml` supplies the same caps for an
older adopter whose project config lacks the block.

If this is a resumed feature (step 7), skip the printing and continue to
`/skill:build`.

## Gotchas
