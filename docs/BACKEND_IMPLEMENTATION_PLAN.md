# SmartTrack Backend Implementation Plan

Status: Seven migrations are deployed only to development project `bdinqnoxrguzkkqrdesp`. Owner-reported pgTAP results are 82/82 foundation and 41/41 transportation assertions passed with fixture cleanup confirmed. The transportation schema includes the approved 5-second collection interval, 30-second stale boundary, 60-second unavailable state, stale-write rejection and scoped route-point/stop RLS. Read-only checks confirmed settings, RLS, function ownership/configuration and ACLs. Post-transport schema lint remains unverified because CLI database authentication failed (SQLSTATE `28P01`); production recovery requirements are unchanged. Local Android integration now covers SecureStore-backed Supabase sessions, trusted authorization resolution, bus/reservation/trip RPCs and the restricted student tracking projection. It has not yet been validated against a provisioned account or physical device. No new migration has been deployed.

## Objective

Plan the implementation of Supabase Auth, PostgreSQL, RLS, atomic reservation/trip operations and the restricted student tracking projection.

## Implementation phases

### 1. Design approval

Before SQL work:

- Approve the proposed table names and cardinalities.
- Approve exact RPC names and failure envelope.
- Decide whether a bus has one route or multiple assignments.
- Decide whether route geometry is stored in ordered points.
- Decide whether `trip_completion_requests` is required in PostgreSQL or can remain RPC-idempotency-only.
- Decide environment isolation mechanism.

Implementation may proceed locally for requirements already settled by the PRD. Unresolved college-domain, Auth bootstrap, timestamp/retention, and Android configuration decisions remain hard gates for their dependent behavior and deployment; do not invent values to close them.

### 2. Supabase environment setup

- Create or access an isolated demo Supabase project.
- Production project remains unopened unless separate access is approved.
- Configure Auth email verification and password recovery.
- Configure environment-specific redirect URLs and Android deep links.
- Do not store privileged credentials in application source or public repository.

### 3. Migration sequence

Ordered migrations:

1. `20261231221500`–`20261231221502`: enums/default ACLs, account profiles/helpers, and college domains (applied to the approved development project).
2. `20270101010000`: demo-scoped transportation, reservation/trip, latest-position, receipt, completion-request, runtime-settings and student-projection tables; constraints, RLS, explicit read grants and restricted Realtime publication (applied to the approved development project).
3. `20270101010001`: own-account authorization and tracking-policy resolution plus caller-checked driver, reservation, trip, location, completion, reconciliation and maintainer functions with explicit ownership/search paths/grants (applied to development; managed operations are restricted to `demo`).
4. `20270101110000` and `20270101120000`: forward-only corrections for RPC output-column ambiguities and the trip conflict target (applied to development).
5. Demo-only seed scripts and additional behavioral/security tests (not yet implemented).
6. Approved next-stage scope: schedule objects, persistent GPS history, restricted replay, history-informed ETA inputs and validated CSV onboarding. No schema for these capabilities is deployed; history retention/replay authorization, schedule semantics and import format remain TBD and gate local migrations.
7. Local CSV onboarding preflight exists at `scripts/validate-transport-csv.mjs`; it validates four file formats without connecting to the database. A transactional importer and remote duplicate lookup are not implemented.

Protected tables enable RLS when created. The Phase 1 82-assertion security suite passed before dependent migrations were applied. The transportation migrations are deployed only to the explicitly designated development project; they are demo-specific and must not be applied to production as-is.

Each migration must be reviewed before application integration.

### 4. Authorization foundation

- Configure profile creation and role assignment.
- Implement exact college-domain validation.
- Implement server-only role and enabled-state updates.
- Enable RLS on all protected tables.
- Implement student, driver and maintainer helper functions.
- Test profile isolation and role escalation before reservation work.

#### Foundation privilege boundaries

- The initial migration executor is required to be `postgres`; the migration guard fails for any other current role. Objects created by these migrations are consequently owned by `postgres`.
- Default privilege changes are scoped to future objects created by `postgres` in the `public` schema. They do not change defaults for `supabase_admin` or another owner, do not revoke privileges on existing objects, and do not control objects in other schemas.
- Schema-scoped default privilege revocations are not a substitute for explicit ACL review of each created function. In particular, PostgreSQL's global function defaults may not be canceled by a schema-scoped revoke; every callable function must separately revoke `PUBLIC`, `anon`, and `service_role` and grant only the required application role.
- `service_role` has no direct grants on the foundation tables or account authorization helpers. This deliberately prevents direct bypass operations through the client-facing database API. Future trusted provisioning and administrative workflows require a separately reviewed, controlled owner-side mechanism or narrowly scoped operation; do not restore broad service-role grants.
- Do not alter `supabase_admin` defaults or Supabase-managed functions as part of application migrations.

#### Hosted development validation gate

- The only current hosted target is project `SmartTrack`, reference `bdinqnoxrguzkkqrdesp`, designated development-only and mapped to `demo`. The CLI prints an environment label of `production`; this is not authoritative for this project's approved use. Never substitute another project reference.
- CLI v3.8.0 supports remote dry-run, database lint, migration listing, and `supabase test db --remote=<ref>`. Remote lint does not need Docker, but the test command needs a local Docker/Podman runtime for `pg_prove`.
- Remote history contains seven migrations, including two forward-only transportation RPC corrections. No migration from the current integration batch has been deployed.
- Foundation remote lint reported no schema errors. The post-transport lint attempt failed before linting because `cli_login_postgres` password authentication returned SQLSTATE `28P01`. CLI `test db` still requires local Docker/Podman, so the 41 transport assertions remain unexecuted.
- Post-transport read-only checks confirmed zero Auth users, RLS on all 12 settings/transport tables, 26 postgres-owned SECURITY DEFINER functions with empty search paths, scoped route geometry policies, private settings table access, and correct tracking-policy RPC grants/settings.
- The already-recorded backup listing contained no backup data and PITR was disabled. The user explicitly accepts that limited recovery risk only for the empty development-only project; do not repeat the backup check for this task.
- Development exception preconditions: verify no application tables/real user data; zero Auth users/identities and Storage objects/buckets; empty remote migration history; all reviewed migration files preserved locally; successful explicit-ref dry run with exactly the three migrations; and explicit user acceptance. If any condition fails, stop.
- Production backup/recovery requirements remain unchanged. The development exception does not apply to production or any other project.
- For the initial foundation application, the accepted exception preconditions were verified and the three migrations were applied. The separately approved transport push used a fresh dry run listing exactly its two migrations; no backup-policy changes apply to production.
- The test file's fixture strategy is transaction-scoped and ends with `ROLLBACK`. Supabase documents this pgTAP transaction pattern. The attempted remote test could not launch `pg_prove`, so runtime transaction behavior and assertions remain unverified. Post-attempt counts confirmed no synthetic fixtures remained. Do not call Auth signup or rely on rollback for external/non-transactional side effects.
- If a local `pg_prove` runtime cannot be made available without installing prohibited software, use a single-submission hosted SQL editor only after its one-connection transaction/rollback behavior is verified; otherwise obtain approval for an existing hosted pgTAP runner. Do not use the CLI `db query --file` path unless its multi-statement transaction semantics are independently confirmed. Catalog-only checks do not replace behavioral assertions.

#### Hosted migration failure recovery

- For production, confirm an approved backup/snapshot and record migration history before applying. This does not block the specifically approved initial foundation deployment to the empty development project.
- If an approved development migration fails, stop immediately, inspect migration history and actual schema state using read-only queries, and report the evidence. Propose a reviewed forward correction. Do not retry, reset, repair migration history, or perform destructive recovery without separate approval.
- A failed transaction-wrapped migration should roll back that migration, but earlier successfully committed migrations may remain. Stop and inspect the error, remote history, and schema state using read-only queries.
- Do not use `db reset`, `migration repair`, rollback, or destructive cleanup. Preserve migration history; inspect actual state and propose a reviewed forward correction.
- Do not retry until the remote migration history and resulting schema state are understood.

### 5. Read contracts

- `get_my_authorization()` is deployed on the development project. It returns the caller's trusted profile role, enabled state, email confirmation, student college-verification state, and demo environment; it does not provision an account or trust client-supplied roles. Transport-stage behavioral tests remain pending.
- Implement permitted bus list.
- Implement route/detail and stop reads.
- Implement student tracking projection.
- Verify no private fields are exposed.

### 6. Reservation operations

- Implement `reserve_bus`.
- Implement `cancel_reservation`.
- Add partial unique indexes and active-state constraints.
- Concurrency-test one bus and one driver invariants.

### 7. Trip operations

- Implement `prepare_trip`.
- Implement `start_trip`.
- Implement `reconcile_my_trip_state`.
- Implement `upload_trip_location`.
- Implement `end_trip` and `retry_end_trip`.
- Implement maintainer recovery.
- Test terminal and stale location rejection.

### 8. Tracking projection

- Implement transactionally consistent physical-table projection updates.
- Configure Supabase Realtime publication for `student_bus_tracking` only.
- Derive Live/Delayed/Offline/Waiting/Inactive status in the app from authoritative trip and captured-time state; do not treat a stored snapshot as live.
- Verify RLS on subscription payload.
- Implement reconnect resync at the app stage.
- Mark simulation data with persistent mode.

### 9. Demo data

Demo-only seed data may include:

- one verified student account.
- one provisioned demo driver.
- deterministic sample routes/stops.
- deterministic buses and reservations.
- simulation trips.

Seed credentials and real Supabase keys stay outside source control.

No production data or real credential is reused.

## 10. Development fixture policy

- All development fixtures are synthetic.
- Demo student and driver accounts use regular Auth and role checks.
- Synthetic buses, routes, stops and GPS positions must not be identified as college data.
- Demo credentials remain outside source control.
- The demo project must not share production Realtime channels, buses or credentials.

## Ordered implementation dependencies

```text
Auth profile foundation
  -> RLS helper functions
  -> read contracts
  -> reservation RPCs
  -> trip RPCs
  -> location RPC and projection
  -> Realtime
  -> demo simulation
  -> app integration
```

No GPS package or runtime UI integration should precede the server authorization and trip lifecycle gates. A typed, dependency-free `get_my_authorization()` RPC adapter and unit tests may be prepared locally; they do not establish a live Supabase connection and do not replace the mock-first app.

## Stop gates

Stop implementation if:

- College domains are absent and production signup cannot be closed correctly.
- Supabase demo access or secure credential handoff is unavailable.
- RLS or role assignment cannot be enforced server-side.
- Reservation uniqueness cannot be proven under concurrency.
- Student projection could expose private metadata.
- Simulation cannot be isolated from production.
- Required Android or route data is missing for dependent real tracking.

## Deliverables after implementation

- Version-controlled migrations.
- Seed scripts restricted to demo environment.
- RPC test suite.
- RLS test suite.
- Concurrency test evidence.
- Realtime privacy evidence.
- Environment setup and rollback instructions.
- No privileged credentials in source or build artifacts.

