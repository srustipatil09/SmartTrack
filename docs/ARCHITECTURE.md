# SmartTrack Architecture

## 1. System boundary

SmartTrack is one Android application with a common authentication flow and two authorized in-app experiences. Supabase is the backend boundary. There is no public website, separate role app or in-app admin dashboard.

```mermaid
flowchart TD
    APP[One SmartTrack Android app] --> AUTH[Supabase Auth]
    AUTH --> ROLE[Trusted role and verified eligibility]
    ROLE --> DRIVER[Driver experience]
    ROLE --> STUDENT[Student experience]
    DRIVER --> DB[Supabase PostgreSQL / RLS]
    DRIVER --> GPS[Expo Location + Expo TaskManager]
    GPS -->|Authorized trip location writes| DB
    DB -->|Restricted tracking projection / Realtime| STUDENT
    STUDENT --> MAP[React Native Maps + Google Maps Android]
    STUDENT --> ETA[Route-aware ETA logic]
```

## 2. Trust boundaries and authorization

- Supabase Auth authenticates both roles using email/password and verified email.
- The backend is authoritative for role, account eligibility, enabled state, reservation ownership and trip ownership.
- Student signup is restricted server-side to a configurable exact college-domain allowlist. Actual domain(s) are TBD. Production signup stays closed until supplied.
- Drivers are provisioned by an authorized maintainer. Public driver registration is prohibited.
- A client-selected role, local preference, editable profile or client claim never grants privileges.
- RLS and restricted transactional operations enforce access. Hiding a button or screen is not authorization.
- Students read only the permitted tracking projection. No driver name, email, phone, private account ID or credentials are returned.
- Driver location writes require an enabled driver, active matching reservation, active trip, permitted mode and valid location data.
- Student location is not collected for the core tracking flow.
- Service-role/admin secrets never enter the Android application.

## 3. Logical data model

The PRD provides logical entities and minimum information, not a final SQL schema. The following is a logical schema inventory only. Exact table names, columns, SQL types, nullability, indexes, foreign keys, enum definitions and retention fields are **TBD** and must be approved in migrations before implementation.

| Logical entity | PRD minimum information | Access boundary |
|---|---|---|
| Auth users / account authorization | Auth identity, verification eligibility, trusted role, enabled status | Private; backend-controlled |
| College configuration | Approved email-domain allowlist; environment-specific demo eligibility | Restricted maintainer operations |
| User profile | Auth user reference, own display information, non-editable role derived from authorization | Own permitted details only |
| Buses | Internal ID, public bus number, enabled status, associated permitted routes | Permitted bus/route data |
| Routes | ID, route name, direction, origin, destination, ordered route geometry | Permitted student tracking data |
| Stops | ID, route association, stop name, order, coordinates | Permitted route data |
| Reservations | ID, driver owner, bus, state, reserved/released timestamps | Private driver/maintainer operations |
| Trips | ID, reservation/bus/route references, authorized tracking mode, start/end timestamps, state | Private trip control; restricted projection |
| Latest valid location | Trip/bus reference, coordinates, capture timestamp, server receipt time, optional accuracy/speed | Driver write; restricted student read |
| Student tracking projection | Bus number, permitted route/stops and latest bus position, status/freshness, mode and last update; excludes driver identity | Verified, eligible student read |

The PRD requires latest-position/minimal lifecycle data for MVP. Full GPS history, replay and analytics are excluded. Exact cleanup, last-known retention and recovery durations are TBD.

## 4. Reservation and trip state

### Reservation state

| State | Meaning | Allowed action |
|---|---|---|
| `AVAILABLE` | No active reservation/trip | Authorized driver may reserve |
| `RESERVED` | Exclusive owner; trip not active | Owner starts or cancels; maintainer may recover |
| `IN_TRIP` | Reservation has active trip | Owner ends; maintainer may recover |

Trip state is `ACTIVE` until terminal `COMPLETED` or `CANCELLED/RECOVERED`.

### Required invariants

1. At most one active reservation and one active trip per bus, and at most one of each per driver.
2. PostgreSQL constraints and atomic operations enforce exclusivity; client-side disabled controls are insufficient.
3. Start validates exact reservation ownership and creates one trip identity atomically.
4. End validates the exact owned trip/reservation, makes the trip terminal and releases the bus atomically.
5. Retries of start/end/cancel are safe and cannot duplicate trips or release a later driver's reservation.
6. Terminal trips reject subsequent location writes.
7. Stale location alone never auto-releases a trip.
8. Maintainer recovery is restricted and records terminal state.
9. Unstarted reservation expiry policy is TBD.
10. The owner may resume a valid active trip after state reconciliation.

## 5. Authentication and navigation flow

1. App starts and restores a valid session securely.
2. Common login/signup/recovery screens are displayed.
3. Student signup checks the configured exact college-domain allowlist server-side and requires email verification.
4. Driver access is available only to provisioned, enabled accounts.
5. Backend role and eligibility determine the destination dashboard.
6. Every protected read/write is independently authorized.
7. Logout/account change stops local GPS collection and prevents cross-account writes.
8. Android recovery deep-link configuration and secure session-storage adapter are TBD.

## 6. API and operation contracts

The PRD specifies required operations and security invariants, but does not define REST paths, RPC names, request/response JSON, generated client types or exact Realtime channel names. Those are **TBD**. Do not invent public endpoint names or claim that the following capability list is an implemented API.

| Capability / contract | Authorized actor | Required behavior | Interface details |
|---|---|---|---|
| Student registration | Public signup flow, server-validated | Exact allowlisted domain; verification required; no role escalation | TBD |
| Login / recovery / logout | Authenticated or eligible auth flow | Supabase Auth email/password, verification and recovery | Supabase Auth configuration/deep links TBD |
| Resolve own account authorization | Signed-in user | Return trusted role and enabled/verified eligibility; no client role assignment | TBD |
| Read permitted buses/routes/stops | Verified eligible student or authorized driver as appropriate | Return only enabled/permitted data | TBD |
| Reserve bus | Enabled driver | Atomic exclusive reservation; conflict response for competitor | TBD |
| Cancel own unstarted reservation | Reservation owner | Idempotent cancellation and release | TBD |
| Start own trip | Reservation owner | Validate readiness/ownership; atomically create or return same active trip on safe retry | TBD |
| Upload location | Authorized active driver trip | Validate identity, ownership, mode, coordinate/time/order; reject terminal/stale writes | TBD |
| Read student tracking projection | Verified eligible student | No driver identity/private metadata; only permitted bus/route/location/status data | TBD |
| Subscribe to tracking changes | Verified eligible student | Authorized Supabase Realtime payloads; resync after reconnect | Channel/payload TBD |
| End own trip | Exact trip/reservation owner | Stop local collection; atomically complete and release; safe retry | TBD |
| Maintainer recovery/provisioning | Authorized maintainer only | Provision drivers, configure routes/buses, recover abandoned state | Restricted interface/tooling TBD |

## 7. Background GPS lifecycle

- Request and explain required foreground/background Android location permissions before real trip start.
- Verify location services, permission state and usable location readiness.
- Start backend trip, then start Expo Location updates using Expo TaskManager background processing.
- If task setup fails, reconcile the server trip; do not display a false tracking-active state.
- Background task operates independently of screen/component lifecycle.
- Configure required Android location foreground service and persistent notification.
- Collect only during an authorized active real trip. Simulation must not request real GPS.
- Upload using authenticated trip identity. Validate coordinate range, capture timestamp, accuracy where available, mode, ownership, ordering and timestamp bounds.
- Do not let late queued updates regress the latest valid position or freshness.
- End Trip stops local collection immediately. If offline, persist minimal pending-end state and retry securely; do not claim server release until acknowledged.
- Force-stop, revoked permission, OS termination, battery exhaustion and network loss may interrupt tracking. Student freshness must age truthfully.
- Physical Android development/release build testing is mandatory; Expo Go alone is insufficient.

Proposed initial cadence is approximately five seconds and/or meaningful movement, subject to device/battery testing. Delayed after 20 seconds and offline after 60 seconds are proposed defaults, not approved measured results. Confirm or revise after testing.

## 8. Student tracking and ETA

Student UI consumes only the restricted selected-bus tracking projection and permitted route data. On bus switch, clear the previous bus's route, marker, stop selection, ETA and subscriptions before accepting new updates.

Tracking states:
- Waiting for GPS: active trip, no valid first position.
- Live: active trip and recent valid position.
- Signal Delayed: position older than live threshold; show last known marker with warning and suppress current ETA.
- Offline: no fresh valid position beyond extended threshold; label last known position and suppress current ETA.
- Inactive / Trip Ended: no active trip; route remains available.
- Simulation is an additional persistent mode label, not a freshness state.

ETA is deterministic route-aware approximation, not AI or traffic prediction:
1. Match current position to assigned route and direction, considering recent progress to reduce loop/intersection errors.
2. Determine whether selected stop is ahead, reached, passed or uncertain.
3. Calculate remaining route distance.
4. `ETA minutes = remaining route distance in km / estimated travel speed in km/h × 60`.
5. Round to approximate minutes.
6. Recalculate on valid position or selected-stop change.
7. If GPS is stale/missing, geometry is missing, progress is uncertain, position is significantly off-route, stop is passed or speed is unusable, show ETA unavailable.
8. When stationary or speed unreliable, use only an approved realistic fallback; otherwise unavailable.

Speed fallback, route matching tolerance, stop reach tolerance and calibration are TBD. No traffic API, automatic rerouting or AI prediction is in scope.

## 9. Simulation

Simulation uses deterministic seeded positions along a sample route, regular repeatable cadence, the same reservation/trip/ownership logic and a persistent simulation label for both roles. It does not request real GPS and cannot overwrite production real-vehicle position. Demo data and credentials are isolated from production.

## 10. Unresolved architecture decisions

Before dependent implementation, resolve the PRD §15 inputs: college email domains; real route data; Google Maps project/key/billing/quotas; physical Android device matrix; Expo SDK/application ID/foreground-service configuration/session storage; auth email/deep links and driver provisioning; ETA calibration; GPS/freshness defaults; retention and recovery policy; capacity/budget; and distribution method. Exact schema and API contracts must be designed and reviewed without weakening PRD invariants.
