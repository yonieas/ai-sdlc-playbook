---
name: feature
description: One entry point after grilling — plan, file issues, build, review, merge into the release branch (or the integration branch when none is set). Runs gates 2-7 without a human checkpoint; promotion and deploy are separate.
hide: true
---

# /skill:feature — everything after the interview

Use this command when the interview is done. The human explains the feature once,
at gate 1, and this command carries the work to a merge.

## Preconditions

- `docs/Requirements.md` exists. If it does not, stop and tell the user to run:

  ```
  /skill:grilling
  /skill:domain-modeling
  ```

  Then run `/skill:feature` again. Do not interview them yourself; those two
  skills are the interview engine, and a second interviewer would drift from
  them.
- The working tree is clean, apart from an untracked `docs/plans/<slug>.md` left
  by a resumed plan or the plan gate, or a known mid-subtask state that
  `/skill:build` asks about.

## Run the gates in order

Read each file and follow it. Do not skip a gate and do not summarize one into
the next.

Start this command in a fresh session after the gate 1 interview when possible:
the contract is on disk, and the interview context is not needed here. Context
caps from `.omp/config.yml` apply automatically (150k main, 100k task
subagents). For a fresh build scheduler, ask `/skill:plan` to stop after the
plan — tell it the build session is budgeted — then start a fresh session for
`/skill:build`: the plan is the position, and the remaining gates need no human.
For an older adopter whose config lacks the caps, start sessions with
`omp --config .omp/context-budget.yml`.

1. `.omp/skills/plan/SKILL.md` — gates 1-2: contract, ambiguity gate,
   architecture, GitHub issues, checklist, branch.
2. `.omp/skills/build/SKILL.md` — gates 3-4: implement, validate, commit, per
   subtask.
3. `.omp/skills/ship/SKILL.md` — gates 5-7: four reviews, CI, merge into the
   release branch (or the integration branch when no release branch is set).

With `release_branch` set, this command ends at that merge: no deploy. The
release branch is promoted to the integration branch by `/skill:release`, and
only when you command it. That is the one merge the pipeline does not decide for
you.

`plan` and `build` are resumable: a partly ticked plan continues at the first
box that is neither ticked nor deferred, and issues are not filed twice.

## The only stops

Stop and report when one of these happens:

- the ambiguity gate lists unresolved questions — ask them, then continue after
  the answers
- a subtask fails three times — revise the plan, then resume; stop only if the
  contract is wrong
- a compaction summary appears in the build session — the budget is spent; finish
  the subtask, commit, report the position, and restart with `/skill:build`
- a review FAIL cannot be fixed inside the frozen contract
- CI is red for a reason outside the diff — reproduce it and report
- branch protection refuses the merge
- the deploy command exits non-zero (when no release branch is configured)

Every other decision is made by the gates. Do not ask "shall I proceed?" between
gates; that is the checkpoint this command removes.

## Report

One block at the end: feature, branch, PR, merge commit, issues closed, GAP
dispositions, layer results with exit codes, and where the work landed. With a
release branch, say that deployment waits for `/skill:release`.

## Gotchas
