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

export type StudentTrackingDisplayState = {
  freshness: TrackingFreshness;
  label: string;
  kind: 'live' | 'warning' | 'inactive' | 'error';
};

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

export function getStudentTrackingDisplayState(input: {
  hasProjection: boolean;
  tripActive: boolean;
  capturedAt: number | null;
  now: number;
  policy: TrackingFreshnessPolicy | null;
}): StudentTrackingDisplayState {
  if (!input.hasProjection) {
    return {
      freshness: 'unavailable',
      label: 'Tracking data unavailable',
      kind: 'error',
    };
  }

  if (!input.tripActive) {
    return {
      freshness: 'inactive',
      label: 'Inactive • No active trip',
      kind: 'inactive',
    };
  }

  if (!input.policy) {
    return {
      freshness: 'unavailable',
      label: 'Tracking policy unavailable',
      kind: 'error',
    };
  }

  const freshness = getTrackingFreshness({
    tripActive: true,
    capturedAt: input.capturedAt,
    now: input.now,
    policy: input.policy,
  });

  if (freshness === 'inactive') {
    return {
      freshness,
      label: 'Inactive • No active trip',
      kind: 'inactive',
    };
  }

  const states: Record<
    Exclude<TrackingFreshness, 'inactive'>,
    Omit<StudentTrackingDisplayState, 'freshness'>
  > = {
    waiting: {
      label: 'Active trip • Waiting for first location',
      kind: 'warning',
    },
    fresh: {
      label: 'Live • Recent bus location',
      kind: 'live',
    },
    stale: {
      label: 'Signal delayed • Last known location',
      kind: 'warning',
    },
    unavailable: {
      label: 'Tracking unavailable • Last known location',
      kind: 'error',
    },
  };

  return { freshness, ...states[freshness] };
}
