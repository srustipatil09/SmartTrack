# SmartTrack — Product Requirements Document

| Field | Value |
|---|---|
| Product | SmartTrack |
| Revision | 2.1 — Owner-approved scope amendment |
| Date | 31 December 2026 |
| Status | Development baseline; remaining implementation decisions listed in Section 15 |
| Target platform | Android only for MVP |
| Primary deliverable | One installable Android mobile application with authorized Driver and Student experiences |
| Development environment | VS Code |
| Design reference | Latest SmartTrack single-mobile-application Google Stitch brief |

## 0. Document authority and confirmed decisions

This PRD supersedes revisions describing a separate driver app and student website. There is **one Android application, one common authentication flow, one backend, and two distinct authorized user experiences**. No standalone website, iOS build or second mobile app belongs to the MVP.

User-confirmed decisions:

- Android only.
- Students can register with a verified college email address. The permitted college email domain(s) will be configurable; the actual domain has not yet been provided.
- Drivers must be pre-approved and provisioned by an authorized maintainer; no public driver registration.
- React Native Maps with Google Maps on Android is the selected interactive map approach.
- Development in VS Code.
- Background GPS tracking is a mandatory product requirement: drivers must not need to keep the app visible during normal journeys.
- Google Stitch is the visual design reference. The latest single-app prompt replaces the earlier two-interface web/mobile prompt.
- Owner-approved scope amendment: SmartTrack includes a complete college transportation database, trusted administrative backend operations, validated college data onboarding, extensive GPS history, authorized trip replay, and ETA refinement using historical travel data. These capabilities do not authorize a separate administrator interface, public driver registration, traffic APIs, or client-side privileged credentials.
- Administrative actions remain available only through reviewed trusted RPCs, Supabase Dashboard operations, and reviewed administrative scripts. No administrator web application or Android administrator screens are in scope.
- GPS-history retention, replay authorization/window, schedule semantics, and historical ETA acceptance thresholds remain TBD and must be approved before dependent persistent behavior is deployed.

**Requirements authority:** This PRD governs scope, functionality, data security and acceptance. Stitch governs the visual design. If a mockup omits a required interaction or error state, implement that requirement consistently with the design system. Changes to core behavior or the technology stack require approval.

**Priority convention:** Must = MVP requirement; Should = desirable only after all Must requirements work. TBD = an unresolved decision that must be confirmed before its dependent implementation. Proposed thresholds and operational defaults are not previously measured results.

## 1. Product overview

SmartTrack is a GPS-based college bus tracking application that helps students find their college bus, see where it is, check its route and estimate when it will reach a selected stop.

A driver signs in, confirms the bus they are driving, starts a trip, and shares their phone's location during that trip. With approved Android background location permissions and a properly configured mobile build, the driver may minimize the app or lock the phone. At the end of the journey, the driver opens the app and ends the trip.

A student signs in using a verified college email, selects a bus, views its live or last known location on an interactive map and checks the approximate ETA for a designated stop.

The primary output is the **student live tracking dashboard**. It is an interactive mobile view, not an analytics report or downloadable export.

## 2. Problem statement

Students relying on college buses often lack reliable information about the vehicle's current location or arrival time. Static timetables cannot reflect delays, and students may wait unnecessarily or repeatedly contact drivers. Drivers need a simple, low-interaction way to share location without having to keep a display open or respond to individual requests.

The tracking system must also prevent two drivers from controlling the same bus, protect personal information and distinguish live data from stale positions. SmartTrack addresses these issues through exclusive bus reservations, trip-controlled background GPS, route visibility, a transparent ETA and status indicators.

## 3. Product objectives and success measures

### 3.1 Objectives

1. Deliver one Android application with a common login flow and secure role-based navigation.
2. Let a driver reserve a bus, start a trip, minimize the app or lock the phone, and end the trip without ongoing interaction.
3. Allow students to track a selected bus, its route, stops and approximate arrival time in real time.
4. Prevent duplicate bus reservations and unauthorized GPS/trip operations.
5. Display truthful tracking freshness during network outages, permission changes or other interruptions.
6. Protect driver and student account information.
7. Support a complete, clearly labeled simulated trip for demonstrations.
8. Keep development focused on a maintainable, testable MVP.

### 3.2 Proposed measurable MVP targets

| Metric | Target / validation |
|---|---|
| Reservation integrity | Zero simultaneous active reservations per bus, including competing requests |
| Tracking update responsiveness | At least 95% of accepted location updates appear in the student UI within 5 seconds under representative normal connectivity; measure during testing |
| Background tracking | On agreed physical Android devices, complete a representative trip with screen locked and app backgrounded without unexplained interruption; record actual GPS update gaps |
| Freshness | No stale or missing position is displayed as live |
| ETA | Formula, stop selection and unavailability behavior pass deterministic tests; real journey accuracy measured before making any accuracy claim |
| Privacy | No driver name, email, phone number, private account ID or credentials in student-facing tracking payloads |
| Demo | One complete simulated trip using reservation, start, updates, ETA and end/release works end to end |
| Access control | Unverified or unauthorized accounts cannot read restricted tracking data or perform driver operations |

Exact target device models, test trip duration, GPS cadence, capacity and performance budgets will be confirmed before final testing.

## 4. Target audience and access model

| Role | Main need | Permitted access |
|---|---|---|
| Student | Check bus location, route and ETA without contacting driver | Register using permitted college email, verify email, log in, read permitted bus/route/tracking data, manage own account |
| Driver | Operate assigned bus and share live location during a trip | Pre-approved login, view permitted bus availability, reserve/cancel own reservation, start/end own trip, upload own valid positions, manage own account |
| Transport maintainer | Provision drivers, configure routes and buses, administer exceptions | Restricted backend operations; not a third in-app dashboard or publicly selectable role |

### 4.1 Authentication and authorization

- Use Supabase Auth for both students and drivers; email/password and verified email are the MVP authentication method.
- Common login redirects according to the user's trusted server-side role and account eligibility. A role selection button, URL, local preference, editable profile or client claim must never grant role privileges.
- Student self-registration requires an email from the configurable allowlist of approved college domains. Validate the exact domain server-side, normalize case appropriately, and require email verification before granting access to protected student data. Do not rely only on a frontend email check or substring matching.
- Actual allowed domain(s) are configurable and currently unspecified. Production student access remains closed until the college confirms them. Never configure a broad wildcard or accept arbitrary domains just to make a demo work.
- Driver accounts are explicitly provisioned/approved through restricted maintainer functionality. Student signup cannot create or promote a driver, overwrite an existing driver role or gain driver actions.
- Account profiles expose only the account's own permitted details. Users cannot modify their role or verification state.
- Provide login, signup (student only), verification instructions, logout, password recovery, invalid credential states and expired session recovery. Password recovery uses Supabase Auth with an approved Android recovery/deep-link configuration; avoid disclosing whether an account exists.
- Restore valid sessions securely after reopening the app. The persistence mechanism must be approved and safe for Android background tasks; do not store plaintext passwords or privileged service keys on the device.
- Enforce role, account eligibility and trip ownership in backend access policies and restricted operations, not only by hiding screens. Deny tracking reads to unauthenticated or unverified students.
- If a driver signs out, changes account or loses authorization, stop local GPS collection and prevent further unauthorized uploads. Require confirmed trip ending/cancellation, or clearly represent unresolved server state.

### 4.2 Demonstration access

- Provision one verified student demo account and one pre-approved demo driver account in an isolated demo environment, with seeded sample buses/routes/stops. Use the regular auth and role checks.
- If the real college domain is not configured, use a maintainer-controlled permitted test domain or provision verified test accounts only in the isolated demo environment. This must not weaken production signup controls.
- No public driver signup, hard-coded demo password in code, privileged key in the app or authentication bypass.
- Simulation is restricted to authorized demo drivers. Demo positions must never overwrite a real production vehicle position. Display a persistent simulation label to both driver and student.
- Demo access credentials, if needed, will be provided securely outside this PRD and source control.

## 5. User stories

| ID | Actor | Story |
|---|---|---|
| US-01 | Student | Register and verify my college email so only eligible users can track buses. |
| US-02 | Student/Driver | Sign in to the common app and reach my authorized dashboard. |
| US-03 | Driver | Select and reserve my available bus so another driver cannot operate it concurrently. |
| US-04 | Driver | Start a trip with the necessary GPS permissions so students can see my bus location. |
| US-05 | Driver | Lock my phone or minimize the application so I do not need to interact constantly while traveling. |
| US-06 | Driver | Check GPS, internet and background tracking status so I can detect interruptions safely while stationary. |
| US-07 | Driver | Cancel an unstarted reservation or confirm End Trip so my bus becomes available again. |
| US-08 | Driver | See an accurate trip completion summary after the server confirms completion. |
| US-09 | Student | Search and select a bus so I can find the correct vehicle quickly. |
| US-10 | Student | View the bus on a live map so I can understand its current location. |
| US-11 | Student | View route, destination and ordered stops so I understand the journey. |
| US-12 | Student | Select a stop and see an approximate ETA so I can plan when to leave. |
| US-13 | Student | See the tracking status and last update so I do not mistake an old position for a current one. |
| US-14 | Student | Switch buses at any time without seeing data from the previously selected bus. |
| US-15 | Student/Driver | Recover my password, view my account and sign out safely. |
| US-16 | Demo driver | Simulate a trip without moving a vehicle so the full system can be demonstrated reliably. |
| US-17 | Maintainer | Configure buses/routes and restore abandoned reservations through authorized backend operations. |

Maintain route information only in the MVP; live timetable or bus scheduling management is not a separate feature.

## 6. Functional requirements

### 6.1 Common application and authentication

| ID | Priority | Requirement |
|---|---|---|
| AU-01 | Must | Display one shared splash, login and recovery flow. |
| AU-02 | Must | Offer student signup using configurable college email restrictions and email verification; show clear eligibility, verification and error states. |
| AU-03 | Must | Authenticate pre-approved drivers with Supabase Auth. No driver self-signup. |
| AU-04 | Must | Determine the authenticated role using trusted backend authorization; redirect the user to the correct dashboard and enforce data-level permissions. |
| AU-05 | Must | Implement password recovery and secure session restoration; handle expired sessions and invalid links. |
| AU-06 | Must | Provide own-account profile, role label, password recovery/change option and logout. |
| AU-07 | Must | Restrict role assignment, account approval and domain configuration to authorized operations. |
| AU-08 | Must | Handle app startup, auth loading, permission and connectivity errors without exposing credentials or personal details of other users. |

### 6.2 Driver experience

| ID | Priority | Requirement |
|---|---|---|
| DR-01 | Must | Show driver home with current reservation/trip state, Select Your Bus or Resume Active Trip, and profile access. |
| DR-02 | Must | Display permitted buses with searchable numbers, route and availability; reserved buses are disabled and labeled In Use. |
| DR-03 | Must | Reserve the selected bus only when confirmed. Backend enforces exclusive reservation atomically; rejected competitors see an availability conflict and refreshed list. |
| DR-04 | Must | Permit one active reservation per driver; allow cancellation before trip start and release the bus. |
| DR-05 | Must | Display reserved bus, route/direction, destination, GPS and connectivity status before Start Trip. |
| DR-06 | Must | Start a real trip only after valid ownership, permissions and usable location readiness are verified. Explain any denied/missing permission and provide a recovery path. |
| DR-07 | Must | Begin real GPS collection only after confirmed Start Trip. Use the authorized trip identity for every location write. |
| DR-08 | Must | Continue permitted background location updates during an active real trip, including when the Android screen locks or app is minimized. Do not require an open visible app screen. |
| DR-09 | Must | Show truthful GPS, internet, background tracking, mode, trip duration, last successful upload and live location preview. If data is unavailable show that state. |
| DR-10 | Must | Provide red End Trip action with confirmation. Cancelling leaves tracking active. Confirming stops local collection, completes the server trip and releases the bus on acknowledgment. |
| DR-11 | Must | Show success summary (bus number, start time, end time, duration) only after backend completion; never invent traveled distance. Return to bus selection. |
| DR-12 | Must | If ending offline, stop local GPS immediately, persist pending completion state, retry securely on reconnection and show that the reservation is not yet released. |
| DR-13 | Must | Restore the existing owned trip/reservation on restart, reconcile state with the backend, and recover eligible tracking without duplicate starts or uploads. |
| DR-14 | Must | Provide authorized simulated movement along seeded route data, using the same reservation/trip/ownership logic, with continuous simulation labeling. |
| DR-15 | Must | Stop collection when no authorized active real trip remains, permissions are revoked or the driver signs out; display a recovery message as appropriate. |

**Driver journey:** Login → Driver Home → Select Bus → Confirm Reservation → Trip Preparation → Authorize Location → Start Trip → Continue in background → Reopen app → Confirm End Trip → Acknowledged completion and reservation release → Trip Summary.

### 6.3 Student experience

| ID | Priority | Requirement |
|---|---|---|
| ST-01 | Must | Provide verified student access with home, Track Bus and profile navigation. |
| ST-02 | Must | Display a readable bus selection list, bus-number search, route name, starting point, destination and tracking status; make inactive buses discoverable without implying live tracking. |
| ST-03 | Must | Select a bus and display its configured route and ordered stops. |
| ST-04 | Must | Display the latest valid bus position using a Google Maps-powered native map; include pan/zoom, bus marker, route line, stop markers, start/destination, selected stop marker, legend and attribution. |
| ST-05 | Must | Update the selected bus's latest position and status automatically via permitted Supabase Realtime data; resynchronize after reconnection. |
| ST-06 | Must | Show tracking status and last update; distinguish live, waiting, delayed, offline, inactive/trip ended and simulation. |
| ST-07 | Must | Display an approximate ETA for the selected upcoming stop; recalculate when valid positions or stop selection change and suppress invalid/stale ETA. |
| ST-08 | Must | Allow switching buses anytime; clear the old bus's route, marker, selected stop, ETA and subscriptions so old updates cannot overwrite the new selection. |
| ST-09 | Must | Support route/stop details with ordered route timeline and selected stop; show reached/passed only when progress supports it. |
| ST-10 | Must | Handle no buses, no matching searches, missing routes, offline tracking, missing GPS, map failure and network errors. Preserve available textual information and provide retry/return actions. |
| ST-11 | Must | Show a prominent simulation label for demo tracking and do not treat simulated data as real bus movement. |
| ST-12 | Must | Never request student location for the core tracking flow or display driver identities, contacts, account records or private trip-management metadata. |
| ST-13 | Should | Provide map recenter control, synchronized stop list/map selection and smooth position changes without extrapolating stale locations as live. |

**Student journey:** Register with eligible college email → Verify email → Sign in → Student Home → Choose/Search Bus → Live Tracking Dashboard → Select Stop → View ETA → Switch Bus or return.

### 6.4 Reservation and trip lifecycle

Reservation status is separate from tracking freshness.

| Bus reservation state | Meaning | Allowed action |
|---|---|---|
| AVAILABLE | No active reservation/trip | Authorized driver can reserve |
| RESERVED | Exclusive owner, trip not active | Owner starts trip or cancels; maintainer may recover |
| IN_TRIP | Reservation has an active trip | Owner ends trip; maintainer may recover |

Trip state is ACTIVE until COMPLETED or CANCELLED/RECOVERED; terminal trips reject every subsequent location write.

Backend invariants:

- At most one active reservation and one active trip per bus, and at most one of each per driver.
- Atomic PostgreSQL operations and database constraints enforce these invariants; disabling a card is not sufficient.
- Start Trip verifies reservation ownership, creates a single trip with a unique identity, records its route/mode and changes state atomically.
- End Trip validates the exact owned trip/reservation identity, marks the trip terminal and releases the bus atomically.
- Retry Start/End/Cancel safely without duplicating a trip or freeing another driver's subsequent reservation.
- Never auto-release an ongoing trip solely because location is stale: a bus may still be traveling through poor connectivity.
- For abandoned trips or reservations, authorized maintainer recovery is available; terminal state is recorded and old updates are rejected. Unstarted reservation expiry policy is configurable/TBD.
- The reservation owner may resume their valid active trip; otherwise show a conflict and recover correctly.

### 6.5 Background GPS tracking (critical requirement)

**Real-device background location is mandatory. A web browser or simulated GPS is not an acceptable replacement.**

#### Intended behavior

1. Driver signs in and reserves the bus.
2. Before trip initiation, explain and request necessary foreground and Android background location permissions. Validate location services and required configuration. A real-trip flow must not silently downgrade to foreground-only operation.
3. Start the authorized backend trip and then start Expo Location updates with Expo TaskManager background processing. If task setup fails, show failure and reconcile the trip responsibly rather than claim tracking is active.
4. During a permitted active trip, collect valid coordinates, capture timestamp, optional accuracy/speed and upload them using the authenticated trip identity. A background task must be able to operate independently of UI screen rendering and component lifecycle.
5. Configure the Android location foreground service and its persistent user-visible notification where required so drivers know tracking is active. Do not bypass Android restrictions, suppress necessary system indicators or track outside a trip.
6. The driver may minimize the app, lock the screen or use another app. Validate this behavior on physical Android phones with a configured development or release build; Expo Go alone does not validate background tracking.
7. End Trip stops the background task and local location collection immediately, removes the tracking indication where applicable and requests backend completion. On force-stop, revoked permission, system kill, exhausted battery or connectivity loss, tracking may stop; communicate this clearly and let student status age appropriately.
8. Restore or reconcile valid state on reopening, but do not restart an ended trip, pending-end trip, unapproved driver or invalid reservation.

#### Location and update policy

- Proposed initial target: request periodic updates approximately every 5 seconds and/or meaningful movement where device capabilities allow; cadence and movement threshold configurable after battery and device tests.
- A stopped bus can remain actively tracked. The implementation must provide reliable fresh location/heartbeat information under normal supported conditions without fabricating movement or falsely marking a stationary bus offline. A heartbeat alone must not make an old GPS coordinate fresh.
- Validate coordinates, trip ownership, mode, capture time, accuracy when available, ordering and reasonable timestamp bounds. A late queued location cannot replace a newer position or reset freshness incorrectly.
- Network interruption may require securely retrying the most recent valid location when connected; discard old stale updates from the live projection. Do not fabricate a route between updates.
- Only collect the driver's location while their authorized real trip is active. No student tracking, location collection at sign-in, between trips or after local End Trip.
- Location estimates may not be exact. Display last-reported position and relevant accuracy limitations instead of promising continuous/perfect GPS.

#### Tracking states

| Student status | Condition | UI behavior |
|---|---|---|
| Waiting for GPS | Active trip, no valid first position | No live marker or invented ETA |
| Live | Active trip, recent valid position | Current reported position and timestamp; ETA if valid |
| Signal Delayed | Active trip, position older than live freshness threshold | Last known marker with warning; suppress current ETA |
| Offline | Active trip, no fresh valid position beyond extended threshold | Offline message, labeled last known position, no current ETA |
| Inactive / Trip Ended | No active trip | No live tracking; route information remains available |

Approved initial demo freshness policy: collect/update every 5 seconds, mark the location stale at 30 seconds, and mark tracking unavailable after 60 seconds without a fresh update. Physical-device behavior, start grace period, stationary behavior and battery impact still require testing. Simulation is an additional mode label, not a replacement for freshness state.

### 6.6 Estimated arrival time (ETA)

The MVP ETA is an approximation, not a traffic-aware prediction or a guaranteed arrival time.

Required inputs:

- Active selected bus/trip and valid current GPS position.
- Assigned route geometry, travel direction and ordered stops.
- Selected target stop.
- Reliable estimated movement speed (from recent valid positions or an approved route-specific fallback).

Algorithm:

1. Match the reported bus position to the assigned route; track progress along the route and direction. Avoid incorrect matches on loops/intersecting segments using direction and recent progress.
2. Determine whether the selected stop is ahead, reached, already passed or uncertain.
3. Calculate remaining route distance, rather than relying solely on straight-line distance.
4. ETA in minutes = remaining route distance in km / estimated travel speed in km/h × 60.
5. Round to a readable approximate minute value and optionally show estimated arrival clock time.
6. Recalculate on new valid positions or a selected stop change. When stationary or speed is unreliable, use only an approved realistic fallback; otherwise display ETA unavailable.
7. Show ETA unavailable for stale/missing GPS, missing geometry, significantly off-route positions, uncertain progress, already-passed stops or unusable speed. Do not silently substitute a made-up value.

Approved development tolerances are 100 metres for route matching and 50 metres for stop arrival. Historical ETA assistance may use only completed real trips with compatible route direction and unchanged geometry/stop fingerprints. It uses the median observed travel time between adjacent ordered stops and requires at least five completed observations per segment by default in development; a trusted maintainer can change that minimum. The current live reported speed estimates travel to the next stop, and historical segment medians estimate subsequent legs. If any required segment lacks sufficient compatible evidence, retain the deterministic live-speed ETA; preserve all existing unavailable, stale, off-route, reached and passed-stop outcomes. Label history-assisted estimates distinctly and expose aggregates only to eligible Students, never raw history. No prediction is made when the live position or movement inputs are unusable. This is a transparent estimate, not a claim of prediction accuracy. Live traffic APIs, automatic rerouting and external AI prediction remain excluded.

### 6.7 Connectivity, recovery and simulation

- Show driver connectivity/permission state and last successful upload. Retry securely without duplicate rows or unauthorized writes.
- Save minimal necessary pending trip-end state locally. Block further local tracking or new reservations until server state is reconciled.
- Students reconnect subscriptions and refresh authoritative state after the app resumes; status freshness recomputes even if no events arrive.
- If the Google Maps view fails, route name, stops, status, timestamp and available ETA remain readable and show retry state.
- Simulation uses deterministic seeded positions along a sample route and a repeatable cadence; do not request real GPS in simulation mode or bypass the backend. Test simulated movement separately from physical GPS.
- Maintainer can disable accounts, buses or recover abandoned reservations in backend tooling; no separate administrative app.

## 7. Data and backend requirements

### 7.1 Logical data model

Final SQL schema/migrations must enforce the data contract. These are logical entities, not claims of existing tables.

| Entity | Minimum required information |
|---|---|
| Auth users / account authorization | Auth identity, verification eligibility, trusted role, enabled status |
| College configuration | Approved email domain allowlist; environment-specific demo eligibility |
| User profile | Auth user reference, own display information, non-editable role derived from authorization |
| Buses | Internal ID, public bus number, enabled status, associated permitted routes |
| Routes | ID, route name, direction, origin, destination, ordered route geometry |
| Stops | ID, route association, stop name, order, coordinates |
| Reservations | ID, driver owner, bus, state, reserved/released timestamps |
| Trips | ID, reservation/bus/route references, authorized tracking mode, start/end timestamps, state |
| Latest valid location | Trip/bus reference, coordinates, capture timestamp, server receipt time, optional accuracy/speed |
| GPS history | Append-only trip location records with client update identity, capture/receipt timestamps, coordinates, accuracy, speed and mode; driver-owner and trusted environment-scoped maintainer retrieval; no raw Student access. Retention duration remains TBD; no automatic deletion is authorized. |
| Student tracking projection | Bus number, permitted route and latest bus position/mode/timestamps; the app derives freshness from the approved policy. It excludes driver identity. Route geometry and stops are read separately under RLS. |
| Route schedules | Approved route/bus service schedules; service calendar, timezone, and effective-date semantics TBD |

- Separate private authorization/profile, reservation and trip records from permitted student tracking projection.
- Use Supabase PostgreSQL constraints, Row Level Security (RLS) and transaction-safe authorized operations. Authenticated students receive only authorized tracking reads, not private account data or driver writes. Unverified emails and unauthenticated users cannot receive tracking data.
- Driver writes require enabled driver role, active matching reservation, ongoing trip and allowed tracking mode. Reject arbitrary client trip IDs and out-of-order/stale positions.
- Use Supabase Realtime for permitted update channels/projections; secure subscriptions and test their actual payloads, not merely UI content. Design refresh fallback as necessary.
- Preserve GPS history and provide read-only trip replay to the owning Driver and trusted environment-scoped maintainers. Student clients receive only sufficiently sampled aggregate ETA segment medians. History is append-only; retention duration and any future deletion process remain TBD, so do not add automatic deletion. Replay does not modify trips, upload locations or affect live Student tracking. Analytics suites remain excluded.
- Support schedule management only after the college's service-calendar, timezone, effective-period, and assignment semantics are specified.
- Provide validated CSV onboarding for approved college transportation data through reviewed trusted administrative tooling; detect duplicate records and report row-level validation errors before writes. Do not invent college route or bus data.
- Seed demo buses, routes and stops separately from production. Real data requires college-provided geometry, directions, stops and bus identifiers.

### 7.2 Security and privacy requirements

- Enforce verified college membership, trusted role, enabled account and record ownership in the backend.
- Protect student and driver profile data from other users. No student tracking response may disclose identity or contact details of the driver.
- Never include Supabase service-role/admin secrets, plain-text passwords or privileged route-management credentials in source code, APK, logs or public repositories.
- Configure the Google Maps API key with Android application restrictions and only required APIs; avoid unrestricted keys. Confirm billing/quotas and distribution signing fingerprints before release.
- Use secure network connections and appropriately secure session storage. Exact adapter/SDK integration packages must be confirmed before adding them.
- Request only necessary location permissions; explain collection, sharing, purpose and the ability to end tracking. Obtain college approval and driver consent for real deployment.
- Publicly hosted website, public anonymous bus tracking, student GPS collection and continuous off-trip driver tracking are prohibited by this scope.

## 8. Application screens and navigation

All screens belong to one Android application. Group screens by authenticated role, not by separate apps. The UI follows the latest single-app Stitch prompt, with a student signup/email verification addition required by the confirmed onboarding decision.

### 8.1 Common screens

| Screen | Required contents / interactions |
|---|---|
| C1 — Splash | SmartTrack identity, startup/loading, session/role resolution |
| C2 — Login | Welcome to SmartTrack, email/password, show/hide password, Login, Forgot Password, student signup link, validation states |
| C3 — Student signup | College email, password, required account fields only, registration/eligibility errors, verification instructions |
| C4 — Verification and recovery | Pending email verification, resend where supported, secure password reset, expired link/error, return to login |
| C5 — Profile/account | Own name if collected, registered email, trusted account role, password change/recovery, logout |

### 8.2 Driver screens

| Screen | Required contents / interactions |
|---|---|
| D1 — Driver Home | Greeting, current trip status, select bus/resume active trip, profile |
| D2 — Bus Selection | Search, bus cards, route, availability/In Use, selection indicator, Continue confirmation |
| D3 — Trip Preparation | Reserved bus, route, start/destination, GPS/internet/permission indicators, Start Trip, cancel, authorized simulation option |
| D4 — Active Trip | Bus identity, valid live/delayed/offline state, GPS/background/internet indicators, trip time, latest upload, compact native location preview, destination, End Trip |
| D5 — End Confirmation | Explain tracking stops and bus release; cancel/confirm, pending-end state |
| D6 — Trip Completed | Acknowledged success, bus number, start/end times, duration, released bus and return |

### 8.3 Student screens

| Screen | Required contents / interactions |
|---|---|
| S1 — Student Home | Welcome, SmartTrack branding, Track Your Bus, bus search, access to routes, feature highlights and bottom navigation |
| S2 — Bus Selection | Searchable cards with number, route, origin/destination, live/waiting/delayed/offline/inactive status and View Bus |
| S3 — Live Tracking | Large map with bus, route, stops, selected stop, controls, legend, attribution, recenter and Switch Bus; compact information bottom sheet with bus, route, destination, ETA and last update |
| S4 — Route / Stop Details | Ordered stop list/timeline, verified progress, selected stop, ETA or unavailability reason; synchronized with map |
| S5 — Offline / Inactive | Distinct Offline versus Trip Ended message, bus number, last known position/time if permitted, ETA unavailable, route info, retry/return |

Student navigation: Home / Track Bus / Profile. Driver navigation: focused trip workflow and profile access. Dialogs and exception states may be integrated without creating unnecessary screens. Both roles use the same app branding and common auth entry.

## 9. Visual design system

| Element | Direction |
|---|---|
| Primary | Deep navy blue #142D4E |
| Secondary | Bright blue #2878E5 |
| Background | White and very light grey |
| Live / success | Green with textual label |
| Delayed / warning | Amber with explanatory label |
| Offline / inactive | Grey with distinct Offline and Trip Ended text |
| Destructive | Red with confirmation |
| Typography | Inter or Poppins style; choose an approved font/fallback consistently |
| Icons | Simple Lucide-style line icons; not approval of a separate icon package |
| Components | Rounded cards, subtle shadows, clean spacing, large accessible touch targets |
| Maps | Native interactive Google Maps presentation; not a desktop web sidebar |
| Illustration | Simple college bus branding, avoid decorative overload |

- Mobile-first Android layouts with clear reading order, concise text, accessible focus/labels and high contrast. Color is never the sole indicator.
- Driver controls are designed for use while stationary; background tracking reduces interaction during the journey.
- No fabricated live marker, ETA, movement analytics or trip-success state.
- Create the key success and non-happy-path states: login/verification failure, reservation conflict, permission denied, waiting, delayed, offline, ended, simulation, map unavailable, pending end, empty search and session expiry.
- Google Stitch mockups use illustrative data and are not proof of real tracking.

## 10. Technology stack and system architecture

### 10.1 Technology baseline

The following is the single-app stack directed by the approved architecture and design discussion. No dependency is claimed installed.

| Technology | Purpose / status |
|---|---|
| React Native + Expo | Native Android application framework and runtime |
| TypeScript | Typed UI, application logic and ETA |
| Expo Router | Proposed navigation and role-gated screen groups from prior stack discussion |
| React Native StyleSheet | Native component styling |
| Supabase Auth | Shared authentication, email verification, password recovery |
| Supabase PostgreSQL | Data model, constraints, RLS, atomic trip and reservation operations |
| Supabase Realtime | Authorized live tracking updates |
| Expo Location | Foreground and background GPS acquisition |
| Expo TaskManager | Background task registration and processing |
| React Native Maps | User-confirmed native map component |
| Google Maps (Android) | User-confirmed map provider; Maps SDK/API key configuration and quotas required |
| VS Code | Development environment |
| Git / GitHub | Version control and collaboration |
| Expo development builds / EAS Build | Proposed Android build workflow; verify target configuration |
| Google Stitch | UI/UX reference, not a runtime dependency |

Package versions, secure token storage adapter, testing tools, exact Android build configuration and any extra integration dependencies must be verified or approved before addition. React Native/Expo and Supabase-related integration packages specifically necessary to implement the stack must be documented before installation. No independently selected frameworks, routing services, map providers or unrelated libraries.

Vite, Leaflet, OpenStreetMap web tiles, Vercel, web Tailwind CSS, separate websites and iOS builds are not part of the current MVP. Google Antigravity is not required: VS Code is the agreed workspace.

### 10.2 Architecture

```mermaid
flowchart TD
    APP[One SmartTrack Android app] --> AUTH[Supabase Auth]
    AUTH --> ROLE[Trusted role and verified eligibility]
    ROLE --> DRIVER[Driver experience]
    ROLE --> STUDENT[Student experience]
    DRIVER -->|Authorized reservation and trip actions| DB[Supabase PostgreSQL / RLS]
    DRIVER --> GPS[Expo Location and TaskManager]
    GPS -->|Valid trip position updates| DB
    DB -->|Restricted tracking projection / Realtime| STUDENT
    STUDENT --> MAP[React Native Maps / Google Maps]
    STUDENT --> ETA[Route-aware ETA calculation]
```

- One app project and one common auth flow. UI navigation is role-based, while the backend is authoritative about permissions.
- Driver background location processing is independent of UI rendering. Authenticate and reconcile server state before location writes.
- Student subscriptions and ETA logic use only the restricted student tracking data and configured route.
- Maps display the latest position and known route geometry; Google Maps display does not imply live traffic/routing services or ETA API usage.
- Android background requirements are based on Expo Location/TaskManager and target OS configuration. Validate in development/release builds, not only the design prototype.

Implementation references (consult current versions at build time):
- Expo Location: https://docs.expo.dev/versions/latest/sdk/location/
- Expo TaskManager: https://docs.expo.dev/versions/latest/sdk/task-manager/
- React Native Maps (Expo): https://docs.expo.dev/versions/latest/sdk/map-view/
- Supabase Auth: https://supabase.com/docs/guides/auth
- Supabase RLS: https://supabase.com/docs/guides/database/postgres/row-level-security

## 11. Non-functional requirements

| Area | Requirement |
|---|---|
| Reliability | Background location must be tested on physical Android phones; gracefully recover after supported interruptions and expose actual status. |
| Security | RLS and trusted roles; verified student eligibility; pre-approved drivers; constrained credentials and maps keys. |
| Correctness | Reservations and trips remain consistent under concurrent requests, retries and delayed updates. |
| Privacy | No location tracking beyond active real trips; no driver contact/identity leakage or student GPS collection. |
| Freshness | Automatically transition tracking states even with no events and avoid premature ETA claims. |
| Performance | Responsive UI and limited selected-bus subscriptions; avoid unnecessary continuous queries. Test representative loads. |
| Battery | Calibrate location accuracy/cadence based on observed consumption; document impact and supported power-management behavior. |
| Accessibility | Readable typography, contrast, clear text status, accessible touch controls. |
| Compatibility | Android only. Confirm supported versions/device models and foreground-service/location permissions. |
| Maintainability | Modular TypeScript logic, clear contracts, reusable components, version-controlled migrations and documented config. |
| Testability | Repeatable simulation, deterministic ETA tests, backend concurrency/privacy tests and real-device background validation. |
| Cost | Confirm Supabase quotas and Google Maps API access/billing/quotas. No assumed free-tier capacity or deployment cost. |
| Operations | Separate demo and production credentials/data; controlled maintainer recovery; documented setup and build prerequisites. |

## 12. Acceptance criteria and release gates

All Must requirements require recorded evidence. The following acceptance scenarios are not evidence that work is already complete.

| ID | Test | Expected result |
|---|---|---|
| AC-01 | Register with configured college email | Signup works; account cannot read tracking before email verification. |
| AC-02 | Register using unapproved domain or lookalike/suffix trick | Server-side eligibility denies registration or blocks authorization; no restricted tracking access. |
| AC-03 | Common login and roles | Verified student reaches student UI; pre-approved driver reaches driver UI; unauthorized account is denied. |
| AC-04 | Attempt student-to-driver privilege escalation | Role/profile manipulation or direct requests cannot grant driver privileges. |
| AC-05 | Password recovery | Secure reset works with valid link; invalid/expired link is handled and no account existence is disclosed. |
| AC-06 | Private profile isolation | Users can view only permitted personal data; student tracking contains no driver identity or personal contacts. |
| AC-07 | Two competing reservations | Exactly one driver reserves the bus; the other gets a conflict and refreshed availability. |
| AC-08 | One bus per driver and cancellation | A second reservation is rejected; cancelling an unstarted owned reservation releases it without GPS collection. |
| AC-09 | Start Trip without permission or owner status | Start is blocked with a reason; no unauthorized location sent. |
| AC-10 | Start Trip with valid permission and reservation | Exactly one active trip is created; tracking starts and correct bus is shown. |
| AC-11 | Real locked-screen tracking | A physical Android device on a configured build continues valid location uploads during a representative locked-screen journey; measure gaps. |
| AC-12 | Real minimized/background tracking | While the driver switches apps, valid updates continue under supported conditions; foreground-service indicator and permission state are accurate. |
| AC-13 | Force-stop or permission revocation | Do not claim tracking remains live; backend rejects unauthorized updates and student status becomes delayed/offline when stale. |
| AC-14 | Stationary vehicle | A valid stationary active trip remains live while fresh position data arrives; no fabricated movement. |
| AC-15 | Unauthorized/stale/invalid position | Backend rejects invalid coordinates, wrong owners/modes and late/terminal trip writes; latest location is not regressed. |
| AC-16 | Real-time student map | New accepted position updates selected bus marker, status and timestamp without manual refresh; responsiveness is measured. |
| AC-17 | Bus search and routes | Search, route origin/destination, ordered stops, markers, legend and attribution display correct configured data. |
| AC-18 | Stop-specific ETA | Known remaining distance and speed give correct approximate ETA within rounding tolerance; updates on stop/position changes. |
| AC-19 | Invalid ETA inputs | Stale GPS, off-route, uncertain progress, unusable speed or missing geometry produce unavailable state. |
| AC-20 | Status ageing | No updates cause accurate delayed/offline states; ETA suppressed; no false live status. |
| AC-21 | Switch bus | Old subscriptions/state are cleared; only selected bus data can update the dashboard. |
| AC-22 | End confirmation | Cancel leaves trip active; confirm stops local tracking; completed state appears only on server acknowledgment. |
| AC-23 | Offline end and reconnect | Local collection stops immediately; pending state persists, no early release, then authorized completion/release on reconnection. |
| AC-24 | Repeated/old trip operations | No duplicate trip, unexpected reservation release or overwriting of later trip positions. |
| AC-25 | Restart and restore | Existing valid owned reservation/trip is recovered; terminal or pending-end trip does not restart. |
| AC-26 | Demo mode | Authorized demo driver follows seeded route; both role views display simulation, real production data remains untouched. |
| AC-27 | Logout and account change | Location task stops appropriately; no cross-account tracking or access; unresolved server state is shown. |
| AC-28 | Error UI | Missing GPS, no results, empty data, map/API failure, network loss, expired session and recovery states remain usable. |
| AC-29 | Native UI/design alignment | Common auth and role navigation, consistent Stitch theme, readable mobile layouts, status states and stop/ETA controls. |
| AC-30 | Maintainer recovery | Authorized maintainer resolves abandoned reservation/trip and old owner writes are denied. |
| AC-31 | Android build and configuration | Installable test build runs on agreed Android devices; Google Maps key/config, auth recovery and background service operate as intended. |
| AC-32 | Subscription authorization | Unauthenticated, unverified or ineligible clients cannot obtain tracking payloads; permitted subscriptions expose no private driver data. |
| AC-33 | Trip history and replay | Authorized replay is restricted to permitted trips and approved time windows; unauthorized identities and expired retention windows are denied. |
| AC-34 | College data onboarding | Invalid and duplicate CSV rows are reported without partial unsafe writes; accepted rows use trusted operations and preserve database constraints. |
| AC-35 | Schedule management | Approved schedule records validate service dates, timezone, route and bus assignment; behavior follows the finalized schedule contract. |

**Critical release gates:** AC-07/08 (reservation integrity), AC-11/12 (real background GPS), AC-15/16 (accurate authorized tracking), AC-18/19 (ETA correctness), AC-22/23 (end trip and release), AC-01/02/04/06/32/33/34 (security/privacy and data onboarding). A working simulation or static design is not proof that these pass.

## 13. MVP scope and development stages

### 13.1 Must deliver

- One installable Android application with common auth and independent role experiences.
- Verified college-domain student signup, pre-approved driver login, recovery and profile.
- Configured bus/route/stop data and exclusive bus reservation.
- Real trip start/end with necessary permissions, foreground and background location handling.
- Student live Google Maps tracking, route/stop display, ETA, freshness states and bus switching.
- End Trip confirmation, pending completion handling and summary.
- Isolated, labeled simulated GPS mode.
- Restricted backend policies, transaction-safe reservation/trip operations and secure data projection.
- Trusted backend administration for approved buses, routes, stops, geometry, schedules, assignments, and account provisioning; no admin interface.
- Validated CSV onboarding for college transportation data using synthetic development fixtures until real approved data is supplied.
- Extensive GPS history, authorized trip replay, and privacy-reviewed history-informed ETA refinement, subject to approved retention/access/validation policies.
- Usable native screens matching the Stitch brief; error/recovery states.
- Android build, database migrations, configuration notes and acceptance test evidence.

### 13.2 Development stages

1. **Foundation:** Initialize one Expo/TypeScript project in VS Code, establish Git workflow, confirm dependency/config decisions and create Supabase schema, constraints, RLS and seed data.
2. **Auth:** Implement common login, verified college-domain signup, predefined driver authorization, password recovery and role navigation. Test unauthorized access.
3. **Trip lifecycle:** Implement bus list/reservation, preparation dashboard, atomic start/end, cancellation and recovery. Test concurrency first.
4. **Background GPS proof:** Configure a physical Android development build, Expo Location/TaskManager and foreground service permissions; prove real updates during screen lock/minimization and stop behavior. Resolve blockers before expanding UI.
5. **Student tracking:** Configure Google Maps, interactive route and stop map, permitted Realtime updates, status/freshness and switching.
6. **ETA and simulation:** Implement route-aware ETA, deterministic demo mode, connectivity recovery and completion summary.
7. **History, schedules and onboarding:** Define retention and replay authorization, schedule semantics, and CSV contracts; implement protected history/replay, schedule operations, and validated import scripts with focused database tests.
8. **ETA refinement:** Validate route/segment historical travel-time inputs and minimum-sample/fallback rules before using history to refine ETA. No traffic or AI prediction service.
9. **Integration and validation:** Match Stitch screens, run real-device and backend acceptance tests, verify privacy/security, document limitations and produce the Android deliverable.

## 14. Out-of-scope traps and constraints

### 14.1 Do not build

- Separate driver or student applications, public desktop/mobile website, iOS build or web hosting deployment.
- Separate administrator dashboard, fleet management portal, attendance, payroll or ticketing. Trusted administrative backend operations and reviewed scripts are in scope.
- Payments, seat reservations, fee management, messaging, notification campaigns or student location tracking.
- AI ETA, traffic-aware API, automatic route optimization/rerouting, vehicle sensors or dedicated hardware trackers.
- Analytics suites or multi-college SaaS. Approved GPS history, authorized trip replay, historical ETA refinement, and CSV data onboarding are in scope under the policies above; analytics/report exports are not.
- Public driver registration or self-selected role escalation.
- Unapproved frameworks, map providers, dependencies, external APIs or features outside this PRD.

### 14.2 Development constraints

- Use only the agreed mobile stack. Any missing package, paid service or policy decision must be flagged and approved, not silently substituted.
- Install no packages or claim a configured backend/build unless verified. Record exact compatible dependency versions after selecting the SDK.
- Do not assume normal foreground, background and force-stop behavior are identical across Android devices. Test and document limits.
- Real production deployment requires approved college data, consent, access policies, retention and recoverable account setup.
- Keep simulation segregated. Do not present mock positions, routes, ETA or data as real.
- Do not overengineer the system before proving secure auth, reservation and background GPS.
- All code must be maintainable in VS Code and version controlled. Keep secret/config values outside the public repository and app privileged credentials outside client builds.
- All new design requirements must work in the single mobile application; student signup and verification screens extend the latest Stitch prompt.

## 15. Clarifications and readiness checklist

The major product decisions are confirmed. The following are outstanding implementation inputs, not reasons to replace the selected architecture.

| ID | Decision / prerequisite | Status |
|---|---|---|
| T01 | Android only | Confirmed |
| T02 | Driver/student accounts | Confirmed: pre-approved drivers; students self-register using verified approved college email |
| T03 | College email domain | Confirmed configurable; actual allowlisted domain(s) to be supplied when known |
| T04 | Native map | Confirmed React Native Maps with Google Maps on Android |
| T05 | Maps API setup | Confirm Google Cloud project/API key, Android package/signing restrictions, billing/usage limits before map integration |
| T06 | College route data | Supply actual bus numbers, ordered stop names/coordinates, route geometry and directions; use clearly labeled seed data until available |
| T07 | Android test devices | Confirm target devices/OS versions and test journey duration; validate screen-lock/background tasks, battery management and forced termination |
| T08 | Expo/Android configuration | Confirm SDK versions, application ID, foreground-service/location permissions, dev/release build method and secure session storage adapter |
| T09 | Auth setup | Confirm approved email delivery/verification, Android recovery deep links, driver provisioning and demo credentials outside source control |
| T10 | ETA calibration | Confirm representative speeds, off-route/stop tolerances and test accuracy with actual journeys |
| T11 | Operating defaults | Initial demo values approved: 5s update, 30s stale, 60s unavailable; physical device/network validation remains pending |
| T12 | Data retention and recovery | Confirm college policy for last known location retention, abandoned trips, reservation expiry and operational responsibility |
| T13 | Capacity/budget | Confirm number of buses, concurrent students, connectivity assumptions and Supabase/Google Maps quotas |
| T14 | Production distribution | Confirm whether internal APK distribution or an approved store release is required; MVP requires a runnable Android build, not a published store listing |
| T15 | GPS-history privacy | Approve retention duration, replay-eligible roles/trips, replay window, and audit requirements before storing or exposing history |
| T16 | Schedule model | Define service days, timezone, effective dates, cancellations, and bus/route assignment semantics before schedule migrations |
| T17 | Historical ETA | Approve minimum sample counts, data-quality filters, fallback behavior, and measured acceptance criteria for history-informed ETA |

**Ask before proceeding when:** a missing input blocks a dependent requirement; a new library or paid integration is needed; Google Maps API access cannot be configured; Android background behavior fails the agreed acceptance tests; security/privacy cannot be satisfied; or a scope change is proposed. Do not remove a confirmed Must feature or pretend it works.

### Definition of done

SmartTrack is MVP-ready when one Android application supports the complete verified student and approved driver workflows, reservations and access policies hold under tests, real GPS continues during supported Android locked/minimized use, location/ETA statuses are accurate, End Trip stops local tracking and releases the bus after server acknowledgment, the simulation is isolated and labeled, and the app has been built and validated on agreed physical devices.

A demo with a stationary phone, mock maps or simulated coordinates alone is not release evidence for background GPS. If a requirement cannot be satisfied, explicitly report the limitation and obtain approval before describing the product as complete.

---

End of document.
