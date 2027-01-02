# SmartTrack Authentication and Security Plan

Status: Eight migrations are deployed only to development project `bdinqnoxrguzkkqrdesp`; the local history/replay migration is not deployed. Owner-reported database tests for the deployed schema passed 82/82 foundation and 41/41 transportation assertions with cleanup confirmed. No Auth users were created. The app uses a Supabase publishable key and Expo SecureStore-backed session persistence. Student signup remains closed pending an approved exact domain and project-environment configuration.

## Authentication model

Use Supabase Auth email/password for one Android application.

- Student signup remains disabled in the application and hosted project until the exact college domain allow-list, email delivery and profile lifecycle are approved.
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

## First-maintainer bootstrap procedure (review only)

This procedure is not automated and has not been executed. It is intentionally limited to the approved development project; production must use a separately reviewed project-specific procedure.

1. The project owner creates one Auth user through the Supabase Dashboard for `bdinqnoxrguzkkqrdesp`, verifies control of that email, and keeps public signup disabled. Do not copy the password into source, scripts, issue comments, or application configuration.
2. Record the Auth user's UUID from the Dashboard and have a second authorized reviewer confirm both the UUID and the target project reference before any database operation.
3. In the Dashboard SQL Editor, verify the project name/reference and confirm the execution role is `postgres`. Review and replace the UUID placeholder below only after the second reviewer confirms the identity. In one transaction, insert exactly one `account_profiles` row for that existing confirmed Auth identity. Do not alter `auth.users` directly and do not use a client-supplied role.

```sql
BEGIN;

DO $bootstrap$
DECLARE
  v_auth_user_id uuid := '<REPLACE_WITH_REVIEWED_AUTH_USER_UUID>'::uuid;
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Bootstrap must run as postgres';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM auth.users AS auth_user
    WHERE auth_user.id = v_auth_user_id
      AND auth_user.email_confirmed_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Reviewed confirmed Auth user was not found';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.account_profiles AS profile
    WHERE profile.id = v_auth_user_id
  ) THEN
    RAISE EXCEPTION 'Auth user already has an account profile';
  END IF;

  INSERT INTO public.account_profiles (
    id, role, enabled, college_verified
  )
  VALUES (v_auth_user_id, 'maintainer', true, false);
END;
$bootstrap$;

COMMIT;
```

The placeholder intentionally is not a valid UUID. Do not run this snippet until the project, identity, executor role and reviewer approval are confirmed.
4. Commit only after the insert affects exactly one row. Otherwise roll back. Verify the resulting account by signing in through the Android client and confirming `get_my_authorization()` returns the caller's own maintainer role. Do not run broad grants or change `service_role` privileges.
5. After verification, the maintainer performs operational tasks only through existing maintainer RPCs and reviewed scripts. No administrator UI is created.

The exact SQL and account identity require a separate owner/reviewer approval before execution. No bootstrap account or SQL fixture is included in this repository.

## Role resolution

The app calls the trusted `get_my_authorization()` RPC, which returns only the caller's row:

```text
profile_id
role
enabled
email_verified
student_college_verified
environment
```

Role is resolved from `account_profiles` and email verification state in the database. No profile produces zero rows; the client maps that response to `ACCOUNT_PROFILE_MISSING`. A disabled account receives `enabled = false` and must remain outside protected flows; protected RPCs independently reject it with `ACCOUNT_DISABLED`. The app may use the result to navigate but cannot treat navigation or local state as authorization.

## Session management

- Use Expo SecureStore with the installed SDK 58-compatible package `~58.0.4`.
- Expo SecureStore is compatible with the existing Expo SDK 58 baseline and stores Android values in Android Keystore-backed SharedPreferences.
- Store the Supabase access and refresh session as an encrypted key-value session record. Do not store plaintext passwords or service-role credentials.
- Supabase session JSON can exceed the historically limited small payload sizes; persist with a native-write error fallback that requires re-authentication rather than silently splitting or corrupting session data.
- Android automatic backup is explicitly disabled for SecureStore data with `configureAndroidBackup: false`.
- On app start, Supabase restores the encrypted stored session, refreshes tokens while the app is active, and the app calls `get_my_authorization` before rendering a role experience.
- On logout, delete all session keys and pending trip/local location state.
- On secure-storage read/write failure, enter a signed-out recovery state and require login; do not continue as an authenticated role.
- The Expo SecureStore adapter is implemented locally; native-device persistence and session refresh still require Android build/device validation.
- Session expiry must return to login/recovery.
- Logout must stop all pending local real-GPS collection and invalidate local trip state.
- An account change or authorization loss must reconcile server state and prevent old-trip location writes.
- Pending completion state remains local and must be retried through authenticated RPCs.

The Supabase client accepts only the approved development project URL and a `sb_publishable_` public key. Its session adapter stores session data through Expo SecureStore; no password or privileged key is persisted. Storage failures are surfaced and require sign-in again.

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

- Student and enabled-driver SELECT: route metadata, geometry, and stops only for enabled routes currently assigned to enabled buses in the authorized demo environment.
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
- Initial demo policy uses a 5-second collection interval, rejects new captures at least 30 seconds old, marks positions stale at 30 seconds, and marks tracking unavailable at 60 seconds. A repeated idempotency key returns its prior receipt before stale-age rejection.
- The client may collect driver GPS only after authorized active-trip start and must stop local collection immediately on trip end or authorization/permission loss. Student location is never collected.
- Terminal trips reject subsequent writes.
- Student projections exclude driver identity and private operational metadata.

## Historical location access (local migration, not deployed)

- Accepted samples are appended in the same transaction as the existing latest-position, receipt and Student projection updates; the `(trip_id, client_update_id)` key prevents duplicate history rows.
- Raw-history table privileges are revoked from `PUBLIC`, `anon`, `authenticated` and `service_role`; RLS is enabled without direct-read policies. Authenticated Drivers use trusted RPCs restricted to their own completed trips. Maintainers use trusted RPCs with explicit environment checks.
- Students have no raw-history RPC. Their eligible, currently permitted route request receives only aggregated adjacent-stop median seconds, sample count and threshold. The aggregate query excludes simulation/incomplete trips and requires the route direction and geometry/stop fingerprint to match.
- Trip snapshots preserve the bus and route metadata, geometry and ordered stops that existed at trip start. Existing journeys are not backfilled.
- The append-only guard blocks row update/delete and truncate. Retention duration remains TBD; automatic cleanup is not implemented. Storage growth and a future reviewed retention/deletion process remain operational considerations.
- Historical ETA uses a five-completed-real-trip development minimum, 100-metre route matching and 50-metre stop-arrival tolerance. It combines live speed to the next stop with history medians for remaining segments and otherwise falls back to the existing deterministic live-speed ETA.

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

