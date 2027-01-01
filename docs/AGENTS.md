# SmartTrack AI Coding Agent Rules

These rules are mandatory for every AI coding agent and automated contributor working in this repository.

## 1. Read before coding

Before planning, editing, generating code or installing dependencies, read **all Markdown documents** in the project root and the product/backend documents under `docs/`, including:

- `docs/prd.md`
- `README.md`
- `docs/DESIGN_SYSTEM.md`
- `docs/TECH_STACK.md`
- `docs/ARCHITECTURE.md`
- `docs/AGENTS.md`
- `docs/TASKS.md`
- `docs/TESTING.md`
- `docs/DEPLOYMENT.md`
- `docs/SUPABASE_SCHEMA.md`
- `docs/AUTH_AND_SECURITY.md`
- `docs/API_CONTRACTS.md`
- `docs/DATABASE_TEST_PLAN.md`
- `docs/BACKEND_IMPLEMENTATION_PLAN.md`
- `docs/BACKEND_ARCHITECTURE_AUDIT.md`
- `docs/BACKEND_AUDIT_CLOSURE.md`

If any document is missing or contradictory, stop and report it. `docs/prd.md` is the source of truth for product behavior, scope, security and acceptance. Stitch is the visual source of truth. Amend the PRD only when the owner explicitly approves a scope change; preserve all unrelated approved requirements.

## 2. Scope and change control

- Build only the approved single Android SmartTrack application.
- Preserve the two authorized experiences: Student and Driver.
- Do not add a website, iOS app, separate admin dashboard, public driver registration, student GPS, AI ETA, traffic/routing APIs, analytics suite or unrelated features.
- Owner-approved scope includes trusted administrative backend operations, complete college transportation data, validated CSV onboarding, extensive GPS history, authorized trip replay and historical-data ETA refinement. Do not create administrator web or Android screens.
- Do not introduce a technology, package, service, API or paid integration without explicit approval.
- Mark unknowns as TBD and raise blockers. Never convert a TBD into an invented implementation decision.
- Do not silently resolve conflicting requirements. Record the conflict and request a decision. The owner may explicitly approve a PRD scope amendment; preserve unrelated requirements and record unresolved retention, replay, schedule and ETA policies as TBD.
- Keep changes small, reviewable and aligned with the task acceptance criteria.

## 3. Design-system compliance

- Follow `DESIGN_SYSTEM.md` exactly.
- Use only confirmed design tokens. If a token is TBD, do not guess; request the finalized Stitch export or approval.
- Do not create a new visual language for student signup/recovery; extend the approved SmartTrack visual language.
- Status always includes text; color alone is insufficient.
- Preserve required error, loading, offline, delayed, inactive, simulation and pending-end states.
- Native Android map behavior and attribution must follow the PRD.
- Do not use web/desktop patterns in the Android app.

## 4. Mock-first development

- Build and review each UI flow with clearly labelled mock data before wiring APIs.
- Mock data must be isolated and must never be presented as live/real.
- Use deterministic fixtures for routes, stops, reservations, trips, GPS states and ETA tests.
- After UI review, wire only approved backend contracts.
- Do not build mock backend behavior that bypasses real authorization, reservation invariants or trip ownership.

## 5. Security and privacy

- Never hardcode, commit, log, print or expose API keys, passwords, Supabase service-role keys, admin credentials, signing secrets or privileged configuration.
- Never put a Supabase service-role/admin key in the Android client.
- Use environment configuration and approved secure secret handling. Exact mechanism is TBD until approved.
- Never trust a client-supplied role, profile role, verification flag, trip owner or arbitrary trip ID.
- Enforce verified college eligibility, enabled account, role, ownership and allowed mode in backend policies/operations.
- Student tracking payloads must not expose driver identity, email, phone, private account IDs or account records.
- Do not collect student location. Do not collect driver location outside an authorized active real trip.
- Do not mark stale data live or fabricate a location, movement, ETA, distance or trip-success state.
- Keep demo data, credentials and tracking isolated from production.

## 6. Backend correctness

- Reservation and trip invariants must be enforced atomically in PostgreSQL, not merely in UI state.
- Make start/end/cancel retries safe and prevent duplicate trips or accidental release of another driver's reservation.
- Reject invalid, out-of-order, stale, unauthorized and terminal-trip location writes.
- Do not auto-release an active trip only because GPS is stale.
- Use only restricted student tracking projections and authorized Realtime subscriptions.
- Clear old subscriptions and selected-bus state when switching buses.

## 7. Background location

- Background GPS is mandatory for real trips and must be implemented with the approved Expo Location/TaskManager approach and Android configuration.
- A background task must not depend on a mounted screen/component.
- Do not claim background tracking works based only on Expo Go, emulator behavior or simulation.
- End Trip stops local collection immediately. Offline completion remains pending until server acknowledgment; do not claim bus release early.
- Permission revocation, force-stop and OS interruption must be represented truthfully.
- Never bypass Android permission prompts, required foreground-service notifications or platform restrictions.

## 8. Verify every completed task

For every task:
1. Read its acceptance criteria and relevant PRD requirement IDs.
2. Implement only the agreed scope.
3. Run the repository's verified checks; do not invent commands.
4. Test success and relevant failure/edge states.
5. Inspect authorization and privacy implications.
6. Confirm UI against `DESIGN_SYSTEM.md` and Stitch evidence.
7. Record test evidence, device/environment and known limitations.
8. Update `TASKS.md` status and report any unresolved issue.

A task is not complete because code was generated or a screen renders. Backend, physical-device and acceptance evidence are required where applicable.

## 9. Stop and escalate

Stop before implementation when:
- a dependency or paid service is not approved;
- schema/API behavior is not specified enough to implement safely;
- an exact visual token is needed but unavailable;
- production email domains, route data, Maps configuration or Android configuration are missing;
- a security/privacy invariant cannot be met;
- background GPS fails its physical-device proof;
- the 24-hour time box would require skipping a Must requirement.

Report the exact decision needed, impact, dependent tasks and safest options. Do not silently substitute or downgrade a Must requirement.
