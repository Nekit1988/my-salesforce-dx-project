# Book Pipeline — Design

**Date:** 2026-07-10
**Goal:** Finish the Salesforce + Agentforce DevOps mentorship task: an Agentforce-enabled
`Book__c` object fed by the Open Library API, shipped through the GitHub Actions CI/CD
pipeline, and proven end-to-end.

**Target org:** `devorg` — Agentforce Developer Edition, Org ID `00Dg500000Bk3FlEAJ`,
`https://orgfarm-4b0b4cdef1-dev-ed.develop.my.salesforce.com`.
Einstein and Agentforce Agents are confirmed enabled in Setup.

**Out of scope (deferred to a later session):** Telegram bot bridge (mentorship step 9).

## Current state (audited 2026-07-10)

Done: private GitHub repo (`Nekit1988/my-salesforce-dx-project`), DX project, `devorg`
authenticated. Both workflows exist (`pr-validation.yml` validates PRs with
`RunLocalTests`; `deploy-on-merge.yml` deploys on push to `main`) — but **only on the
unmerged `feature/test-pipeline` branch**. On `main` the workflow files sit at a broken
nested path (`.github/workflows/.github/workflows/…`) that GitHub Actions cannot see,
and `main` contains no `force-app` metadata at all. All prior work (DemoController +
test, PipelineTest__c, workflow path fix) lives on `feature/test-pipeline`.

Consequence: the work branch `feature/book-pipeline` is based on
`feature/test-pipeline`, not `main`. The final PR to `main` therefore also delivers the
workflow-path fix and the baseline metadata. Stale artifacts that would break a deploy
to a fresh org (`Pipeline_Test__c` field without an object definition,
`force-app/test.txt`) were removed on the work branch.

Not done: `Book__c`, Named Credential, Open Library callout, Batch Apex import,
Agentforce agent/action, end-to-end pipeline proof. The `SFDX_AUTH_URL` GitHub secret
likely points at a dead scratch org (wise-bear, DomainNotFoundError) and must be
regenerated. Branch protection on `main` is not configured (verified via `gh`).

## Phase 1 — CI/CD repair

- Set `devorg` as the project-local sf CLI default (`sf config set target-org devorg`).
- Regenerate the SFDX auth URL from `devorg` and overwrite the `SFDX_AUTH_URL` secret
  via `gh secret set`.
- Verify/enable branch protection on `main`: require the PR validation check to pass
  before merge.
- Confirm `DemoControllerTest` passes in `devorg` (validation runs `RunLocalTests`).

## Phase 2 — Book__c object

New feature branch off `main` (the old `feature/test-pipeline` working tree contains
unrelated uncommitted files; they stay untouched and uncommitted).

- **Name** (Text label "Title") — the book title; searchable, natural for agent lookup.
- **Author__c** — Text(255).
- **Subject__c** — Text(255).
- **ISBN__c** — Text(13), **External ID, unique** — idempotent upsert key for the import.
- Search and Reports enabled; a custom tab for UI visibility.

## Phase 3 — Open Library integration + batch import

- **Named Credential** (legacy single-file format: `protocol=NoAuthentication`,
  `principalType=Anonymous`) pointing at `https://openlibrary.org`. Chosen over the
  newer External Credential model because Open Library needs no auth at all — the
  modern model would add an external credential, a principal, and permission-set
  wiring for zero benefit.
- **`OpenLibraryService`** — Apex callout to `search.json` with
  `fields=title,author_name,isbn,subject` (chosen over `/subjects/` because it returns
  ISBNs, needed for the upsert key). Returns typed DTOs.
- **`BookImportBatch`** — `Database.Batchable<Integer>` + `Database.AllowsCallouts`.
  `start` returns page offsets; `execute` makes one callout per page, maps JSON to
  `Book__c`, upserts on `ISBN__c`. Books without an ISBN are skipped (count logged).
  Target: ~100 books for one subject (e.g. `science_fiction`).
- **Tests:** `OpenLibraryServiceTest` and `BookImportBatchTest` with `HttpCalloutMock` —
  required for the 75% coverage gate in CI validation.

## Phase 4 — Agentforce agent + Book action

Approach chosen: **Flows + Agent Builder UI, then retrieve metadata** (most reliable
path today; matches the mentorship's "Flow-based action" wording). Alternatives
considered: Agent Script pro-code (toolchain too young), hand-written agent XML
(brittle).

- **`Find_Books`** autolaunched Flow — input: search text; output: matching Book__c
  records (by Name/Author).
- **`Create_Book`** autolaunched Flow — inputs: title, author, ISBN, subject; creates a
  Book__c record.
- **`Book_Agent_Access`** permission set — object + field access on Book__c, assigned
  to the agent user. This is what makes Book__c "Agentforce-enabled".
- Agent + topic created in Agent Builder pointing at the two Flows, then
  `sf project retrieve` of the agent metadata (Bot, GenAiPlanner, GenAiPlugin,
  GenAiFunction) into the repo.

## Phase 5 — End-to-end pipeline proof

- Open a PR with all committed changes → `pr-validation.yml` must pass.
- Merge → `deploy-on-merge.yml` ships to `devorg`.
- Run `BookImportBatch` in the org; verify ~100 `Book__c` records via SOQL.
- Test the agent in Agent Builder: find an imported book, create a new one.

## Error handling

- Callout failures in batch `execute` fail that batch scope only; batch finishes with
  per-scope errors visible in `AsyncApexJob` / debug logs.
- JSON records missing title or ISBN are skipped, never partially inserted
  (`Database.upsert` with `allOrNone=false` and result logging).

## Success criteria

1. Validation workflow green on the PR; deploy workflow green on merge.
2. ≥50 Book__c records in `devorg` after one batch run; re-run creates no duplicates.
3. Agent answers "find me books about X" and "add book Y by author Z" against Book__c.
