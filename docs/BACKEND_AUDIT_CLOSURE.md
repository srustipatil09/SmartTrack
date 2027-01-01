# SmartTrack Backend Audit Findings Closure

Status: this closure describes the design state at the time of the audit and does not claim implementation evidence. Since then, Phase 1 foundation migrations have been applied only to development project `bdinqnoxrguzkkqrdesp`; later implementation and complete test evidence remain outstanding.

This document closes the 15 findings in `BACKEND_ARCHITECTURE_AUDIT.md`. It does not replace or rewrite the original audit, and it does not claim implementation testing.

## Closure Summary

| Status | Count |
|---|---:|
| RESOLVED IN DESIGN | 13 |
| PARTIALLY RESOLVED | 1 |
| OPEN - USER DECISION REQUIRED | 1 |
| OPEN - TECHNICAL CORRECTION REQUIRED | 0 |
| Total | 15 |

## 15-Finding Closure Matrix

### BAA-01

- Original severity: CRITICAL
- Original problem: RPC execution privileges were not explicitly denied to anonymous and public callers.
- Correction made: Planning now requires `REVOKE EXECUTE ON FUNCTION ... FROM PUBLIC, anon` and role-specific authenticated grants.
- Exact correction location:
  - `AUTH_AND_SECURITY.md`, RLS policies section.
  - `API_CONTRACTS.md`, general RPC section.
  - `BACKEND_IMPLEMENTATION_PLAN.md`, migration sequence and authorization stage.
- Remaining unresolved issues: None in design. Actual grant names and role tests remain implementation evidence.
- Closure status: **RESOLVED IN DESIGN**

### BAA-02

- Original severity: CRITICAL
- Original problem: Server-maintained profile creation and exact-domain verification were not fully specified.
- Correction made: Profile creation is server-controlled; public signup creates only students; role and eligibility fields are denied direct client updates; verification rechecks exact normalized domain.
- Exact correction location:
  - `AUTH_AND_SECURITY.md`, Student signup, Role escalation prevention and RLS helper sections.
  - `SUPABASE_SCHEMA.md`, `account_profiles` and `college_domains`.
- Remaining unresolved issues: Actual college domains and Auth trigger/RPC implementation details.
- Closure status: **RESOLVED IN DESIGN**

### BAA-03

- Original severity: CRITICAL
- Original problem: Independent trip and reservation foreign keys could permit mismatched bus, driver or route records.
- Correction made: Reservations retain route snapshot; reservations have composite uniqueness; trips use a composite foreign key to reservation bus, driver and route.
- Exact correction location:
  - `SUPABASE_SCHEMA.md`, `reservations` and `trips` constraint sections.
  - `DATABASE_TEST_PLAN.md`, reservation and trip consistency tests.
- Remaining unresolved issues: Final SQL syntax and constraints require implementation validation.
- Closure status: **RESOLVED IN DESIGN**

### BAA-04

- Original severity: CRITICAL
- Original problem: Demo and production isolation was not strong enough.
- Correction made: Planning recommends and documents separate demo/development and production Supabase projects. An environment enum is retained for defense-in-depth but is not treated as the sole isolation boundary. Simulation is prohibited in production.
- Exact correction location:
  - `AUTH_AND_SECURITY.md`, Secret management section.
  - `SUPABASE_SCHEMA.md`, environment design principles and enum.
  - `BACKEND_IMPLEMENTATION_PLAN.md`, Supabase environment setup.
- Remaining unresolved issues: The user must approve final environment architecture and provide demo-project access.
- Closure status: **OPEN - USER DECISION REQUIRED**

### BAA-05

- Original severity: HIGH
- Original problem: Network retries lacked a persisted location dedupe key.
- Correction made: Added `location_upload_receipts` scoped by `(trip_id, client_update_id)`, and separate duplicate behavior in the upload contract.
- Exact correction location:
  - `SUPABASE_SCHEMA.md`, `location_upload_receipts` and location receipt rules.
  - `API_CONTRACTS.md`, `upload_trip_location`.
  - `DATABASE_TEST_PLAN.md`, trip location tests.
- Remaining unresolved issues: Production dedupe retention and cleanup schedule remain TBD.
- Closure status: **RESOLVED IN DESIGN**

### BAA-06

- Original severity: HIGH
- Original problem: A stored freshness status would not age automatically.
- Correction made: Removed stored-authoritative freshness status; freshness is calculated in the app from active trip state and latest accepted capture timestamp.
- Exact correction location:
  - `SUPABASE_SCHEMA.md`, `student_bus_tracking`.
  - `API_CONTRACTS.md`, Realtime subscription contract.
  - `BACKEND_IMPLEMENTATION_PLAN.md`, tracking projection stage.
- Remaining unresolved issues: Production thresholds and timer behavior require GPS testing.
- Closure status: **RESOLVED IN DESIGN**

### BAA-07

- Original severity: HIGH
- Original problem: Bus/route assignment relationships were ambiguous and could not preserve historical assignments.
- Correction made: The model defines one active assignment per bus, multiple buses per route, effective dates, historical assignment rows, and route snapshots on reservations/trips.
- Exact correction location:
  - `SUPABASE_SCHEMA.md`, `bus_route_assignments`, reservations and trips.
  - `BACKEND_IMPLEMENTATION_PLAN.md`, design approval and migration sequence.
- Remaining unresolved issues: None for the MVP planning model. If real college operations require multiple simultaneous routes per bus, that is a product decision.
- Closure status: **RESOLVED IN DESIGN**

### BAA-08

- Original severity: HIGH
- Original problem: Offline completion lacked a fully durable retry/reconciliation contract.
- Correction made: Planning defines local minimal pending-end state, immutable idempotency key, immediate stop, server retry, acknowledged release and terminal-trip reconciliation.
- Exact correction location:
  - `AUTH_AND_SECURITY.md`, Session management and Android logout sections.
  - `API_CONTRACTS.md`, `end_trip`, `retry_end_trip` and `reconcile_my_trip_state`.
  - `DATABASE_TEST_PLAN.md`, trip completion tests.
- Remaining unresolved issues: Exact secure local storage adapter, pending-record storage format and device-failure behavior remain implementation decisions.
- Closure status: **PARTIALLY RESOLVED**

### BAA-09

- Original severity: HIGH
- Original problem: SECURITY DEFINER functions lacked explicit hardening requirements.
- Correction made: Planning requires fixed empty search paths, fully qualified objects and internal revalidation of auth identity, role, enabled state and ownership.
- Exact correction location:
  - `AUTH_AND_SECURITY.md`, RLS helper functions and role escalation prevention sections.
  - `DATABASE_TEST_PLAN.md`, RLS tests.
- Remaining unresolved issues: Implementation syntax and test evidence remain pending.
- Closure status: **RESOLVED IN DESIGN**

### BAA-10

- Original severity: MEDIUM
- Original problem: The student projection did not define optional speed needed by ETA.
- Correction made: The projection includes optional `speed_kmh`; ETA is unavailable unless an approved fallback is defined.
- Exact correction location:
  - `SUPABASE_SCHEMA.md`, `student_bus_tracking`.
  - `API_CONTRACTS.md`, tracking and location output fields.
  - `DATABASE_TEST_PLAN.md`, ETA tests.
- Remaining unresolved issues: Speed fallback value and calibration remain TBD.
- Closure status: **RESOLVED IN DESIGN**

### BAA-11

- Original severity: MEDIUM
- Original problem: RPC privilege and location duplicate cases were incomplete in tests.
- Correction made: Added anonymous RPC denial, authenticated role grants, duplicate update, equal timestamp and stale request tests.
- Exact correction location:
  - `DATABASE_TEST_PLAN.md`, migration, RLS, reservation and trip location tests.
  - `AUTH_AND_SECURITY.md`, RPC grant requirements.
- Remaining unresolved issues: Test framework and execution evidence.
- Closure status: **RESOLVED IN DESIGN**

### BAA-12

- Original severity: MEDIUM
- Original problem: Frontend mock role selection could be mistaken for backend authorization.
- Correction made: Planning requires replacement by session restoration and trusted `get_my_authorization`; mock role selection is only a local demo preview and must be absent from authenticated builds.
- Exact correction location:
  - `AUTH_AND_SECURITY.md`, Role resolution and Android logout sections.
  - `API_CONTRACTS.md`, `get_my_authorization`.
  - `BACKEND_IMPLEMENTATION_PLAN.md`, frontend integration dependency.
- Remaining unresolved issues: The existing source still has mock role selection, but implementation is not authorized and it is explicitly marked mock-only.
- Closure status: **RESOLVED IN DESIGN**

### BAA-13

- Original severity: MEDIUM
- Original problem: Frontend models did not match server lifecycle fields.
- Correction made: Planning defines server DTO fields for timestamps, environment, pending completion, route snapshots and receipt state.
- Exact correction location:
  - `API_CONTRACTS.md`, read and lifecycle output fields.
  - `SUPABASE_SCHEMA.md`, reservation, trip, location and completion tables.
  - `BACKEND_ARCHITECTURE_AUDIT.md`, Frontend compatibility audit.
- Remaining unresolved issues: Actual TypeScript migration is scheduled for progressive frontend integration.
- Closure status: **RESOLVED IN DESIGN**

### BAA-14

- Original severity: LOW
- Original problem: Ordered route/stop data and historical assignment changes needed consistency.
- Correction made: Route points and stops remain unique and ordered; effective assignment dates and trip/reservation route snapshots preserve historical context.
- Exact correction location:
  - `SUPABASE_SCHEMA.md`, route points, stops and bus-route assignments.
- Remaining unresolved issues: None in design.
- Closure status: **RESOLVED IN DESIGN**

### BAA-15

- Original severity: LOW
- Original problem: Migration sequence scheduled RLS and privilege review too late.
- Correction made: Protected tables enable RLS immediately, RPC privileges are revoked/granted during function creation, and database tests precede app integration.
- Exact correction location:
  - `BACKEND_IMPLEMENTATION_PLAN.md`, migration sequence and authorization foundation.
  - `AUTH_AND_SECURITY.md`, RLS and RPC privilege sections.
- Remaining unresolved issues: Actual migration syntax and test execution.
- Closure status: **RESOLVED IN DESIGN**

## Proposed Architecture Decisions

### Environment separation

- Development/demo and production must use separate Supabase projects.
- Initial implementation creates only the development/demo environment.
- Production setup remains deferred.
- Development auth, data and Realtime channels remain separate from production.
- Simulation trips and seeded production bus IDs are prohibited in production.

This is the recommended architecture and is consistent with PRD requirement 4.2 and `DEPLOYMENT.md`.

### Bus and route assignments

- One active assignment per bus.
- Multiple buses may use the same route.
- Historical assignments remain with effective dates.
- Reservations and trips retain route snapshots.
- Active trips retain route and stop identity even if a later bus assignment changes.

This does not add student reservations or a new public feature.

### Freshness

Freshness is computed from:

```text
latest accepted captured_at
current authoritative active trip state
configured delayed threshold
configured offline threshold
```

Production thresholds remain TBD. Development fixtures may define deterministic test values, clearly labelled synthetic.

### Location timestamp validation

The server should:

- reject missing or non-finite coordinates;
- reject coordinates outside valid latitude/longitude ranges;
- reject missing or future-dated capture timestamps;
- reject capture timestamps outside configurable clock-skew bounds;
- reject capture timestamps older than the latest accepted location;
- use server `received_at` for receipt/audit purposes;
- never regress the latest location from a late queued update.

Production timestamp bounds remain TBD.

### Location deduplication

- Scope uniqueness to `(trip_id, client_update_id)`.
- Insert a receipt only after a location passes validation.
- Return an acknowledged duplicate for replay.
- Never overwrite a newer accepted location with a delayed update.
- Cleanup is deferred and must preserve an approved retry window.
- Cleanup does not alter `trip_latest_locations`.

Production cleanup duration remains TBD.

### ETA

The existing route-segment ETA remains the planning baseline. Production integration must still address:

- route direction;
- loops and intersecting segments;
- recent progress;
- reached/passed/uncertain stop state;
- unavailable stale/off-route/missing geometry behavior.

Speed fallback, route tolerance and stop tolerance remain TBD.

### Reservation expiry and abandoned trips

- Do not automatically release an active trip because GPS becomes stale.
- Do not automatically expire or terminate an abandoned reservation/trip without an approved maintainer policy.
- Network failure after an end request is reconciled by persisted idempotency and server retry.
- Maintainer recovery is terminal and restricted.
- Application termination or logout does not silently imply server completion.

The exact abandoned-trip timeout or reservation expiry policy is an unresolved production decision.

### Expo SecureStore

Expo SDK 58's bundled `expo-secure-store` is `~58.0.4` and is compatible with the existing SDK baseline.

Recommended architecture:

- Store Supabase access and refresh session JSON in SecureStore.
- Keep a single session key per demo/production app build to avoid cross-project restore.
- Handle native read/write errors as signed-out/reauthentication-required states.
- Do not store plaintext passwords or privileged credentials.
- Set Android backup behavior explicitly and securely. Because session restoration to an unintended device state is a privacy concern, `configureAndroidBackup: false` is recommended until backup behavior is approved.
- SecureStore has platform-native value-size limits and no application-defined unlimited payload behavior.
- Session refresh and expiry must be validated on each app start.
- Logout deletes session keys and pending trip state.

Package installation is deferred.

### Android authentication deep links

Separate flows:

1. Email verification:
   - route: `verify-email`
   - Supabase environment-specific redirect
   - validate token/type and verification state

2. Password recovery:
   - route: `reset-password`
   - Supabase environment-specific redirect
   - validate token/type and expiry
   - update password without account-existence disclosure

No production domain or redirect URL is proposed.

## Development-Only Fixtures

All fixtures are synthetic.

### Accounts

- One verified synthetic student.
- One synthetic enabled provisioned driver.
- One synthetic maintainer account for restricted recovery tests.
- One unverified synthetic student.
- One disabled synthetic account.

No account uses a real college identity.

### Buses

- `DEV-BUS-01`
- `DEV-BUS-02`
- `DEV-BUS-03`

These identifiers are synthetic development fixtures.

### Routes and stops

- `DEV-Route-North`, synthetic northbound route.
- `DEV-Route-East`, synthetic eastbound route.
- Synthetic stop names and ordered coordinates.

The existing mock coordinates and names must remain explicitly labelled synthetic and must not be seeded as real college data.

### Reservations and trips

- Available bus.
- Reserved bus owned by the demo driver.
- Active real trip fixture only on the development project.
- Active simulation trip with persistent simulation label.
- Terminal completed trip.
- Cancelled reservation.
- Maintainer-recovered abandoned trip.
- Pending completion fixture for offline retry testing.

### Location scenarios

- Waiting with no location.
- Valid accepted location.
- Stale location.
- Offline location.
- Future timestamp.
- Out-of-order timestamp.
- Invalid coordinate.
- Duplicate `client_update_id`.
- Terminal-trip replay.
- Unauthorized driver replay.

## Implementation Blocker Reclassification

### A. Required before initial database implementation

1. Development/demo Supabase project access and secure credential handoff.
2. Approval of separate demo and production projects.
3. Approved SQL schema/RPC design at a migration-review checkpoint.
4. Confirmation of one active route assignment per bus.
5. Synthetic fixture plan approval.
6. Environment identifier and demo-only seed rules.

Production credentials and real college data are not required for initial database implementation.

### B. Required before authentication integration

1. Development Supabase Auth configuration.
2. Demo email verification behavior.
3. Android verification and password-recovery deep-link routes.
4. Secure session-storage adapter approval.
5. Demo student-domain policy or test-only exact domain.
6. Maintainer-driver provisioning mechanism.

### C. Required before reservation and trip integration

1. Reserved-trip expiry/recovery policy.
2. Idempotency key generation and collision policy.
3. Pending completion storage architecture.
4. Approved route snapshot behavior.
5. Maintainer recovery responsibility.

### D. Required before GPS, Maps and ETA integration

1. Physical Android device and OS matrix.
2. GPS update cadence and meaningful-movement policy, pending testing.
3. Captured timestamp bounds and clock-skew allowance.
4. Location receipt cleanup retention.
5. Freshness thresholds.
6. ETA speed fallback and route/stop tolerances.
7. Google Maps project/key and Android restrictions.
8. App location permissions and foreground-service configuration.

### E. Required before production deployment

1. Production Supabase project.
2. Exact college email domains.
3. Real bus, route, stop and geometry data.
4. Production Auth/deep-link configuration.
5. Production Android package/signing and Maps restrictions.
6. Production location retention and recovery policy.
7. Privacy/consent and driver-location approval.
8. Capacity, billing, quotas and distribution method.
9. Physical-device release acceptance evidence.

### F. Can remain configurable or TBD during initial implementation

- Production freshness thresholds.
- Production GPS cadence and movement threshold.
- Clock-skew and timestamp bounds.
- Location dedupe retention and cleanup.
- ETA fallback and calibration values.
- Route/stop tolerances.
- Capacity and quota assumptions.
- EAS distribution profile.
- Exact test framework and coverage threshold.

## Finalized Implementation Sequence

### Stage 1: Development Supabase environment

- Prerequisites: approved demo project and credential handoff.
- Scope: separate demo project, Auth, Realtime and database access.
- Expected files: environment configuration documentation; no app source changes.
- Dependencies: approved environment isolation.
- Acceptance: demo project accessible and no production project/credential created.
- Tests: environment isolation check.
- Approval checkpoint: environment access and project separation.

### Stage 2: Core database schema and migrations

- Prerequisites: synthetic fixture model and approved schema.
- Scope: enum types, profiles, college configuration, buses, routes, stops, assignments, reservations, trips and projections.
- Expected files: version-controlled Supabase migrations and rollback notes.
- Dependencies: Stage 1.
- Acceptance: clean fresh migration and constraint verification.
- Tests: migration and basic table/RLS existence tests.
- Approval checkpoint: migration review.

### Stage 3: Authentication and trusted authorization

- Prerequisites: demo Auth configuration and synthetic accounts.
- Scope: profile trigger, exact-domain verification, role resolution and RLS.
- Expected files: Auth trigger/RPC migrations and test fixtures.
- Dependencies: Stage 2.
- Acceptance: role escalation denied and student verification enforced.
- Tests: auth and RLS test suite.
- Approval checkpoint: security review.

### Stage 4: Reservation and trip RPC operations

- Prerequisites: auth profile and driver provisioning in demo.
- Scope: reserve, cancel, prepare, start, reconcile and end/retry functions.
- Expected files: transactional RPC migrations.
- Dependencies: Stage 3.
- Acceptance: concurrency and retry-safe trip lifecycle.
- Tests: reservation, trip start/end and idempotency suite.
- Approval checkpoint: concurrency and terminal-state review.

### Stage 5: Location storage and Realtime projection

- Prerequisites: Stage 4 and synthetic location fixtures.
- Scope: latest location, dedupe receipts, projection table and Realtime publication.
- Expected files: location RPC/projection migrations.
- Dependencies: Stage 4.
- Acceptance: authorized location updates and privacy-safe projection.
- Tests: location ordering, dedupe and Realtime RLS suite.
- Approval checkpoint: payload privacy review.

### Stage 6: Database security and concurrency testing

- Prerequisites: completed migrations and RPC contracts.
- Scope: full RLS, RPC grant and concurrency test suite.
- Expected files: test SQL/scripts.
- Dependencies: Stages 2-5.
- Acceptance: no anonymous/private/role-escalation access and all race tests pass.
- Tests: full database test plan.
- Approval checkpoint: database release gate.

### Stage 7: Progressive frontend-backend integration

- Prerequisites: approved API DTOs and demo environment.
- Scope: replace mock auth/role state and reservation/trip state.
- Expected files: app service/client files and screen state changes.
- Dependencies: Stage 6.
- Acceptance: mock UI remains explicitly demo-only and no hidden auth bypass.
- Tests: screen integration and error-state tests.
- Approval checkpoint: frontend contract review.

### Stage 8: Android authentication/session testing

- Prerequisites: SecureStore package approval and deep-link configuration.
- Scope: session persistence, verification, recovery, logout and restart.
- Expected files: app auth client/session adapter and app-link configuration.
- Dependencies: Stage 7.
- Acceptance: secure restore and signed-out failure recovery.
- Tests: Android auth/deep-link test matrix.
- Approval checkpoint: auth implementation review.

### Stage 9: GPS and background tracking

- Prerequisites: Android device, permissions and approved foreground service.
- Scope: real and demo location lifecycle.
- Dependencies: Stage 8 plus location RPC.
- Acceptance: authorized active-trip collection and immediate stop.
- Tests: physical-device background/lock/logout/permission tests.
- Approval checkpoint: critical background GPS gate.

### Stage 10: Maps and ETA integration

- Prerequisites: Maps configuration and real or synthetic route data.
- Scope: native map, route, stop, projection and ETA integration.
- Dependencies: Stage 9.
- Acceptance: map/text fallback and ETA unavailable states.
- Tests: route/ETA, freshness and map-failure tests.
- Approval checkpoint: tracking UI review.

### Stage 11: Physical Android and end-to-end testing

- Prerequisites: physical devices and complete demo environment.
- Scope: complete Student/Driver workflows.
- Dependencies: Stages 8-10.
- Acceptance: critical PRD scenarios pass with evidence.
- Tests: database plus Android physical tests.
- Approval checkpoint: demo release gate.

### Stage 12: Production readiness

- Prerequisites: production data, credentials and policies.
- Scope: production migration, auth, limits, signing and deployment.
- Dependencies: Stages 1-11 plus external approvals.
- Acceptance: every critical PRD release gate passes.
- Tests: production-minus-live risk review and release evidence.
- Approval checkpoint: explicit production authorization.

