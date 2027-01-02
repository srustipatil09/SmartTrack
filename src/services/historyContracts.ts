import type { Route } from '../models/smartTrack';
import type { HistoricalEtaSegment } from '../logic/eta';

export type TripMode = 'real' | 'simulation';

export type CompletedTrip = {
  tripId: string;
  busNumber: string | null;
  routeId: string;
  routeName: string | null;
  direction: string | null;
  routeSnapshot: Route | null;
  mode: TripMode;
  startedAt: number | null;
  endedAt: number | null;
  durationSeconds: number | null;
  locationCount: number;
};

export type TripHistoryLocation = {
  tripId: string;
  clientUpdateId: string;
  latitude: number;
  longitude: number;
  capturedAt: number;
  receivedAt: number;
  accuracyMeters: number | null;
  speedKmh: number | null;
  mode: TripMode;
};

function objectRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null
    ? (value as Record<string, unknown>)
    : null;
}

function requiredUuid(value: unknown): string {
  if (
    typeof value !== 'string' ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
      value,
    )
  ) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return value;
}

function nullableText(value: unknown): string | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'string') {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return value;
}

function nullableTimestamp(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'string') {
    throw new Error('The SmartTrack history response is invalid.');
  }
  const parsed = Date.parse(value);
  if (!Number.isFinite(parsed)) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return parsed;
}

function nonNegativeInteger(value: unknown): number {
  const parsed =
    typeof value === 'number'
      ? value
      : typeof value === 'string' && /^\d+$/.test(value)
        ? Number(value)
        : Number.NaN;
  if (!Number.isSafeInteger(parsed) || parsed < 0) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return parsed;
}

function nullableNonNegativeNumber(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  if (
    typeof value !== 'number' ||
    !Number.isFinite(value) ||
    value < 0
  ) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return value;
}

function requiredFiniteNumber(value: unknown): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return value;
}

function parseRouteSnapshot(value: unknown, routeId: string): Route | null {
  if (value === null || value === undefined) return null;
  const row = objectRecord(value);
  if (!row || !Array.isArray(row.geometry) || !Array.isArray(row.stops)) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  const geometry = row.geometry.map((entry) => {
    const coordinate = objectRecord(entry);
    if (!coordinate) {
      throw new Error('The SmartTrack history response is invalid.');
    }
    const latitude = requiredFiniteNumber(coordinate.latitude);
    const longitude = requiredFiniteNumber(coordinate.longitude);
    if (
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180
    ) {
      throw new Error('The SmartTrack history response is invalid.');
    }
    return { latitude, longitude };
  });
  const stops = row.stops.map((entry) => {
    const stop = objectRecord(entry);
    const coordinate = stop ? objectRecord(stop.coordinate) : null;
    if (!stop || !coordinate) {
      throw new Error('The SmartTrack history response is invalid.');
    }
    const latitude = requiredFiniteNumber(coordinate.latitude);
    const longitude = requiredFiniteNumber(coordinate.longitude);
    const order = nonNegativeInteger(stop.order);
    if (
      order < 1 ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180
    ) {
      throw new Error('The SmartTrack history response is invalid.');
    }
    return {
      id: requiredUuid(stop.id),
      name: requireSnapshotText(stop.name),
      order,
      coordinate: { latitude, longitude },
    };
  });
  const stopIds = new Set<string>();
  let previousOrder = 0;
  for (const stop of stops) {
    if (stopIds.has(stop.id) || stop.order <= previousOrder) {
      throw new Error('The SmartTrack history response is invalid.');
    }
    stopIds.add(stop.id);
    previousOrder = stop.order;
  }
  const name = requireSnapshotText(row.name);
  const direction = requireSnapshotText(row.direction);
  const origin = requireSnapshotText(row.origin);
  const destination = requireSnapshotText(row.destination);
  return {
    id: routeId,
    name,
    direction,
    origin,
    destination,
    geometry,
    stops,
  };
}

function requireSnapshotText(value: unknown): string {
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return value;
}

function requiredMode(value: unknown): TripMode {
  if (value !== 'real' && value !== 'simulation') {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return value;
}

export function parseCompletedTrip(value: unknown): CompletedTrip {
  const row = objectRecord(value);
  if (!row) throw new Error('The SmartTrack history response is invalid.');
  const routeId = requiredUuid(row.route_id);
  const routeName = nullableText(row.route_name);
  const direction = nullableText(row.route_direction);
  const routeSnapshot = parseRouteSnapshot(row.route_snapshot, routeId);
  if (
    routeSnapshot &&
    (routeSnapshot.name !== routeName || routeSnapshot.direction !== direction)
  ) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  const startedAt = nullableTimestamp(row.started_at);
  const endedAt = nullableTimestamp(row.ended_at);
  const durationSeconds =
    row.duration_seconds === null || row.duration_seconds === undefined
      ? null
      : nonNegativeInteger(row.duration_seconds);
  if (
    startedAt !== null &&
    endedAt !== null &&
    endedAt < startedAt
  ) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  return {
    tripId: requiredUuid(row.trip_id),
    busNumber: nullableText(row.bus_number),
    routeId,
    routeName,
    direction,
    routeSnapshot,
    mode: requiredMode(row.mode),
    startedAt,
    endedAt,
    durationSeconds,
    locationCount: nonNegativeInteger(row.location_count),
  };
}

export function parseTripHistoryLocationPage(
  value: unknown,
  input: {
    expectedTripId: string;
    expectedMode: TripMode;
    afterCapturedAt?: number | null;
  },
): TripHistoryLocation[] {
  if (!Array.isArray(value)) {
    throw new Error('The SmartTrack history response is invalid.');
  }
  let previousCapture = input.afterCapturedAt ?? null;
  return value.map((item) => {
    const row = objectRecord(item);
    if (!row) throw new Error('The SmartTrack history response is invalid.');
    const tripId = requiredUuid(row.trip_id);
    const clientUpdateId = requiredUuid(row.client_update_id);
    const latitude = row.latitude;
    const longitude = row.longitude;
    const capturedAt = nullableTimestamp(row.captured_at);
    const receivedAt = nullableTimestamp(row.received_at);
    const mode = requiredMode(row.mode);
    if (
      tripId !== input.expectedTripId ||
      mode !== input.expectedMode ||
      typeof latitude !== 'number' ||
      !Number.isFinite(latitude) ||
      latitude < -90 ||
      latitude > 90 ||
      typeof longitude !== 'number' ||
      !Number.isFinite(longitude) ||
      longitude < -180 ||
      longitude > 180 ||
      capturedAt === null ||
      receivedAt === null ||
      capturedAt > receivedAt ||
      (previousCapture !== null && capturedAt < previousCapture)
    ) {
      throw new Error('The SmartTrack history response is invalid.');
    }
    previousCapture = capturedAt;
    return {
      tripId,
      clientUpdateId,
      latitude,
      longitude,
      capturedAt,
      receivedAt,
      accuracyMeters: nullableNonNegativeNumber(row.accuracy_meters),
      speedKmh: nullableNonNegativeNumber(row.speed_kmh),
      mode,
    };
  });
}

export function parseHistoricalEtaSegments(
  value: unknown,
  route: Route,
): HistoricalEtaSegment[] {
  if (!Array.isArray(value)) {
    throw new Error('The historical ETA response is invalid.');
  }
  const stopById = new Map(
    route.stops.map((stop) => [stop.id, stop] as const),
  );
  const seenSegments = new Set<string>();
  return value.map((item) => {
    const row = objectRecord(item);
    if (!row) throw new Error('The historical ETA response is invalid.');
    const routeId = requiredUuid(row.route_id);
    const fromStopId = requiredUuid(row.from_stop_id);
    const toStopId = requiredUuid(row.to_stop_id);
    const fromSequence = nonNegativeInteger(row.from_sequence);
    const toSequence = nonNegativeInteger(row.to_sequence);
    const sampleCount = nonNegativeInteger(row.sample_count);
    const minimumSampleCount = nonNegativeInteger(
      row.minimum_sample_count,
    );
    const medianSeconds = row.median_seconds;
    const direction = row.route_direction;
    const fromStop = stopById.get(fromStopId);
    const toStop = stopById.get(toStopId);
    const key = `${fromStopId}:${toStopId}`;
    if (
      routeId !== route.id ||
      direction !== route.direction ||
      !fromStop ||
      !toStop ||
      typeof medianSeconds !== 'number' ||
      !Number.isFinite(medianSeconds) ||
      fromStop.order !== fromSequence ||
      toStop.order !== toSequence ||
      toSequence !== fromSequence + 1 ||
      medianSeconds <= 0 ||
      minimumSampleCount < 1 ||
      sampleCount < minimumSampleCount ||
      seenSegments.has(key)
    ) {
      throw new Error('The historical ETA response is invalid.');
    }
    seenSegments.add(key);
    return {
      routeId,
      direction: route.direction,
      fromStopId,
      toStopId,
      fromSequence,
      toSequence,
      medianSeconds,
      sampleCount,
      minimumSampleCount,
    };
  });
}
