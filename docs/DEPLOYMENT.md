# SmartTrack Deployment

## 1. Deployment scope

The MVP deliverable is one installable Android application. The approved baseline names Supabase for backend services and Expo development builds / EAS Build as the proposed Android build workflow. Google Maps on Android requires Google Cloud project/API configuration. The PRD does not select a public website host or a store-release provider; none is introduced here.

Production deployment is blocked until the PRD §15 prerequisites and critical acceptance gates are satisfied.

## 2. Environments

Maintain separate demo and production configuration/data.

| Environment | Purpose | Required controls |
|---|---|---|
| Demo | Seeded student/driver accounts and simulated routes/trips | Isolated Supabase data and credentials; normal Auth/role checks; persistent simulation label |
| Production | Approved college users and real buses | Confirmed college domains, real route data, consent, RLS, retention/recovery policy, Maps key restrictions and quotas |

The existing SmartTrack project `bdinqnoxrguzkkqrdesp` is development-only and maps to the demo environment. Production must use a separate Supabase project. Do not copy demo credentials or seed data into production.

## 2.1 Local Android development configuration

1. Copy `.env.example` to `.env` in `SmartTrackApp/`.
2. Set `EXPO_PUBLIC_SUPABASE_URL` to the approved development project URL and `EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY` to its public publishable key from the Dashboard.
3. Keep `.env` local; Git ignores it. The Android client rejects URLs outside `bdinqnoxrguzkkqrdesp.supabase.co` and rejects privileged/legacy key formats. Never put a service-role key, password, or maintainer credential in an `EXPO_PUBLIC_*` variable.
4. Restart Metro after changing environment variables. No actual Auth account or project credential is stored in this repository.

## 3. Backend release (Supabase)

1. Obtain the approved Supabase project/environment access.
2. Verify Auth email/password, email verification, password recovery and Android deep-link configuration.
3. Confirm college domain allowlist before enabling production student signup. Do not use a wildcard or arbitrary domain.
4. Provision drivers through restricted maintainer operations; do not enable public driver signup.
5. Review and apply version-controlled PostgreSQL migrations.
6. Verify constraints for exclusive bus/driver reservations and active trips.
7. Verify RLS and restricted student tracking projection with unauthorized, unverified, student and driver test accounts.
8. Configure and test authorized Supabase Realtime subscriptions and actual payload fields.
9. Apply separate demo seed data only to demo environment.
10. Verify recovery/retention and maintainer procedures before production activation.

All seven reviewed foundation/transport migrations are already deployed only to the development project. No migration from the current Android integration batch is ready or approved for deployment. For a future reviewed migration, first run:

```powershell
.\node_modules\.bin\supabase.cmd db push --dry-run --project-ref bdinqnoxrguzkkqrdesp
```

Only after explicit approval and a clean, expected dry run, apply using:

```powershell
.\node_modules\.bin\supabase.cmd db push --project-ref bdinqnoxrguzkkqrdesp
```

Never use these commands against production without a separate approved project-specific review. Never place service-role/admin keys in the Android app.

## 4. Google Maps configuration

1. Obtain the approved Google Cloud project.
2. Enable only the required Android Maps API/SDK access.
3. Create an Android-restricted API key.
4. Apply the approved Android application ID and signing fingerprint restrictions.
5. Confirm billing, quotas and usage monitoring.
6. Configure the key through the approved build configuration without committing unrestricted secrets.
7. Validate map rendering, markers, route line, stop markers and attribution on a physical Android build.

Project ID, API enablement, key injection method, application ID, signing fingerprints, billing owner and quotas are TBD. Maps display does not imply traffic or routing API access.

## 5. Android build

The PRD proposes Expo development builds / EAS Build; exact SDK and build profiles must be verified.

1. Confirm compatible Expo SDK, React Native and TypeScript versions.
2. Confirm Android application ID, versioning, signing ownership and supported OS/device matrix.
3. Configure required foreground/background location permissions and Android foreground-service behavior for the selected SDK/target OS.
4. Confirm secure session persistence adapter and auth recovery deep links.
5. Configure demo/production build profiles and environment separation without exposing privileged keys.
6. Produce a development build for physical-device background GPS testing.
7. Validate location while screen locked and app minimized; Expo Go is not acceptable evidence.
8. Run all critical release gates in `TESTING.md`.
9. Produce the approved installable Android artifact through EAS Build only after configuration and access are confirmed.
10. Record build identifier, commit, environment, signing/build profile and test evidence.

Exact EAS commands, profile names, SDK versions, signing configuration, artifact type and distribution path are TBD. Do not invent them or claim an EAS project is configured.

## 6. Distribution

The PRD requires a runnable Android build but does not decide between internal APK distribution and an approved store release. Distribution method is TBD (PRD T14). Do not publish to a store or configure another hosting provider without approval.

## 7. Rollback and recovery

- Keep version-controlled database migrations and document the approved rollback/recovery procedure before production migration.
- Production migrations require an adequate, confirmed recovery mechanism. Narrow development exception: the owner has accepted proceeding without a restorable backup/PITR point only for the initial reviewed foundation migrations to the otherwise empty development project `bdinqnoxrguzkkqrdesp`, after verifying no application relations/real user data, zero Auth users/identities and Storage objects/buckets, empty remote migration history, preserved local migration sources, and a successful dry run listing exactly those migrations. This exception does not apply to production or later development changes.
- If an initial development foundation migration fails under this exception, stop, inspect remote migration history and actual schema state read-only, then propose a reviewed forward correction. Do not retry automatically, reset, repair migration history, or perform destructive recovery.
- Do not roll back in a way that removes reservation/trip integrity or exposes private tracking data.
- If a client release is defective, stop distribution and use the approved EAS/build distribution process to provide a corrected Android build.
- Preserve pending-end and trip ownership semantics; never release a bus by an unverified client-side action.
- Restrict abandoned reservation/trip recovery to authorized maintainer operations.
- Production backup, restore, retention, migration rollback and incident ownership policies remain TBD and require college approval. The development exception does not change those production requirements.

## 8. Production go-live checklist

- [ ] College domain allowlist confirmed and enforced server-side.
- [ ] Driver provisioning and maintainer access tested.
- [ ] Real buses, routes, ordered stops, coordinates and route geometry supplied.
- [ ] Google Maps key restricted to approved Android application/signing fingerprints.
- [ ] Billing and quotas confirmed.
- [ ] Supabase Auth, RLS, constraints, atomic operations and Realtime privacy verified.
- [ ] Android application ID, SDK, permissions and foreground-service configuration approved.
- [ ] Secure session storage and recovery deep links validated.
- [ ] Physical Android background GPS tests pass.
- [ ] Reservation concurrency and location authorization tests pass.
- [ ] ETA invalid-input and route-calibration tests pass.
- [ ] End Trip and offline pending completion tests pass.
- [ ] Driver consent, location purpose and college privacy/retention policies approved.
- [ ] Capacity and operating budget confirmed.
- [ ] Distribution method approved.
- [ ] All critical PRD release gates have evidence.

If any critical gate fails, do not describe the product as production-ready. Record the limitation and obtain approval for the next action.
