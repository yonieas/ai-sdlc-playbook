# RULES

Repo invariants and pointers. Keep this short — omp carries it on every request,
in every session including every subagent. Detail belongs in the file it is
about, not here.

## What this repo is

This is the **ai-sdlc-playbook** — a copy-in agentic SDLC workflow for omp.
It is copied into a project repo, where `/skill:init-project` rewrites this
paragraph for that project. In the playbook repo itself, it is the source.

## Process

Seven gates, one of them human: requirements (grilling) → architecture + GitHub
issues → implement → validate → commit, looping per subtask → 4-agent review →
CI → merge → deploy or CI only. With `release_branch` set, gate 7 merges into
that branch and `/skill:release` promotes it to the integration branch and
deploys, only when the human commands the promotion. The human answers at
grilling, and stops only when the contract is ambiguous, a subtask fails three
times, a merge condition cannot be met, or a promotion is waiting for an
explicit command. Full process: `docs/SDLC.md`.

## Invariants

- **Owner scoping.** Every query filters by the owning user. No exceptions.
- **No secrets in commits.** Real values live in `.env` (gitignored);
  `.env.example` holds placeholders.
- **No PII in logs.**
- **Uploads are untrusted input.**
- **Destructive actions need explicit human confirmation** — force-push, branch
  delete, `DROP`/`DELETE`/`TRUNCATE`, `docker compose down -v`, `rm -rf`,
  merging, closing issues. A question is not an authorization. **Exceptions:**
  `/skill:init-project` may make the single initial push that publishes the
  adoption commit and create and push the configured release branch, before
  protection exists; `/skill:ship` may merge its own PR
  into `release_branch` (or `integration_branch` when it is empty) and close the
  issues its PR body names, once the definition of ready in
  `project-profile.md` holds; `/skill:release` may merge the release branch into
  the integration branch and deploy only when the human's command authorized
  that promotion; in parallel mode the coordinator merges the prep PR on CI
  green plus the validator PASS, and each feature PR through ship's gate 7.
  Nothing else is pre-authorized.
- **A merged change branch is deleted.** `gh pr merge --delete-branch`, or
  `git push origin --delete <branch>` after the fact. The merge authorization
  covers the deletion; it is not a second destructive action. The **release
  branch is not deleted at promotion**: it is the current release line, and
  deleting it would leave `release_branch` pointing at nothing.
- **Never push to the integration branch or the release branch** —
  `integration_branch` and `release_branch` in the profile (`main` and empty by
  default). Protected when set. Open a PR.

## Pointers

| Need | Read |
|---|---|
| **Where the work stands** | `docs/plans/<slug>.md` — the first box that is neither ticked nor deferred is the position |
| Stack, commands, ports, globs | `.omp/project-profile.md` |
| Domain vocabulary | `CONTEXT.md` |
| Why a decision was made | `docs/adr/` |
| The process itself | `docs/SDLC.md` |
| What we're building | `docs/Requirements.md` |

`docs/plans/<slug>.md` is the contract for *progress*: one plan per change
branch, path derived from the branch (`feat|fix|chore/<slug>` →
`docs/plans/<slug>.md`). Parallel worktrees therefore add different files
instead of fighting over one path. The `session_start` handler prints where you
are, and `bash .omp/hooks/session-start.sh --check` verifies every ticked box
has a commit naming it. Never tick a box for work that is not committed.

## When you learn something

Write it next to the thing it is about — not in a journal:

- Build/run detail → `project-profile.md`
- Domain term → `CONTEXT.md`
- Why we chose X over Y → an ADR
- A trap another agent would hit → a comment in the code or test that explains it
- A repeatable skill or agent failure → a line in that skill's or agent's `## Gotchas` section

A note in the same file as its subject cannot go stale on its own.
