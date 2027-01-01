# SmartTrack Backend Architecture and Security Audit

Status: audit complete; its implementation-status statement below reflects the state at audit time. Since then, the reviewed Phase 1 foundation migrations have been applied only to the development project `bdinqnoxrguzkkqrdesp`; later backend stages remain unimplemented.

Audit basis:

- PRD and supporting architecture, technology, testing and deployment documents.
- Existing planning documents.
- Existing Expo/React Native mock source.

## Verdict

**FAIL for implementation readiness.**

The planning package has the correct overall boundaries, but it has critical or high-severity gaps in RPC privilege, demo/production isolation, cross-table consistency and Realtime freshness design. These must be corrected before SQL or application implementation.

Finding counts:

- CRITICAL: 4
- HIGH: 5
- MEDIUM: 4
- LOW: 2
- Total: 15

## Confirmed architectural decisions

- One Android application, two authorized experiences.
- Supabase Auth and PostgreSQL remain the approved backend.
- Supabase Realtime is the approved student update mechanism.
- Student GPS collection is out of scope.
- Real driver GPS is allowed only during an active real trip.
- Simulation is demo-only and must not overwrite production data.
- Student seat/passenger reservations are not required and are absent.
- `trips`, `reservations`, `trip_latest_locations` and `account_profiles` are private operational records.
- `student_bus_tracking` should be a physical PostgreSQL table to support Postgres Changes subscriptions.
- Latest position only is the current deployed behavior. Full GPS history and authorized replay are now approved scope; retention, replay authorization/window and audit rules remain TBD before implementation.
- Terminal trips reject later location writes.

## Findings

### BAA-01 — RPC functions are not explicitly denied to anonymous users

- Severity: CRITICAL
- Affected documents: `AUTH_AND_SECURITY.md`, `API_CONTRACTS.md`, `BACKEND_IMPLEMENTATION_PLAN.md`
- Description: The design relies on RLS and function authorization logic but does not explicitly revoke default PostgreSQL/Supabase RPC execution privileges.
- Evidence: PostgreSQL functions are executable by `PUBLIC` unless privileges are revoked. The original contract plan did not define revoke/grant statements.
- Recommended correction: Each function must be created with `REVOKE EXECUTE ON FUNCTION ... FROM PUBLIC, anon`; role-specific `GRANT EXECUTE` must be added for `authenticated` or the approved narrower role.
- User approval: No. This is a security correction.

### BAA-02 — Student profile and verification creation is not a complete server mechanism

- Severity: CRITICAL
- Affected documents: `AUTH_AND_SECURITY.md`, `SUPABASE_SCHEMA.md`
- Description: The plan proposes an auth trigger or signup function but does not explicitly require exact verification state, domain re-check or protected profile creation.
- Evidence: It is possible to design a trigger that creates a profile but does not revalidate verification after email changes, or accidentally leaves profile fields writable.
- Recommended correction:
  - Create profiles only through a server-maintained auth trigger or controlled signup process.
  - Set `role = student` unconditionally.
  - Set `college_verified = false` until `auth.users.email_confirmed_at` and the exact domain allow-list both pass.
  - Re-check eligibility whenever verification state or email changes.
  - Deny direct profile INSERT/UPDATE for role and eligibility fields.
- User approval: No, because it follows confirmed PRD requirements.

### BAA-03 — Trip and reservation rows can become inconsistent without composite database constraints

- Severity: CRITICAL
- Affected document: `SUPABASE_SCHEMA.md`
- Description: `trips.bus_id`, `trips.driver_id` and `trips.route_id` were independent foreign keys from `reservations`; a direct or buggy write could mismatch an owned reservation.
- Evidence: A trip can reference reservation A while storing bus B or route C unless RPC logic also catches it.
- Recommended correction:
  - Add `reservations.route_id`.
  - Add `UNIQUE(id, bus_id, driver_id, route_id)` to reservations.
  - Add a composite foreign key from trips to reservations.
  - Preserve route as a trip/reservation snapshot.
- User approval: No for technical consistency. Actual route-cardinality rules remain TBD.

### BAA-04 — Demo and production isolation is not sufficiently strong

- Severity: CRITICAL
- Affected documents: `SUPABASE_SCHEMA.md`, `AUTH_AND_SECURITY.md`, `BACKEND_IMPLEMENTATION_PLAN.md`
- Description: A free-text `environment` column and RLS could still allow cross-environment updates if RPC validation is incomplete.
- Evidence: Demo and production simulation separation is mandatory, but the plan listed environment identity as TBD and did not make separate projects a requirement.
- Recommended correction:
  - Preferred implementation: separate demo and production Supabase projects.
  - If one project is used, use a strict enum and consistent environment fields, plus RPC validation and separate demo IDs, without relying on RLS alone.
- User approval: Required for environment architecture.

### BAA-05 — Location updates lack a stored duplicate-upload key

- Severity: HIGH
- Affected documents: `SUPABASE_SCHEMA.md`, `API_CONTRACTS.md`, `DATABASE_TEST_PLAN.md`
- Description: Network retries could replay a location request, and the API plan did not persist a dedupe key.
- Evidence: `client_update_id` was accepted but absent from `trip_latest_locations`.
- Recommended correction:
  - Add `client_update_id` as a required unique key per trip.
  - Return an acknowledged duplicate without republishing the same update.
  - Retain the key only for the latest location/MVP dedupe window; retention policy remains TBD.
- User approval: No.

### BAA-06 — The proposed stored tracking-status snapshot can become stale

- Severity: HIGH
- Affected documents: `SUPABASE_SCHEMA.md`, `API_CONTRACTS.md`
- Description: A PostgreSQL row cannot automatically age a Live position into Delayed or Offline at elapsed time boundaries.
- Evidence: The plan stored `tracking_status` but proposed no approved scheduled worker or threshold.
- Recommended correction:
  - Keep `student_bus_tracking` as a physical table.
  - Remove the stored authoritative `tracking_status` field.
  - Compute Waiting/Live/Delayed/Offline/Inactive in the app from active trip state, `captured_at`, and approved thresholds.
  - Recompute status by timer even when no Realtime event arrives.
- User approval: Required for thresholds, not for the mechanism.

### BAA-07 — The bus/route assignment model needs effective dates and one-active-assignment enforcement

- Severity: HIGH
- Affected documents: `SUPABASE_SCHEMA.md`, `BACKEND_IMPLEMENTATION_PLAN.md`
- Description: The junction table preserved no historical effective period and did not unambiguously enforce one active assignment.
- Evidence: It was unclear whether a bus could have multiple active routes or whether a trip remains connected to an old route after reassignment.
- Recommended correction:
  - Add `effective_from` and `effective_to`.
  - Require no more than one active assignment per bus for the MVP planning model.
  - Store route snapshots in reservations and trips.
- User approval: Required only if the college needs multiple active routes per bus.

### BAA-08 — Offline completion needs durable local state and server idempotency

- Severity: HIGH
- Affected documents: `API_CONTRACTS.md`, `DATABASE_TEST_PLAN.md`
- Description: The plan documented retry behavior but did not specify a durable Android pending-end record or restoration of the original idempotency key.
- Evidence: Network loss can occur before or after the RPC commits, leaving the client unable to distinguish pending, acknowledged or unknown server state.
- Recommended correction:
  - Persist a minimal approved pending-end record locally.
  - Persist `trip_id`, `reservation_id`, `idempotency_key` and requested time.
  - Stop local GPS immediately.
  - Retry `retry_end_trip` without changing or losing the key.
  - Never claim release until acknowledged.
- User approval: No for mechanics. Exact secure local-storage adapter remains TBD.

### BAA-09 — `SECURITY DEFINER` requirements lack a complete hardening contract

- Severity: HIGH
- Affected documents: `AUTH_AND_SECURITY.md`
- Description: Security-definer helper functions were proposed but did not explicitly require fixed search paths or internal reauthorization.
- Evidence: Missing `search_path` hardening and internal authorization checks can create privilege-escalation risk.
- Recommended correction:
  - Use `SET search_path = ''`.
  - Fully qualify all schema objects.
  - Recheck `auth.uid()`, role, enabled state and ownership inside each function.
  - Keep privileged functions inaccessible to `PUBLIC` and `anon`.
- User approval: No.

### BAA-10 — The projection omits speed information required by the ETA flow

- Severity: MEDIUM
- Affected documents: `SUPABASE_SCHEMA.md`, `API_CONTRACTS.md`
- Description: The private location table contains optional `speed_kmh`, but the student projection did not expose it.
- Evidence: Existing frontend ETA logic accepts a single `speedKmh` value and cannot derive a real usable speed from the projection without a backend contract.
- Recommended correction:
  - Include optional `speed_kmh` in `student_bus_tracking`.
  - Suppress ETA when it is missing or unusable unless an explicitly approved fallback is defined.
- User approval: Required for fallback/calibration.

### BAA-11 — Test coverage lacks RPC privilege and duplicate location cases

- Severity: MEDIUM
- Affected documents: `DATABASE_TEST_PLAN.md`
- Description: The test plan covered RLS and data operations but did not originally verify default RPC privileges or duplicate location replay.
- Evidence: The audit gap is in explicit test statements.
- Recommended correction: Add anonymous RPC denial, role-grant verification, duplicate `client_update_id`, equal timestamps and repeated completion-key tests.
- User approval: No.

### BAA-12 — The frontend mock role state can be mistaken for backend role authorization

- Severity: MEDIUM
- Affected documents: `App.tsx`, `LoginScreen.tsx`, `SmartTrackApp/src/*`
- Description: The app currently selects Student or Driver locally through two demo buttons.
- Evidence: `role` is React state and does not consult Supabase or `account_profiles`.
- Recommended correction:
  - Replace mock role selection with session restoration and `get_my_authorization`.
  - Keep demo role preview only behind an explicit demo build/configuration.
  - Remove insecure mock role selection from authenticated builds.
- User approval: No. This is required by confirmed PRD security.

### BAA-13 — Frontend types do not yet match backend lifecycle state

- Severity: MEDIUM
- Affected documents: `src/models/smartTrack.ts`, `src/data/mockData.ts`, backend API contracts
- Description: Mock types omit server timestamps, environment, pending completion, route snapshot and reconnect state.
- Evidence: Frontend types use local `Date.now()` and boolean/state names rather than server acknowledgment fields.
- Recommended correction:
  - Replace mock types with versioned API DTO types.
  - Include server trip state, reservation state, completion pending/acknowledged state, location capture/receipt times and private/public split.
- User approval: No.

### BAA-14 — Route stop ordering is preserved but assignment changes need historical consistency

- Severity: LOW
- Affected documents: `SUPABASE_SCHEMA.md`
- Description: Ordered stops and route points are unique by sequence, but assignments have no effective dates in the original plan.
- Evidence: Historical trip route snapshots can otherwise drift from current route assignment.
- Recommended correction: Keep ordered uniqueness and effective assignment dates as specified in BAA-07.
- User approval: No.

### BAA-15 — Some implementation sequencing is redundant or too coarse

- Severity: LOW
- Affected documents: `BACKEND_IMPLEMENTATION_PLAN.md`
- Description: RLS was scheduled after all tables and Realtime after RPCs, which is not unsafe but can delay security checks.
- Evidence: The migration plan was a list rather than a security-gated sequence.
- Recommended correction:
  - Enable RLS as soon as each protected table is created.
  - Revoke RPC execution during function creation.
  - Verify RLS/RPC grants before seed or app integration.
- User approval: No.

## Database architecture audit

### Tables that are necessary

- `account_profiles`
- `college_domains`
- `buses`
- `routes`
- `route_points`
- `stops`
- `bus_route_assignments`
- `reservations`
- `trips`
- `trip_latest_locations`
- `student_bus_tracking`
- `trip_completion_requests`

### Table redundancy or simplification

- `trip_latest_locations.environment` is redundant if all demo/production data is separated by project. It is removed from the corrected design.
- `trip_latest_locations.mode` and `bus_id` are redundant because they belong to the associated trip and may diverge. They are removed.
- `tracking_status` should not be stored. It is time-dependent and can be falsely live.
- `college_domains` is necessary for exact server validation.
- `trip_completion_requests` is necessary unless an equivalent idempotency key is stored durably on a transaction terminal record.

### Database constraints required before implementation

- Partial unique active reservation per bus.
- Partial unique active reservation per driver.
- Partial unique active trip per bus.
- Partial unique active trip per driver.
- Unique reservation trip.
- Composite reservation/trip foreign key.
- Route snapshot on reservation and trip.
- Coordinate range constraints.
- Terminal trip ended timestamp constraint.
- Duplicate location key unique per trip.

## Lifecycle trace

1. Student or driver authenticates.
2. The server resolves profile, role, enabled state and student verification.
3. An enabled driver lists permitted buses.
4. The driver reserves a bus by RPC.
5. PostgreSQL locks the bus/driver state and partial unique indexes prevent races.
6. The owner prepares and starts a trip.
7. Start atomically creates one trip and moves reservation to `in_trip`.
8. Real or simulation location writes are accepted only by a matching active trip.
9. Location RPC updates latest private location and `student_bus_tracking` in the same transaction.
10. End or retry RPC atomically completes trip and reservation.
11. Projection becomes inactive/trip-ended and no longer exposes live tracking.
12. Maintainer recovery may terminalize abandoned state and old writes are denied.

### Concurrency findings

- Two competing reservations are protected by partial unique indexes and row-locking RPC.
- One-driver/multiple-bus requests are protected by the active reservation partial unique index.
- Duplicate reservation/start/cancel/end requests require idempotency keys and terminal-state checks.
- Application/network failure is handled by local pending-end state and server retry RPC.
- Application termination uses reconciliation RPC.
- Logout stops local collection but must not release server state until the server acknowledges completion or maintainer recovery.
- Unauthorized operations must fail by profile, ownership and trip-status checks independent of RLS.

## Realtime audit

`student_bus_tracking` should be a physical table. Ordinary views are not directly suitable for the RLS-controlled Postgres Changes design described in the PRD. The table should be updated transactionally in the same operations that start, update or end the trip.

Student access:

- Student must be verified and enabled.
- RLS must allow only enabled environment rows.
- Realtime and direct SELECT must use the same RLS logic.
- No private driver or reservation fields are present.

Reconnect:

- The app first performs a direct authoritative read.
- The app then subscribes or reconciles selected-bus state.
- Bus switching clears old route, position, stop selection, ETA and subscription.

Invalid updates:

- Validate coordinates, timestamp, mode, ownership and active terminal state.
- Reject out-of-order captures.
- Dedupe repeated `client_update_id`.
- Never regress stale position.

Completed trips:

- Set projection trip to inactive and clear or label last-known position appropriately.
- Do not leave `trip_id` active or coordinates marked Live.

## Frontend compatibility audit

### Required integration changes

- Replace local role selection with server authorization resolution.
- Replace mock reservation/trip state with RPC calls.
- Replace mock location data with Realtime plus direct resync.
- Replace bus switch state with explicit unsubscribe and cache clearing.
- Add loading, unavailable, conflict, permission, pending-end and expired-session states.
- Use backend route geometry and ordered stops rather than hard-coded mock routes.
- Use server capture/receipt timestamps for freshness.
- Add optional projection speed or explicitly reject ETA when speed is unavailable.

### Frontend mismatches

- `smartTrack.ts` lacks environment and server receipt/pending-state fields.
- Mock trip state includes `not_started`, which is not a database trip state and should be represented as reservation state plus no trip.
- Mock route data may not match real route snapshots.
- Student map is a placeholder and cannot demonstrate Realtime or map attribution.
- Mock role/profile controls are not authentication.

## Testing coverage audit

The test plan covers the principal database and lifecycle cases. It now needs the added privilege, duplicate, cross-table, Realtime and environment-isolation tests from BAA-01, BAA-04, BAA-05 and BAA-06.

Physical Android tests remain separate:

- locked/minimized real GPS
- force-stop and permission revocation
- foreground notification
- offline end and application restart
- battery and GPS gaps

## Implementation readiness

### Confirmed architectural decisions

- Physical restricted tracking projection.
- RLS plus RPC-only mutation.
- Partial unique index concurrency protection.
- Transactional trip and reservation lifecycle.
- Idempotency and replay protection.
- Demo/production separation required.
- No student seat reservations.

### Remaining implementation blockers

- Supabase demo environment credentials and access.
- Exact college domain allow-list.
- Real route/bus/stop data.
- Secure session adapter approval.
- Android verification/recovery deep links.
- Environment isolation approval.
- Route assignment cardinality confirmation.
- Captured timestamp bounds and late-update policy.
- Freshness thresholds.
- GPS update/retention policy remains TBD.
- ETA fallback and calibration.
- Maintainer recovery/driver provisioning process approval.

### Decisions requiring user approval

1. Separate demo and production Supabase projects or one project with strict isolation.
2. Exact bus/route cardinality if it can exceed one active route per bus.
3. Freshness thresholds.
4. Captured timestamp bounds and clock-skew allowance.
5. Location history, duplicate-key retention and cleanup policy.
6. ETA speed fallback and route/stop tolerances.
7. Reserved-trip expiry and maintainer recovery policy.
8. Secure session-storage package and Android deep-link routes.

### Decisions that can remain TBD during initial implementation

- Exact device matrix.
- Production capacity and quotas.
- Distribution method.
- Final route geometry source.
- Formal test framework and coverage threshold.
- Retention cleanup schedule.
- Optional analytics and operational reporting remain out of scope.

### Required external credentials and data

- Demo Supabase project configuration.
- Production Supabase project access only after approval.
- College domain allow-list.
- Demo and real bus/route/stop data.
- Android package/signing information.
- Approved Auth deep links and email templates.
- Supplied secure credentials outside source control.

## Acceptance criteria for the first backend implementation stage

The first stage may begin only after:

1. Demo Supabase access is available.
2. Environment isolation is approved.
3. One active route assignment per bus is confirmed or a different cardinality is approved.
4. Schema, RPC privilege and composite constraints are accepted.
5. College domain is supplied or demo-only production signup is explicitly closed.

The first stage is complete when:

1. Profile, role and exact-domain verification tests pass.
2. RLS blocks anonymous/unverified/student/other-driver access.
3. RPC execution is denied for PUBLIC and anon.
4. Concurrent reservation tests pass.
5. Trip start/end/location state transitions pass.
6. Realtime projection contains no private fields and reconnect resync passes.
7. Demo simulation cannot write production projection.

