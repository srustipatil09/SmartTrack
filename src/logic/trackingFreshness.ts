export type TrackingFreshnessPolicy = {
  locationUpdateIntervalMs: number;
  staleAfterMs: number;
  unavailableAfterMs: number;
};

export type TrackingFreshness =
  | 'inactive'
  | 'waiting'
  | 'fresh'
  | 'stale'
  | 'unavailable';

export const demoTrackingFreshnessPolicy: TrackingFreshnessPolicy = {
  locationUpdateIntervalMs: 5_000,
  staleAfterMs: 30_000,
  unavailableAfterMs: 60_000,
};

export function getTrackingFreshness(input: {
  tripActive: boolean;
  capturedAt: number | null;
  now: number;
  policy: TrackingFreshnessPolicy;
}): TrackingFreshness {
  if (!input.tripActive) {
    return 'inactive';
  }
  if (input.capturedAt === null) {
    return 'waiting';
  }
  const { locationUpdateIntervalMs, staleAfterMs, unavailableAfterMs } =
    input.policy;
  if (
    !Number.isFinite(input.now) ||
    !Number.isFinite(input.capturedAt) ||
    input.capturedAt > input.now ||
    !Number.isFinite(locationUpdateIntervalMs) ||
    locationUpdateIntervalMs <= 0 ||
    !Number.isFinite(staleAfterMs) ||
    staleAfterMs <= 0 ||
    !Number.isFinite(unavailableAfterMs) ||
    unavailableAfterMs <= staleAfterMs
  ) {
    return 'unavailable';
  }

  const ageMs = input.now - input.capturedAt;
  if (ageMs >= unavailableAfterMs) {
    return 'unavailable';
  }
  if (ageMs >= staleAfterMs) {
    return 'stale';
  }
  return 'fresh';
}
