# SmartTrack Database and Security Test Plan

Status: Eight migrations are applied only to development project `bdinqnoxrguzkkqrdesp`. Owner-reported Dashboard results for the deployed schema: foundation 82/82 and transportation 41/41 passed with cleanup confirmed. The new history/replay migration is local and unapplied; its 30-assertion Dashboard runner has not been executed. Post-deployment schema lint remains unverified because CLI database authentication failed with SQLSTATE `28P01`.

## Test environments

Separate:

1. Local SQL tests.
2. Isolated hosted development project mapped to the `demo` environment.
3. Production Supabase project.

No demo credentials or seeded GPS positions may be copied into production.

## Current hosted validation evidence

- Supabase CLI v3.8.0 is installed locally. The linked reference and CLI target both identify project `SmartTrack` / `bdinqnoxrguzkkqrdesp`. The CLI labels its target `production`; the project owner has designated it development-only and mapped to `demo`. Do not infer the environment from the CLI label.
- Remote migration history contains eight deployed migrations: three foundation, two transportation, and three forward-only transportation corrections.
- Before transport deployment, read-only counts found zero Auth users/identities and Storage objects/buckets, and no transportation tables. After deployment, read-only checks confirmed zero Auth users, one `demo` runtime-settings row, RLS enabled on all 12 transport/settings tables, 26 postgres-owned SECURITY DEFINER functions with empty search paths, scoped geometry policies, private settings-table ACLs, and an authenticated-only tracking-policy RPC.
- The already-recorded `supabase backups list` result was empty, with PITR disabled. The project owner explicitly accepts this limited risk for the empty development-only foundation deployment; do not repeat the backup check. Production backup requirements are unchanged.
- The CLI can produce a logical schema dump, but Supabase documents that these dumps omit Auth/Storage schema changes and migration history. No dump was created; this was not treated as an adequate substitute for a verified project restore point ([Supabase backup documentation](https://supabase.com/docs/guides/platform/backups)).
- Hosted pgTAP is installed in schema `extensions`, version `1.3.3`.
- The fresh explicit-ref `db push --dry-run --skip-vault` listed exactly the two approved transportation migrations; `db push --yes --skip-vault` applied both successfully.
- After the transportation test failure, a fresh CLI v3.8.0 dry run against the explicit development reference listed only `20270101110000_fix_transport_rpc_output_column_ambiguity.sql`. It remains unapplied. Read-only counts after the failed test confirmed zero Auth users, identities, profiles, college domains, buses, routes, assignments, route points, stops, reservations, trips, latest locations, location receipts, tracking rows, and completion requests.
- Foundation remote lint previously reported `No schema errors found`. A post-transport lint attempt did not reach linting: CLI database authentication failed for `cli_login_postgres` (SQLSTATE `28P01`). This is an unresolved validation/tool credential issue, not a reported SQL lint error.
- `supabase test db --yes --remote=bdinqnoxrguzkkqrdesp ...` stopped with `DockerRunError: docker: command not found (podman also not found)`. The pgTAP runner did not start and no assertions ran. This CLI invocation needs a local Docker/Podman runtime for `pg_prove`, even with a remote database target.
- The test file remains one SQL file with `BEGIN` and a final `ROLLBACK`. Supabase's pgTAP guide documents that transaction pattern. Since `pg_prove` did not launch, runtime transaction behavior and assertion results are unverified. No fixture changes remain, confirmed by post-attempt counts.
- The 41-assertion transport suite covers schema/ACL/RLS, approved tracking settings, route-geometry environment isolation, stale-location rejection and core lifecycle behavior. The user reports that the Dashboard runner `002_transport_and_trip_operations_dashboard.sql` passed 41/41 after the deployed forward corrections; fixture cleanup was confirmed. The separate CLI pgTAP path still requires Docker/Podman, which is unavailable.

### Local history/replay migration test (not run)

The forward-only migration is `20270102180000_add_location_history_and_historical_eta.sql`. Its transaction-scoped Dashboard runner is `supabase/sql-editor/003_history_and_eta_dashboard.sql` with a 30-assertion plan and final `ROLLBACK`. It covers append-only table ACL/RLS, snapshot creation, authorized/idempotent history recording, null-sample rejection, Driver ownership, Student raw-history denial, completed-trip listing, environment isolation, simulation exclusion, the five-sample ETA minimum and preservation of existing trip/location operations.

This runner has not been executed against either a local database or the hosted project. Do not count its assertions as passed. After separately reviewing and approving the migration, apply it only to the designated development project, then run the complete SQL Editor file in one transaction on that same project and verify its `SUMMARY` row reports planned/reported/passed `30` and failed `0`. Confirm rollback fixture cleanup with read-only checks. Do not use `db push`, `db reset`, or migration repair without explicit approval.

### Development-only no-backup exception

The three initial foundation migrations may be applied to SmartTrack development project `bdinqnoxrguzkkqrdesp` without a restorable backup only while every condition below is verified immediately before application:

- No application relations or real user data exist.
- Auth users and identities and Storage objects and buckets are absent.
- Remote migration history is empty.
- All three migration files are preserved locally and unchanged from the reviewed set.
- The explicit-project CLI dry run succeeds and lists exactly those three migrations.
- The user has explicitly accepted the limited recovery risk (approved for this deployment).

If any condition fails, stop. This exception does not authorize applying migrations without adequate recovery to production or any other project. For a failure, stop immediately, inspect migration history and actual schema state read-only, then propose a reviewed forward correction. No destructive recovery, reset, or migration-history repair is authorized.

## Hosted development validation

Supabase CLI v3.8.0 exposes `--remote` for both `test db` and `db lint`. Remote lint does not need Docker, but the remote `test db` command still needs Docker/Podman locally to run `pg_prove`; this environment has neither, and Docker installation is prohibited.

All commands below except `test db` were run successfully against the explicit development reference. The pgTAP command was attempted but could not start because its local `pg_prove` container runtime is missing:

```powershell
.\node_modules\.bin\supabase.cmd migration list --remote=bdinqnoxrguzkkqrdesp
.\node_modules\.bin\supabase.cmd db push --dry-run --skip-vault --remote=bdinqnoxrguzkkqrdesp
.\node_modules\.bin\supabase.cmd db push --yes --skip-vault --remote=bdinqnoxrguzkkqrdesp
.\node_modules\.bin\supabase.cmd migration list --remote=bdinqnoxrguzkkqrdesp
.\node_modules\.bin\supabase.cmd db query --yes --remote=bdinqnoxrguzkkqrdesp "CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;"
.\node_modules\.bin\supabase.cmd db lint --remote=bdinqnoxrguzkkqrdesp --schema public --fail-on warning
.\node_modules\.bin\supabase.cmd test db --yes --remote=bdinqnoxrguzkkqrdesp supabase/tests/database/001_account_foundation.test.sql
```

The migration command was executed with the CLI-required `--yes` confirmation and `--skip-vault`; all three migrations succeeded. pgTAP was enabled using the documented `CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;` SQL procedure. The test command above was attempted but could not start without Docker/Podman. Do not rerun it in this environment unless the runner prerequisite is otherwise met.

### Fixture and rollback safety

The pgTAP file uses a top-level `BEGIN` and a final `ROLLBACK`. Its Auth fixtures are direct, synthetic rows using `.example.invalid` addresses; it does not call Auth signup, configure email, or create persistent development accounts. Domain, Auth-user, profile, DDL, role, and RLS probes are intended to exist only within the test transaction.

The test file has one top-level `BEGIN` and final `ROLLBACK`. Its Auth fixtures are direct `.example.invalid` rows; it does not call Auth signup. The CLI `pg_prove` runner could not start without Docker/Podman. The owner later executed the Dashboard runner and confirmed transaction rollback and zero leftover Auth users, profiles, domains, probe table, and probe sequence. Rollback does not undo external effects from non-transactional extensions, external calls, or out-of-transaction triggers; this suite must not invoke those.

### Alternate runner while local CLI runner is unavailable

pgTAP is already enabled, but the CLI `test db` runner needs local Docker/Podman. The Dashboard-compatible copy is [`001_account_foundation_dashboard.sql`](../supabase/sql-editor/001_account_foundation_dashboard.sql). It preserves the original 82 assertion calls and fixture setup, captures the pgTAP plan/assertion/finish output in a temporary table, and emits all captured rows plus planned/passed/failed totals in one `SELECT` before `ROLLBACK`. The authoritative source file [`001_account_foundation.test.sql`](../supabase/tests/database/001_account_foundation.test.sql) is unchanged. The owner confirmed the runner's consolidated results and rollback; aggregate assertion acceptance is pending inspection of the summary row.

#### Owner-operated SQL Editor run

The project owner ran the complete Dashboard file as one submission in the SQL Editor for project `bdinqnoxrguzkkqrdesp`. The owner reported 84 result rows and confirmed cleanup; record acceptance only after inspecting the summary values listed below.

1. Confirm the Dashboard project reference is `bdinqnoxrguzkkqrdesp` before opening SQL Editor.
2. In the existing result grid, inspect the final row with `result_type = SUMMARY`. Verify `planned_assertions = 82`, `reported_assertions = 82`, `passed = 82`, and `failed = 0`; `detail` repeats the counts. Also verify the plan and all assertion rows show `ok`, with no SQL errors or failure diagnostics.
3. If the original result grid remains open but the summary is below the visible area, scroll to the bottom or export/copy the existing 84 rows and inspect the row where `result_type` is `SUMMARY`. Do not rerun merely because the summary is off-screen.
4. If the grid/result data is no longer available, the temporary capture table was removed by `ROLLBACK`; the summary cannot be queried afterward. Only then rerun the same complete Dashboard file once to recreate the output. The script's synthetic fixtures remain transaction-scoped and the previously confirmed cleanup makes that rerun safe under the same project and unchanged file.
5. After inspecting the output, run the read-only fixture checks below:
```sql
SELECT count(*) AS leftover_auth_users
FROM auth.users
WHERE id IN (
  '11111111-1111-4111-8111-111111111111',
  '22222222-2222-4222-8222-222222222222',
  '33333333-3333-4333-8333-333333333333',
  '44444444-4444-4444-8444-444444444444',
  '55555555-5555-4555-8555-555555555555',
  '66666666-6666-4666-8666-666666666666',
  '77777777-7777-4777-8777-777777777777',
  '88888888-8888-4888-8888-888888888888',
  '99999999-9999-4999-8999-999999999999'
);

SELECT
  to_regclass('public.smarttrack_default_privilege_probe') AS leftover_probe_table,
  to_regclass('public.smarttrack_default_privilege_probe_seq') AS leftover_probe_sequence;

SELECT count(*) AS leftover_test_domain
FROM public.college_domains
WHERE domain = 'foundation.example.invalid'
  AND environment = 'demo';
```

All counts must be zero and both `to_regclass` values must be `NULL`. If any fixture remains or the runner's output is unclear, stop and report the actual result; do not claim a pass or rerun blindly.

The 84-row output, recorded aggregate, and confirmed cleanup show the consolidated runner and rollback path operated as intended. Foundation validation is accepted. Do not use `supabase db query --file` unless its remote multi-statement transaction semantics are independently confirmed. Do not install Docker/Podman or another laptop database tool.

### Transportation suite (retest pending)

The transport suite and its Dashboard wrapper are [`002_transport_and_trip_operations.test.sql`](../supabase/tests/database/002_transport_and_trip_operations.test.sql) and [`002_transport_and_trip_operations_dashboard.sql`](../supabase/sql-editor/002_transport_and_trip_operations_dashboard.sql). The plan is 41 assertions, including approved tracking policy values, stale-location rejection, demo-route geometry isolation, and caller authorization. The first owner-operated run failed before acceptance at the ambiguous `status` reference in `reserve_bus`; rollback and zero-fixture cleanup were verified. After approval and application of the corrective migration, rerun the unchanged Dashboard file, inspect the `SUMMARY` row for `planned_assertions = 41`, `reported_assertions = 41`, `passed = 41`, `failed = 0`, and confirm fixture cleanup.

## Migration failure recovery

- Save the dry-run output and verify the remote migration history immediately before application.
- For production, require a confirmed adequate recovery mechanism before migration. For this specific empty development project, apply the accepted no-backup exception only when all preconditions are freshly verified.
- Apply only the reviewed foundation migrations to the development project. Each migration is transaction-wrapped; a failure inside a migration should roll back that migration, but earlier successfully committed migrations can remain applied.
- On any error, stop. Do not run `db reset`, `migration repair`, or a destructive cleanup. Read the remote migration list and inspect the failing SQLSTATE/catalog state using read-only queries.
- If an earlier migration committed, inspect the actual state and propose a reviewed forward corrective migration. No destructive recovery or rollback is authorized; never edit remote migration history to conceal a partial application.
- For production changes, take or confirm an approved recoverable database backup/snapshot before changing the hosted database. Do not assume point-in-time restore or plan-level backup availability.
- A CLI logical schema dump is not assumed to be a complete project restore because it omits Auth/Storage schema changes and migration history. Confirm the project's actual restorable backup/PITR point or a separately approved and tested recovery plan.
- Re-run dry-run and the relevant validation after a reviewed correction; do not retry an uncertain operation until remote history and schema state are known.

## Migration tests

- Fresh migration succeeds.
- Migration is repeatable or protected by a migration system.
- Enum and constraint names are stable.
- Foreign-key deletes do not expose or orphan private trip data.
- Partial unique indexes exist and are verified.
- RLS is enabled for every protected table.
- Realtime publication includes only the allowed projection table.
- No service-role key is present in repository or app configuration.
- RPC functions default to no public/anonymous execution and required authenticated grants are verified.
- `student_bus_tracking` is a physical published table with RLS, not an ordinary view.

## Authentication tests

- Student signup with exact approved domain succeeds in configured demo environment.
- Unapproved domain is denied.
- `student@college.edu.evil.example` is denied.
- `student@evilcollege.edu` is denied.
- Case-normalized exact domain succeeds only if approved.
- Unverified student receives no tracking.
- Disabled student receives no tracking.
- Pre-approved driver receives driver access.
- Public driver signup is denied.
- A student cannot set `account_profiles.role = driver`.
- A student cannot set `college_verified = true`.
- A student cannot set `enabled = true` to bypass disabled state.
- Email re-verification re-checks the exact approved domain.
- Password recovery works and expired/invalid links are denied.
- Recovery response does not disclose account existence.
- Session restoration resolves the trusted role.
- Logout/account change prevents further location operations.

## RLS tests

For each test, execute as anonymous, student, driver, maintainer and a second user.

- Anonymous account read is denied for all protected data.
- Student profile read is own-row-only.
- Student cannot read other profiles.
- Student cannot read reservations or trips.
- Student can read only enabled permitted buses/routes/stops.
- Student tracking projection contains no driver, email, phone or private account fields.
- Student cannot read `trip_latest_locations`.
- Student cannot subscribe to private tables.
- Unverified student cannot read projection.
- Disabled student cannot read projection.
- Driver can read only own reservations/trips.
- Driver cannot read another driver's reservation/trip.
- Driver cannot perform direct location table inserts.
- Direct trip or reservation mutation is denied.
- Anonymous RPC execution is denied.
- Authenticated users can execute only operation classes permitted by their role.
- SECURITY DEFINER helper and RPC functions use an empty search path and reject mismatched authorization state.
- Maintainer can perform only approved recovery/provisioning operations.
- Simulation data is denied in production environment.
- Production data is denied in demo environment if environment isolation is implemented by separate projects or strict environment constraints.

## Reservation concurrency tests

- Two drivers reserve the same bus concurrently; exactly one succeeds.
- Reservation winner can cancel or start.
- Loser receives `BUS_UNAVAILABLE` or `RESERVATION_CONFLICT`.
- Two buses concurrently reserved by one driver; exactly one succeeds.
- One driver cannot hold two active reservations.
- Cancel owner succeeds and releases active partial index.
- Cancel non-owner fails.
- Cancel completed or in-trip reservation fails.
- Repeated cancel with matching idempotency key is safe.
- Repeated cancel with mismatched key is denied or safely conflict.
- Reservation retry returns the same reservation when ownership/key match.
- Reservation retry cannot release another driver's later reservation.
- Maintainer recovery makes abandoned reservation terminal and releaseable.
- A trip cannot match a bus, driver or route different from its reservation.

## Trip start tests

- Start requires owner, enabled status, bus enabled and reserved state.
- Non-owner cannot start.
- Start without owned reservation is denied.
- Start creates exactly one trip.
- Repeated start with matching key returns the same trip.
- Repeated start with mismatched key does not duplicate the trip.
- One active trip per bus is enforced.
- One active trip per driver is enforced.
- Real trip cannot start in demo-only? Approved demo and production separation must be explicit.
- Simulation trip cannot start in production.
- Simulation trip cannot overwrite production location projection.
- Route mismatch rejects start.
- Invalid mode rejects start.

## Trip location tests

- Active owner can upload valid real location.
- Non-owner cannot upload.
- Student cannot upload.
- Terminal trip location is rejected.
- Cancelled/recovered trip location is rejected.
- Wrong reservation/trip pairing is rejected.
- Invalid latitude or longitude is rejected.
- Future timestamp is rejected.
- Timestamp outside approved bounds is rejected.
- Capture timestamp older than latest is rejected.
- Capture timestamp equal to latest is handled according to approved dedupe policy.
- Wrong mode is rejected.
- Late update cannot regress latest projection.
- Repeated `client_update_id` returns an acknowledged duplicate without republishing stale data.
- Dedupe receipts are scoped to `(trip_id, client_update_id)`, not to the entire app or bus.
- A delayed older request with a new `client_update_id` cannot overwrite a newer accepted location.
- Removing expired dedupe receipts does not affect the latest position, but is tested against approved retry-window behavior.
- Equal capture timestamps follow an explicitly approved duplicate or dedupe rule.
- Active simulation trip updates only demo projection.
- Accuracy and speed values outside approved ranges are rejected if ranges are defined.
- Direct location table writes are denied.
- No student payload exposes private driver metadata.

## Trip completion tests

- Owner can complete active trip.
- Cancel dialog cancel leaves trip active.
- Non-owner cannot complete.
- Completion atomically sets trip terminal and reservation terminal/released.
- Completion updates student projection to inactive/trip-ended.
- Repeated end with matching key returns the acknowledged result.
- Repeated end cannot free a later reservation.
- End during stale GPS does not auto-release incorrectly; stale GPS does not drive server completion.
- Offline completion request stops local collection immediately.
- Pending completion remains local until server acknowledgment.
- Retry completion after reconnect is safe.
- Reconnect cannot restart a terminal trip.
- Terminal trip rejects old location writes.
- Maintainer recovery terminalizes abandoned trip and denies old owner writes.

## Student projection and freshness tests

- Waiting state: active trip with no location.
- Live state: recent valid captured position.
- Delayed state: older than approved live threshold.
- Offline state: older than approved offline threshold.
- Inactive state: no active trip.
- Simulation label remains visible as a separate mode.
- Stale marker is labelled last-known and not live.
- ETA is suppressed for stale/offline data.
- Bus switching clears local old bus state.
- Realtime resync after reconnect matches direct read.
- Realtime payload contains no private fields.
- Realtime payload includes only the restricted projection columns, including no driver or reservation identifiers.
- A Postgres Changes subscription is authorized by RLS and initial read resync is tested after reconnect.
- Freshness status ages locally even without a Realtime event.

## ETA tests

- Deterministic route distance/speed examples produce rounded ETA.
- ETA recalculates on position or stop change.
- Stop ahead/reached/passed/uncertain behavior.
- Missing/stale GPS produces unavailable.
- Missing geometry produces unavailable.
- Off-route position produces unavailable.
- Unusable speed produces unavailable or approved fallback only.
- Loops/intersecting segments are tested with route direction and progress fixtures.
- No traffic or AI prediction dependency exists.
- Existing local ETA tests remain passing.
- Projection supplies a permitted optional speed; missing/unusable speed produces unavailable unless an approved fallback is defined.

## Performance and reliability tests

- Representative normal-network update appears in student UI within 5 seconds for at least 95% of accepted updates.
- Bus-switch subscription cleanup leaves no old-bus updates.
- Status age is computed even with no new Realtime events.
- Concurrent student reads remain RLS-safe.
- Test capacity only after bus/student concurrency assumptions are supplied.

## Evidence template

Each test record must contain:

- Test ID / PRD AC ID
- Migration or commit
- Environment
- Device model and Android version
- Role and account state without secrets
- Network conditions
- Input fixture
- Expected result
- Actual result
- Pass/fail
- Logs/screenshots with personal data removed
- GPS gap, latency or battery result if applicable
- Defect and owner
- Retest result

