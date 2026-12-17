---
name: ship
description: Four blind reviewers, CI, then merge into the release branch (or the integration branch when no release branch is set). Gates 5, 6 and 7. Merges when the definition of ready holds.
hide: true
---

# /skill:ship — gates 5, 6 and 7

Review, wait for CI, open the PR, then merge when the definition of ready in
`.omp/project-profile.md` holds. Gate 7 is now yours; branch protection is what
stops a merge that does not meet the conditions.

The PR targets `release_branch` when the profile sets one, otherwise
`integration_branch`. With a release branch, gate 7 ends at that merge and does
not deploy: `/skill:release` promotes the release branch to the integration
branch and deploys, and only when the human commands it.

## Gate 5 — four reviewers, blind

Dispatch all four in **one `task` call**, as four items in `tasks[]`. Each owns
one axis and has no `edit` or `write` tools: its `bash` is for inspecting the
repo, not editing. Each runs with `memory: false`, so they cannot see each
other or the implementer's notes.

| Agent | The question only it asks |
|---|---|
| `spec-reviewer` | does the diff satisfy every `AC-n` in this feature's `## <slug>` section of `Requirements.md`? |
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
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
BASE="${RELEASE_BRANCH:-${INTEGRATION_BRANCH:-main}}"
git push -u origin "$BRANCH"
PR="$(gh pr list --head "$BRANCH" --base "$BASE" --state open \
      --json number,isCrossRepository \
      --jq '[.[] | select(.isCrossRepository == false)][0].number // ""' 2>/dev/null || true)"
if [[ -z "$PR" ]]; then
  gh pr create --draft --base "$BASE" \
    --title "<feature>" --body "CI gate — body filled at gate 7."
  PR="$(gh pr list --head "$BRANCH" --base "$BASE" --state open \
        --json number,isCrossRepository \
        --jq '[.[] | select(.isCrossRepository == false)][0].number // ""')"
fi
# A same-named branch in a fork is not this PR, and the merge must land in the
# base branch. Refuse anything else rather than adopt it.
[[ "$(gh pr view "$PR" --json baseRefName --jq .baseRefName)" == "$BASE" ]] \
  && [[ "$(gh pr view "$PR" --json isCrossRepository --jq .isCrossRepository)" == "false" ]] \
  || { echo "open PR is not $BRANCH → $BASE — refusing"; exit 1; }
gh pr checks "$PR" --watch
```

The PR is looked up from the branch and base every time, open and same-repo;
there is no `/tmp/pr-number`, because that path is machine-global, so parallel
worktrees overwrite each other's number and a worker can merge someone else's
PR.

If `gh pr checks` reports no checks yet, wait a few seconds and run it again:
the run is created just after the PR.

**Install the required status check now, while its name is observable.** A
required context must match a check GitHub has actually seen; a guessed string
blocks every merge forever, which is why `/skill:init-project` leaves the
required-checks list empty. Once CI has run on this PR:

```bash
gh pr view --json statusCheckRollup \
  --jq '[.statusCheckRollup[] | (.name // .context) | select(test("(^|/) *verify$"))] | unique'   # verify, or CI / verify
for B in "$BASE" "$INTEGRATION_BRANCH"; do
  [[ -n "$B" ]] || continue
  gh api "repos/{owner}/{repo}/branches/$B/protection" --jq '.required_status_checks.contexts // []'
done
```

If a branch's list is empty, add the name to it. While
`required_status_checks` is `null`, GitHub has no sub-resource to update: both
`PUT` and `PATCH` on `/protection/required_status_checks` return 404. Only the
full protection `PUT` turns it on, so send the four fields again (the values
`/skill:init-project` set):

```bash
CTX="<the verify name printed above>"
BODY="$(jq -cn --arg c "$CTX" '{enforce_admins:true,required_pull_request_reviews:{required_approving_review_count:0},required_status_checks:{strict:true,contexts:[$c]},restrictions:null}')"
for B in "$BASE" "$INTEGRATION_BRANCH"; do
  [[ -n "$B" ]] || continue
  gh api -X PUT "repos/{owner}/{repo}/branches/$B/protection" --input - <<<"$BODY"
done
```

Pick `verify`, not `changes`: `changes` only detects paths and always passes. A
`verify` skipped for a docs/playbook-only change reports success, so it still
satisfies branch protection.

Both branches need the check: feature PRs are tested against the release branch,
and the promotion PR is tested against the integration branch. After this,
branch protection requires the check, not only the gate-7 chain.

Do not mark the PR ready while CI is red or still running. Waiting is the gate;
marking ready early is the same as not having one.

If CI fails and the failure is not yours, say so plainly and with evidence.
Reproduce it on the PR's base branch before assuming either way.

## Gate 7 — close GAPs, merge

The draft PR from gate 6 is open against the base branch: `release_branch` when
the profile sets one, otherwise `integration_branch` (`main` by default). Gate 7
has three parts, in this order: close every GAP, merge, then deploy or report
CI-only — and with a release branch, "CI-only" is the outcome: deployment is the
promotion's job.

### 1. Close every GAP

Each GAP gets exactly one disposition. "Waive" is not one — a GAP that is not
fixed must point at an issue.

The plan's `## Notes` carries the durable `GAPs:` block written at gate 4; the
PR body is a copy of it.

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

Write the body to a file from the template below.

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

Then run **one block** — fill the body, mark ready, merge, prove, close. One
block, because `PR` is captured before the merge: after `--delete-branch` gh
switches to the base branch and deletes the local head, so re-deriving `PR`
afterwards queries the wrong branch.

```bash
BRANCH="${PR_BRANCH:-$(git branch --show-current)}"
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
BASE="${RELEASE_BRANCH:-$INTEGRATION_BRANCH}"
PR="$(gh pr list --head "$BRANCH" --base "$BASE" --state open \
      --json number,isCrossRepository \
      --jq '[.[] | select(.isCrossRepository == false)][0].number // ""')"
[[ "$(gh pr view "$PR" --json baseRefName --jq .baseRefName)" == "$BASE" ]] \
  && [[ "$(gh pr view "$PR" --json isCrossRepository --jq .isCrossRepository)" == "false" ]] \
  || { echo "PR is not $BRANCH → $BASE — refusing to merge"; exit 1; }

# gh 2.23's `pr edit` can fail on a projectCards GraphQL error; REST PATCH works.
gh pr edit "$PR" --body-file /tmp/pr-body.md \
  || gh api -X PATCH "repos/{owner}/{repo}/pulls/$PR" -F "body=@/tmp/pr-body.md" \
  || { echo "PR body not set — refusing to merge"; exit 1; }
gh pr view "$PR" --json isDraft --jq '.isDraft' | grep -q true && gh pr ready "$PR"

bash .omp/hooks/session-start.sh --check \
  && gh pr checks "$PR" --watch \
  && gh pr view "$PR" --json statusCheckRollup \
       --jq '(.statusCheckRollup | length) > 0 and ([.statusCheckRollup[] | (.conclusion // .state)] | map(select(. != "SUCCESS" and . != "SKIPPED" and . != "NEUTRAL")) | length == 0)' \
       | grep -qx true \
  || { echo "definition of ready not met — refusing to merge"; exit 1; }

# In a linked worktree the head branch is held by another checkout, so gh can
# exit non-zero after the merge landed. Treat that as cleanup only: fatal
# unless the PR is actually MERGED.
if ! gh pr merge "$PR" --squash --delete-branch; then
  STATE="$(gh pr view "$PR" --json state --jq .state)"
  [[ "$STATE" == "MERGED" ]] || { echo "merge failed (state $STATE) — stopping"; exit 1; }
fi
gh pr view "$PR" --json state,mergedAt,mergeCommit

# GitHub closes `Closes #N` only on the default branch. Elsewhere, close here.
DEFAULT_BRANCH="$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name)"
if [[ "$BASE" != "$DEFAULT_BRANCH" ]] \
   && [[ "$(gh pr view "$PR" --json state --jq .state)" == "MERGED" ]]; then
  MERGE_SHA="$(gh pr view "$PR" --json mergeCommit --jq .mergeCommit.oid)"
  for n in <feature> <T1> <T2>; do
    gh issue close "$n" --comment "Merged into $BASE in $MERGE_SHA"
  done
fi
```

The close loop runs only when the PR is `MERGED`, so a refused merge closes
nothing.

A non-zero from either guard must stop the merge. Branch protection may not yet
require the CI check (it is installed at the first PR, in gate 6), so this chain
is the gate — do not split it back into separate commands.

Plain `--watch`, no `--fail-fast`: that flag does not exist in gh 2.23, and a
usage error here is a non-zero that blocks every merge. The rollup guard is
explicit rather than trusting the exit code: an empty rollup (no checks yet)
must not read as green, and one non-success conclusion must refuse the merge.

If the block stopped with `merge failed (state OPEN)`, that is branch protection
working — **stop and report**. No `--admin`, no direct push to the integration
or release branch, no merge with red or pending checks.

### 3. Deploy — only when there is no release branch

With `RELEASE_BRANCH` non-empty, stop here. Report that the work is merged into
`$RELEASE_BRANCH`, not deployed, and that `/skill:release` promotes the branch
to `$INTEGRATION_BRANCH` and deploys — when the human commands it. Do not switch,
pull, or deploy from this gate.

Without a release branch, switch to the merged code before anything runs. After
`--delete-branch` the checkout is not guaranteed to be on the integration
branch, and a deploy from the wrong tree ships the wrong commit:

```bash
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
[[ -z "$RELEASE_BRANCH" ]] || {
  echo "merged into $RELEASE_BRANCH; deploy happens at promotion (/skill:release)"
  exit 0
}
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
  linked to a filed issue; branch protection allows it. The PR base is
  `release_branch` when set, and the merge lands there.
- **Do not deploy after merging into a release branch.** Deployment belongs to
  `/skill:release`, and only after the human authorizes the promotion.
- **Never bypass protection.** No `--admin`, no direct push to the integration
  or release branch, no merge on red or pending checks. A refusal is the gate
  working.
- **Never force-push** a branch under review. Add commits.
- **Never close an issue by hand.** `Closes #N` does it on merge — with one
  exception, the explicit close block above, for a PR base that is not the
  default branch.
- **Never re-run CI hoping for green.** If it is flaky, that is a finding.
- **Do not pad the GAP list** to look careful, and do not empty it to look
  clean. It is the record of what the merge accepted.
- **The plan already lives at its final path.** `docs/plans/<slug>.md` is the
  record of that feature; there is no archive move. Do not delete it.
- **When the coordinator owns the merge (parallel mode), stop after gate 6**
  and report the draft PR — gate 7 belongs to the coordinator, because two
  workers merging at once race the single protected base branch.

## Gotchas
