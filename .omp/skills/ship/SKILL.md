---
name: ship
description: Four blind reviewers, then CI, then a PR for the human to merge. Gates 5, 6 and 7. Never merges.
hide: true
---

# /skill:ship — gates 5, 6 and 7

Review, wait for CI, open the PR. **You never merge.** Merging is gate 7 and it
belongs to the human, enforced by branch protection rather than by this file
being polite about it.

## Gate 5 — four reviewers, blind

Dispatch all four in **one `task` call**, as four items in `tasks[]`. Each is
read-only, each owns one axis, and each runs with `memory: false`, so they
cannot see each other or the implementer's notes.

| Agent | The question only it asks |
|---|---|
| `spec-reviewer` | does the diff satisfy every `AC-n` in `Requirements.md`? |
| `standards-reviewer` | does it follow this repo's written rules? |
| `security-reviewer` | can it be made to do something it should not? |
| `ponytail-reviewer` | what should be deleted? |

```json
{
  "context": "The current diff, docs/Requirements.md, docs/PLAN.md, .omp/RULES.md, .omp/project-profile.md, docs/SDLC.md, and CONTEXT.md.",
  "tasks": [
    { "agent": "spec-reviewer", "task": "Review the diff against every AC-n. Emit SPEC: PASS or SPEC: FAIL.", "solutionSpace": "One review: the requirements are fixed; find what is missing or wrong." },
    { "agent": "standards-reviewer", "task": "Review the diff against the repo's written rules. Emit STANDARDS: PASS or STANDARDS: FAIL.", "solutionSpace": "One review: the rules are written; find violations." },
    { "agent": "security-reviewer", "task": "Review the diff for exploitable defects. Emit SECURITY: PASS or SECURITY: FAIL.", "solutionSpace": "One review: the diff is fixed; find exploit paths." },
    { "agent": "ponytail-reviewer", "task": "Review the diff for what should be deleted. Emit PONYTAIL: PASS or PONYTAIL: N findings.", "solutionSpace": "One review: the diff is fixed; find unnecessary code." }
  ]
}
```

**Do not let them share findings.** If you pass one reviewer's output to
another, their agreement stops being evidence — you get one opinion reported
four times. Collect all four verdicts, then read them together.

Why four and not one: they search different spaces. Three look for what is
missing, one for what should not exist. A reviewer told to find gaps will
usually produce some even when the work is sound — which in practice means
added abstraction and defensive code. The ponytail reviewer is the counterweight
that keeps review from making the diff bigger every round.

**Acting on findings:** fix and re-validate what is a genuine defect. `SPEC:
FAIL` is the serious one — it means the contract was not met. For the rest, use
judgement: this is a review, not a gate. Record anything you choose not to fix,
with the reason, for the PR body.

## Gate 6 — CI

Before pushing, confirm the plan is honest:

```bash
bash .omp/hooks/session-start.sh --check
```

This verifies every ticked box in `docs/PLAN.md` has a commit naming its
`**T<n>**`. Ticking a box without doing the work is the cheapest way to look
finished, and nothing else would catch it. A failure here means either the work
is missing or a commit subject is wrong — fix it rather than proceeding.

CI runs the same commands as `layers.conf`, on a clean machine. That is the
whole point: your machine has warm caches, running containers, and a `.env`, any
of which can hide a failure.

CI is triggered by `pull_request`, not by a feature-branch push, so there is no
run to watch until a PR exists. Open it as a **draft** — a draft is not for
merge — then watch the run. Gate 7 fills the body and marks it ready.

```bash
BRANCH="$(git branch --show-current)"
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
git push -u origin "$BRANCH"
gh pr view --json number >/dev/null 2>&1 \
  || gh pr create --draft --base "${INTEGRATION_BRANCH:-main}" \
       --title "<feature>" --body "CI gate — body filled at gate 7."
gh pr checks --watch
```

If `gh pr checks` reports no checks yet, wait a few seconds and run it again:
the run is created just after the PR.

Do not mark the PR ready while CI is red or still running. Waiting is the gate;
marking ready early is the same as not having one.

If CI fails and the failure is not yours, say so plainly and with evidence.
Reproduce it on the integration branch before assuming either way.

## Gate 7 — fill the body, hand over

The draft PR from gate 6 is open against the integration branch from the
profile (`main` by default). Write the body below to a file, fill it, then mark
it ready:

```bash
gh pr edit --body-file /tmp/pr-body.md
gh pr view --json isDraft --jq '.isDraft' | grep -q true && gh pr ready
```

**The PR body is where the GAPs go.** A GAP that never reaches a human was never
enforced — this is the only place they become visible, and gate 7 is the only
gate that acts on them.

```markdown
Closes #<issue>

## What changed
<bullets>

## Verification
<each layer run, with its real exit code>

## GAP — human decision needed before merge
- [ ] <layer not applicable / source file with no test / integrity not verified>
      → propose: fix now · waive · split into a follow-up ticket

## Review findings not fixed
<finding, and why it was left>
```

The CI, layer, and review results each include a real exit code or a real
verdict line. A pass claim without one is not a claim.

Then **stop and hand over**:

- PR number and URL
- commits, files changed
- every GAP with a proposed disposition
- a one-line statement of what was verified, and by what

Ask explicitly: **"Merge, or hold?"**

## Rules

- **Never merge.** Not with `gh pr merge`, not on the web, not "since CI is
  green". Branch protection should refuse it; if it does not, the protection is
  misconfigured — say so rather than merging anyway.
- **Never force-push** a branch under review. Add commits.
- **Never close the issue yourself.** `Closes #N` does it on merge.
- **Never re-run CI hoping for green.** If it is flaky, that is a finding.
- **Do not pad the GAP list** to look careful, and do not empty it to look
  clean. It is the one artefact the human at gate 7 actually reads.
- **Archive the plan after merge, not before.** Once the human has merged, move
  `docs/PLAN.md` to `docs/plans/<feature>.md` in a small follow-up commit, so
  the next feature starts from an empty plan. `/skill:plan` will refuse to
  overwrite a completed plan and offer to archive it for you.
