# SmartTrack Database and Security Test Plan

Status: planning only. Test framework, device matrix and coverage thresholds remain TBD.

## Test environments

Separate:

1. Local SQL tests.
2. Isolated demo Supabase project.
3. Production Supabase project.

No demo credentials or seeded GPS positions may be copied into production.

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

