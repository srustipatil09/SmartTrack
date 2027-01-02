# SmartTrack API and RPC Contract Plan

Status: eight reviewed migrations are deployed only to development project `bdinqnoxrguzkkqrdesp`. Owner-reported Dashboard results for the deployed schema: foundation 82/82 and transportation 41/41 passed; fixture cleanup was confirmed. Post-deployment schema lint remains unverified because CLI database authentication failed with SQLSTATE `28P01`. The Android app now has local Supabase Auth/session, trusted role resolution, bus/trip RPC, and student projection/Realtime integration; no real account credentials are stored in the repository. Student signup remains closed. The new history/replay migration is local and unapplied.

All RPCs execute with the Supabase authenticated JWT. Supabase Auth signup/login/recovery remain native Auth operations.
Before migrations are considered ready, revoke RPC execution from `PUBLIC` and `anon`; grant only to `authenticated` or a narrower approved role for each operation.

## Common response envelope

Success response shapes vary by operation. For consistency, transactional operations should return an explicit state object.

Common failure codes:

```text
UNAUTHENTICATED
UNVERIFIED_STUDENT
ACCOUNT_DISABLED
NOT_DRIVER
NOT_MAINTAINER
NOT_OWNER
RESERVATION_CONFLICT
ONE_ACTIVE_RESERVATION
BUS_INACTIVE
TRIP_NOT_ACTIVE
TRIP_ALREADY_TERMINAL
INVALID_LOCATION
STALE_LOCATION
OUT_OF_ORDER_LOCATION
INVALID_MODE
DUPLICATE_LOCATION_UPDATE
MAP_DATA_MISSING
RETRY_NOT_FOUND
INTERNAL_CONFLICT
```

Failure response fields should include:

```text
error_code
message
retryable
```

Messages must be user-safe and must not disclose whether accounts or private records exist.

## `auth` / session operations

These are Supabase Auth operations, not custom RPCs.

### Student signup

- Operation: Supabase Auth sign-up.
- Inputs: email, password, minimum required account fields.
- Output: verification-required state or authenticated session as configured.
- Authentication: public signup.
- Authorization: exact domain allow-list; no public driver role assignment.
- Failure: `DOMAIN_NOT_ALLOWED`, `EMAIL_ALREADY_EXISTS` where disclosure policy permits, `VERIFICATION_REQUIRED`, `SIGNUP_DISABLED`.

### Login

- Operation: Supabase Auth password sign-in.
- Inputs: email, password.
- Output: Supabase session.
- Authentication: public login.
- Authorization: session and profile resolved separately.
- Failure: generic invalid credentials or disabled account.

### Password recovery

- Operation: Supabase Auth recovery.
- Inputs: email and approved redirect URL.
- Output: recovery initiated state.
- Authentication: public eligibility flow.
- Authorization: no account existence disclosure.
- Failure: generic `RECOVERY_REQUEST_ACCEPTED` or invalid redirect configuration.

### `get_my_authorization`

- Operation: PostgreSQL RPC.
- Inputs: none.
- Output:

```text
profile_id
role
enabled
email_verified
student_college_verified
environment
```

- Authentication: required.
- Authorization: own profile only.
- Failure: `UNAUTHENTICATED`. An authenticated caller with no profile receives zero rows, mapped by the client to `ACCOUNT_PROFILE_MISSING`.
- Disabled accounts receive their own row with `enabled = false`; this is authorization state, not permission to enter protected flows. Every protected RPC independently rejects disabled accounts with `ACCOUNT_DISABLED`.

### `get_tracking_policy`

- Operation: read-only PostgreSQL RPC.
- Inputs: none.
- Authentication: enabled driver or verified student.
- Output: environment and the configured location collection interval, stale threshold, and unavailable threshold in seconds.
- Initial demo values: 5-second collection interval, 30-second stale threshold, and 60-second unavailable threshold.
- Direct table access to `smarttrack_runtime_settings` is denied; values are exposed only by this caller-checked RPC.

## Read operations

### `list_permitted_buses`

- Operation: RPC or RLS-backed table read.
- Inputs: optional search text.
- Output:

```text
bus_id
bus_number
route_id
route_name
origin
destination
availability_state
is_simulation
```

- Authentication: verified student or enabled driver.
- Authorization: only enabled environment, bus and route records.
- Failure: `UNAUTHENTICATED`, `UNVERIFIED_STUDENT`, `NOT_DRIVER`, `ACCOUNT_DISABLED`.
- Direct table access may be used only when RLS and payload privacy are approved.

### `get_bus_tracking_projection`

- Operation: RPC or RLS-backed `student_bus_tracking` read.
- Inputs: `bus_id`.
- Output:

```text
bus_id
bus_number
route_id
trip_id
latitude
longitude
captured_at
received_at
mode
speed_kmh
updated_at
```

- Authentication: verified student.
- Authorization: bus/route enabled and selected environment.
- Failure: `UNAUTHENTICATED`, `UNVERIFIED_STUDENT`, `BUS_INACTIVE_FOR_ENVIRONMENT`, `BUS_NOT_FOUND`.
- No driver identity or private metadata.

### `get_route_details`

- Operation: RPC or RLS-backed reads.
- Inputs: `route_id`.
- Output: route metadata, ordered geometry points and ordered stops.
- Authentication: verified student or enabled driver.
- Authorization: route enabled and permitted for the selected bus.
- Failure: `UNAUTHENTICATED`, `ROUTE_NOT_PERMITTED`, `ROUTE_DATA_MISSING`.

## Driver reservation operations

### `reserve_bus`

- Operation: PostgreSQL RPC with row locks and partial unique indexes.
- Inputs:

```text
bus_id
idempotency_key
```

- Output:

```text
reservation_id
bus_id
status
reserved_at
idempotent_retry
```

- Authentication: enabled, provisioned driver.
- Authorization: bus enabled and correct environment; exact ownership is created server-side.
- Required transaction:
  - Lock bus and driver active state.
  - Reject a second active reservation for the same driver.
  - Reject an active reservation for the bus.
  - Insert or return the same reservation for a safe matching idempotency retry.
- Failure:
  - `BUS_UNAVAILABLE`
  - `ACTIVE_RESERVATION_EXISTS`
  - `BUS_INACTIVE`
  - `NOT_DRIVER`
  - `ACCOUNT_DISABLED`

### `cancel_reservation`

- Operation: PostgreSQL RPC.
- Inputs:

```text
reservation_id
idempotency_key
```

- Output:

```text
reservation_id
status
released_at
idempotent_retry
```

- Authentication: enabled driver.
- Authorization: exact authenticated `driver_id` owns the reservation and status is `reserved`.
- Required transaction: lock reservation and bus, set `cancelled`, release the active partial unique index, and no duplicate trip.
- Failure:
  - `NOT_OWNER`
  - `RESERVATION_NOT_ACTIVE`
  - `TRIP_ALREADY_STARTED`
  - `STALE_RESERVATION`

## Trip operations

### `prepare_trip`

- Operation: RPC read/reconciliation.
- Inputs: `reservation_id`.
- Output: reservation, bus, route, direction, destination, GPS configuration state placeholder, connectivity state is client-observed.
- Authentication: enabled driver.
- Authorization: exact owner and `reserved` status.
- Failure: `NOT_OWNER`, `RESERVATION_NOT_ACTIVE`, `ROUTE_NOT_ASSIGNED`.
- This RPC must not start GPS or create a trip.

### `start_trip`

- Operation: PostgreSQL RPC.
- Inputs:

```text
reservation_id
trip_mode
idempotency_key
```

- Output:

```text
trip_id
reservation_id
bus_id
route_id
status
mode
started_at
idempotent_retry
```

- Authentication: enabled driver.
- Authorization: exact owner, reserved status, bus enabled, correct route assignment, and mode allowed.
- Required transaction:
  - Lock reservation and bus.
  - Validate no other active trip for bus or driver.
  - Create the one trip.
  - Set reservation status to `in_trip`.
  - Activate or resume simulation projection only in the demo environment.
- Failure:
  - `NOT_OWNER`
  - `RESERVATION_NOT_ACTIVE`
  - `ACTIVE_TRIP_EXISTS`
  - `INVALID_MODE`
  - `SIMULATION_PRODUCTION_MISMATCH`
  - `ROUTE_NOT_ASSIGNED`

Safe retry returns the same active trip only when the matching owner, reservation and idempotency key match.

### `upload_trip_location`

- Operation: PostgreSQL RPC.
- Inputs:

```text
trip_id
latitude
longitude
captured_at
accuracy_meters
speed_kmh
trip_mode
client_update_id
```

- Output:

```text
trip_id
accepted
captured_at
received_at
latest_position
```

- Authentication: enabled driver.
- Authorization: exact active trip owner, matching reservation, active bus/route, matching mode and environment.
- GPS collection starts only after the authorized active trip is confirmed and stops immediately on local End Trip, logout, permission loss, or trip authorization loss.
- Required transaction:
  - Lock `trip_latest_locations` and active trip.
  - Check `(trip_id, client_update_id)` for an existing accepted location; return an acknowledged duplicate instead of publishing a second update.
  - Insert an accepted receipt in `location_upload_receipts` only when the update passes validation.
  - Reject terminal trip and mismatched reservation.
  - Validate coordinate ranges and timestamp bounds.
  - Reject capture times at least 30 seconds older than server receipt as `STALE_LOCATION`, and reject non-monotonic `captured_at`.
  - Update private latest location.
  - Update restricted student projection.
- Failure:
  - `NOT_OWNER`
  - `TRIP_NOT_ACTIVE`
  - `INVALID_LOCATION`
  - `STALE_LOCATION`
  - `INVALID_TIMESTAMP`
  - `OUT_OF_ORDER_LOCATION`
  - `INVALID_MODE`
  - `PERMISSION_REVOKED` is primarily client/GPS state, not a database response.

Timestamp and duplicate behavior:

- Non-finite or out-of-range coordinates are `INVALID_LOCATION`.
- Missing or future-dated capture timestamps are `INVALID_TIMESTAMP`; capture timestamps at the 30-second stale boundary or older are `STALE_LOCATION`.
- A capture older than the latest accepted capture is `OUT_OF_ORDER_LOCATION`.
- A repeated `(trip_id, client_update_id)` returns `accepted: true` with the original acknowledged result.
- Student freshness uses `captured_at`: stale at 30 seconds; tracking unavailable at 60 seconds. A late idempotent retry returns its original receipt and does not republish a location.
- Receipt cleanup is TBD and must not run before the approved offline retry window.

### `end_trip`

- Operation: PostgreSQL RPC.
- Inputs:

```text
trip_id
idempotency_key
```

- Output:

```text
trip_id
reservation_id
bus_id
status
ended_at
reservation_released
summary
idempotent_retry
```

- Authentication: enabled driver.
- Authorization: exact owner and exact reservation/trip match.
- Required transaction:
  - Lock trip, reservation and bus.
  - Create or find completion request.
  - Set trip status terminal.
  - Set reservation status completed.
  - Release active partial unique indexes.
  - Update projection to inactive/trip-ended while preserving permitted route and last-known location only when policy allows.
  - Acknowledge the completion request.
- Failure:
  - `NOT_OWNER`
  - `TRIP_NOT_ACTIVE`
  - `RESERVATION_MISMATCH`
  - `COMPLETION_ALREADY_ACKNOWLEDGED`
  - `INTERNAL_CONFLICT`

The summary contains bus number, route and server timestamps/duration. It must not include traveled distance or fabricated movement.

### `retry_end_trip`

- Operation: PostgreSQL RPC.
- Inputs:

```text
trip_id
idempotency_key
```

- Output: same acknowledged result as `end_trip`, or pending state.
- Authentication: enabled driver.
- Authorization: exact owner.
- If server completion already exists, return the same result.
- If no completed state exists, re-run the end transaction.
- Failure: `TRIP_NOT_FOUND`, `NOT_OWNER`, `ALREADY_TERMINAL_FOR_DIFFERENT_REQUEST`.

### `reconcile_my_trip_state`

- Operation: PostgreSQL RPC.
- Inputs: none or optional trip/reservation id.
- Output: owned active reservation, active trip, or terminal/pending state.
- Authentication: enabled driver.
- Authorization: exact own data only.
- Failure: `NOT_OWNER`, `NO_ACTIVE_TRIP`, `NO_ACTIVE_RESERVATION`, `SERVER_STATE_CONFLICT`.

## Maintainer operations

### `recover_abandoned_trip`

- Operation: restricted maintainer RPC.
- Inputs:

```text
trip_id
reservation_id
recovery_reason
idempotency_key
```

- Output: terminal trip and released reservation.
- Authentication: maintainer only.
- Authorization: restricted role and environment.
- Required transaction: terminalize trip, mark reservation recovered, record timestamps/reason and reject subsequent location writes.

### `provision_driver`

- Operation: restricted maintainer RPC or secure administrative tooling.
- Inputs: Supabase Auth user identity, display name and enabled state.
- Output: driver profile identity.
- Authentication: maintainer.
- Authorization: trusted maintainer role.
- Failure: `NOT_MAINTAINER`, `AUTH_USER_NOT_FOUND`, `ROLE_ESCALATION_DENIED`.

No public driver provisioning endpoint.

## Realtime subscription contract

- Channel and exact payload names are TBD.
- `student_bus_tracking` is a physical PostgreSQL table, not a view.
- Enable Supabase Realtime publication for this table only.
- Apply RLS and grant SELECT to authenticated students.
- Realtime payload freshness is recomputed by the app; no stored Live state is authoritative.
- Subscribe only to `student_bus_tracking` changes for verified student accounts.
- Channel selection must include the environment and selected `bus_id`.
- Payload fields are limited to the projection.
- Realtime RLS must deny private payload access.
- On reconnect, the app performs an authoritative read/resync.
- Bus switching unsubscribes the old bus before accepting the new bus.

## RPC versus direct operations

Require RPC for:

- reserve/cancel/start/end/retry/recovery/location operations.
- role resolution.
- maintainer provisioning/recovery.

May use RLS-backed reads for:

- enabled bus list.
- route and stop details.
- own profile.
- student tracking projection.

## Implemented database functions and validation status

The local migration `20270101010001_create_trusted_transport_operations.sql` defines:

- `get_my_authorization()` for caller-owned profile authorization state; no profile is represented by zero rows and disabled accounts receive `enabled = false`.
- `get_tracking_policy()` for eligible callers to read the server-owned interval/freshness settings; `upload_trip_location` rejects new captures at or beyond the 30-second stale boundary.
- `list_permitted_buses(p_search text)` with availability but no owner details.
- `reserve_bus`, `cancel_reservation`, `start_trip`, `upload_trip_location`, `end_trip`, `retry_end_trip`, and `reconcile_my_trip_state`.
- Maintainer-only checked functions for provisioning a driver profile for an existing Auth user, managing the exact-domain allowlist, enabling/disabling accounts/buses/routes/stops, creating and editing route metadata and buses, adding ordered points/stops, assigning routes, and explicit reservation/trip recovery.

The local migration `20270101010000_create_transport_and_tracking_schema.sql` defines RLS-protected transport tables and publishes only `student_bus_tracking` to Supabase Realtime. Route geometry and stops are available only to eligible authenticated users for enabled routes currently assigned to enabled demo buses. All later-stage functions check the authenticated caller in the database, use `SECURITY DEFINER` with an empty search path, are owned by `postgres`, revoke `PUBLIC`/`anon`/`service_role`, and grant execution to `authenticated`; maintainer operations also check the caller's trusted profile through `is_maintainer()`.

The transport operations are deployed only to the development project. Read-only catalog checks confirmed their owner, SECURITY DEFINER status, empty search paths, scoped grants, table RLS and tracking policy values. The owner reports the 41-assertion transport suite passed 41/41 with fixture cleanup; post-deployment `db lint` was blocked before linting by CLI PostgreSQL password authentication (SQLSTATE `28P01`). The eight deployed migrations remain development-only. Student Auth signup/profile creation remains closed pending the exact domain and project-environment configuration. The domain-management function does not enable signup. Driver provisioning links an existing Auth identity to a trusted driver profile; it does not create Auth users or use a client-side privileged key. Auth-user creation and initial maintainer bootstrap remain unexecuted. The history/replay/ETA contracts below are in an unapplied local migration and have not been remotely validated.

## Local history and ETA RPC contracts (not deployed)

Migration `20270102180000_add_location_history_and_historical_eta.sql` prepares these forward-only operations:

- `list_my_completed_trips(p_limit, p_offset)` returns only the caller's completed trips, immutable bus/route/geometry/stop snapshots, mode, start/end/duration and recorded sample count.
- `get_my_trip_location_history(p_trip_id, p_limit, p_offset)` returns chronological raw samples only for the authenticated Driver's own completed trip. Page size is capped at 500.
- `maintainer_list_trip_history(p_environment, p_limit, p_offset)` and `maintainer_get_trip_location_history(p_environment, p_trip_id, p_limit, p_offset)` enforce trusted maintainer authorization and explicit environment matching.
- `get_student_historical_eta_segments(p_route_id)` returns only adjacent-stop median seconds, count and minimum threshold for the caller's permitted route; it never returns raw GPS.
- `maintainer_set_historical_eta_min_samples(p_environment, p_minimum_sample_count)` changes the environment-scoped minimum through trusted authorization. The development default is five compatible completed real trips per segment.

All history RPCs are authenticated-only, postgres-owned `SECURITY DEFINER` functions with empty search paths. `trip_location_history` has no direct client grants. ETA uses completed real trips, valid samples within trip bounds, a matching route geometry/stop fingerprint and a 50-metre stop-arrival tolerance. Route matching tolerance is 100 metres. Simulation and incomplete trips are excluded. The Student combines current live speed to the next stop with medians for later segments, and falls back to deterministic live-speed ETA when historical evidence is insufficient. Retention duration remains TBD; no automatic deletion is included.

## College transportation CSV preflight

Run `node scripts/validate-transport-csv.mjs <csv-directory>` before any reviewed onboarding operation. The directory must contain these exact UTF-8 header schemas:

```text
routes.csv:       route_key,name,direction,origin,destination
buses.csv:        bus_number,route_key
route_points.csv: route_key,sequence,latitude,longitude
stops.csv:        route_key,sequence,name,latitude,longitude
```

The validator checks required fields, CSV quoting, duplicate route keys/names, bus numbers and route-local sequence numbers, route references, numeric ranges, and minimum route geometry/stop presence. It is an offline preflight only: it neither connects to Supabase nor writes data. A transactional, remotely duplicate-aware import operation remains pending review; do not call the existing row-at-a-time maintainer RPCs as if a multi-file import were atomic.

