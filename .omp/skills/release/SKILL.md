---
name: release
description: Promote the release branch to the integration branch and deploy. The one merge that waits for an explicit human command.
hide: true
---

# /skill:release — release branch → integration branch → deploy

`/skill:ship` merges features into `release_branch` and stops. This skill runs
the second merge, and it is the only step that deploys when a release branch is
configured. It is not part of `/skill:feature`: the merge into the integration
branch is the one step that waits for you.

## Preconditions

- `release_branch` is set in `.omp/project-profile.md`. If it is empty, this repo
  is main-only: `/skill:ship` merges into `integration_branch` and deploys
  itself. Say so and stop.
- the working tree is clean
- `gh auth status` succeeds
- **the human commanded the promotion.** Merging into the integration branch and
  deploying are destructive actions (`.omp/RULES.md`). If the invocation does not
  explicitly say to merge the release, open the PR, report its URL, and stop:
  "Promotion PR #N is green. Tell me to merge it, or merge it yourself." A
  question is not an authorization.

## 1. Read the two branches

```bash
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
[[ -n "$RELEASE_BRANCH" ]] || { echo "release_branch is empty — main-only; nothing to promote"; exit 0; }
git fetch origin "$INTEGRATION_BRANCH" "$RELEASE_BRANCH"
```

Fail closed if either ref is missing from `origin`. A release branch that is not
on the remote is not a promotion source.

## 2. Is there anything to promote?

```bash
COUNT="$(git rev-list --count "origin/$INTEGRATION_BRANCH..origin/$RELEASE_BRANCH")"
[[ "$COUNT" -gt 0 ]] || {
  echo "nothing to promote — $RELEASE_BRANCH has no commits beyond $INTEGRATION_BRANCH"
  exit 0
}
```

## 3. Open the promotion PR — idempotent

Look the **open** PR up by head branch first, so a rerun reuses it instead of
opening a second one. Do not use `gh pr view "$RELEASE_BRANCH"`: that resolves the
previous merged promotion PR too, and the second promotion would reuse a closed
PR.

```bash
PR="$(gh pr list --head "$RELEASE_BRANCH" --base "$INTEGRATION_BRANCH" --state open \
      --json number,isCrossRepository \
      --jq '[.[] | select(.isCrossRepository == false)][0].number // ""' 2>/dev/null || true)"
if [[ -z "$PR" ]]; then
  LOG="$(mktemp)"; BODY="$(mktemp)"
  git log --oneline "origin/$INTEGRATION_BRANCH..origin/$RELEASE_BRANCH" > "$LOG"
  { printf '# Release %s → %s\n\n## Commits\n\n```\n' "$RELEASE_BRANCH" "$INTEGRATION_BRANCH"
    cat "$LOG"
    printf '```\n\nEvery commit arrived through a reviewed feature PR; those PR bodies\ncarry the verification and GAP dispositions.\n'
  } > "$BODY"
  gh pr create --base "$INTEGRATION_BRANCH" --head "$RELEASE_BRANCH" \
    --title "release: $RELEASE_BRANCH → $INTEGRATION_BRANCH" \
    --body-file "$BODY"
  PR="$(gh pr list --head "$RELEASE_BRANCH" --base "$INTEGRATION_BRANCH" --state open \
        --json number,isCrossRepository \
        --jq '[.[] | select(.isCrossRepository == false)][0].number // ""')"
fi

# The PR must describe the branch we are about to merge, from this repo. A
# same-named branch pushed to a fork is not the release.
REMOTE_TIP="$(git rev-parse "origin/$RELEASE_BRANCH")"
read -r HEAD_OID PR_BASE CROSS < <(gh pr view "$PR" \
  --json headRefOid,baseRefName,isCrossRepository \
  --jq '[.headRefOid, .baseRefName, (.isCrossRepository | tostring)] | @tsv')
[[ "$HEAD_OID" == "$REMOTE_TIP" && "$PR_BASE" == "$INTEGRATION_BRANCH" && "$CROSS" == false ]] \
  || { echo "promotion PR does not match origin/$RELEASE_BRANCH → $INTEGRATION_BRANCH — refusing"; exit 1; }
```

## 4. CI

`gh pr checks --watch` alone is not enough: a PR with no checks exits without a
red verdict, and an empty rollup must not read as green. Use ship's guard:

```bash
gh pr checks "$PR" --watch
gh pr view "$PR" --json statusCheckRollup \
  --jq '(.statusCheckRollup | length) > 0 and ([.statusCheckRollup[] | (.conclusion // .state)] | map(select(. != "SUCCESS" and . != "SKIPPED" and . != "NEUTRAL")) | length == 0)' \
  | grep -qx true \
  || { echo "no green CI on the promotion PR — refusing to merge"; exit 1; }
```

Do not merge on pending or red checks. If the failure is outside the diff,
reproduce it on `$INTEGRATION_BRANCH` and report — the promotion waits.

## 5. Merge — only with the human's command

```bash
gh pr merge "$PR" --merge
STATE="$(gh pr view "$PR" --json state --jq .state)"
[[ "$STATE" == "MERGED" ]] || { echo "promotion did not land (state $STATE) — stopping"; exit 1; }
MERGE_SHA="$(gh pr view "$PR" --json mergeCommit --jq .mergeCommit.oid)"
gh pr view "$PR" --json state,mergedAt,mergeCommit
```

Keep `MERGE_SHA`: step 6 deploys exactly that commit. Do **not** pass
`--delete-branch`: the release branch is the current release line and stays.
If the repo forbids merge commits, one `--squash` retry is allowed; if that also
fails, stop and report. No `--admin`.

## 6. Deploy

The deploy is part of the authorized promotion. Switch to the merged code first:

```bash
git switch "$INTEGRATION_BRANCH"
git pull --ff-only origin "$INTEGRATION_BRANCH"
[[ "$(git rev-parse HEAD)" == "$MERGE_SHA" ]] \
  || { echo "integration branch moved past the promoted merge — refusing to deploy"; exit 1; }
DEPLOY_COMMAND="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get deploy_command)"
```

- `none` or empty → CI only. Report "promoted, no deploy configured".
- anything else → run it from the repo root, capture the real exit code, and
  report it. Do not retry, roll back, or re-run CI. A failed deploy is a finding,
  not a reason to hide the merge.
- if the switch or pull fails, stop and report; do not deploy from an unknown
  tree.

## 7. Report the kept release branch

The release branch stays: it is the current release line, and features keep
landing on it for the next promotion. Deleting it would leave `release_branch`
pointing at nothing and stop `/skill:plan`, so there is no delete step.

A new version line is manual, from your own terminal, and the order is the whole
trick — the new branch is cut before the profile names it:

```bash
git fetch origin
git switch -c "release/<next-semver>" "origin/$INTEGRATION_BRANCH"
git push -u origin "release/<next-semver>"
git switch -c "chore/release-<next-semver>" "origin/release/<next-semver>"
# edit .omp/project-profile.md:  release_branch: release/<next-semver>
git add .omp/project-profile.md
git commit -m "chore(release): start <next-semver>"
git push -u origin "chore/release-<next-semver>"
gh pr create --base "release/<next-semver>" --fill
```

The commit is made from the human's terminal, like the adoption commit, because
the agent's commit gate requires a validator verdict and this one-line change has
no subtask. Merge the PR when CI is green; the profile change reaches the
integration branch at the next promotion.

Protect the new branch with the same call `/skill:init-project` used, and add the
required status-check context there once CI has seen it. A release branch without
protection is a direct-push hole in the flow. Report the commands above and the
protection step; do not run them unasked.

## Report

Promotion PR number and URL, merge commit, deploy exit code or CI-only, and the
next version-line command. State that the release branch was kept.

## Rules

- **The human's command is the authorization.** An empty invocation opens the PR
  and stops. Do not treat the release PR being green as permission.
- **Never bypass protection.** No `--admin`, no direct push to either branch, no
  merge on red or pending checks.
- **One release at a time.** Do not run this while a feature PR is open against
  the same release branch; that merge would land after the promotion and silently
  belong to the next one.

## Gotchas
