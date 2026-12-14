---
name: build
description: Implement one subtask at a time from the plan checklist, each with a clean-context implementer and an independent validator. Gates 3 and 4. Commits only on a passing verdict.
hide: true
---

# /skill:build — gates 3 and 4

Implement the plan checklist, one subtask at a time, each validated before it is
committed.

## You are a scheduler, not a coder

**Do not write implementation code in this session.** Not one line. You dispatch
a `task` agent per subtask and a validator after it.

The reason is context, and it is measured: output quality degrades as a context
fills — not a cliff, a gradient. An orchestrator that also codes is carrying
every line it has written plus every verdict it has read, and it degrades
exactly where it matters most, at the last subtask. Task agents run in their own
context and hand back a short report, so your window stays a scheduler's window.

You hold only: the subtask list, the verdicts, and the GAP list.

## Context budget

**Stay under 20% of your window.** The budget is the reason this skill exists: a
session that fills up with contract text, diffs, or raw test output spends it
before the last subtask.

- **The contract is not yours to read.** `docs/Requirements.md` and
  `docs/Architecture.md` go to the implementer and the reviewers. Your plan
  lines carry the `AC-n` ids; hand those over instead of re-reading the
  criteria.
- **A compaction summary ends this session.** When one appears, you are past the
  budget: finish the current subtask, commit, and stop with the position. Rerun
  `/skill:build`; it resumes at the first box that is neither ticked nor
  deferred, and a fresh session costs only the system prompt.
- **The hard cap is opt-in.** `omp --config .omp/context-budget.yml` sets a 20%
  maintenance threshold with a smaller recent window. The two settings travel
  together: at 20% on a 128k window the default recent window leaves no room for
  the summary. The implementer and reviewer agents are exempted at 90%, so the
  cap lands on the scheduler, not on the work.

## Resume first

Before anything, work out where you are. There is no state file — the answer is
on disk.

1. Read `.omp/project-profile.md` and `.omp/RULES.md`
2. Read `docs/plans/<slug>.md` for the current `feat/<slug>` branch — **the
   first box that is neither ticked nor deferred is the position**. The path
   comes from the branch, so a worktree cannot read another feature's plan;
   never guess a plan file
3. `bash .omp/hooks/session-start.sh` — prints progress, the next task, and
   whether the tree is dirty. The `session_start` handler already ran it at
   session start, but re-run it if you have been working a while
4. **Which branch are you on?** `git branch --show-current` must not be
   `integration_branch` from the profile. Work committed there bypasses the PR
   and gate 7 entirely. If you are on it, stop and create the feature branch
   (`/skill:plan` step 9 does this) — do not commit and sort it out later. Also
   compare against the `Branch:` line in `docs/plans/<slug>.md`; if they disagree, say
   so rather than switching, because a plan from a different branch is a
   different feature
5. `git status` — is the tree dirty? An untracked `docs/plans/<slug>.md` on a
   fresh plan is expected, not dirt: the plan gate writes it and the first
   subtask commit carries it. Any other uncommitted change means a previous
   session died mid-subtask — report it and ask: continue it, or discard? Never
   discard work you were not asked to touch
6. If a PR is open, read its body for the GAP list. The plan's `## Notes`
   `GAPs:` block is the durable copy; when the two disagree, the plan is newer

Print the brief — feature, subtasks done, next subtask, open GAPs, dirty tree —
then continue. Starting a fresh session is normal and cheap; starting one
without reading the artefacts is how work gets redone.

## Per subtask

### 1. Dispatch the implementer

One task agent, **fresh context**, given the **whole stack** — not a one-line
brief. A subagent working from a summary will make reasonable implicit decisions
that quietly conflict with the plan; that is a documented failure mode, and the
fix is to hand it everything:

- `docs/Requirements.md` — the contract, with the `AC-n` this subtask covers
- `docs/Architecture.md` — conventions and seams
- `docs/DESIGN.md` — if the subtask touches UI
- **for a UI subtask, tell the implementer to load the `emil-design-eng` skill**
  — it carries the interaction and motion guidance, and it is worth far more
  while the component is being written than in review afterwards. If the skill
  is not installed, record that as a GAP rather than approximating the guidance
- `docs/plans/<slug>.md` — this subtask and its blocking edges
- `.omp/RULES.md` — invariants
- `CONTEXT.md` — domain vocabulary
- the contract files this subtask implements (`openapi.yaml`, schema)

Dispatch it by name with the `task` tool. **One subtask per spawn.** Do not ask
one agent for "the rest of the plan" — that recreates the context problem you
delegated to avoid.

```json
{
  "context": "Repo root and shared background: the contract, conventions, invariants, vocabulary, and the plan.",
  "tasks": [
    {
      "agent": "implementer",
      "task": "Implement T2 only. Read the files listed in context. ...",
      "solutionSpace": "One subtask: implement the slice as specified; design decisions are given by the plan."
    }
  ]
}
```

The agent definition is `.omp/agents/implementer.md`; omp discovers it from
`.omp/agents/` by name.

### 2. Dispatch the validator

Immediately after, dispatch `.omp/agents/validator.md` as `agent: "validator"`.
It has no `edit`/`write` tools, so it cannot fix what it finds, which is the
point; its `bash` is for running layers, not editing. Do not summarise the diff
for it or tell it what you think the answer is — hand it the subtask and let it
look.

```json
{
  "context": "The subtask, its AC-n, the layers it must pass, and the working tree it must inspect.",
  "tasks": [
    {
      "agent": "validator",
      "task": "Validate T2. Run the relevant layers, audit test integrity, and begin your final message with the verdict line: VERDICT: PASS or VERDICT: FAIL: <one line why>.",
      "solutionSpace": "One verdict: the diff is fixed; find whether it passes."
    }
  ]
}
```

Its `assistant_message` handler writes the commit token when a message begins
with `VERDICT: PASS`. That event is awaited before the task returns, so the
token is on disk before the orchestrator can commit.

### 3. Act on the verdict

**`VERDICT: PASS`**
- Tick the subtask's box in `docs/plans/<slug>.md`
- Append the validator's GAPs to the plan's `## Notes` under a `GAPs:` line in
  the same commit — a GAP that lives only in a validator report is lost when
  the session dies. Each GAP is a plain `- ` line, never a checkbox:
  `session-start.sh` counts top-level boxes as subtasks
- Commit — **include `**T<n>**` in the subject** (e.g.
  `feat(checkout): **T2** checkout form`). The id is what ties the commit to the
  plan, and `bash .omp/hooks/session-start.sh --check` verifies every ticked box
  has a matching commit. A tick with no commit is caught, not believed
- The tick goes in the same commit as the code, so one commit stays one logical
  change. The tick is a markdown change, so it does not invalidate the verdict
- Commit format: `<type>(<scope>): <subject>`, imperative, ≤72 chars. Body
  explains what and why. **Attribution follows `commit_attribution` in the
  profile** — if it is `none`, no AI trailer
- `git commit` will be refused unless the validator actually passed for the
  current diff. The workflow extension intercepts the `bash` tool and checks a
  hash written by the validator's session. If it is refused, the validator did
  not emit its verdict or the code changed after it ran. Re-run gate 4; do not
  look for a way around the hook. The gate denies any command that names `git`
  and could commit. Searches pass when the phrase is quoted (`grep -r "git
  commit"`) or when the `git` subcommand cannot commit (`git log --grep
  commit`); an unquoted mention is refused — quote it
- Move to the next unblocked subtask

**`VERDICT: FAIL`**
- Spawn a fresh implementer with the validator's findings
- **Count consecutive failures for the same subtask**
- At **3**, stop. Do not try a fourth time

### 4. At three failures, escalate — do not retry

Three consecutive failures on one subtask is not bad luck. It means the subtask
is not understood, and more attempts at gate 3 will not fix an error made at
gate 2.

Stop and report: the subtask, what each attempt tried, what the validator said
each time, and your read on whether the plan or the contract is wrong.

Routing back to gate 2 is the fix. Retrying is the thing that feels like
progress and is not. If the contract holds, revise the failing subtask line and
resume (plan step 7's revision branch). If the contract is wrong, stop — that is
gate 1.

## Rules

- **The contract is frozen during implementation.** If the code needs
  `Requirements.md` or `Architecture.md` changed, that is a gate-1 or gate-2
  problem — stop and escalate. Silently editing the contract to match the code
  is how a workflow like this rots.
- **Never invoke the validator's job yourself.** Do not run `run.sh` and decide
  the result is fine; that is the self-grading the separate validator exists to
  prevent.
- **Never bypass the commit gate.** The extension is not a git hook, so
  `--no-verify` does not skip it. No editing the sentinel, no committing through
  a tool the extension does not inspect. If the gate blocks you, it is telling
  you something true.
- **Never rewrite the plan checklist** to make progress look better. Tick a box
  when its subtask passed, never before.
- **Do not start `/skill:ship`** until every box is ticked, or carries
  `· deferred: #<issue>` at the end of its line, with that issue filed.

## When the checklist is done

Report: subtasks completed, GAPs read from the plan's `GAPs:` block (they travel
to the PR body), anything deferred. Then read `.omp/skills/ship/SKILL.md` and
start gate 5. Do not wait for the user: `/skill:ship` merges and deploys under
its own definition of ready.
