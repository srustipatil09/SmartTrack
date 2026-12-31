# SmartTrack API and RPC Contract Plan

Status: planning only. Names below are proposed contract names for review, not implemented API endpoints.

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
- Failure: `UNAUTHENTICATED`, `ACCOUNT_PROFILE_MISSING`, `ACCOUNT_DISABLED`.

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
- Required transaction:
  - Lock `trip_latest_locations` and active trip.
  - Check `(trip_id, client_update_id)` for an existing accepted location; return an acknowledged duplicate instead of publishing a second update.
  - Insert an accepted receipt in `location_upload_receipts` only when the update passes validation.
  - Reject terminal trip and mismatched reservation.
  - Validate coordinate ranges and timestamp bounds.
  - Reject stale capture time or non-monotonic `captured_at`.
  - Update private latest location.
  - Update restricted student projection.
- Failure:
  - `NOT_OWNER`
  - `TRIP_NOT_ACTIVE`
  - `INVALID_LOCATION`
  - `INVALID_TIMESTAMP`
  - `OUT_OF_ORDER_LOCATION`
  - `INVALID_MODE`
  - `PERMISSION_REVOKED` is primarily client/GPS state, not a database response.

Timestamp and duplicate behavior:

- Non-finite or out-of-range coordinates are `INVALID_LOCATION`.
- Missing, future-dated or out-of-policy capture timestamps are `INVALID_TIMESTAMP`.
- A capture older than the latest accepted capture is `OUT_OF_ORDER_LOCATION`.
- A repeated `(trip_id, client_update_id)` returns `accepted: true` with the original acknowledged result.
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

