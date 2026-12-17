---
name: init-project
description: First-time setup for a repo using this workflow — fill the profile, protect the integration and release branches, create labels, generate CI. Run once per repo. Idempotent.
hide: true
---

# /skill:init-project

Once per repo. Takes a bare directory to a repo the pipeline can run in.

**Idempotent.** Check the mark before starting:

```bash
INITIALIZED="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get initialized)"
```

If `INITIALIZED` is `true`, setup was committed; ask before overwriting. If it is
`false` or empty, run the setup. Running this twice must not damage anything.

## Read first

- `.omp/project-profile.md` — the template to fill
- `scripts/verify/layers.conf` — the commands the profile indexes

## Steps

### 1. Fill the profile — line by line, out loud

Walk the user through `.omp/project-profile.md` field by field and confirm each.
Skip `initialized`: it is the setup state mark, not a field to confirm. The
shipped values are a **house default** (pnpm + Next.js in `web/` + FastAPI
in `api/` + Postgres). They are a starting point, not an assumption.

Do not skip this and do not batch it into one "ok?". Every field you leave
unconfirmed becomes a silent default, and a silent default is how a gate ends up
checking nothing.

Confirm explicitly, because the answer is not obvious and silence is wrong:

- `commit_attribution` — `none` means no AI trailer on commits. The agent's own
  default behaviour is the opposite, so this must be stated, not implied.
- `integration_branch` — `main` is the house default.
- `release_branch` — suggest `release/0.1.0`: `feat|fix|chore`
  branches merge into it first, and `/skill:release` promotes it to the
  integration branch and deploys, only on your command. Empty means main-only:
  `/skill:ship` deploys after every merge.
- `deploy_command` — `none` means CI only; with a release branch this runs at
  promotion; without one, after every merge.
- `test_globs` — **the revert check cannot run without it**. Without
  `test_globs`, gate 4 cannot tell a test from a source file and test
  integrity goes unverified.

Rewrite the `## What this repo is` paragraph in `.omp/RULES.md` — the copy you
start from describes the playbook, not this project. Every agent carries that
file on every request, so a wrong paragraph is a context tax paid for the whole
pipeline.

### 2. Check what the workflow needs

Check each item, then offer the install command — do not assume, and report what
was already there.

**omp skill commands.** The workflow's seven skills are invoked as
`/skill:feature`, `/skill:plan`, `/skill:build`, `/skill:ship`,
`/skill:release`, `/skill:init-project`, and `/skill:parallel`. `/skill:parallel`
is optional and only for repos that run herdr: it needs `HERDR_ENV=1` and the
global herdr skill, so a missing herdr is not an install failure. Check:

```bash
omp config get skills.enableSkillCommands   # must print true
```

`.omp/config.yml` sets it for this project. If the user's global settings
disable it and the project setting is not taking effect, say so before going
further — without it, `/skill:` is not a command surface and the workflow has no
entry point.

**The interview engine — two user-level skills.**

```bash
omp skill list --json | jq -r '.skills[].name' | grep -xE 'grilling|domain-modeling'
```

Gate 1 runs `/skill:grilling` and `/skill:domain-modeling`. They are **not
vendored** into this playbook: a copy would drift from the originals. If either
is missing, report which one and stop; install it for omp before continuing. The
workflow does not prescribe a registry package because these skills may come
from a user-level skill set rather than skills.omp.sh.

**The UI skills, project-scoped.**

```bash
omp skill list --json | jq -r '.skills[].name' | grep -xE 'create-design-md|emil-design-eng'
```

If missing:

```bash
npx skills add https://github.com/ibelick/ui-skills --skill create-design-md
npx skills add https://github.com/emilkowalski/skills --skill emil-design-eng
```

`npx skills add` writes to the project's `.claude/skills/`. omp discovers that
directory as a compatibility source (the `claude` provider, project roots only),
so the skills load as-is. If you prefer the native layout, move the installed
folders to `.omp/skills/` instead.

`create-design-md` reconciles `DESIGN.md` against the built UI at gate 6 — it
cannot run earlier, because both of its modes require evidence that does not
exist yet. `emil-design-eng` is handed to the implementer for UI subtasks.

**The browser tools.** The implementer uses omp's built-in browser tools to poke
at a live flow. Nothing to install for that. L4 and L5 need **test runners**,
which are a different job:

```bash
npx playwright --version            # L4: the project's Node test runner
python3 -c 'import playwright'      # L5: ui_audit.py imports the Python package
```

If either is missing, install it as a project dev dependency. `scripts/verify/ui_audit.py`
is Python, so `npx playwright` alone does not satisfy L5. In CI, L4 and L5 are
wired but commented out — do not turn them on until the workflow starts the app
and waits for it.

**GitHub CLI.**

```bash
gh auth status
command -v git python3 jq      # hooks, CI generator, and the checks above
```

Needed for the repo, branch protection, labels, and PRs.

### 3. Fill `layers.conf`

Every layer the repo can run gets a real command. Leave a layer without a
command only if the repo genuinely has none — `run.sh` fails an empty layer as
an unknown layer, and a missing layer becomes a GAP that blocks merge.

Verify the wrappers actually work before going further:

```bash
bash scripts/verify/run.sh --selftest
bash scripts/verify/run.sh lint
```

`--selftest` failing means the runner is broken; fix it before trusting any
layer result, because a broken gate looks exactly like a passing one.

**If `.github/workflows/ci.yml` already exists and lacks the `GENERATED by
scripts/verify/generate-ci.py` header, stop and ask before generating.** The
generator overwrites the file unconditionally, and `rsync --ignore-existing` did
not protect it — this step writes the file after the copy. Offer three choices:
rename the existing file (e.g. `ci.project.yml`), merge its steps into
`generate-ci.py`, or accept the overwrite. Say which one you did.

Then generate CI from the same `layers.conf`, so gate 6 runs the commands you
just verified rather than a second copy of them:

```bash
python3 scripts/verify/generate-ci.py
python3 scripts/verify/generate-ci.py --check
```

`--check` must print PASS. If it reports that `ci.yml` is out of date, you edited
the generated file instead of the generator — regenerate and use the result.

**If this project's stack is not pnpm + Node + Postgres**, the generated workflow
will not run here: its scaffold (install step, `.nvmrc`, the Postgres service) is
hardcoded in `generate-ci.py`. Edit that script, not `ci.yml` — the file is
overwritten on every run. Say plainly what you changed, so the next person knows
the workflow was adapted rather than generated.

Write `.nvmrc` from `runtime` in the profile, because `generate-ci.py` points
`setup-node` at it and a missing `.nvmrc` fails CI before any test runs:

```bash
# runtime: node22  ->  .nvmrc: 22
```

### 4. Commit the setup — from your own terminal

Once the profile, rules, layers, and CI are ready, set `initialized: true` in
`.omp/project-profile.md` so the setup commit carries the mark. Ask the user to
run this block. The commit gate refuses agent-run commits without a validator
verdict, and no subtask exists yet:

```bash
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"
git rev-parse --git-dir >/dev/null 2>&1 || git init -b "$INTEGRATION_BRANCH"
git add .omp/project-profile.md .omp/RULES.md scripts/verify/layers.conf \
        .github/workflows/ci.yml .nvmrc
git commit -m "chore: configure ai-sdlc-playbook"
```

Do not continue until those paths are clean. If the user cannot run it now, stop:
the first gate-3 commit would be refused, and the build would open on a dirty
tree. Reset `initialized` to `false` before you stop, so the next run does not
mistake the uncommitted mark for a finished setup.

### 5. Create the repo and protect the branch

**Ask permission before each of these.** They act outside the machine, and they
are not reversible by `git reset`. Do not batch them into one confirmation.

Read the branch name from the profile — do not assume `main`:

```bash
INTEGRATION_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get integration_branch)"
INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"

git rev-parse --git-dir >/dev/null 2>&1 || git init -b "$INTEGRATION_BRANCH"
git rev-parse --verify HEAD >/dev/null 2>&1 || {
  echo "No commit yet. Commit the adopted playbook from your terminal first (README step 2)."
  exit 1
}

# The adoption commit may be on `main` while the profile says another branch.
git show-ref --verify --quiet "refs/heads/$INTEGRATION_BRANCH" \
  || git switch -c "$INTEGRATION_BRANCH"

# An existing project already has a remote; do not create a second repo.
if git remote get-url origin >/dev/null 2>&1; then
  git push -u origin "$INTEGRATION_BRANCH"
else
  gh repo create <name> --private --source=. --remote=origin
  git push -u origin "$INTEGRATION_BRANCH"
fi
```

The push publishes the adoption commit from README step 2 and the setup commit
from step 4. The commit gate refuses an agent-run commit until a validator PASS
exists, which is why both are made from the user's terminal.

Create the release branch when the profile names one. Branch creation is not a
commit, so it is allowed before protection exists; the release branch starts at
the integration branch and is pushed once:

```bash
RELEASE_BRANCH="$(source .omp/hooks/lib/profile.sh; PROJECT_DIR="$PWD" profile_get release_branch)"
if [[ -n "$RELEASE_BRANCH" ]]; then
  git show-ref --verify --quiet "refs/heads/$RELEASE_BRANCH" \
    || git switch -c "$RELEASE_BRANCH" "$INTEGRATION_BRANCH"
  git push -u origin "$RELEASE_BRANCH"
  git switch "$INTEGRATION_BRANCH"
fi
```

Then protect `$INTEGRATION_BRANCH` and, when set, `$RELEASE_BRANCH` — this is the
machine enforcement for the autonomous merge, and it is the reason this step is
automated rather than left to a checklist.
`gh api` substitutes `{owner}` and `{repo}` (not `:owner`/`:repo`). Send the
body with `--input -` and name all four fields: GitHub rejects a body that omits
`required_status_checks` or `restrictions` with HTTP 422, although its docs show
them as optional. Required checks stay `null` here — the context name cannot be
known until CI has run, below.

```bash
for B in "$INTEGRATION_BRANCH" ${RELEASE_BRANCH:+"$RELEASE_BRANCH"}; do
  gh api -X PUT "repos/{owner}/{repo}/branches/$B/protection" --input - <<'JSON'
{"enforce_admins":true,"required_pull_request_reviews":{"required_approving_review_count":0},"required_status_checks":null,"restrictions":null}
JSON
done
```

**Do not put a status check in that call yet.** The required context must match a
check name GitHub has actually seen, and the exact string — job name, or
`workflow / job` — cannot be confirmed from documentation. A wrong string does
not fail loudly: it blocks every merge forever, or gets bypassed with admin and
turns the merge gate into fiction. Both are worse than an empty list.

Add the check once the first PR has run CI, when the real name is observable —
to both branches, because feature PRs are tested against the release branch and
the promotion PR against the integration branch.

While `required_status_checks` is `null`, GitHub has no status-check sub-resource
to update: both `PUT` and `PATCH` on `/protection/required_status_checks` return
404. Only the full protection `PUT` turns it on, so send the four fields again:

```bash
gh pr view --json statusCheckRollup \
  --jq '[.statusCheckRollup[] | (.name // .context) | select(test("(^|/) *verify$"))] | unique'   # verify, or CI / verify
CTX="<the verify name printed above>"
BODY="$(jq -cn --arg c "$CTX" '{enforce_admins:true,required_pull_request_reviews:{required_approving_review_count:0},required_status_checks:{strict:true,contexts:[$c]},restrictions:null}')"
for B in "$INTEGRATION_BRANCH" ${RELEASE_BRANCH:+"$RELEASE_BRANCH"}; do
  gh api -X PUT "repos/{owner}/{repo}/branches/$B/protection" --input - <<<"$BODY"
done
```

Confirm the protection took, rather than trusting the command:

```bash
for B in "$INTEGRATION_BRANCH" ${RELEASE_BRANCH:+"$RELEASE_BRANCH"}; do
  gh api "repos/{owner}/{repo}/branches/$B/protection" --jq '.enforce_admins, .required_pull_request_reviews'
done
```

Pick `verify`, not `changes`: `changes` only detects paths and always passes. A
`verify` skipped for a docs/playbook-only change reports success, so it still
satisfies branch protection.

If it did not apply — a free plan, a private repo on an org without the feature,
a token missing scope — **say so plainly**. A silent failure here means the
autonomous merge is propped up by nothing but prose.

`required_approving_review_count=0` is what lets `/skill:ship` merge its own PR:
GitHub does not let an author approve their own PR. If the org requires
approvals, autonomous merge cannot work — say that before the first feature, so
the stop at gate 7 is expected rather than a surprise.

### 6. Labels

```bash
for l in ready-for-agent in-progress blocked needs-triage follow-up; do
  gh label create "$l" --force 2>/dev/null
done
```

### 7. Seed `CONTEXT.md`

Leave the template in place. Do not invent domain terms — an invented glossary
is worse than an empty one, because it will be believed.

## Report

Print exactly:

- profile fields confirmed, and any left at default — including `release_branch`
  (empty = main-only) and `deploy_command` (`none` = CI only)
- tooling: what was already installed, what you installed, what is still missing
  — including `skills.enableSkillCommands`, `grilling`, `domain-modeling`,
  `create-design-md`, `emil-design-eng`, Playwright (Node for L4, Python for
  L5), and `gh`
- `run.sh --selftest` result, with its exit code
- setup commit: made from the user's terminal with `initialized: true`, and the
  tree clean for the paths in step 4
- release branch: created and pushed when `release_branch` is set, or "main-only"
  when it is empty
- branch protection: applied to the integration branch and, when set, the release
  branch — or **why not** — and state explicitly that the required status check
  is **deferred until the first PR**, with the command to add it, if protection
  was not applied without it
- CI: what `generate-ci.py --check` reported, whether an existing `ci.yml` was
  renamed or merged, and whether the scaffold was adapted for a non-pnpm stack
- the commands to run next: `/skill:grilling` and `/skill:domain-modeling`, then
  `/skill:feature`

## Gotchas
