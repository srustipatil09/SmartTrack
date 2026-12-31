# SmartTrack Technology Stack

## Authority

This is the technology baseline recorded in `PRD.md` §10.1. It is not a declaration that packages are installed or services configured. No technology outside this list is approved by this document. Exact versions and package identifiers remain TBD where the PRD requires verification.

## Approved baseline

| Technology / product | Role | Approval status |
|---|---|---|
| React Native | Native mobile UI/application framework | Approved |
| Expo | React Native runtime and Android development/build workflow | Approved |
| TypeScript | Typed application logic and ETA calculations | Approved |
| Expo Router | Navigation and role-gated screen groups | Proposed in PRD baseline; confirm exact configuration before implementation |
| React Native StyleSheet | Native component styling | Approved |
| Supabase Auth | Email/password authentication, email verification and password recovery for both roles | Approved |
| Supabase PostgreSQL | Persistent data, constraints, RLS and atomic reservation/trip operations | Approved |
| Supabase Realtime | Authorized live tracking updates | Approved |
| Expo Location | Foreground and background GPS acquisition | Approved |
| Expo TaskManager | Background task registration and processing | Approved |
| React Native Maps | Native map component | User-confirmed |
| Google Maps on Android | Map provider / Android Maps SDK configuration | User-confirmed |
| VS Code | Development environment | Confirmed |
| Git / GitHub | Version control and collaboration | Confirmed |
| Expo development builds / EAS Build | Proposed Android build workflow | Proposed; target configuration to verify |
| Google Stitch | Visual design reference | Reference only; not a runtime dependency |

## Package inventory and version policy

The PRD names technology products but does not approve exact package versions, a package manager, or every integration adapter. Therefore:

| Package identifier / version | Status | Required action |
|---|---|---|
| React Native / Expo SDK package versions | TBD | Select a mutually compatible supported SDK set and record exact versions before install |
| TypeScript package version | TBD | Align with selected Expo SDK |
| Expo Router package identifier/version | TBD | Verify official package and compatibility |
| React Native StyleSheet | Part of React Native; separate package not required | Use native API |
| Supabase client package identifier/version | TBD | Verify official supported client integration |
| Expo Location package identifier/version | TBD | Verify official Expo SDK package/version |
| Expo TaskManager package identifier/version | TBD | Verify official Expo SDK package/version |
| React Native Maps package identifier/version | TBD | Verify compatibility with selected Expo SDK and Google Maps Android provider |
| Secure session storage adapter | TBD | PRD explicitly requires safe Android persistence; obtain approval before adding package |
| Test runner / assertion library | TBD | Not selected in PRD |
| Lint / formatting tools | TBD | Not selected in PRD |

Do not infer that a package is installed from its product name. Check the repository manifest and lockfile. Do not install a new dependency until compatibility, necessity and approval are recorded.

## Service/configuration dependencies

- Supabase project(s): isolated demo and production separation required; project identifiers/regions/plans TBD.
- Supabase Auth: email delivery, verification templates and Android password-recovery deep links TBD.
- Supabase PostgreSQL: migrations, constraints, RLS and authorized transactional operations required.
- Supabase Realtime: secure publication/channel configuration TBD.
- Google Cloud project and Maps API key: required for Android Maps; key restrictions, enabled APIs, billing and quotas TBD.
- Android application ID, signing fingerprints and foreground-service/location configuration: TBD.
- EAS account/project and build profile configuration: TBD.

## Explicitly excluded

Do not introduce Vite, Leaflet, OpenStreetMap web tiles, Vercel, web Tailwind CSS, a separate website, iOS, another map provider, traffic/routing APIs, AI prediction services, or an independent admin dashboard. These are outside the approved MVP or explicitly excluded by PRD §§10 and 14.

## Approval gate for additions

Any missing package, paid service, external API, framework, map integration or build dependency must be presented for approval with its purpose, alternatives (if requested), compatibility evidence, security implications and cost. Do not silently substitute a technology when a selected component proves difficult.
