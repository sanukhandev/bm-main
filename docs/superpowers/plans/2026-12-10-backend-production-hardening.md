# Backend Production Hardening Plan

> **For agentic workers:** Use `superpowers:executing-plans` to deliver each phase. Keep each phase reviewable and independently reversible where possible.

**Goal:** Fix confirmed integrity and release risks, then harden the Laravel API for safe operation across branches and multiple application workers without changing existing product behavior unexpectedly.

**Architecture:** Keep business rules in the existing Laravel controllers, FormRequests, policies, actions, and services. Add database guarantees where they match existing business rules, move rollout controls into GitHub Actions, and introduce operational changes behind configuration so releases can be staged and rolled back.

**Tech Stack:** Laravel 12, PHP 8.2+, MySQL 8.4, PHPUnit, GitHub Actions, current cPanel deployment target.

**Review scope:** Backend routes, controllers, key FormRequests, auth/branch middleware, financial posting actions, document-number generation, lifecycle/availability paths, Zaakiy agent and API handling, migration/deploy configuration, dependency configuration, and existing test inventory. The repo has broad test coverage and CI; this was a static review, not an execution of the test suite or a line-by-line review of every low-risk read skill.

## Implementation Progress

- [x] Stop idempotency lookups for keyless manual postings; generate customer codes inside the customer creation transaction.
- [x] Reject out-of-range `per_page` values on billing, audit, account, and administration list endpoints.
- [x] Chunk lifecycle transitions, report failures without exception messages, return failure if any transition fails, and prevent overlapping scheduler runs.
- [x] Remove the two unused private money conversion helpers.
- [x] Add a read-only allocation integrity diagnostic; database constraints remain gated until it reports no invalid rows on a production-sized database copy.
- [x] Batch tenant room availability and owner coverage reads to avoid per-property database queries.
- [x] Bound agreement expiry reports with database-side date filtering and pagination; eager load properties only for the current page.
- [x] Bound Gemini failover/retry time and return typed API errors for identity extraction provider failures.
- [ ] Add and run regressions, diagnose production allocation rows before schema constraints, and complete remaining application hardening phases below.

Deployment pipeline hardening is deferred at the user's direction. No pipeline changes are included in the current implementation.

Tests have not been run in this implementation pass. PHP syntax checks passed for changed service files and `git diff --check` reported no whitespace errors.

## Global Constraints

- Preserve branch isolation, existing permissions, current response shapes, and explicit user confirmation for Zaakiy writes.
- Do not silently change financial meaning, agreement lifecycle states, or the intended scope of a data migration.
- Any database or external-service change must be deployable in stages and support the current application during rollout.
- Never log identity document contents, prompts containing ERP data, API credentials, or unmasked identity numbers.
- Automated tests are required during implementation; this review did not run tests or mutate application code.

## Review Findings

### Must fix

1. **A missing idempotency key can block later manual postings** (`backend/app/Actions/PostManualAccountTransaction.php:23`)
   - **What this is:** The action queries `idempotency_key` even when the optional key is `null`.
   - **Problem:** SQL treats this as `IS NULL`; after any transaction without a key exists in the branch, another ordinary manual posting can find it and return a false key-conflict error. If the first matching row is not manual, the conflict can happen on the first request.
   - **Fix:** Only perform idempotency lookups when a non-empty key is supplied. Keep the existing unique `(branch_id, idempotency_key)` constraint and apply the same rule to every posting action.
   - **If we skip it:** Manual receipt and voucher posting can fail unpredictably in normal use.

2. **Customer codes can collide under concurrent creation** (`backend/app/Http/Controllers/Api/V1/CustomerController.php:87`, `backend/app/Services/DocumentNumberGenerator.php:10`)
   - **What this is:** `next()` uses `lockForUpdate()` to serialize document sequence updates, but customer creation calls it before opening its database transaction.
   - **Problem:** Under concurrent customer creation, the row lock is not held through the read and increment; two requests can issue the same code and one will fail the unique constraint.
   - **Fix:** Generate the code inside the same transaction that writes the customer, as the agreement and vendor paths already do. Add a MySQL concurrency regression test.
   - **If we skip it:** Busy branches can get customer-create 500 errors and sequence gaps.

3. **A push to `dev-release` deploys directly to the configured production target** (`.github/workflows/backend-deploy.yml:5,127`)
   - **What this is:** The workflow runs the test-and-deploy job on every `dev-release` push and copies files into the active server path.
   - **Problem:** There is no GitHub deployment environment or required human approval gate in this workflow. A routine push to this branch can therefore publish to the configured target automatically.
   - **Fix:** Separate CI from production deployment; protect production with a GitHub Environment requiring reviewers, restrict deployment to an explicitly protected release ref, and record the deployed SHA.
   - **If we skip it:** A development release can become a production release without an intentional release approval.

4. **Deployment overwrites the live tree before migrations finish** (`.github/workflows/backend-deploy.yml:127`)
   - **What this is:** The archive is extracted to a temporary folder, copied into the active target, then migrations and cache clears run.
   - **Problem:** If a migration or cache command fails, production can contain new code with an old schema and there is no automated rollback or health check before the release is considered successful.
   - **Fix:** Deploy into versioned release directories, run preflight and expand-compatible migrations there, atomically switch the active release, health-check it, and retain the last known-good release for rollback. Keep shared `.env` and storage outside release directories.
   - **If we skip it:** A failed deploy can leave the live API in a mixed or unavailable state.

5. **The property/agreement reset migration is irreversible and global** (`backend/database/migrations/2026_12_09_000001_clear_legacy_property_agreement_data.php:73-91`)
   - **What this is:** The migration deletes property-linked work orders and payments, all additional agreement payments, all owner/tenant agreements and schedules, and all properties across every branch; `down()` cannot restore them.
   - **Problem:** This was intentionally authorized earlier, but a production deploy still needs evidence that the target database has the intended snapshot and the migration has not already run against the wrong environment. The current deploy has no migration-specific backup or row-count approval gate.
   - **Fix:** Before any environment runs this migration, capture and verify a restorable database snapshot, record affected counts per branch, and require an explicit production approval. Treat it as one-time and forward-only; never attempt a compensating rollback.
   - **If we skip it:** Valid production leasing and payment history can be permanently removed from the wrong environment.

### Should fix

6. **Pagination limits are capped above but not below** (`backend/app/Http/Controllers/Api/V1/BillingController.php:28,85`; same pattern in `AuditLogController` and `AccountsController`)
   - **What this is:** Several list endpoints use `min(per_page, 100)` without a minimum or shared validation rule.
   - **Problem:** Values such as `0` or negative numbers reach Laravel pagination and may produce empty or database-specific behavior instead of a consistent client error.
   - **Fix:** Validate `per_page` as an integer from 1 to 100 with the same request pattern used by the other index endpoints.
   - **If we skip it:** Callers can trigger confusing responses and make behavior vary by database driver.

7. **Lifecycle batch errors are logged but the command still exits successfully** (`backend/app/Console/Commands/ProcessAgreementLifecycle.php:40`)
   - **What this is:** Each failed transition is caught and reported, then the loop continues and returns `SUCCESS`.
   - **Problem:** The scheduler and deployment monitors cannot distinguish a fully successful run from one that left agreements unprocessed.
   - **Fix:** Count failures, emit a branch/agreement-scoped structured error without PII, and return a failing exit code when any transition failed. Use bounded chunking instead of loading every matching ID for a branch at once.
   - **If we skip it:** Expiry/commencement failures can remain silent until a user notices stale agreement status.

8. **Production readiness depends on runtime settings not enforced by code** (`backend/.env.example:30,44`; `config/cache.php`, `config/queue.php`, `config/session.php`)
   - **What this is:** The example environment uses debug-level logs and insecure cookies for local development; cache, session, and queue can use database stores.
   - **Problem:** If production copies local values or runs multiple app nodes with local/file state, cookies may be sent over HTTP, throttles and locks may not coordinate, and queue/cache load will compete with transactional ERP queries.
   - **Fix:** Add a deploy preflight that rejects `APP_DEBUG=true`, missing `APP_KEY`, non-HTTPS session cookies, unsafe CORS origins, and non-shared cache/queue/session stores for multi-node deployment. Prefer a shared Redis-compatible store where the hosting environment supports it; keep a documented single-node profile if it does not.
   - **If we skip it:** Deployment mistakes can expose debug output or break login, rate limits, locks, and background processing as load grows.

9. **Financial invariants rely mostly on application code rather than complete database constraints** (`backend/database/migrations/2026_09_22_000008_create_account_transactions.php`)
   - **What this is:** The database has branch/document and idempotency uniqueness, but allocation rows permit both installment foreign keys to be null or both to be set, and do not enforce that allocations reconcile to a posted transaction.
   - **Problem:** A future action, repair script, or concurrent code path can write a structurally invalid allocation that makes voiding and outstanding balances disagree.
   - **Fix:** First add diagnostics for existing invalid allocations. Then add compatible constraints or guarded write validation for exactly one installment target, matching branch, positive amount, and allocation totals. Do not add a constraint until the diagnostic is clean.
   - **If we skip it:** A bad row can corrupt installment balances or make a payment impossible to reverse safely.

10. **There is no checked-in OpenAPI or Postman contract for the API** (no `openapi`, `swagger`, or collection artifact found)
    - **What this is:** The authoritative contract is distributed across routes, FormRequests, resources, and frontend callers.
    - **Problem:** Agents and future clients cannot reliably discover required fields, permissions, response examples, idempotency behavior, or recovery steps from one versioned contract.
    - **Fix:** Generate or maintain one OpenAPI document from the real routes and request/resource behavior, then add AI-readiness and breaking-change checks to CI. Keep authentication, branch header, error codes, and pagination examples explicit.
    - **If we skip it:** Integrations will keep guessing API behavior and regressions will be harder to detect before release.

### Nice to have

11. **Two unused money-conversion helpers duplicate `Money::toCents()`** (`backend/app/Actions/PostAgreementPayment.php:127`, `backend/app/Actions/VoidAccountTransaction.php:67`)
    - **What this is:** Both private `cents()` methods have no callers in the repository; both actions already use the shared `Money` helper.
    - **Problem:** Dead code makes it less clear which conversion routine is authoritative.
    - **Fix:** Remove the two unused methods after confirming no dynamic references.
    - **If we skip it:** The codebase keeps duplicate, untested money logic.

12. **The codebase has no static type-analysis gate** (`backend/composer.json`, `.github/workflows/backend-deploy.yml`)
    - **What this is:** CI currently runs Pint, Composer audit, SQLite/MySQL tests, and deploy packaging, but no PHPStan/Larastan pass.
    - **Problem:** Invalid service signatures, dead branches, and nullable relationship mistakes can survive until a particular production path executes.
    - **Fix:** Introduce Larastan at a conservative level, baseline current debt, then raise the level by subsystem as hardening phases close.
    - **If we skip it:** Runtime-only defects will remain more expensive to find.

## File Map

- `backend/app/Actions/` and `backend/app/Services/DocumentNumberGenerator.php`: financial idempotency, document sequence, and allocation guarantees.
- `backend/app/Http/Requests/`, `backend/routes/api.php`, and API controllers: trust-boundary validation, authorization, branch binding, and pagination.
- `backend/app/Console/Commands/ProcessAgreementLifecycle.php`, `backend/app/Console/Commands/CheckAccountAllocationIntegrity.php`, `backend/bootstrap/app.php`, and `backend/config/`: job/scheduler behavior and shared runtime settings.
- `backend/database/migrations/`: additive integrity constraints and safe migration preflight; preserve the already-run destructive reset migration.
- `.github/workflows/backend-deploy.yml`: CI/deploy separation, approval, staged release, health check, and rollback.
- `backend/tests/Feature/Api/Accounts/FinancialPostingIntegrityTest.php`, `backend/tests/Feature/Api/Security/SecurityHardeningTest.php`, `backend/tests/Feature/Api/Security/MySqlFinancialConcurrencyTest.php`, `backend/tests/Feature/Api/Agreements/`, `backend/tests/Feature/Api/Zaakiy/`: regression coverage.
- `backend/openapi.yaml` (new): versioned API contract; generate from or verify against the actual API rather than treating it as a second source of truth.

## Review Focus

- No idempotency header: a second manual post succeeds as a distinct transaction; repeating a non-empty key returns the original transaction; reusing it with a different payload returns 409.
- Concurrent same-branch customer creation: customer codes remain unique on MySQL and both requests either succeed with distinct codes or return a typed conflict.
- Cross-branch parent/child IDs: a branch A request using a branch B property, room, agreement line, payment, or vendor cannot read or mutate it.
- Pagination values below/above bounds: invalid values return the standard 422 error; valid large values are capped at 100.
- Failed deployment/migration: production continues serving the previous release and can switch back without undoing database data.

---

## Implementation Plan

### Phase 0: Establish a production-safe release gate

**Files:** `.github/workflows/backend-deploy.yml`; GitHub repository environment settings; deployment runbook.

- [ ] Split backend CI from production deployment; CI must still run on all intended development branches.
- [ ] Restrict deploy to a protected release ref and a GitHub Environment with required reviewers and protected secrets.
- [ ] Package commit SHA, migration status, and dependency-audit result into the deployment record.
- [ ] Implement versioned release directories and atomic active-release switch; preserve `.env` and `storage` as shared directories.
- [ ] Run preflight before switch, health-check `/up` and a non-mutating database query after switch, then automatically restore the prior release on failure.
- [ ] Keep migrations expand-compatible first; destructive/contract migrations require a separate approved release after old code no longer needs the old schema.
- [ ] Validate the rollback using a staging deployment with a deliberately failing health check.

### Phase 1: Repair financial posting and sequence correctness

**Files:** `backend/app/Actions/PostManualAccountTransaction.php`; `backend/app/Services/DocumentNumberGenerator.php`; `backend/app/Http/Controllers/Api/V1/CustomerController.php`; financial posting actions and related MySQL tests.

- [ ] Add a feature regression for two manual postings without idempotency keys; assert both are recorded with distinct document numbers.
- [ ] Add a regression for same-key retry and changed-payload key reuse.
- [x] Guard optional idempotency lookups consistently across posting actions.
- [x] Move customer code generation into the customer creation transaction.
- [ ] Add MySQL concurrency coverage for document sequences and posting idempotency; retain database unique constraints as the final race guard.
- [x] Add a read-only diagnostic command/query for invalid allocation shapes and unreconciled posted transactions before adding any new constraints.
- [ ] After diagnostics pass, add the smallest MySQL-compatible constraints/validation and tests for one-target allocation, same-branch relationship, positive amounts, and exact allocated total.

### Phase 2: Close API trust-boundary gaps

**Files:** list endpoints in `backend/app/Http/Controllers/Api/V1/`; matching `backend/app/Http/Requests/Api/V1/`; branch-scoped model relationships/policies; security feature tests.

- [ ] Inventory every route method and confirm it uses a FormRequest or an explicit validated parameter schema before database writes.
- [ ] Replace raw `per_page` handling with a common validated 1–100 contract and add lower/upper boundary cases.
- [ ] Audit nested resources for parent-child agreement, property, room, payment, and branch consistency; enforce checks again inside the locked write action where writes are concurrent.
- [ ] Add cross-branch negative tests for every parent-child relationship affected by tenancy and payments.
- [ ] Keep existing route paths, resource payloads, and permission semantics unless a failing security test proves the current behavior unsafe.

### Phase 3: Make background failures visible and bounded

**Files:** `backend/app/Console/Commands/ProcessAgreementLifecycle.php`; `backend/bootstrap/app.php`; `backend/config/queue.php`; logging/monitoring configuration.

- [x] Return a failed command exit code if one or more lifecycle transitions fail; include branch and agreement identifiers in structured logs, but no sensitive fields.
- [x] Process candidate agreements in bounded chunks and keep transition row locks/idempotent state checks.
- [x] Add scheduler overlap protection and single-run coordination using the configured shared cache store.
- [ ] Set explicit worker retry, timeout, backoff, failed-job retention, and alert behavior; verify queue `retry_after` exceeds job timeout.
- [ ] Add a runbook for failed jobs, lifecycle retries, and queue backlog recovery.

### Phase 4: Measure and harden database performance

**Files:** `backend/app/Services/PropertyAvailabilityService.php`; listing/profile/report services; `backend/database/migrations/` for evidence-backed indexes; MySQL tests/benchmarks.

- [ ] Capture query counts and `EXPLAIN` output for high-cardinality endpoints: property availability, agreement lists, accounts, audit logs, reports, and Zaakiy entity/analytics tools.
- [ ] Fix confirmed N+1 queries and repeated identical counts by eager loading or grouped queries without widening branch scope.
- [ ] Add indexes only where query plans show scans on branch, status, date, parent IDs, or pivot occupancy keys; verify write cost and migration duration on a production-sized copy.
- [ ] Add stable pagination for any unbounded result path and streaming/chunking for export or scheduled paths.
- [ ] Establish representative load targets and a repeatable MySQL load profile before claiming capacity.

### Phase 5: Production configuration and data protection

**Files:** `backend/.env.example`; `backend/config/{app,cache,queue,session,cors,logging}.php`; deployment preflight and operations docs.

- [ ] Add production preflight checks for `APP_ENV=production`, `APP_DEBUG=false`, non-empty `APP_KEY`, HTTPS secure cookies, exact HTTPS allowed origins, and non-debug logging.
- [ ] Confirm session, cache/locks, rate limits, queue, and maintenance mode use stores shared by all production nodes; document single-node values separately.
- [ ] Review retention, encryption, access controls, and backup/restore for audit logs, sessions, uploaded identity documents, and AI thread data.
- [ ] Verify identity document extraction uses strict upload size/MIME checks, bounded provider calls, safe error messages, and no file persistence beyond the request.
- [ ] Perform a restore rehearsal before deploying any irreversible migration. For the existing reset migration, record per-branch counts and verify it is already applied exactly once in each target environment.

### Phase 6: Improve API and agent contract safety

**Files:** `backend/openapi.yaml`; CI workflow; API error/request/resource implementations; Zaakiy tool registry/client.

- [ ] Document auth, `X-Branch-Id`, permission behavior, idempotency headers, pagination, errors, and request/response examples from actual implementation.
- [ ] Add contract lint and breaking-change checks; measure AI readiness only after this contract is authoritative.
- [ ] Review Zaakiy tool outputs for branch scope, permission gates, bounded result size, explicit read-only versus proposal behavior, and safe retry/error recovery.
- [ ] Keep external tracing opt-in and redacted; do not export prompts, arguments, tool outputs, identity data, or financial details by default.
- [ ] Evaluate Gemini Interactions API migration behind a feature flag with stateless storage, a complete tool-call replay test, provider contract checks, and a fallback/rollback path before changing the default transport.

### Phase 7: Remove proven dead code and add static analysis

**Files:** `backend/app/Actions/PostAgreementPayment.php`; `backend/app/Actions/VoidAccountTransaction.php`; `backend/composer.json`; CI workflow.

- [x] Delete the two unreferenced `cents()` methods after a whole-tree reference check.
- [ ] Add Larastan as a development-only dependency and baseline existing findings.
- [ ] Add the analyzer to CI as a separate named gate; raise its level only after each subsystem is clean.
- [ ] Remove baseline entries when their underlying code is fixed; do not suppress new findings broadly.

## Rollout Gates

1. Protect and exercise the deployment/rollback path before changing production code.
2. Ship regression tests and fixes for idempotency and sequence transactions before adding schema constraints.
3. Run database diagnostics on a production-sized copy; constraints are blocked until invalid-row counts are zero or have an approved repair.
4. Deploy additive schema changes first, then compatible application code, then any contract/cleanup migration in a later release.
5. Require green SQLite and MySQL suites, static analysis, Composer audit, and Pint before production approval.
6. After each phase, compare API response snapshots, financial balances, error rates, queue lag, and high-volume query latency to the recorded baseline.

## Not covered by this review

- Production secrets, live database contents, real traffic volumes, hosting configuration, and current production deployment state were not inspected.
- The backend test suite, route boot, migrations, performance profiling, and live provider calls were not run.
- No API contract artifact exists to score yet; no Postman readiness score is claimed.
