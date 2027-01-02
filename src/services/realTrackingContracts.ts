import type { DriverTripState } from './transportContracts';

export type RawGpsSample = {
  latitude: number;
  longitude: number;
  capturedAt: number;
  accuracyMeters: number | null;
  speedMetersPerSecond: number | null;
  mocked?: boolean;
};

export type GpsUploadSample = {
  latitude: number;
  longitude: number;
  capturedAt: number;
  accuracyMeters: number | null;
  speedKmh: number | null;
};

export type PendingGpsUpload = {
  clientUpdateId: string;
  sample: GpsUploadSample;
};

export type PersistedRealTripContext = {
  version: 1;
  driverUserId: string;
  tripId: string;
  reservationId: string;
  locationUpdateIntervalMs: number;
  staleAfterMs: number;
  unavailableAfterMs: number;
  trackingEnabled: boolean;
  pendingEnd: boolean;
  endRequestId: string | null;
  pendingUpload: PendingGpsUpload | null;
  lastUploadedSample: GpsUploadSample | null;
  lastError:
    | 'network'
    | 'stale_sample'
    | 'invalid_sample'
    | 'tracking_start_failed'
    | 'location_unavailable'
    | null;
};

export type RealTrackingLifecycleDecision =
  | 'inactive'
  | 'clear-context'
  | 'recover-tracking'
  | 'resume-tracking'
  | 'tracking-enabled'
  | 'pending-end';

export function speedMetersPerSecondToKmh(
  speedMetersPerSecond: number | null,
): number | null {
  if (
    speedMetersPerSecond === null ||
    !Number.isFinite(speedMetersPerSecond) ||
    speedMetersPerSecond < 0
  ) {
    return null;
  }
  return speedMetersPerSecond * 3.6;
}

export function normalizeGpsSample(
  input: RawGpsSample,
  now: number,
  staleAfterMs: number,
): GpsUploadSample | null {
  if (
    input.mocked === true ||
    !Number.isFinite(input.latitude) ||
    input.latitude < -90 ||
    input.latitude > 90 ||
    !Number.isFinite(input.longitude) ||
    input.longitude < -180 ||
    input.longitude > 180 ||
    !Number.isFinite(input.capturedAt) ||
    !Number.isFinite(now) ||
    !Number.isFinite(staleAfterMs) ||
    staleAfterMs <= 0 ||
    input.capturedAt > now ||
    now - input.capturedAt >= staleAfterMs
  ) {
    return null;
  }

  return {
    latitude: input.latitude,
    longitude: input.longitude,
    capturedAt: input.capturedAt,
    accuracyMeters:
      input.accuracyMeters !== null &&
      Number.isFinite(input.accuracyMeters) &&
      input.accuracyMeters >= 0
        ? input.accuracyMeters
        : null,
    speedKmh: speedMetersPerSecondToKmh(input.speedMetersPerSecond),
  };
}

export function decideRealTrackingLifecycle(input: {
  userId: string;
  context: PersistedRealTripContext | null;
  serverTrip: DriverTripState | null;
}): RealTrackingLifecycleDecision {
  if (
    !input.serverTrip ||
    input.serverTrip.tripStatus !== 'active' ||
    input.serverTrip.mode !== 'real' ||
    input.serverTrip.tripId === null
  ) {
    return input.context ? 'clear-context' : 'inactive';
  }
  if (!input.context) return 'recover-tracking';
  if (
    input.context.driverUserId !== input.userId ||
    input.context.tripId !== input.serverTrip.tripId ||
    input.context.reservationId !== input.serverTrip.reservationId
  ) {
    return 'clear-context';
  }
  if (input.context.pendingEnd) return 'pending-end';
  return input.context.trackingEnabled
    ? 'tracking-enabled'
    : 'resume-tracking';
}
