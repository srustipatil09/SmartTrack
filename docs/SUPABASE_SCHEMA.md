# SmartTrack Supabase PostgreSQL Schema Plan

Status: eight migrations are deployed only to development project `bdinqnoxrguzkkqrdesp`. The additional history/replay/ETA migration is prepared locally as `20270102180000_add_location_history_and_historical_eta.sql` and has not been applied. Owner-reported pgTAP results for the deployed schema are foundation 82/82 and transportation 41/41 passed with cleanup confirmed. Post-deployment schema lint remains unverified because CLI database authentication failed (SQLSTATE `28P01`). No migration from the current batch has been deployed. GPS history and replay are append-only and role/environment scoped; retention duration remains unresolved and no automatic deletion is planned.

## Design principles

- Supabase Auth owns identity in `auth.users`.
- Application authorization belongs in `public.account_profiles`; clients cannot assign or update role or verification fields.
- Student signup eligibility is derived from a server-controlled exact-domain allowlist.
- Reservation and trip states are enforced by constraints and `FOR UPDATE` transactional RPC functions.
- `trips` and `reservations` contain private operational data.
- Student tracking is exposed through `student_bus_tracking`, a separate projection with no driver identity or private trip metadata.
- The deployed schema currently stores latest positions and retry receipts. The local forward migration adds append-only GPS history, exact route snapshots/fingerprints, authorized replay RPCs, and aggregate-only historical ETA RPCs. It does not backfill old trips or define automatic retention/deletion.
- Analytics, seat/passenger reservations and student location collection remain out of scope.

## Custom enum types

```sql
create type public.account_role as enum ('student', 'driver', 'maintainer');
create type public.reservation_status as enum ('reserved', 'in_trip', 'cancelled', 'completed', 'recovered');
create type public.trip_status as enum ('active', 'completed', 'cancelled', 'recovered');
create type public.trip_mode as enum ('real', 'simulation');
create type public.completion_request_status as enum ('pending', 'acknowledged', 'failed');
create type public.smarttrack_environment as enum ('demo', 'production');
```

## `smarttrack_runtime_settings`

Server-owned runtime policy. Clients cannot read or modify the table directly; eligible callers receive values through `get_tracking_policy()`.

| Environment | Collection interval | Stale boundary | Tracking unavailable |
|---|---:|---:|---:|
| `demo` | 5 seconds | 30 seconds | 60 seconds |

`upload_trip_location()` rejects new captures at or older than the 30-second boundary. A repeated idempotency key returns its prior receipt before freshness checks.

## `account_profiles`

Owns the trusted application role and account-enabled state.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK, FK `auth.users(id)` | Same identifier as Supabase Auth |
| `display_name` | `text` | YES | None | Permitted own-profile display name |
| `role` | `account_role` | NO | None | Trusted application role |
| `enabled` | `boolean` | NO | `true` | Account access switch |
| `college_verified` | `boolean` | NO | `false` | Server-maintained verified-eligibility flag |
| `created_at` | `timestamptz` | NO | `now()` | Creation time |
| `updated_at` | `timestamptz` | NO | `now()` | Update time |

Required fields: `id`, `role`, `enabled`, `college_verified`, `created_at`, `updated_at`.

Constraints:

- `account_profiles_pkey PRIMARY KEY (id)`
- `account_profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE`
- Clients must not be granted direct UPDATE for `role`, `enabled`, or `college_verified`.

Indexes:

- PK lookup.
- Optional `account_profiles_role_enabled_idx ON (role, enabled)` for authorization queries.

Relationships: one profile per auth identity.

## `college_domains`

Exact approved student email domains.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK, `gen_random_uuid()` | Domain record |
| `domain` | `text` | NO | Unique | Lowercase exact domain without scheme or wildcard |
| `environment` | `smarttrack_environment` | NO | None | Demo or production identifier |
| `enabled` | `boolean` | NO | `true` | Allow-list switch |
| `created_at` | `timestamptz` | NO | `now()` | Creation time |

Constraints:

- Unique `(environment, lower(domain))`.
- No public SELECT policy.
- Exact validation must occur in a security-definer database function or signup trigger using the normalized domain after the `@`.

Indexes:

- Unique index on `(environment, domain)`.
- `college_domains_environment_enabled_idx ON (environment, enabled)`.

## `buses`

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK | Bus |
| `bus_number` | `text` | NO | Unique | Public searchable bus number |
| `enabled` | `boolean` | NO | `true` | Whether it can be selected |
| `environment` | `smarttrack_environment` | NO | None | Demo or production isolation |
| `created_at` | `timestamptz` | NO | `now()` | Creation time |
| `updated_at` | `timestamptz` | NO | `now()` | Update time |

Constraints:

- Unique `(environment, bus_number)`.
- `id` must remain internal while `bus_number` is the only public identifier.

Indexes:

- Unique `(environment, bus_number)`.
- `(environment, enabled)`.

## `routes`

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK | Route |
| `name` | `text` | NO | None | Route name |
| `direction` | `text` | NO | None | Direction label |
| `origin` | `text` | NO | None | Origin label |
| `destination` | `text` | NO | None | Destination label |
| `enabled` | `boolean` | NO | `true` | Permitted route visibility |
| `environment` | `smarttrack_environment` | NO | None | Demo or production isolation |
| `created_at` | `timestamptz` | NO | `now()` | Creation time |
| `updated_at` | `timestamptz` | NO | `now()` | Update time |

Unique constraints:

- Unique `(environment, name, direction)` is a proposed constraint; production naming uniqueness must be approved before migration.

Indexes:

- `(environment, enabled)`.

## `route_points`

Ordered geometry points supplied by the college.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK | Point |
| `route_id` | `uuid` | NO | FK `routes(id)` | Route |
| `sequence` | `integer` | NO | None | Ordered route position |
| `latitude` | `double precision` | NO | None | WGS84 latitude |
| `longitude` | `double precision` | NO | None | WGS84 longitude |

Constraints:

- Unique `(route_id, sequence)`.
- `sequence > 0`.
- Latitude and longitude ranges.
- Cascade delete route geometry only through approved maintainer operations.

Indexes:

- PK.
- `(route_id, sequence)`.

## `stops`

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK | Stop |
| `route_id` | `uuid` | NO | FK `routes(id)` | Assigned route |
| `name` | `text` | NO | None | Stop name |
| `sequence` | `integer` | NO | None | Ordered stop position |
| `latitude` | `double precision` | NO | None | Stop coordinate |
| `longitude` | `double precision` | NO | None | Stop coordinate |
| `enabled` | `boolean` | NO | `true` | Permitted stop visibility |

Constraints:

- Unique `(route_id, sequence)`.
- Unique `(route_id, name)` proposed; names may be approved later.
- `sequence > 0`.
- Coordinate range checks.

Indexes:

- `(route_id, sequence)`.
- `(route_id, enabled)`.

## `bus_route_assignments`

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `bus_id` | `uuid` | NO | PK/FK `buses(id)` | Bus |
| `route_id` | `uuid` | NO | PK/FK `routes(id)` | Assigned route |
| `direction` | `text` | NO | None | Approved route direction |
| `enabled` | `boolean` | NO | `true` | Assignment availability |
| `created_at` | `timestamptz` | NO | `now()` | Creation time |
| `effective_from` | `timestamptz` | NO | `now()` | Assignment start |
| `effective_to` | `timestamptz` | YES | None | Assignment end |

Constraint:

- The approved MVP planning model permits one active assignment per bus until user data proves multiple active assignments are required.
- A partial unique index `UNIQUE (bus_id) WHERE enabled = true AND effective_to IS NULL` is required for an unambiguous active assignment.
- `effective_to` preserves historical assignment context; trips retain `route_id` as a snapshot.

If a bus has one route only, a simpler `buses.route_id NOT NULL` is preferable. The final migration must be approved before implementation.

## `reservations`

Driver-owned bus reservations.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK | Reservation |
| `bus_id` | `uuid` | NO | FK `buses(id)` | Reserved bus |
| `driver_id` | `uuid` | NO | FK `account_profiles(id)` | Owner |
| `route_id` | `uuid` | NO | FK `routes(id)` | Route snapshot established at reservation |
| `status` | `reservation_status` | NO | `reserved` | Reservation lifecycle |
| `reserved_at` | `timestamptz` | NO | `now()` | Reservation time |
| `released_at` | `timestamptz` | YES | None | Cancel/completion/recovery time |
| `recovered_at` | `timestamptz` | YES | None | Maintainer recovery time |
| `recovery_reason` | `text` | YES | None | Maintainer-only reason |

Active-state constraints:

- `UNIQUE (bus_id) WHERE status IN ('reserved', 'in_trip')`
- `UNIQUE (driver_id) WHERE status IN ('reserved', 'in_trip')`

Required consistency constraints:

- `UNIQUE (id, bus_id, driver_id, route_id)`.
- RPCs must also verify the reservation route is the bus's currently active route at preparation/start.

These partial unique indexes are the database-level race-condition protection.

Indexes:

- `(driver_id, status)`.
- `(bus_id, status)`.
- `(status, reserved_at)` for recovery operations if approved.

Relationships:

- Exactly one reservation owner.
- Optional one trip at a later stage.
- No student/passenger relationship.

## `trips`

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK | Trip |
| `reservation_id` | `uuid` | NO | FK `reservations(id)` | Exact reservation identity |
| `bus_id` | `uuid` | NO | FK `buses(id)` | Reserved bus |
| `driver_id` | `uuid` | NO | FK `account_profiles(id)` | Exact driver owner |
| `route_id` | `uuid` | NO | FK `routes(id)` | Assigned route |
| `mode` | `trip_mode` | NO | None | Real or simulation |
| `status` | `trip_status` | NO | `active` | Trip lifecycle |
| `started_at` | `timestamptz` | NO | `now()` | Start acknowledgment time |
| `ended_at` | `timestamptz` | YES | None | Terminal time |
| `recovered_at` | `timestamptz` | YES | None | Maintainer recovery time |
| `recovery_reason` | `text` | YES | None | Maintainer-only reason |

Constraints:

- Unique `(reservation_id)`; one trip identity per reservation.
- Trip identity and owner/bus/route must match the reservation through a composite foreign key:
  - `FOREIGN KEY (reservation_id, bus_id, driver_id, route_id) REFERENCES reservations(id, bus_id, driver_id, route_id)`.
- `UNIQUE (bus_id) WHERE status = 'active'`.
- `UNIQUE (driver_id) WHERE status = 'active'`.
- `ended_at IS NULL` for active status; active trips require null end times.
- Terminal status requires `ended_at` not null.
- Simulation trips must be created only in the demo environment and must not share a production bus or location projection.

Indexes:

- `(bus_id, status)`.
- `(driver_id, status)`.
- `(route_id, status)`.

## `trip_latest_locations`

Private latest valid location table.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `trip_id` | `uuid` | NO | PK/FK `trips(id)` | Trip identity |
| `latitude` | `double precision` | NO | None | Valid latitude |
| `longitude` | `double precision` | NO | None | Valid longitude |
| `captured_at` | `timestamptz` | NO | None | Device capture time |
| `received_at` | `timestamptz` | NO | `now()` | Server receipt time |
| `accuracy_meters` | `double precision` | YES | None | Optional device accuracy |
| `speed_kmh` | `double precision` | YES | None | Optional device speed |

Constraints:

- Coordinate ranges.
- Captured timestamp bounds TBD.
- `captured_at <= received_at + allowed_clock_skew` TBD.
- Out-of-order updates are rejected by RPC if `captured_at` is older than the current latest.
- No direct client INSERT/UPDATE/DELETE; writes only through an RPC.

Indexes:

- PK `trip_id`.

The local, unapplied migration adds an append-only `trip_location_history` table keyed by `(trip_id, client_update_id)`, with captured/received time, coordinates, optional accuracy/speed and mode. `upload_trip_location()` writes history atomically with the existing latest-position/projection/receipt operations; repeated IDs remain idempotent and invalid samples fail before any write. New trips snapshot their bus number, route metadata, ordered geometry/stops and a route fingerprint. Existing trips/history are not backfilled. The new schema and RPCs are not remotely tested or deployed.

Raw history has no direct client grants. Authenticated Drivers can page through only their own completed trips and location samples; trusted maintainers use explicit environment-scoped RPCs. Students cannot retrieve raw history; they receive only adjacent-stop median travel-time aggregates for permitted routes, after at least five compatible completed real-trip observations per segment by default in development. Route matching tolerance is 100 metres and stop arrival tolerance is 50 metres. Simulation, incomplete journeys and route-version mismatches are excluded. History retention duration remains TBD; automatic deletion is not implemented.

Indexes support `(trip_id, captured_at, client_update_id)` chronological retrieval and completed-trip queries. RLS is enabled with no direct raw-history or ETA-settings policies; grants are limited to authenticated RPC execution.

Location receipt rules:

- Reject non-finite coordinates and coordinates outside valid latitude/longitude ranges.
- Reject missing or future-dated capture timestamps.
- Reject stale or out-of-order capture timestamps according to configurable server bounds.
- Compare against the latest accepted `captured_at`; never allow a late update to overwrite a newer accepted location.
- Use server `received_at` for audit and network-received ordering; freshness uses captured-time and/or approved server policy, not receipt-only movement.
- Persist accepted `(trip_id, client_update_id)` receipts in `location_upload_receipts`.

## `student_bus_tracking`

Restricted student-facing projection and Realtime publication table.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---|---|
| `bus_id` | `uuid` | NO | PK/FK `buses(id)` |
| `trip_id` | `uuid` | YES | Active trip, if any |
| `bus_number` | `text` | NO | Public bus number |
| `route_id` | `uuid` | YES | Permitted assigned route |
| `latitude` | `double precision` | YES | Last permitted position |
| `longitude` | `double precision` | YES | Last permitted position |
| `captured_at` | `timestamptz` | YES | Last permitted capture time |
| `received_at` | `timestamptz` | YES | Last permitted receipt time |
| `mode` | `trip_mode` | YES | Real or simulation |
| `speed_kmh` | `double precision` | YES | Last permitted reported speed |
| `updated_at` | `timestamptz` | NO | Projection update time |
| `environment` | `smarttrack_environment` | NO | Demo or production isolation |

The projection must not expose `driver_id`, profile, email, phone, reservation, or private trip metadata.

Suggested update mechanism:

- Update the projection inside the same transaction as trip start/end/location update or maintainer recovery.
- Freshness status is computed by the client from `captured_at` and approved thresholds, and recomputed by a timer without requiring a Realtime event.
- A stored `tracking_status` snapshot must not be treated as authoritative or as a source of Live state.

Indexes:

- PK `bus_id`.
- `(environment, mode)`.
- `(route_id, environment)`.

## `trip_completion_requests`

Supports offline end retries and idempotency. Exact need and schema are pending backend approval.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `id` | `uuid` | NO | PK | Server completion identity |
| `trip_id` | `uuid` | NO | FK `trips(id)` | Target trip |
| `reservation_id` | `uuid` | NO | FK `reservations(id)` | Target reservation |
| `idempotency_key` | `text` | NO | Client/operation retry key | Safe repeat handling |
| `status` | `completion_request_status` | NO | `pending` | Request state |
| `requested_at` | `timestamptz` | NO | `now()` | Request time |
| `acknowledged_at` | `timestamptz` | YES | None | Server completion acknowledgment |
| `attempt_count` | `integer` | NO | `1` | Retry count |

Unique `(trip_id, idempotency_key)`.
Status terminal trip transition occurs in the same transaction that acknowledges the request.

## `location_upload_receipts`

Temporary dedupe receipts for accepted location RPC retries.

| Column | PostgreSQL type | Null | Key/default | Purpose |
|---|---|---:|---|---|
| `trip_id` | `uuid` | NO | PK/FK `trips(id)` | Trip identity |
| `client_update_id` | `uuid` | NO | PK | App-generated location update identity |
| `captured_at` | `timestamptz` | NO | None | Accepted capture time |
| `accepted_at` | `timestamptz` | NO | `now()` | Server receipt time |

Constraints:

- Composite PK `(trip_id, client_update_id)`.
- RPC repeat for the same key returns the accepted result only.
- The table is not a GPS history table.
- Cleanup/retention duration remains TBD; cleanup must preserve the approved retry window.

Indexes:

- Composite PK supports receipt lookup.
- Optional `(accepted_at)` index only if scheduled cleanup is approved.

## Relationships

```text
auth.users 1:1 account_profiles
account_profiles 1:N reservations
buses 1:N reservations
buses 1:N historical route assignments through bus_route_assignments; one active assignment is required
routes 1:N route_points
routes 1:N stops
reservations 1:1 trips
trips 1:1 trip_latest_locations
buses 1:1 student_bus_tracking
trips 1:N trip_completion_requests
trips 1:N location_upload_receipts
trips 1:N trip_location_history
```

## Relationship cardinality decisions pending approval

- The approved MVP planning model permits one active route assignment per bus. Multiple historical assignments are retained through effective dates.
- Whether route geometry is stored as JSON or ordered points. This plan proposes ordered `route_points` for deterministic route-aware ETA.
- Whether trip completion request retries require a second table or can remain client-side pending state with RPC idempotency only.
- GPS update history and retention policy.
- Location dedupe receipt retention and cleanup policy.
- Captured timestamp bounds and late-update policy.
- Demonstration environment identity design.

