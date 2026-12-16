# SDLC — how work moves through this repo

The process. Seven gates, one of them yours. Skills run it; this file explains
*why* it is shaped this way, so the next person can change it on purpose instead
of by accident.

## The shape

```
 1  Requirements      you     grill the idea → contract (AC + non-goals)
 2  Architecture      agent   ambiguity gate, contracts, issues, checklist
 3  Implement         agent   one subtask, fresh context, test-first     ┐
 4  Validate          agent   independent, cannot edit, real exit codes   │ loop
    commit                        pass → commit · fail → back to 3       ┘
 5  Review            agent   four blind reviewers, in parallel
 6  CI                agent   same commands, clean machine
 7  Merge             agent   GAPs closed, PR merged into the release branch
```

`/skill:feature` runs gates 2–7 as one command. `/skill:plan`, `/skill:build`,
and `/skill:ship` remain runnable on their own. `/skill:init-project` runs once
per repo.

Promotion is the one step outside the seven: `/skill:release` merges the release
branch into the integration branch and deploys, and only when you command it.
With `release_branch` empty, gate 7 merges straight into the integration branch
and deploys, as before.

## omp layout

Four directories carry the workflow:

- `.omp/RULES.md` — the sticky rules. omp carries it on every request, in every
  session *including every subagent*, so the invariants and pointers live here.
  There is no `CLAUDE.md`: a second context file would either duplicate it or be
  absent from the sessions that need it.
- `.omp/agents/*.md` — task agent definitions. `/skill:build` and `/skill:ship`
  dispatch them by name with the `task` tool; omp discovers them from
  `.omp/agents/`.
- `.omp/skills/*/SKILL.md` — the seven workflow skills, of which `/skill:parallel`
  is optional and herdr-only, plus the optional setup helper
  `/skill:adopt-skill` for vendoring stack-reference skills. It is not a gate.
  `hide: true` keeps them out of the model's skill catalog while leaving
  `/skill:<name>` reachable, which is the omp equivalent of a user-invoked-only
  command.
- `.omp/hooks/pre/workflow.ts` — the event bridge. It maps `session_start`,
  `tool_call`, and `assistant_message` onto the shell scripts beside it, which
  keep the logic and the tests.

`.omp/project-profile.md` is the stack seam every skill reads.

## The one human gate, and the stops that replace the others

**Gate 1 — requirements.** Not delegatable. This is where the contract is
decided, and everything downstream is checked against it. An agent that
interviews itself agrees with its own assumptions. Start `/skill:feature` in a
fresh session after the interview when possible: the contract is already on
disk, and the interview context is not needed for gates 2–7.

**The ambiguity gate** replaces the plan review at gate 2. Before designing, the
agent checks the contract for testability, contradictions, missing non-goals, and
decisions the interview did not make. It proceeds only when every check holds;
otherwise it stops with a numbered list of questions. That is the second and last
design decision a human makes.

**The feature merge is machine-gated, not human-gated.** The conditions live in
*Definition of ready* in `.omp/project-profile.md`, and `/skill:ship` checks
them: four verdicts, CI green, no unticked box unless deferred to a filed issue,
every GAP fixed or filed, branch protection allows it. The agent does not waive a
GAP; it fixes it or files it.

**Promotion is human-authorized.** With a release branch set, gate 7 merges into
that branch and stops; `/skill:release` merges the release into the integration
branch and deploys only on an explicit command. That is not a design gate — the
work is already reviewed and merged — it is the destructive-action confirmation
the rules require. With `release_branch` empty, merge and deploy stay fully
machine-gated.

Gates 3–7 are autonomous on purpose. They are mechanical, they are long, and
pausing inside them buys very little. The feature merge is reversible; the
promotion that puts a release into the integration branch and deploys is not.
That is why promotion is the one merge that waits for an explicit human command.
Every other merge condition is written down and checked by machine rather than
left to a review that happens once.

What replaced the human plan review: the ambiguity gate, four blind reviewers,
and an independent validator. What replaced the human merge review: the
definition of ready, branch protection, and the GAP dispositions. The trade is
deliberate — the human's judgement at gates 2 and 7 becomes written conditions,
and a run that cannot meet a condition stops instead of guessing.

## The contract

`docs/Requirements.md` is the spine. Every criterion is one line:

```
AC-1: WHEN <condition> THE SYSTEM SHALL <observable behaviour>
      verify: <command, URL, or UI flow>
```

EARS form, because the sentence is testable as written; and `verify:` because an
agent handed a criterion with no way to exercise it will invent its own standard.

**Non-goals are mandatory.** They are what stops gate 2 from quietly adding
scope, and what the ponytail reviewer checks against.

**Scope is decided at gate 1 and nowhere else.** Gate 2 may not add scope; if it
finds the contract incomplete it goes back.

**`AC-n` is the thread.** It appears on the subtask, in the validator's report,
and in the spec review. The spec reviewer anchors to `Requirements.md`, not to
the plan — so a plan that quietly drops a criterion is caught rather than
blessed.

**With parallel fan-out the spine holds one `## <slug>` section per feature.**
AC numbers stay globally unique and append-only across sections, and the spec
review is scoped to the section of the feature under review. One file keeps the
thread resolvable — plan line, validator, spec review, and `Closes` all name the
same `AC-n` — and a reviewer confined to its section cannot misread another
feature's criteria as a gap in its own. A section named by a review that does
not exist is a spec failure, not an empty scope, so a mis-scoped review cannot
pass vacuously.

## GitHub issues

`/skill:plan` files them after the checklist exists, before the branch:

- one **feature issue** — the contract link, the subtask list, the non-goals
- one **subtask issue** per `T<n>`, labeled `ready-for-agent`
- **follow-up issues** — created at gate 7 for a GAP that is real but out of
  scope, so the merge is not blocked by work nobody planned

Creation is idempotent: an exact title match is reused, so a resumed plan never
files a second copy. The numbers go in the plan's `## Notes`, and gate 7 writes
`Closes #N` into the PR body. GitHub only auto-closes on the repository's default
branch, so when the PR base is not that branch — a release branch, or an
`integration_branch` such as `develop` — gate 7 closes the issues explicitly.
The plan file stays the source of truth; the issues are its tracker copy.

## Conventions the reviewers cite

`standards-reviewer` at gate 5 enforces these against a **written** source rather
than its own taste — a finding without a cited rule is opinion, and that reviewer
exists to be the non-opinionated one. So the rules live here.

**Commit format.** `<type>(<scope>): <subject>` — imperative, lower-case, no
trailing period, at most 72 characters. One commit per subtask; the subject
carries `**T<n>**`, which is what `session-start.sh --check` matches a tick
against. Attribution follows `commit_attribution` in the profile.

**Branch naming.** `feat/<slug>`, `fix/<slug>`, or `chore/<slug>` — `feat` for a
new capability, `fix` for a defect, `chore` for maintenance or tooling. `<slug>`
is the name lowercased with spaces replaced by hyphens, after the prefix, and it
selects `docs/plans/<slug>.md` whatever the type. `/skill:plan` cuts the branch
from `release_branch` when one is configured, otherwise from
`integration_branch`, at the end of gate 2.

Nothing is committed on the integration branch or the release branch: branch
protection refuses a direct push, and `session-start.sh --check` refuses to
verify a plan while you are standing on either. The two mechanisms are separate
on purpose — the first stops the push, the second stops the work earlier, where
it is cheaper to fix.

## Release branches

`/skill:ship` merges a feature into the branch its PR targets. When
`release_branch` is set in the profile, that is the release branch, and the
feature does not deploy. Promotion is a second merge:

- `/skill:release` opens `release_branch` → `integration_branch`, waits for CI,
  and merges only when the invocation explicitly commands it, or after you say
  yes. A question is not an authorization.
- It then deploys from the integration branch. This is the only deploy point
  when a release branch is configured.
- The release branch is **kept** at promotion: it is the current release line,
  and features keep landing on it. Deleting it would leave `release_branch`
  pointing at nothing and stop `/skill:plan`, so there is no delete step.
- Starting a new version line is manual, from your own terminal: cut
  `release/<next>` from the integration branch, then change `release_branch` on a
  chore branch based on the new branch. The profile change reaches the
  integration branch at the next promotion.

Why: work accumulates in a release branch that can be exercised as a whole, and
the irreversible step — what production runs — gets one explicit human decision.
The cost is one more merge per release; the benefit is that `/skill:ship` needs
no new human gate inside a feature.

`session-start.sh --check` measures a feature's commits from `release_branch`
when it is set. Measured from the integration branch instead, a previous
feature's `**T1**` — already merged into the release — would satisfy this
feature's tick for free, which is exactly the bug the scoping exists to prevent.

## Why the validator is separate, and cannot edit

An agent that writes code and then grades it grades it generously. A validator
subagent runs in its own context, sees only the diff and the criteria, and has
tools `read`, `grep`, `glob`, `bash` and no `edit`/`write`: its `bash` runs
layers and reads the repo, not edits. So it **cannot fix what it judges**. That
is not tidiness; it is what makes "independent" a fact rather than a claim.

It is also the reason you can leave gates 3–6 alone.

What it checks, cheapest first:

| | Layer | Blocks |
|---|---|---|
| L0 | lint / format / typecheck | commit |
| L1 | unit tests | commit |
| L2 | integration, real database | commit |
| L3 | build | commit |
| L4 | e2e, real browser | commit |
| L5 | rendered UI — contrast, overflow, console | commit |

L4 runs the **test runner** (`playwright test`), not omp's browser tools. Two
different jobs: the runner is headless, deterministic, and has a suite exit code
— which is what a gate needs. The browser tools are what the *implementer* uses
to poke at a live flow while working: element refs, snapshots, console,
requests. Neither replaces the other.

L5 overlaps the browser tools on purpose. It is kept because they do not compute
contrast ratios or detect horizontal overflow — the two things a rendered page
gets wrong that no other layer can see.

Plus two checks tests cannot do for themselves:

**Revert check.** New tests are re-run with the source change reverted. They must
**fail**. A test that passes without the implementation asserts nothing, and it
was the only evidence the subtask worked. This is a narrow, machine-checkable
form of mutation testing, and it exists because agents do weaken tests. METR
measured frontier models monkey-patching evaluators or otherwise scoring by
subterfuge in **39 of 128 RE-Bench runs (30.4%)**, and found that telling them
not to barely helped: an explicit "please do not reward hack" instruction moved
o3 from 80% to 70% of runs on one task.
<https://metr.org/blog/2025-06-05-recent-reward-hacking/>

**Test inspection.** For *modified* tests — weakened assertions, new skips,
widened mocks. The revert check cannot see these, because reverting source still
fails a weak test.

## Two verdicts, because there are two gates

A layer that applies to the diff but does not exist in the repo, or a changed
source file no test references, is a **GAP**.

- **GAP does not block the commit.** The loop has to stay fast, and a module
  cannot have tests before it exists.
- **GAP blocks the merge.** It is written into the PR body, where gate 7 reads
  it. At merge, each one is fixed or filed as a `follow-up` issue; a GAP that is
  neither is a decision nobody made.

There is no coverage percentage. It was removed deliberately: a target forces
tests for one-liners and constants to hit a number, and is gameable. "This
changed source has no test" is not.

## Machine enforcement — the part that is not prose

Five things must hold when nobody is watching. Each is a mechanism, not a rule.

**Progress.** The `session_start` handler runs `session-start.sh`, which prints
how far the plan has got, names the next task, and warns when the tree is dirty
— so a session that starts with no human present still knows where it is.
`session-start.sh --check` is the integrity half: every ticked box must have a
commit naming its `**T<n>**`, which is what stops "tick the box and move on"
from looking like progress.

**Commit gate.** The workflow extension's `assistant_message` handler, matched
to the `validator` task agent, writes a token recording the hash of the
validated diff. Its `tool_call` handler refuses the `bash` call when the
command could commit — it names `git` and a commit indicator (`commit`,
`--amend`, `-m`, `-F`) — unless the token matches the current diff. The test is
containment, not a command-position match: wrappers such as `env -S "git
commit"`, `sh -c`, `xargs`, `sudo -u`, `nice -n`, `timeout` and `stdbuf` can
consume a commit as an option value, so no wrapper list is complete. Two
fail-closed allowances keep reading commands usable: a `git` subcommand that
cannot commit (`log`, `diff`, `status`, `grep`, …) passes, as does a mention
that lives only inside quotes in a simple reader command (`grep -r "git
commit"`, `echo "git commit"`). An unrecognised shape is refused. It uses
`assistant_message`, not `agent_end`: agent-core invokes the event subscriber
fire-and-forget, so an `agent_end` write can land after the task returns and the
orchestrator is already committing. The validator's verdict must be the first
line of its final message — one rule, enforced by the sentinel script.
Consequences:

- the validator cannot be skipped
- a verdict cannot be reused after the code changes under it
- it self-clears: once committed, the diff is empty, so the next subtask needs
  its own verdict. No cleanup, no stale state.

The shell gate denies with exit code 2; the extension turns any non-zero into
`{ block: true }`. omp makes a `tool_call` handler's error or timeout a block
too, so a hung gate is shut, not open. That is why the gate does no network or
test work; it hashes a diff and exits.

**Destructive-command gate.** `destructive-gate.sh` runs beside the commit gate
on every `bash` tool call. It refuses best-effort matches for direct destructive
commands: force-push, recursive forced `rm` (`-r`/`-R` with `-f`),
`docker compose down -v`, and destructive SQL through recognized DB clients
(`DROP`/`TRUNCATE`/`DELETE FROM`, ignoring SQL comments). It has no
authorization token — these are actions a human runs in their own terminal.
Commands the workflow pre-authorizes pass by construction: the non-force
`git push` calls, `gh pr merge` (with `--delete-branch`), `gh issue close`, and
`gh label create ... --force` used by `/skill:init-project`, `/skill:plan`, and
`/skill:ship`. Branch deletion via `git push origin --delete` is deliberately
outside it: a text matcher cannot tell a merged change branch from an arbitrary
delete.
`deploy_command` is not guaranteed to be inspected: the skills may run it
through a variable, and a literal run that matches a blocked shape is refused.
The gate is a best-effort shell text guard, not a sandbox — a command assembled
at run time, an unrecognized option spelling, or an unrecognized DB client can
evade it, same boundary as the commit gate.

**Branch protection.** The integration branch — and the release branch when one
is configured — refuses direct pushes, and the required status check is
installed at the first PR on each, the only moment its name is observable. Before
then protection requires no check, and gate 7's command chain is the gate. It is
what makes the autonomous merge safe: `/skill:ship` cannot push to the
integration branch, and a PR that does not meet the conditions is refused.
`/skill:init-project` applies it and then **verifies it applied**, because a
silent failure here leaves the merge gate propped up by nothing.

**Verification wrapper.** Every layer runs through `scripts/verify/run.sh`,
never the raw tool. Raw output is written for a terminal: one measured case ran
3,683 tests in 24s but cost 224s of agent time, with two "failures" that were
misread output. The wrapper prints `PASS`/`FAIL`, one summary line, and the real
exit code in at most four lines on a pass (fifteen on a failure).

A pass claim without a real exit code is cosplay. Here the wrapper prints it, so
the rule enforces itself.

## Context and memory

The orchestrator **does not write code**. It spawns an implementer per subtask
and receives short reports, so its context stays a scheduler's context.

Why: output quality degrades as a context fills — a gradient, not a cliff. An
orchestrator that also codes degrades exactly where mistakes cost most, at the
last subtask. Subagents have their own windows; Anthropic's guidance for
long-running agents is to spawn fresh contexts and pass back lightweight
references, and the Ralph technique treats the main context as a scheduler and
re-feeds the stack every loop.

**There is no memory file, no journal, no state JSON.** State is derived from
what is already on disk:

| Question | Answered by |
|---|---|
| what is done | `git log` — one commit per subtask, naming `**T<n>**` and its `AC-n` |
| what is next | the first box neither ticked nor deferred in `docs/plans/<slug>.md` |
| what is open | the plan's `## Notes` `GAPs:` block — the PR body carries a copy |
| how to build/run | `.omp/project-profile.md` |
| what the words mean | `CONTEXT.md` |
| why we chose this | `docs/adr/` |

The plan file is a checklist, ticked in the same commit as its subtask. It is
plan *and* progress in one artefact, so they cannot disagree — and a session
that dies mid-subtask is resumable, because the first box that is neither ticked
nor deferred is the position.

**One plan per change branch, path derived from the branch:** a
`feat|fix|chore/<slug>` branch reads `docs/plans/<slug>.md`. A session still
never has to work out which plan file is current, and two worktrees on two
features add different files instead of colliding on one path. The plan stays at
that path after merge; there is no archive move. `/skill:plan` refuses to
overwrite an existing plan.

Parallel worktrees can still collide on the shared intent documents —
`docs/Requirements.md`, `docs/Architecture.md`, `docs/DESIGN.md`, `CONTEXT.md`,
`docs/adr/`, `.omp/project-profile.md`, and any source file both features touch.
The plan path removes the structural conflict, not every conflict. A coordinator
must still serialize merges or resolve those files by hand.

Three mechanisms make the plan hard to lie about:

| Mechanism | Catches |
|---|---|
| `session_start` handler | a session starting with no idea where it is; prints progress, next task, dirty tree |
| commit subject carries `**T<n>**` | a tick with no corresponding commit |
| `session-start.sh --check` | the same, on demand — `/skill:ship` runs it before pushing |

**Where a lesson goes.** Next to the thing it is about: a build detail into the
profile, a domain term into `CONTEXT.md`, a decision into an ADR, a trap into a
comment in the code or test that explains it, and a repeatable skill or agent
failure into that file's `## Gotchas` section. A note in the same file as its
subject cannot go stale on its own. This is why there is no `AGENT.md`.

`docs/adr/` ships **empty on purpose**. It is where *this project* records why
it chose X over Y; the playbook's own reasoning lives in this file, next to the
mechanism it explains. Seeding it with invented decisions would be worse than
leaving it bare — an ADR that describes a choice nobody made gets believed.

`.omp/RULES.md` is kept under ~50 lines. omp carries it on every request, in
every session *including every subagent*, so it is a context tax paid for the
whole pipeline; detail belongs in the file it is about.

## Parallel features (herdr)

Parallel features fan the same seven gates out; they do not fork the process, and
two workers can disagree about facts — cheap to prevent at freeze, costly at merge.

**The contract freezes first.** Every feature's contracts are written and merged
in a prep PR before any worker starts, and workers may not edit that shared
intent set. Otherwise the first feature to finish rewrites the global truth.

**The prep PR merges on CI green plus the validator PASS its commit gate already
required.** It runs no gate-5 reviewer fan-out and no gate-7 readiness check:
every AC names behaviour that is not implemented yet, so spec review would fail
it by construction, and there is no plan on that branch for
`session-start.sh --check` to verify. The human reviewed the contract at gate 1,
which is what gate 5 would otherwise do.

**One visible herdr worktree and omp session per feature, capped at three.** They
stay visible so a human can inspect progress without the agent's help. The cap is
a resource limit — one database, one set of ports, one CPU.

**Gates cannot cross-contaminate.** Each worktree has its own plan file and its
own commit-gate sentinel, so a ticked box in one feature is invisible to another.
Sharing either would let a worker pass a gate on evidence it did not produce.

**A worker stops at gate 6.** Gate 7 integrates into a single protected branch, so
it is serialized: the worker stops with a reviewed, green branch and the
coordinator merges. Parallel merges would race that protection.

**Disk is truth; herdr state only detects a dead or blocked pane.** What a worker
did is answered by its files and commits. Pane state cannot answer it, because
`idle` can hide a running job, so no worker is reaped on that signal alone.

**A stopped worker is parked, not a global halt.** One feature stopping at a
contract question leaves the others on their line; only the freeze is global. A
dependent feature is refused, not ordered — a worktree cannot see its plan.

## Documents

| Document | Written | Nature |
|---|---|---|
| `docs/Requirements.md` | gate 1 | contract — the spine |
| `docs/PRD.md`, `DESIGN.md`, `Architecture.md` | gate 1–2 | intent |
| `openapi.yaml`, schema, migrations | gate 2, per subtask | **executable** contract |
| `API.md`, `Database.md`, `User-Flow.md` | after merge, if wanted | rendered from the code |

Intent documents are point-in-time and are *allowed* to drift; they answer
*why*, not *what*, and Google's design-doc practice accepts exactly this. API,
schema, and flow are contracts, and a contract that is not enforced gets
violated — so they are executable, not prose.

`DESIGN.md` is the one intent document with a **scheduled reconciliation**.
Written at gate 1 in the schema `create-design-md` uses, then filled from real
tokens at gate 6 by that skill. Writing the intent in the extractor's own schema
up front is what lets the later pass be a fill-in rather than a rewrite — and
the skill genuinely cannot run at gate 1, since both of its modes require
evidence that does not exist yet.

## Deliberate departures

Three, all chosen, all reversible.

**Fewer human gates than the industry.** GitHub spec-kit gates every transition
and reviews each result before continuing; Kiro gates each phase. This workflow
gates once, at the requirement, and replaces the later checkpoints with written
conditions and stops. Given that the 50%-reliable task horizon for coding agents
is around an hour when that was measured, a gate 2→7 run is long enough that a
wrong plan is expensive by the time it is noticed.

That horizon is **a moving number, not a constant**: METR's March 2025 estimate
put the best model then (Claude 3.7 Sonnet) at ~1 hour, with a doubling time of
roughly 7 months, and the post itself now flags those figures as superseded.
Treat it as "long enough that a wrong plan costs the feature", and re-read the
current estimate rather than quoting this one
(<https://metr.org/blog/2025-03-19-measuring-ai-ability-to-complete-long-tasks/>).

If that bites, add a checkpoint at each subtask boundary in `/skill:build` — the plan
checklist already carries the state needed for it.

**The validator is an invention.** Independent review before acceptance is
documented recommended practice, but a *blocking, machine-enforced* validation
stage is not a pattern from the published toolkits. It is the part of this
design with the least external evidence, which is why the gate it depends on has
its own test.

**The agent merges its own PR.** The published toolkits stop at a human merge
review. This workflow replaces that review with an explicit, machine-checked
definition of ready, and keeps the human at the one place their judgement cannot
be reconstructed later: the requirement. The cost is real — a wrong merge is
paid for in production, not in a plan review — which is why the stop conditions
are listed in `/skill:feature` and why branch protection is not optional. With a
release branch, the autonomous merge only accumulates work in a branch that can
still be fixed; the irreversible promotion keeps an explicit human confirmation.

## Sources, and how far to trust them

The two METR figures above are **checked** — links included, numbers as
published. They are the load-bearing external evidence for the validator and for
the gate spacing.

These are **stated from memory and were not verified** when this file was
written. They are directionally right as far as the author knows, but before
anyone relies on one to justify a change, check it:

- GitHub spec-kit and AWS Kiro gating every transition (the *Deliberate
  departures* section depends on this)
- Anthropic's guidance for long-running agents on spawning fresh contexts
- the Ralph technique treating the main context as a scheduler
- Google's design-doc practice accepting that intent documents drift

An unverified citation is the same kind of claim as a pass without an exit code.
It is listed here rather than deleted so the next person can either check it or
stop leaning on it.

## Known boundaries

- The commit gate **fails open** outside a git repository: it cannot inspect a
  diff it cannot find. Asserted in `test_gate.sh` so it stays known.
- `run.sh` is a single point of failure — if it breaks, all six layers break.
  `run.sh --selftest` is therefore the first step of CI, before anything it
  gates.
- L4 needs a running app, and L4 and L5 need a browser. In CI they are wired but
  commented out rather than faked; integration (L2) does run, against a CI
  postgres service. A browser test that never opens a browser is worse than no
  browser test.
- The tests here cover the playbook's *mechanisms* (wrapper contract, commit
  gate, destructive gate, CI generation). That omp invokes the extension on
  `session_start`, `tool_call`, and `assistant_message` is harness behaviour
  these tests cannot reach — verify it once, by making a real commit with no
  token and watching it be refused.
- The commit gate matches the `bash` tool. A command assembled at run time (a
  variable holding `git commit`, `eval` of such a string, `$'\x67it'`) is not
  inspected; a literal `eval "git commit …"` is, by containment. The workflow's
  skills commit through `bash`.
  Mentions pass only in two shapes: a `git` subcommand that cannot commit
  (`git log --grep commit`, `git grep "git commit"`), or a quoted mention in a
  simple reader command (`grep -r "git commit" docs`, `echo "git commit"`). An
  unquoted mention is refused — quote the text. Do not widen the matcher,
  because every new exception reopens a wrapper hole.
- The destructive-command gate has the same `bash`-only, text-matching boundary.
  It does not block branch deletion (`git push origin --delete`), merges, or
  issue closes because the workflow pre-authorizes them. It recognizes a finite
  list of DB clients and option spellings. `deploy_command` may run through a
  variable, so its contents are not inspected when expanded that way; a literal
  run that matches a blocked shape is refused. Scripts are not inspected either:
  `bash scripts/verify/run.sh integration` passes without its contents being
  read.
- The autonomous merge needs branch protection that lets the PR author merge:
  `required_approving_review_count=0`. An org that requires approvals stops the
  run at gate 7 by design — `gh pr merge --admin` is not the workaround, because
  it would bypass the same protection the definition of ready relies on.
- The issue tracker is GitHub Issues only. There is no adapter for Jira, Linear,
  or a local tracker; adding one means changing `/skill:plan` step 8 and
  `/skill:ship` gate 7 together, because they share the `#N` thread.
- Promotion is human-authorized by design, so a release-first repo stops after
  the release merge. Removing that stop means merging to the integration branch
  without a human, which is the opposite of the rules.
