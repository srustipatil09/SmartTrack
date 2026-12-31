# SmartTrack

## Product overview

SmartTrack is a single Android mobile application for college-bus tracking. It provides one common authentication flow and two separately authorized experiences: Student and Driver. Students can find a bus, view its configured route and latest permitted location, select a stop and see an approximate ETA when the inputs are valid. Pre-approved drivers can reserve a bus, start and end a trip, and share location during an authorized trip, including supported Android background operation.

**Authority:** `PRD.md` is the product, scope, security and acceptance source of truth. The latest approved Google Stitch design is the visual source of truth. This document does not amend either source.

## MVP scope

- Android only; one installable application.
- Common Supabase email/password authentication, verified student college-email signup, and pre-provisioned driver accounts.
- Trusted server-side role authorization.
- Exclusive bus reservations and controlled trip lifecycle.
- Real foreground/background GPS during authorized real trips.
- Student map, configured route/stops, tracking freshness and route-aware approximate ETA.
- Isolated, visibly labelled simulated trips for demonstrations.
- Profile, recovery, logout, error and recovery states.

Out of scope: separate driver/student apps, public website, iOS, admin dashboard, public driver signup, student GPS, traffic-aware or AI ETA, routing services, analytics, route replay and unrelated fleet features.

## Approved technology baseline

| Technology | Role |
|---|---|
| React Native + Expo | Native Android application |
| TypeScript | Application and ETA logic |
| Expo Router | Navigation and role-gated screen groups |
| React Native StyleSheet | Native styling |
| Supabase Auth | Shared authentication, verification and recovery |
| Supabase PostgreSQL | Data, constraints, RLS and atomic authorized operations |
| Supabase Realtime | Permitted student tracking updates |
| Expo Location + Expo TaskManager | Foreground/background location acquisition and processing |
| React Native Maps + Google Maps on Android | Native interactive map |
| VS Code; Git/GitHub | Development environment and collaboration |
| Expo development builds / EAS Build | Proposed Android build workflow; configuration must be verified |
| Google Stitch | Design reference only; not a runtime dependency |

Exact versions, package identifiers, secure session-storage adapter, testing tools, Android configuration and deployment/distribution details remain TBD until verified and approved. Do not add dependencies or services without approval.

## Repository documentation

Keep these documents in the project root:

- `PRD.md` — unchanged product requirements and acceptance authority.
- `README.md` — this project entry point.
- `DESIGN_SYSTEM.md` — visual tokens and component rules.
- `TECH_STACK.md` — approved technologies and unresolved package decisions.
- `ARCHITECTURE.md` — logical data, trust boundaries and backend contracts.
- `AGENTS.md` — mandatory coding-agent operating rules.
- `TASKS.md` — 24-hour time-boxed parallel work plan and gates.
- `TESTING.md` — verification strategy and acceptance evidence.
- `DEPLOYMENT.md` — Android build and backend release procedure.

## Local setup

The PRD confirms VS Code and the technology baseline, but does not provide repository contents, dependency versions, application ID, environment names, Supabase project credentials, Google Cloud configuration or a completed build configuration. Therefore, do not treat the following as already configured.

1. Obtain the approved repository and confirm its default branch and collaboration owners (TBD).
2. Install the Node.js, package-manager, Expo SDK and Android development prerequisites at versions approved for the selected Expo SDK (all exact versions TBD).
3. Clone the repository and open it in VS Code.
4. Read all eight supporting documents and `PRD.md` before changing files.
5. Confirm the package manifest and lockfile. Do not install an unapproved package or silently replace a dependency.
6. Obtain separate demo and production configuration through the approved secure channel. Never commit secrets.
7. Configure Supabase Auth, PostgreSQL migrations, RLS and seeded demo data in the isolated demo environment.
8. Configure the Google Cloud project, Android-restricted Maps key, required Maps API access, billing and quotas before map integration.
9. Configure the Android application ID, signing/build settings, location permissions and foreground-service behavior after approval.
10. Build and validate on physical Android devices. Expo Go alone is not evidence of background GPS behavior.

## Development commands

Exact scripts depend on the repository's verified package manifest and are **TBD**. Do not invent scripts. Once verified, record the exact commands here for:

- dependency installation;
- local Expo development server;
- Android development build;
- TypeScript/type checking;
- linting/formatting, if approved;
- unit/integration tests, if approved;
- Android EAS build.

Until then, inspect the repository's `package.json` and lockfile and use only commands actually defined there. The PRD does not approve a particular package manager, test runner, linter or formatter.

## Important operational rules

- Build UI against clearly labelled mock data first; then connect approved backend contracts.
- Mock/simulated locations must never be represented as real tracking.
- Backend authorization, not screen visibility, controls access.
- Never expose service-role keys, admin credentials or other privileged secrets in the app.
- Background GPS is a release-critical physical-device requirement.
- Do not claim release readiness based on a static mockup or simulated trip.

## Current readiness blockers

The college email domain(s), real bus/route/stop data, Maps project/key, Android device matrix, Expo/Android configuration, auth email/deep-link setup, ETA calibration, freshness/update defaults, retention/recovery policy, capacity/budget and distribution method remain outstanding as listed in `PRD.md` Section 15. These must be resolved before dependent production work or release.
