# SmartTrack Authentication and Security Plan

Status: planning only. No auth configuration or security migration has been applied.

## Authentication model

Use Supabase Auth email/password for one Android application.

- Students use public signup, but the exact college domain allow-list and email delivery must be supplied and configured.
- Drivers have no public signup. Drivers are created and enabled by a restricted maintainer process.
- The backend derives role and eligibility from `account_profiles`, never from an app-selected role or editable profile claim.
- Email verification is required for restricted student reads and student signup eligibility.
- All protected RPC reads and writes validate the JWT and profile state independently of UI state.

## Student signup

1. Supabase Auth creates the auth identity.
2. A database-auth trigger or security-definer signup function checks the submitted email domain against `college_domains` for the active environment.
3. The normalized email domain must match exactly. Substring, suffix-only, wildcard or lookalike matching is prohibited.
4. The profile is created with `role = student`, `enabled` only as an approved default, and `college_verified = false` until verification.
5. Supabase sends verification email with the approved Android verification/deep-link configuration.
6. After successful verification, a server process or trigger sets `college_verified = true`.
7. Unverified or disabled profiles cannot read tracking or execute student operations.
8. A server-maintained verification trigger or function must re-check the exact domain if email verification changes.

Production signup remains closed if the exact college domain is unavailable.

Lookalike domains, uppercase normalization, multiple `@` characters and suffix tricks must be denied.

## Driver provisioning

- No public RPC or signup path creates a driver.
- A maintainer-only process creates the Supabase Auth identity and `account_profiles` row.
- The maintainer process sets `role = driver`, `enabled = true`, and any required profile fields.
- Client role/profile updates cannot change `role`, `enabled`, or `college_verified`.
- Provisioning credentials and a service role key, if used, stay in restricted maintainer tooling and not in the Android application.

## Role resolution

The app calls a trusted RPC equivalent to `get_my_authorization`, which returns only:

```text
profile_id
role
enabled
verified_student
demo_environment_allowed
```

Role is resolved from `account_profiles` and email verification state in the database. The app may use the result to navigate but cannot treat navigation or local state as authorization.

## Session management

- Use Expo SecureStore with the SDK 58-compatible recommended package `~58.0.4` only after package approval.
- Expo SecureStore is compatible with the existing Expo SDK 58 baseline and stores Android values in Android Keystore-backed SharedPreferences.
- Store the Supabase access and refresh session as an encrypted key-value session record. Do not store plaintext passwords or service-role credentials.
- Supabase session JSON can exceed the historically limited small payload sizes; persist with a native-write error fallback that requires re-authentication rather than silently splitting or corrupting session data.
- Configure Android automatic backup explicitly. The recommended initial implementation is `configureAndroidBackup: false` pending privacy/backup approval, because auth sessions should not silently restore to an unintended device state.
- On every app start, read the stored session, validate expiration, refresh if approved and call `get_my_authorization`.
- On logout, delete all session keys and pending trip/local location state.
- On secure-storage read/write failure, enter a signed-out recovery state and require login; do not continue as an authenticated role.
- Restore session from an approved secure Android persistence adapter.
- Session expiry must return to login/recovery.
- Logout must stop all pending local real-GPS collection and invalidate local trip state.
- An account change or authorization loss must reconcile server state and prevent old-trip location writes.
- Pending completion state remains local and must be retried through authenticated RPCs.

The exact secure session-storage package remains TBD until package approval.

## Password recovery

- Use Supabase Auth password recovery.
- Configure two separate Android deep-link flows:
  - Email verification: `verify-email` route.
  - Password recovery: `reset-password` route.
- Supabase Auth redirect URLs must use environment-specific approved URLs.
- Deep-link routes must validate the Supabase token/type, reject mismatched or missing tokens and discard the flow if session state is invalid.
- Production domain and redirect URLs are TBD and must not be invented.
- Invalid or expired links show a generic recovery error.
- Recovery responses must not disclose whether an account exists.
- After recovery or account change, re-resolve role and eligibility.

The exact deep-link route and redirect URLs are TBD.

## Account profile access

RLS permits a signed-in user to read only their own profile.

- Direct student access to another profile is denied.
- Direct role, verification and enabled-state updates are denied.
- The profile table is private and is not used as a student tracking payload.
- A profile update RPC permits only display name and approved non-sensitive fields.

## RLS helper functions

Use security-definer helper functions with stable `auth.uid()` and strict searches.

Required helpers:

```text
is_enabled_account()
is_verified_student()
is_enabled_driver()
is_maintainer()
owns_reservation(reservation_id)
owns_active_trip(trip_id)
```

Helper functions must not accept a client-supplied role. They must read `auth.users.email_confirmed_at` and `account_profiles`.
Every SECURITY DEFINER function must use `SET search_path = ''` and fully qualify `auth`, `public`, and extension references.
Every SECURITY DEFINER function must revalidate `auth.uid()`, enabled state, role and ownership inside the function even if RLS already exists.

## RLS policies

### `account_profiles`

- SELECT: `auth.uid() = id`.
- INSERT: no direct client insert; created by controlled auth/database process.
- UPDATE: no direct client update for security fields; optional display-name RPC.
- DELETE: no direct client delete.

### `college_domains`

- No public SELECT/INSERT/UPDATE/DELETE policies.
- Managed only by maintainer/database tooling.

Anonymous and authenticated permissions must be explicitly revoked before scoped grants.
All app-callable RPC functions must `REVOKE EXECUTE ON FUNCTION ... FROM PUBLIC, anon` and grant execution only to `authenticated`, or to a narrower role where supported.

### `buses`

- Student SELECT: only enabled buses in the environment with a visible route assignment.
- Enabled-driver SELECT: enabled buses and permitted route assignments.
- No direct INSERT/UPDATE/DELETE from the app.

### `routes` and `route_points` / `stops`

- Student SELECT: enabled route/point/stop records in the authorized environment.
- Enabled-driver SELECT: permitted assigned route only.
- No direct mutation from the app.

### `reservations`

- Enabled-driver SELECT: only `auth.uid() = driver_id`.
- Maintainer SELECT/UPDATE: only where environment and authorization permit.
- No direct student SELECT.
- No direct INSERT/UPDATE/DELETE; use reserved RPC operations.

### `trips`

- Enabled-driver SELECT: only `auth.uid() = driver_id`.
- Maintainer SELECT/UPDATE for recovery.
- No direct student SELECT.
- No direct INSERT/UPDATE/DELETE; use start/end RPC operations.

### `trip_latest_locations`

- No direct client SELECT/INSERT/UPDATE/DELETE.
- Location writes remain RPC-only.
- Student access is only through `student_bus_tracking`.

### `student_bus_tracking`

- Verified eligible students may SELECT only enabled environment rows.
- Unverified, disabled, unauthenticated and role-mismatched users are denied.
- Realtime subscription uses the same RLS as SELECT.
- No driver or private account fields exist in this table.

### Completion requests

- Owner or maintainer SELECT.
- Direct owner/maintainer INSERT/UPDATE denied; RPC-only.

## Reservation race prevention

- Reservation existence, bus availability and driver availability are checked in one `SERIALIZABLE` or row-locked transaction.
- Partial unique indexes prevent two active reservations for the same bus or driver.
- RPC locks the bus and driver rows before state changes.
- Competing reservations return a conflict code and the current availability list.
- A retry with the same reservation idempotency key returns the same owned reservation where safe.

## Trip race prevention

- Start locks and validates the reservation and bus.
- Start creates no duplicate trip because `trips.reservation_id` is unique.
- Active trip partial unique indexes prevent duplicate active bus or driver trips.
- End locks the trip, reservation and bus before terminal status and release.
- Repeated end returns the acknowledged result for the same request only.
- A stale end request cannot release a later reservation.
- Location writes lock or conditionally validate the active trip and reject mismatched or terminal trips.

## Location security

- Every location RPC validates `auth.uid()`, enabled driver role, reservation ownership, active trip ownership, environment, `trip_mode`, coordinate ranges, timestamp bounds and out-of-order state.
- `trip_id` is not an authorization credential; ownership and status are checked independently.
- Simulation location writes use a demo-only `trip_mode = simulation` and are isolated from production bus IDs.
- Real location writes are prohibited for simulation trips and vice versa.
- Late locations cannot replace a newer `captured_at`.
- Terminal trips reject subsequent writes.
- Student projections exclude driver identity and private operational metadata.

## Role escalation prevention

- Users cannot update `account_profiles.role`.
- Public signup functions always create a student profile.
- Driver provisioning is maintainer-only.
- RPC service functions read profile state after JWT authentication.
- RLS and RPC checks reject a student or unenabled account independently of hidden UI controls.

## Secret management

- The Android application receives only public Supabase configuration and an Android-restricted Maps key when approved.
- The Supabase service-role key, maintainer credentials and privileged database credentials never enter source, logs, APK resources or public repository files.
- Demo and production credentials remain separate.
- The package manifests and environment configuration must not contain privileged keys.

Demo and production must remain separate Supabase projects unless a separate environment architecture is explicitly approved. Environment text in application data must not be the sole isolation boundary.

## Android logout and authorization loss

- Logout stops local real-location collection.
- The app blocks further location uploads after account loss.
- Supabase authorization is rechecked before every upload and trip operation.
- Unresolved server trip state must be reconciled rather than silently cancelled.

