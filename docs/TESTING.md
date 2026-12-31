# SmartTrack Testing Strategy

## 1. Principles

Testing must demonstrate the requirements in `PRD.md`, not merely that screens render. Every Must requirement needs recorded evidence. Simulation, emulator-only behavior or static mockups do not prove real background GPS. Test only approved technologies and tools; exact test runner, assertion library, device matrix and automation tooling are TBD.

## 2. Test environments and data

| Environment | Purpose | Rules |
|---|---|---|
| Local development | UI and logic iteration | Mock data clearly labelled; no production secrets |
| Isolated demo | End-to-end demonstration and seeded simulation | Regular Auth/role checks; seeded buses/routes/stops; simulation label always visible |
| Production | Real college users and vehicles | Only after college data, consent, policies, keys, quotas and release gates are approved |

Never mix demo and production location data. Test accounts/credentials must be provisioned securely outside source control.

## 3. Functional test coverage

### Authentication and account
- Student signup with exact approved domain succeeds only in configured environment.
- Unapproved, lookalike and suffix-trick domains are rejected server-side.
- Unverified student cannot read restricted tracking data.
- Pre-approved driver can log in; public driver signup and student role escalation are denied.
- Common login routes by trusted backend role, not client selection.
- Password recovery, invalid/expired link, verification and session restoration work.
- Logout/account change stops local tracking and prevents cross-account access.
- Users can view only permitted own-account details.

### Driver and reservation
- Bus search and availability display correct configured bus/route.
- Two drivers competing for one bus: exactly one reservation succeeds.
- One driver cannot hold multiple active reservations.
- Unstarted owner reservation can be cancelled and released.
- Non-owner cannot start, cancel or end another driver's reservation/trip.
- Start requires valid reservation, permissions and usable location readiness.
- Repeated start/end/cancel operations are safe and do not duplicate trips or release a later reservation.
- End confirmation cancel leaves tracking active.
- Confirmed End Trip stops local collection immediately; UI reports completion/release only after server acknowledgment.
- Offline end remains pending, blocks unsafe new actions and reconciles on reconnect.
- Restart restores only valid owned state; terminal/pending-end trips do not restart.
- Maintainer recovery is restricted and terminalizes old state.

### Background GPS
- Real trip begins collection only after confirmed authorized start.
- Screen lock and app minimization continue permitted updates on agreed physical Android devices.
- Required foreground-service notification/indicator is visible and accurate.
- Stationary active bus remains live only while valid fresh position updates arrive; no fabricated movement.
- Permission revocation, force-stop, OS termination, battery restrictions and connectivity loss do not produce false live claims.
- No GPS collection before trip, after local End Trip, after sign-out/authorization loss, or in student flow.
- Location writes with invalid coordinates, wrong owner/trip/mode, out-of-range timestamps, out-of-order capture times or terminal trip are rejected.
- Late queued writes cannot regress latest valid location or reset freshness incorrectly.
- Record update gaps and observed battery/device behavior.

### Student tracking and map
- Search, bus selection, route, direction, origin/destination and ordered stops are correct.
- Map shows permitted bus marker, route, stops, selected stop, start/destination, legend and attribution.
- Accepted location updates refresh selected marker/status/time.
- Waiting, Live, Signal Delayed, Offline and Inactive/Trip Ended are distinct.
- Stale location is labelled last known and never displayed as live.
- Student switching buses clears all prior bus state and subscriptions.
- Map failure preserves textual route/status information and retry behavior.
- Simulation is persistently labelled and isolated from production.
- Student location is never requested for core tracking.

### ETA
- Deterministic known route-distance/speed examples produce expected rounded ETA.
- ETA recalculates on valid position and selected-stop changes.
- Route matching considers direction and recent progress on loops/intersections.
- Ahead, reached, passed and uncertain stop states are handled.
- Missing/stale GPS, missing geometry, off-route position, uncertain progress, passed stop or unusable speed produces ETA unavailable.
- Stationary/unreliable speed uses only an approved fallback; otherwise unavailable.
- No traffic-aware or AI prediction is introduced.

## 4. API, database and security tests

- RLS denies unauthenticated, unverified and ineligible student reads.
- Driver operations require enabled trusted driver role and exact ownership.
- Student tracking projection contains no driver name, email, phone, private account ID, credentials or private trip metadata.
- Realtime subscriptions enforce the same authorization and expose only permitted payload fields.
- Reservation uniqueness holds under concurrent requests.
- Trip start/end and release are atomic and retry-safe.
- Terminal trips reject location writes.
- Location validation enforces coordinate, timestamp, mode, ownership and ordering rules.
- Profile/role/verification fields cannot be self-promoted or modified by clients.
- Service-role/admin credentials are absent from app bundle, repository and logs.
- Demo data cannot overwrite real production position.
- Migrations apply cleanly to an isolated test database and constraints are verified.

Exact API paths, RPC names, request/response shapes and Realtime channel names are TBD until approved contracts are defined in `ARCHITECTURE.md`.

## 5. Responsive, usability and accessibility tests

Android-only validation:
- Test agreed physical Android screen sizes and OS versions (device matrix TBD).
- Check safe areas, scrolling, keyboard behavior, form validation and touch target usability.
- Verify text scaling/readability, contrast and accessible labels/focus order.
- Ensure color is never the only state indicator.
- Confirm map and bottom sheet remain usable on supported screen sizes.
- Test portrait behavior; other orientations are TBD unless approved.
- Verify loading, empty, error, offline, delayed, inactive, simulation and pending-end states.

## 6. Performance and reliability tests

- Measure accepted location update to student UI latency; PRD target is at least 95% within five seconds under representative normal connectivity.
- Measure GPS update gaps during locked/minimized real trips.
- Measure battery impact and tune cadence/accuracy only after device tests.
- Verify selected-bus subscription behavior and reconnect resynchronization.
- Verify status ageing occurs even without incoming events.
- Test representative concurrent students/buses after capacity assumptions are supplied; target capacity is TBD.
- Do not make journey ETA accuracy claims until measured with actual journeys.

## 7. Release acceptance gates

Critical gates from PRD §12 must pass with evidence:
- AC-01/02/04/06/32: verified eligibility, role escalation prevention and privacy.
- AC-07/08: reservation integrity and cancellation.
- AC-11/12: real locked-screen/minimized background GPS on physical Android.
- AC-15/16: authorized accurate location and student updates.
- AC-18/19: ETA correctness and invalid-input suppression.
- AC-22/23: End Trip and offline completion/release.
- AC-31: installable Android build and required configuration.

Also execute the remaining AC-01 through AC-32 scenarios in the PRD acceptance table. No critical gate may be waived silently.

## 8. Evidence record template

For each test, record:
- Test ID / PRD AC ID:
- Build commit and Android build identifier:
- Environment (local/demo/production):
- Device model and Android version:
- Account role and permission state (no passwords/tokens):
- Network conditions:
- Steps and input fixture:
- Expected result:
- Actual result:
- Pass/fail:
- Logs/screenshots with secrets and personal data removed:
- GPS gap / latency / battery observations where applicable:
- Defect link and owner:
- Retest result:

Test framework, automation commands and coverage thresholds are TBD pending approved package selection and repository inspection.
