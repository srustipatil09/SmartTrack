# SmartTrack Backend Implementation Plan

Status: planning only. Backend implementation is not authorized by this document.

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

No implementation starts until required decisions are resolved.

### 2. Supabase environment setup

- Create or access an isolated demo Supabase project.
- Production project remains unopened unless separate access is approved.
- Configure Auth email verification and password recovery.
- Configure environment-specific redirect URLs and Android deep links.
- Do not store privileged credentials in application source or public repository.

### 3. Migration sequence

Proposed ordered migrations:

1. Extensions and enum types.
2. `account_profiles` and authorization helpers.
3. `college_domains`.
4. `buses`, `routes`, `route_points`, `stops`, `bus_route_assignments`.
5. `reservations`.
6. `trips`.
7. `trip_latest_locations`.
8. `student_bus_tracking`.
9. `trip_completion_requests`.
10. RLS policies immediately after protected tables are created.
11. Revoke RPC execution from `PUBLIC` and `anon` during function creation.
12. Atomic RPC functions and narrowly scoped authenticated grants.
13. Realtime publication and physical `student_bus_tracking` projection update mechanism.
14. Seed scripts for demo only.
15. Database test suite and rollback/recovery procedure.

Each migration must be reviewed before application integration.

### 4. Authorization foundation

- Configure profile creation and role assignment.
- Implement exact college-domain validation.
- Implement server-only role and enabled-state updates.
- Enable RLS on all protected tables.
- Implement student, driver and maintainer helper functions.
- Test profile isolation and role escalation before reservation work.

### 5. Read contracts

- Implement own authorization resolution.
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

No GPS package or frontend integration should precede the server authorization and trip lifecycle gates.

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

