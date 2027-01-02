# SmartTrack 24-Hour Build Plan

## Purpose and feasibility warning

This is a 24-hour **time-boxed implementation plan**, not a guarantee that every MVP release gate can be completed in 24 hours. The PRD requires real Android background GPS, secure auth/RLS, atomic reservations, Realtime, map integration and physical-device validation. Device setup, college data, Google Maps credentials, auth delivery and policy approvals may block work. Do not declare the MVP complete or remove Must requirements to fit the time box.

All owners below are role placeholders because the actual team structure and named owners were not supplied. Assign real owners before starting. Track A and Track B work in parallel only after the initial shared setup phase.

## Tracks and ownership

- **Track A — Frontend/UI:** React Native screens, navigation, design-system implementation, mock-first UI, map presentation and client integration.
- **Track B — Backend/DB/AI:** Backend/DB/security and ETA logic. No AI prediction feature is approved; “AI” in the track label does not authorize an AI service. Implement deterministic ETA only.
- **Integration/QA:** Shared checkpoints and verification. Named team/QA ownership TBD.

## Phase plan (elapsed hours from kickoff)

### Phase 0 — Environment and project setup (Hour 0–2, shared; mandatory)

- [x] Confirm repository state, package manifest, lockfile and existing code before changing anything. The repository contained documentation only.
- [x] Read all nine project Markdown documents, including unchanged `prd.md`.
- [ ] Confirm repository, branch strategy, team members and task owners (TBD).
- [x] Confirm compatible Expo SDK / React Native / TypeScript versions and exact approved package list for the baseline. Generated with Expo SDK 58.1.5, React Native 0.88.2 and TypeScript 6.0.3.
- [ ] Confirm VS Code, Android build prerequisites, EAS access and physical test-device availability.
- [ ] Confirm isolated demo and production Supabase environments and secure configuration handoff.
- [ ] Confirm Google Cloud Maps project/key/billing/quota owner.
- [ ] Record blockers: college domain, route seed data, auth email/deep links, Android application ID, signing and background service configuration.
- [ ] Establish shared TypeScript contracts only after both tracks agree on the logical data/operation boundaries.

**Checkpoint 0:** No feature implementation starts until repository/toolchain status, owners, credentials handling and blockers are recorded. `PRD.md` remains unchanged.

### Phase 1 — Parallel foundation (Hour 2–5)

**Track A — Frontend/UI**
- [x] Initialize/verify the single Expo Android app structure in `SmartTrackApp/`. Android-only scripts/configuration added; Expo Router remains pending package/config approval.
- [ ] Implement shared app shell, startup/loading and common auth navigation.
- [x] Extract only confirmed visual tokens; unavailable Stitch measurements remain TBD.
- [ ] Build common login, signup, verification/recovery and profile screens using mock fixtures.
  - [x] Login screen mock UI is implemented and explicitly labeled as not connected to authentication.
- [x] Build Student and Driver tab shells with explicitly mock-only role entry; this is not authentication or authorization.

**Track B — Backend/DB/AI**
- [x] Define local SQL schema/migrations for transport and core trip operations against the approved PRD contract. They remain untested and undeployed; field-level blockers are listed below.
- [x] Inspect the linked development project reference, remote schemas/tables, and migration history using read-only CLI operations; no application tables or migrations existed remotely.
- [x] Prepare and apply the three reviewed database foundation migrations for enums, account profiles, authorization helpers, and the private college-domain allowlist to the approved development project only.
- [x] Correct the Phase 1 security review findings: confirmed-email checks, migration executor/ownership guards, service-role denials, explicit helper ownership/configuration assertions, enum coverage and Auth-user cascade coverage.
- [x] Add and execute database foundation tests for grants, RLS, domain constraints, default table/sequence privileges, and caller-scoped authorization helpers; 82 planned, 82 passed, 0 failed.
- [x] Verify the hosted development reference, empty remote migration history, zero Auth/Storage fixture counts, no custom application relations, and the non-applying remote migration dry run.
- [x] Record the owner's explicit acceptance of the bounded no-backup risk for initial foundation migrations to the empty development-only project; production backup requirements remain unchanged.
- [x] Re-verify the no-backup exception preconditions, repeat the dry run, and apply the three reviewed foundation migrations to the specified development project only.
- [x] Enable hosted pgTAP 1.3.3 in the `extensions` schema using the documented SQL procedure.
- [x] Run remote public-schema lint; it reported no schema errors.
- [x] Run and accept the 82-assertion foundation suite in Dashboard SQL Editor: 82 planned, 82 reported, 82 passed, 0 failed; fixture cleanup verified.
- [ ] Implement student Auth profile/signup trigger only after the exact college email domain and per-project environment configuration are approved; do not enable hosted signup.
- [x] Implement the database-side trusted driver-profile provisioning function locally for an existing Auth identity. Auth-user creation and initial maintainer bootstrap remain TBD; no account was created.
- [ ] Configure Supabase Auth flows and secure maintainer bootstrap/provisioning process.
- [x] Implement local RLS and privacy-separated student tracking projection; tests and remote validation remain pending.
- [x] Implement local core database operations and Realtime publication for the documented contract. Client integration remains pending.
- [ ] Seed isolated demo buses/routes/stops without production crossover.

**Phase 1 security correction status:** The three reviewed migrations are applied only to the approved development project; pgTAP 1.3.3 is installed and remote public-schema lint passed. The owner executed the consolidated SQL Editor runner: 82 planned, 82 reported, 82 passed, 0 failed. Transaction rollback, role switching, result visibility, and fixture cleanup were confirmed. The bounded no-backup exception applies only to initial development foundation deployment; production backup requirements remain unchanged. Read-only post-run counts showed zero synthetic Auth users, profiles, and domains; probe table and sequence were absent. `service_role` has no direct foundation-table or authorization-helper access. PostgreSQL default privilege changes apply only to future objects created by `postgres` in `public`; they do not alter `supabase_admin`, other owners, other schemas, existing objects, or global defaults.

**Backend/frontend status (owner-reported):** Eight migrations are deployed only to development project `bdinqnoxrguzkkqrdesp`; the 82-assertion foundation suite and 41-assertion transportation suite passed (82/82 and 41/41), and fixture cleanup was confirmed. The deployed tracking policy is 5-second updates, 30-second stale, and 60-second unavailable. Post-deployment schema lint remains unverified because CLI PostgreSQL authentication failed (SQLSTATE `28P01`). Locally, the Android app has Supabase sessions, trusted authorization gating, transportation operations, real GPS/background tracking, Maps and Student Realtime tracking. Student signup remains closed pending an approved domain. Auth-user creation and initial maintainer bootstrap remain unexecuted. The history/replay/aggregate ETA batch is prepared locally in one unapplied migration and is not remotely tested. Schedule tables and remote CSV import remain pending; retention duration remains unresolved. A local CSV preflight validator and review-only first-maintainer procedure are prepared.

**Checkpoint 1 (Hour 5):** Review schema, role model, RLS and frontend navigation together. No client integration until contracts and authorization tests are reviewed.

### Phase 2 — Core workflows (Hour 5–10)

**Track A — Frontend/UI**
- [x] Driver Home, Bus Selection, Trip Preparation and reservation controls using mock data only; no backend reservation is created.
- [x] Student Home, bus selection, route/stop list, service status and tracking dashboard shell using mock data.
- [x] Implement empty search, inactive service, route-unavailable, simulated and aging mock-position states.
- [x] Add mock bus-number search to the Driver and Student bus-selection flows.
- [ ] Implement subscription lifecycle and verify bus-switch clearing against Realtime updates.
- [ ] Review mobile layouts against available Stitch evidence.

**Track B — Backend/DB/AI**
- [x] Implement local atomic exclusive reservation and one-reservation-per-driver/bus invariants (database tests not executed).
- [x] Implement local safe cancel and trip start/end lifecycle operations (database tests not executed).
- [x] Implement local trip/reservation ownership, terminal-write rejection and idempotency checks (database tests not executed).
- [x] Implement local location validation and latest-position projection; stale-age threshold and receipt retention remain TBD.
- [x] Implement deterministic route-distance ETA calculation and stale/off-route/missing-speed/stop-state handling in local TypeScript; thresholds and fixtures are mock-only.
- [x] Pass authorization, concurrency, privacy and lifecycle database tests; owner-reported transportation Dashboard suite passed 41/41 after forward corrections. Post-deployment lint remains unverified.

**Checkpoint 2 (Hour 10):** Demonstrate competing reservation behavior and prove unauthorized operations are denied before connecting the client to real operations.

### Phase 3 — Critical GPS proof and tracking integration (Hour 10–16)

**Track A — Frontend/UI**
- [ ] Integrate approved auth and bus/trip operations.
- [ ] Implement Driver Active Trip status UI, End Trip confirmation and pending-end state.
- [ ] Integrate student Google Maps view, route geometry, bus/stop markers and attribution.
- [ ] Integrate permitted Realtime tracking projection and last-update/freshness labels.
- [ ] Ensure bus switch removes old route, marker, ETA and subscriptions.

**Track B — Backend/DB/AI**
- [ ] Configure Realtime access and verify actual student payload privacy.
- [ ] Complete location write validation, ordering and terminal-trip rejection.
- [ ] Configure Expo Location/TaskManager integration requirements with Android foreground-service configuration on the approved physical build.
- [ ] Prove authorized real location collection while screen locked and app backgrounded.
- [ ] Prove immediate local stop on End Trip and secure pending-end reconciliation offline.
- [ ] Record observed GPS gaps, device, OS, permissions and connectivity.

**Checkpoint 3 (Hour 16 — critical go/no-go):** Physical Android background GPS must be demonstrated on the agreed device/build. If it fails, stop feature expansion, record the blocker and do not claim MVP completion. Simulation is not a substitute.

### Phase 4 — End-to-end completion and recovery (Hour 16–20)

**Track A — Frontend/UI**
- [ ] Complete trip summary only after server acknowledgment.
- [ ] Complete student stop selection, route timeline and ETA/unavailable states.
- [x] Complete persistent simulation labels in both role experiences.
- [ ] Complete map/network/auth/session error and recovery UI.
- [ ] Verify design-system consistency and accessibility basics.

**Track B — Backend/DB/AI**
- [ ] Complete deterministic simulation using seeded route positions and normal reservation/trip ownership.
- [ ] Verify ETA route matching, progress, speed fallback/unavailable cases.
- [ ] Verify stale/delayed/offline transitions without false live state.
- [ ] Verify restart, pending-end, retries, maintainer recovery and old-write rejection.
- [ ] Review retention/recovery decisions; unresolved policy remains a release blocker.

**Checkpoint 4 (Hour 20):** Run a complete simulated flow and, separately, the available real-device flow. Ensure simulation cannot overwrite production data.

### Phase 5 — Integration QA, Android build and handoff (Hour 20–24)

**Track A — Frontend/UI**
- [ ] Run screen-by-screen checks for common, driver and student flows.
- [ ] Test no results, map unavailable, no GPS, offline, delayed, expired session and permission denied states.
- [ ] Verify no stale selected-bus data leaks after switching.
- [ ] Record Stitch gaps and visual TBDs.

**Track B — Backend/DB/AI**
- [ ] Run RLS/privacy, concurrency, idempotency, location-ordering and ETA tests.
- [ ] Verify migrations and demo/production separation.
- [ ] Verify student Realtime payload contains no driver identity/private metadata.
- [ ] Confirm no secrets in source, logs or Android client.

**Integration/QA**
- [ ] Build installable Android artifact using approved EAS configuration.
- [ ] Install on agreed physical device(s); record build/configuration.
- [ ] Run critical release gates from PRD §12.
- [ ] Produce evidence, known limitations and unresolved-decision report.
- [ ] Update task status and hand off setup/build instructions.

**Checkpoint 5 (Hour 24):** Release readiness is based on passed evidence, not elapsed time. Any unpassed critical gate means the MVP is not release-ready.

## Team ownership register

| Work area | Track | Named owner |
|---|---|---|
| Android UI/navigation/design | A | TBD |
| Auth and account screens | A + B | TBD |
| Database/schema/RLS | B | TBD |
| Reservation/trip operations | B | TBD |
| Background GPS / Android build | A + B | TBD |
| Maps / Realtime / student tracking | A + B | TBD |
| ETA and simulation | A + B | TBD |
| Integration QA / release evidence | Shared | TBD |

## Critical dependencies and stop conditions

- College domains block production student signup.
- Bus/route/stop data blocks real route/ETA validation.
- Google Maps project/key/billing blocks map integration.
- Android device/configuration and Expo build setup block background GPS proof.
- Auth email/deep links block complete verification/recovery validation.
- Retention, reservation expiry and maintainer recovery policy block production operational readiness.
- Actual team structure is unknown; ownership must be assigned before kickoff.
- No feature is marked done without test evidence under `TESTING.md`.

## Recorded progress evidence

- Current approved integration batch: Supabase JS, Expo SecureStore, URL polyfill and Expo Crypto installed at SDK-compatible versions. Public config is environment-only and restricted in the client to the approved development project and a publishable public key. No Auth user or credential was added to the repository.
- Current approved integration batch: Auth session restore, trusted `get_my_authorization()` gating, bus/route reads, driver reservation/cancel/simulation start/end RPCs, and student projection/Realtime subscription are implemented locally. A local-only CSV preflight validator and review-only maintainer bootstrap procedure are prepared. The current Batch 3 change adds local-only history/replay and aggregate historical ETA; its SQL runner and application checks are recorded below. Schedule management and remote CSV import remain pending.
- 2027-01-02: Prepared the unapplied `20270102180000_add_location_history_and_historical_eta.sql` migration and 30-assertion Dashboard runner. Added append-only historical GPS, authorized Driver/maintainer history RPCs, immutable trip route snapshots and Student-only aggregate median ETA segments. Added Driver trip history/replay and Student history-assisted ETA.
- 2027-01-02: `npm test` passed 40/40; `npm run typecheck`, `npm run lint`, and `git diff --check` passed. A Supabase `db push --dry-run --skip-vault --remote=bdinqnoxrguzkkqrdesp` listed only the new migration and made no changes; CLI target label was `production`, while the owner-designated project environment remains development. The Dashboard SQL runner and remote lint were not executed; retention duration and physical-device verification remain pending.

- 2026-12-31: Read all nine root Markdown documents. Repository audit found documentation only; no existing application manifest or source project.
- 2026-12-31: Created `SmartTrackApp/` as a separate Expo TypeScript app.
- 2026-12-31: Verified Node.js 26.15.1, npm 11.21.3 and Git 2.56.1.
- 2026-12-31: Generated Expo SDK 58.1.5 / React Native 0.88.2 / TypeScript 6.0.3 baseline.
- 2026-12-31: Added an explicit mock-only login UI with no authentication or role routing.
- 2026-12-31: `npm run typecheck` passed.
- 2026-12-31: `npx expo export --platform android --output-dir dist/android` passed and produced an Android bundle.
- 2026-12-31: `npm audit --omit=dev` reports 3 moderate findings in the Expo fingerprint/minimatch dependency chain. No forced breaking downgrade was applied.
- 2026-12-31: Added mock Student and Driver navigation tabs, route/stop selection, bus-service reservation state, profile exit, and a manually advanced driver simulation. These are local-only previews, not backend functionality.
- 2026-12-31: Added route-segment distance ETA and tests for rounding, stale/off-route/future/invalid positions, invalid speed, stop reached/passed, inactive trips, and missing geometry.
- 2026-12-31: Current ETA test run: 7 passed, 0 failed. Type checking and Android bundle export passed after final fixes.
- 2026-12-31: Android device tooling (`adb`) was not found; no physical-device interaction or background-GPS test was performed.
- 2026-12-31: Implementation audit found the mock-only role preview, navigation shells, mock ETA and mock route/stop models. It also identified no production auth/backend integration and several required PRD features as not implemented or not verified.
- 2026-12-31: Fixed duplicate Driver bus-selection card, added Driver bus search, and added mock reservation confirmation. Re-ran `npm run typecheck`, `npm test`, Android bundle export and `git diff --check`; all passed.
- 2026-12-31: Removed the unused template-only `expo-status-bar` dependency.
- 2026-12-31: `npm audit --omit=dev` found 3 moderate minimatch vulnerabilities in the Expo fingerprint dependency chain. The forced fix would downgrade Expo and was not applied.
- 2026-12-31: Backend planning stage completed as documentation only. Created `SUPABASE_SCHEMA.md`, `AUTH_AND_SECURITY.md`, `API_CONTRACTS.md`, `DATABASE_TEST_PLAN.md`, and `BACKEND_IMPLEMENTATION_PLAN.md`. No SQL migrations, package installs, Supabase connection or source-code backend implementation was performed.
- 2026-12-31: Backend planning requires Supabase demo environment access, exact college domain, route/bus/stop data, Android deep links/session storage, environment isolation decision, schema/RPC approval, and retention/recovery policy before implementation.
- 2026-12-31: Backend architecture and security audit completed in `BACKEND_ARCHITECTURE_AUDIT.md`; verdict is FAIL for implementation readiness pending critical/high corrections.
- 2026-12-31: Audit findings: 4 CRITICAL, 5 HIGH, 4 MEDIUM and 2 LOW. Documentation corrections were made for RPC grants, profile verification, cross-table constraints, physical Realtime projection freshness, route snapshots and location dedupe.
- 2026-12-31: Backend audit findings closure completed in `BACKEND_AUDIT_CLOSURE.md`. Closure matrix: 13 RESOLVED IN DESIGN, 1 PARTIALLY RESOLVED, 1 OPEN - USER DECISION REQUIRED, 0 OPEN - TECHNICAL CORRECTION REQUIRED, 0 DEFERRED TO IMPLEMENTATION TESTING.
- 2026-12-31: Planning now recommends separate demo/development and production Supabase projects, one active route per bus, deterministic development fixtures, Expo SecureStore compatibility and separate verification/recovery deep-link flows.
- 2026-12-31: Design readiness verdict is CONDITIONAL PASS: the remaining environment-architecture approval is required, while exact college domain, real routes, production thresholds, GPS parameters and production credentials remain deferred until their dependent stages.
- 2026-12-31: Application source and PRD remain unchanged. No migration, package install, Supabase connection or backend implementation was performed.
- Outstanding: Stitch export/tokens, Expo Router approval/configuration, Supabase demo project and credentials, college domain, route data, Maps key, Android application ID/signing, physical devices and EAS access.
- 2026-12-31: Phase 1 backend foundation prepared locally. Supabase CLI 3.8.0 is available through the project-local executable; the linked reference matched the supplied development reference. CLI metadata labels its target `production`, while the owner-designated environment is development; no writes were performed.
- 2026-12-31: Read-only remote inspection listed only Supabase-managed relations in `auth`, `extensions`, `realtime`, `storage`, and `vault`; `public` exists but has no relations. Remote migration history and local migration files were empty before this task.
- 2026-12-31: Added three ordered foundation migrations and a pgTAP database test file. No Auth users, domain allowlist entries, or role records were created. Signup/profile provisioning remains deferred pending explicit project-environment/domain configuration.
- 2026-12-31: `npm audit --json` reports 3 moderate findings in the existing Expo/fingerprint/minimatch dependency chain; no automatic upgrade was performed. Local database lint/tests were not run because Docker-based Supabase is unavailable.
- 2026-12-31: Hosted read-only validation confirmed project `SmartTrack` / `bdinqnoxrguzkkqrdesp`, empty remote migration history, zero Auth users/identities and Storage objects/buckets, and no custom application relations. CLI v3.8.0 dry-run listed the three foundation migrations and did not apply them.
- 2026-12-31: Hosted pgTAP availability check found version 1.3.3 available but not installed. No extension was enabled and no database tests were run. Remote test syntax and transaction/rollback guidance are documented; remote testing remains gated on migration and extension approval.
- 2027-01-01: Owner approved a narrow no-backup exception for initial foundation migrations to empty development project `bdinqnoxrguzkkqrdesp`; all required emptiness/history/source checks passed and the repeat dry run listed exactly three migrations. All three migrations applied successfully and were recorded remotely.
- 2027-01-01: Enabled pgTAP 1.3.3 in `extensions` via documented SQL, verified installation, and ran remote `db lint --schema public --fail-on warning`; no schema errors were found.
- 2027-01-01: Attempted the remote 82-assertion pgTAP suite. CLI v3.8.0 returned `DockerRunError` because neither Docker nor Podman is installed; runner did not start. No assertions executed. Post-attempt read-only counts confirmed no synthetic users, identities, profiles, domains, or Storage fixtures remain. No Docker/Podman was installed.
