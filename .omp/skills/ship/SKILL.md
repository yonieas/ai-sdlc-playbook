---
name: ship
description: Four blind reviewers, CI, then merge and deploy. Gates 5, 6 and 7. Merges when the definition of ready holds.
hide: true
---

# /skill:ship — gates 5, 6 and 7

Review, wait for CI, open the PR, then merge and deploy when the definition of
ready in `.omp/project-profile.md` holds. Gate 7 is now yours; branch protection
is what stops a merge that does not meet the conditions.

## Gate 5 — four reviewers, blind

Dispatch all four in **one `task` call**, as four items in `tasks[]`. Each is
read-only, each owns one axis, and each runs with `memory: false`, so they
cannot see each other or the implementer's notes.

| Agent | The question only it asks |
|---|---|
| `spec-reviewer` | does the diff satisfy every `AC-n` in this feature's `## <feature>` section of `Requirements.md`? |
| `standards-reviewer` | does it follow this repo's written rules? |
| `security-reviewer` | can it be made to do something it should not? |
| `ponytail-reviewer` | what should be deleted? |

```json
{
  "context": "The current diff, docs/Requirements.md, docs/plans/<slug>.md, .omp/RULES.md, .omp/project-profile.md, docs/SDLC.md, and CONTEXT.md.",
  "tasks": [
    { "agent": "spec-reviewer", "task": "Review the diff against every AC-n in the `<slug>` section of Requirements.md. Emit SPEC: PASS or SPEC: FAIL.", "solutionSpace": "One review: the requirements are fixed; find what is missing or wrong." },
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

A `SPEC: FAIL` or `SECURITY: FAIL` that cannot be fixed inside the frozen
contract is a **stop**: report it and do not merge.

## Gate 6 — CI

Before pushing, confirm the plan is honest:

```bash
bash .omp/hooks/session-start.sh --check
```

This verifies every ticked box in `docs/plans/<slug>.md` has a commit naming its
`**T<n>**`. Ticking a box without doing the work is the cheapest way to look
finished, and nothing else would catch it. A failure here means either the work
is missing or a commit subject is wrong — fix it rather than proceeding.

**Design, if this feature has UI.** Load the `create-design-md` skill and
reconcile `docs/DESIGN.md` against the built UI before the PR. Gate 1 wrote
intent; this pass fills it from real tokens. If the skill is not installed,
record that as a GAP rather than inventing tokens.

CI runs the lint, unit, integration, and build layers from `layers.conf`, on a
clean machine. That is the whole point: your machine has warm caches, running
containers, and a `.env`, any of which can hide a failure. The e2e and ui layers
stay local until CI starts the app — they are commented out in the generated
workflow, so a green CI does not cover them.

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
gh pr view --json number --jq .number > /tmp/pr-number
gh pr checks --watch
```

If `gh pr checks` reports no checks yet, wait a few seconds and run it again:
the run is created just after the PR.

**Install the required status check now, while its name is observable.** A
required context must match a check GitHub has actually seen; a guessed string
blocks every merge forever, which is why `/skill:init-project` leaves the
required-checks list empty. Once CI has run on this PR:

```bash
gh pr checks --json name --jq '.[].name'          # the real context string
gh api "repos/{owner}/{repo}/branches/$INTEGRATION_BRANCH/protection/required_status_checks" --jq '.contexts'
```

If `.contexts` is empty, add the name (skip if it already contains it):

```bash
gh api -X PATCH "repos/{owner}/{repo}/branches/$INTEGRATION_BRANCH/protection/required_status_checks" \
  -F "strict=true" -f "contexts[]=<the name printed above>"
```

After this, branch protection requires the check, not only the gate-7 chain.

Do not mark the PR ready while CI is red or still running. Waiting is the gate;
marking ready early is the same as not having one.

If CI fails and the failure is not yours, say so plainly and with evidence.
Reproduce it on the integration branch before assuming either way.

## Gate 7 — close GAPs, merge, deploy

The draft PR from gate 6 is open against the integration branch from the
profile (`main` by default). Gate 7 has three parts, in this order: close every
GAP, merge, then deploy or report CI-only.

### 1. Close every GAP

Each GAP gets exactly one disposition. "Waive" is not one — a GAP that is not
fixed must point at an issue.

| GAP | Disposition |
|---|---|
| fixable inside the frozen contract | fix it: implementer, validator, commit, push, wait for CI again |
| real, but out of scope | file an issue labeled `follow-up`, link it in the PR body |
| means the contract or the plan is wrong | **stop** and report — the one escalation after grilling |

If the `follow-up` label is missing, create it before filing:
`gh label create follow-up --force 2>/dev/null`.

Do not edit `docs/Requirements.md` to make a GAP disappear. That is the contract
changing under the code, and it is how this workflow rots.

### 2. Fill the body, mark ready, merge

Write the body to a file, fill it, mark the PR ready:

```bash
PR="$(cat /tmp/pr-number 2>/dev/null || gh pr view --json number --jq .number)"
printf '%s' "$PR" > /tmp/pr-number
gh pr edit "$PR" --body-file /tmp/pr-body.md
gh pr view "$PR" --json isDraft --jq '.isDraft' | grep -q true && gh pr ready "$PR"
```

**The PR body is where the GAPs stay visible after the merge.** A GAP that is
neither fixed nor filed is a decision nobody made.

```markdown
Closes #<feature>, closes #<T1>, closes #<T2>

## What changed
<bullets>

## Verification
<each layer run, with its real exit code>

## GAP — disposition
- [x] <gap> → fixed in <commit>
- [ ] <gap> → follow-up #<n>

## Review findings not fixed
<finding, and why it was left>
```

Then check the definition of ready and merge:

```bash
PR="$(cat /tmp/pr-number)"
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
bash .omp/hooks/session-start.sh --check \
  && gh pr checks "$PR" --watch \
  && gh pr view "$PR" --json statusCheckRollup \
       --jq '(.statusCheckRollup | length) > 0 and ([.statusCheckRollup[] | (.conclusion // .state)] | map(select(. != "SUCCESS" and . != "SKIPPED" and . != "NEUTRAL")) | length == 0)' \
       | grep -qx true \
  && gh pr merge "$PR" --squash --delete-branch
```

A non-zero from either guard must stop the merge. Branch protection may not yet
require the CI check (it is installed at the first PR, in gate 6), so this chain
is the gate — do not split it back into separate commands.

Plain `--watch`, no `--fail-fast`: that flag does not exist in gh 2.23, and a
usage error here is a non-zero that blocks every merge. The rollup guard is
explicit rather than trusting the exit code: an empty rollup (no checks yet)
must not read as green, and one non-success conclusion must refuse the merge.

If `gh pr merge` is refused, that is branch protection working — **stop and
report**. No `--admin`, no direct push to the integration branch, no merge with
red or pending checks.

Prove the merge landed rather than assume it:

```bash
PR="$(cat /tmp/pr-number)"
MERGE_SHA="$(gh pr view "$PR" --json mergeCommit --jq .mergeCommit.oid)"
gh pr view "$PR" --json state,mergedAt,mergeCommit
```

GitHub closes `Closes #N` only when the merge lands on the repository's **default
branch**. If `integration_branch` is different (for example `develop`), close the
linked issues explicitly, naming the merge commit:

```bash
PR="$(cat /tmp/pr-number)"
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
MERGE_SHA="$(gh pr view "$PR" --json mergeCommit --jq .mergeCommit.oid)"
DEFAULT_BRANCH="$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name)"
if [[ "$INTEGRATION_BRANCH" != "$DEFAULT_BRANCH" ]]; then
  for n in <feature> <T1> <T2>; do
    gh issue close "$n" --comment "Merged into $INTEGRATION_BRANCH in $MERGE_SHA"
  done
fi
```

### 3. Deploy, or CI only

Switch to the merged code before anything runs. After `--delete-branch` the
checkout is not guaranteed to be on the integration branch, and a deploy from the
wrong tree ships the wrong commit:

```bash
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
git switch "$INTEGRATION_BRANCH"
git pull --ff-only origin "$INTEGRATION_BRANCH"
DEPLOY_COMMAND="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get deploy_command)"
```

- `none` or empty → CI only. Report "CI green, no deploy configured".
- anything else → run it from the repo root, capture the real exit code, and
  report that. Do not retry, do not roll back, do not re-run CI. A failed
  deploy is a finding, not a reason to hide the merge.
- if the switch or pull fails, stop and report; do not deploy from an unknown
  tree.

### Report

Print: PR number and URL, merge commit, issues closed (and any that did not
close, with why), every GAP with its disposition, what each layer proved with
its exit code, and the deploy result. Do not ask "merge or hold?" — the
definition of ready already answered that.

## Rules

- **Merge only through the PR**, and only when all of these hold: `SPEC`,
  `STANDARDS`, and `SECURITY` PASS; ponytail findings acted on or recorded;
  `session-start.sh --check` passes; CI green on the PR; every GAP fixed or
  linked to a filed issue; branch protection allows it.
- **Never bypass protection.** No `--admin`, no direct push to the integration
  branch, no merge on red or pending checks. A refusal is the gate working.
- **Never force-push** a branch under review. Add commits.
- **Never close the issue yourself.** `Closes #N` does it on merge.
- **Never re-run CI hoping for green.** If it is flaky, that is a finding.
- **Do not pad the GAP list** to look careful, and do not empty it to look
  clean. It is the record of what the merge accepted.
- **The plan already lives at its final path.** `docs/plans/<slug>.md` is the
  record of that feature; there is no archive move. Do not delete it.
- **When the coordinator owns the merge (parallel mode), stop after gate 6**
  and report the draft PR — gate 7 belongs to the coordinator, because two
  workers merging at once race the single protected integration branch.
