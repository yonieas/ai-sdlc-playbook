---
name: plan
description: Turn an idea into a contract, an architecture, and a checklist of subtasks. Gate 1 and gate 2 of the workflow. Ends at a human review of the plan.
hide: true
---

# /skill:plan — gates 1 and 2

Turns an idea into three things: a written contract, an architecture, and a
checklist of subtasks. Ends by **stopping** and asking the human to review.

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

Read the current branch and the integration branch first:

```bash
git branch --show-current
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
```

- On the integration branch (`main` by default): a new plan starts here.
- On `feat/<slug>`: this is a resumed plan, not a new one. The plan path must be
  `docs/plans/<slug>.md`. If the feature you are about to plan has a different
  slug, stop and ask — do not write a new plan onto another feature's branch.
- On any other branch: stop. Work belongs on `feat/<slug>`.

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

**One plan per feature branch, path derived from the branch.** Branch
`feat/<slug>` reads `docs/plans/<slug>.md`; the `session_start` handler derives
it, so no session ever guesses which file is current. Two worktrees on two
features add two different files, so parallel builds do not fight over one
`PLAN.md`.

`<slug>` is the feature name lowercased with spaces replaced by hyphens. On the
integration branch, step 8 creates `feat/<slug>`. On an existing `feat/<slug>`
branch, that branch's slug is the only path you may write.

**If `docs/plans/<slug>.md` already exists**, read it first:

- fully ticked → its feature shipped. Do not overwrite it — it is the record.
  Tell the user to choose a new feature slug and start a new plan
- partly ticked → a feature is in flight. Do not start a second plan for the
  same slug. Tell the user, and offer to finish it (`/skill:build`) or abandon
  it explicitly

Use this shape exactly. The workflow's `session_start` handler parses it —
counts `- [x]` against `- [ ]`, names the next task, and warns about a dirty
tree — so a creative format means a session starts blind.

```markdown
# <feature>

Contract: docs/Requirements.md
Branch: feat/<slug>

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

### 8. Create the feature branch

Nothing is committed on the integration branch, so the branch has to exist before
`/skill:build` starts. Create it here — the plan file is the only uncommitted
change, and `git switch -c` carries it onto the new branch unchanged.

```bash
git switch -c "feat/<slug>"
```

The branch and the plan path must agree: `feat/<slug>` selects
`docs/plans/<slug>.md`. **Idempotent:** if step 1 found you already on the
feature branch for this plan, do nothing. If you are on a *different* feature
branch, step 1 must have stopped you before any plan file was written — that is
a resumed session, not a new plan.

The convention is written in `docs/SDLC.md`, which is the source
`standards-reviewer` cites at gate 5. A convention that only exists as a habit
gives the reviewer nothing to quote, and it will invent one instead.

## Then STOP

Print the plan — subtasks, AC coverage, what you cut and why, dependency edges —
and hand it to the human.

Do not begin implementing. This is gate 2's review point, and the last place a
wrong plan is still cheap: rejecting six lines of plan costs two minutes;
rejecting five finished subtasks costs the whole feature.

Ask directly: **"Does this plan match what you want built? Anything to add or
cut before I start?"**
