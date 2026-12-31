# SmartTrack Design System

## Authority and extraction status

`PRD.md` Section 9 establishes the approved visual direction. The linked Google Stitch project is the intended source for exact screen-level measurements and component styling. The Stitch project could not be inspected from the supplied project URL in this documentation pass, and no exported Stitch code, screenshots or design tokens were attached. Accordingly, this document locks only values explicitly present in the PRD. All unprovided exact values are **TBD**; they must be extracted from the finalized Stitch output before implementation. Do not guess or substitute a visually similar system.

## Approved visual tokens

| Token | Approved value | Status / source |
|---|---|---|
| Primary color | `#142D4E` | Confirmed, PRD §9 |
| Secondary color | `#2878E5` | Confirmed, PRD §9 |
| Background | White and very light grey | Direction confirmed; exact grey hex TBD, PRD §9 |
| Live / success | Green with textual label | Color family confirmed; exact hex TBD, PRD §9 |
| Delayed / warning | Amber with explanatory label | Color family confirmed; exact hex TBD, PRD §9 |
| Offline / inactive | Grey; distinguish Offline from Trip Ended in text | Color family confirmed; exact hex TBD, PRD §9 |
| Destructive | Red with confirmation | Color family confirmed; exact hex TBD, PRD §9 |
| Typography | Inter or Poppins style; choose one approved font/fallback consistently | Exact family, weights, sizes, line heights and fallback TBD, PRD §9 |
| Icons | Simple Lucide-style line icons | Exact icon inventory and package TBD; no package approval implied, PRD §9 |
| Cards | Rounded cards, subtle shadows | Radius, shadow values and elevation TBD, PRD §9 |
| Spacing | Clean spacing | Exact spacing scale and component insets TBD, PRD §9 |
| Touch targets | Large, accessible | Exact dimensions TBD, PRD §9 |
| Map | Native interactive Google Maps presentation on Android | Confirmed, PRD §§9–10 |

## Values that must be extracted from Stitch

Do not implement arbitrary values for the following. Record the measured/extracted value and the source screen/component when the Stitch export or screenshots are supplied.

| Design property | Exact value |
|---|---|
| Font family and available weights | TBD |
| Type scale, line heights and letter spacing | TBD |
| Spacing scale and screen gutters | TBD |
| Card, input, modal and sheet radii | TBD |
| Button height, horizontal padding, radius and typography | TBD |
| Primary, secondary, outline, text and destructive button states | TBD |
| Disabled, pressed, focused and loading states | TBD |
| Border colors/widths and dividers | TBD |
| Shadow/elevation specifications | TBD |
| Input height, label/help/error spacing | TBD |
| Navigation bar dimensions and selected state | TBD |
| Map bottom-sheet dimensions and behavior | TBD |
| Bus marker, stop marker and route-line styling | TBD |
| Breakpoints/adaptive layout rules, if present | TBD |
| Empty, loading, error, offline and simulation visual states | TBD |

## Required screen inventory

The implementation must follow the screen and behavior inventory in `PRD.md` Section 8. These are required product screens, not a claim that every screen was visible in the inaccessible Stitch link.

### Common
- C1 Splash and startup/session resolution.
- C2 Login.
- C3 Student signup.
- C4 Verification and password recovery.
- C5 Own-account profile.

### Driver
- D1 Driver Home.
- D2 Bus Selection.
- D3 Trip Preparation.
- D4 Active Trip.
- D5 End Confirmation, including pending-end state.
- D6 Trip Completed.

### Student
- S1 Student Home.
- S2 Bus Selection.
- S3 Live Tracking.
- S4 Route / Stop Details.
- S5 Offline / Inactive.

Student signup and verification are required by the PRD even if omitted from the earlier Stitch mockups. Add them using the approved shared visual language; do not invent a new visual theme.

## Component behavior rules

- Use the same SmartTrack branding and shared authentication entry for both roles.
- Role-specific navigation is based on trusted server authorization.
- Status must never rely on color alone: pair every state with readable text.
- Use distinct text for Live, Waiting for GPS, Signal Delayed, Offline, Inactive / Trip Ended and Simulation.
- Never render a stale coordinate as a live marker or show an invalid ETA.
- Driver trip controls are designed for stationary interaction; background tracking avoids continuous driver interaction.
- The End Trip action is destructive and requires confirmation. Cancelling the confirmation leaves tracking active.
- Bus switching clears old route, marker, selected stop, ETA and subscriptions.
- Preserve textual route/status information if the map fails.
- Map attribution is required.
- Use accessible labels, focus/reading order, contrast and large touch targets.
- Simulation has a persistent, prominent label in both driver and student experiences.

## Layout and responsive rules

- Mobile-first native Android layouts.
- No desktop web sidebar or web-specific layout.
- Student tracking uses a large native map with a compact information bottom sheet, as specified in PRD §8.3.
- Driver screens prioritize the focused trip workflow and status visibility.
- Exact safe-area, device-size and adaptive layout measurements are TBD pending Stitch export and Android device decisions.

## Change control

The PRD governs required behavior and scope; Stitch governs visual appearance. If a visual mockup conflicts with a Must requirement or omits an error state, preserve the PRD behavior and apply the established design language. Any change to confirmed colors, typography choice, component behavior or screen scope requires explicit approval. Do not infer missing tokens from generic design conventions.
