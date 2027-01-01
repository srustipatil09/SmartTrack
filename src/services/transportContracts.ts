import type { Coordinate, Stop } from '../models/smartTrack';

export type PermittedBus = {
  busId: string;
  busNumber: string;
  routeId: string;
  routeName: string;
  direction: string;
  origin: string;
  destination: string;
  available: boolean;
};

export type TrackingProjection = {
  busId: string;
  activeTrip: boolean;
  latitude: number | null;
  longitude: number | null;
  capturedAt: number | null;
  receivedAt: number | null;
  mode: 'real' | 'simulation' | null;
  speedKmh: number | null;
};

export type DriverTripState = {
  reservationId: string;
  reservationStatus: 'reserved' | 'in_trip';
  tripId: string | null;
  tripStatus: 'active' | null;
  mode: 'real' | 'simulation' | null;
  busNumber: string;
  routeId: string;
  startedAt: string | null;
};

function objectRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null
    ? (value as Record<string, unknown>)
    : null;
}

function requireText(row: Record<string, unknown>, key: string): string {
  const value = row[key];
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error('The SmartTrack service returned invalid data.');
  }
  return value;
}

function nullableNumber(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    throw new Error('The SmartTrack service returned invalid numeric data.');
  }
  return value;
}

function nullableTimestamp(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'string') {
    throw new Error('The SmartTrack service returned invalid timestamp data.');
  }
  const timestamp = Date.parse(value);
  if (!Number.isFinite(timestamp)) {
    throw new Error('The SmartTrack service returned invalid timestamp data.');
  }
  return timestamp;
}

export function parsePermittedBus(value: unknown): PermittedBus {
  const row = objectRecord(value);
  if (!row || typeof row.is_available !== 'boolean' || row.environment !== 'demo') {
    throw new Error('The SmartTrack service returned invalid bus data.');
  }
  return {
    busId: requireText(row, 'bus_id'),
    busNumber: requireText(row, 'bus_number'),
    routeId: requireText(row, 'route_id'),
    routeName: requireText(row, 'route_name'),
    direction: requireText(row, 'direction'),
    origin: requireText(row, 'origin'),
    destination: requireText(row, 'destination'),
    available: row.is_available,
  };
}

export function parseTrackingProjection(
  value: unknown,
  fallbackBusId?: string,
): TrackingProjection {
  const row = objectRecord(value);
  if (!row || typeof row.active_trip !== 'boolean') {
    throw new Error('The SmartTrack service returned invalid tracking data.');
  }
  const mode =
    row.mode === null || row.mode === undefined
      ? null
      : row.mode === 'real' || row.mode === 'simulation'
        ? row.mode
        : (() => {
            throw new Error('The SmartTrack service returned invalid tracking data.');
          })();
  const latitude = nullableNumber(row.latitude);
  const longitude = nullableNumber(row.longitude);
  if (
    (latitude !== null && (latitude < -90 || latitude > 90)) ||
    (longitude !== null && (longitude < -180 || longitude > 180)) ||
    (latitude === null) !== (longitude === null)
  ) {
    throw new Error('The SmartTrack service returned invalid tracking data.');
  }
  return {
    busId:
      typeof row.bus_id === 'string'
        ? row.bus_id
        : fallbackBusId ?? requireText(row, 'bus_id'),
    activeTrip: row.active_trip,
    latitude,
    longitude,
    capturedAt: nullableTimestamp(row.captured_at),
    receivedAt: nullableTimestamp(row.received_at),
    mode,
    speedKmh: nullableNumber(row.speed_kmh),
  };
}

export function parseDriverTripState(value: unknown): DriverTripState {
  const row = objectRecord(value);
  if (!row) {
    throw new Error('The SmartTrack service returned invalid trip state.');
  }
  const reservationStatus = row.reservation_status;
  const tripStatus = row.trip_status;
  const mode =
    row.mode === null || row.mode === undefined
      ? null
      : row.mode === 'real' || row.mode === 'simulation'
        ? row.mode
        : (() => {
            throw new Error('The SmartTrack service returned invalid trip state.');
          })();
  if (
    (reservationStatus !== 'reserved' && reservationStatus !== 'in_trip') ||
    (tripStatus !== null && tripStatus !== 'active') ||
    (reservationStatus === 'reserved' &&
      (tripStatus !== null || mode !== null || row.trip_id !== null)) ||
    (reservationStatus === 'in_trip' &&
      (tripStatus !== 'active' ||
        typeof row.trip_id !== 'string' ||
        mode === null ||
        typeof row.started_at !== 'string'))
  ) {
    throw new Error('The SmartTrack service returned invalid trip state.');
  }
  return {
    reservationId: requireText(row, 'reservation_id'),
    reservationStatus,
    tripId: typeof row.trip_id === 'string' ? row.trip_id : null,
    tripStatus,
    mode,
    busNumber: requireText(row, 'bus_number'),
    routeId: requireText(row, 'route_id'),
    startedAt: typeof row.started_at === 'string' ? row.started_at : null,
  };
}

export function parseRoutePoint(value: unknown): Coordinate {
  const row = objectRecord(value);
  if (
    !row ||
    typeof row.latitude !== 'number' ||
    !Number.isFinite(row.latitude) ||
    typeof row.longitude !== 'number' ||
    !Number.isFinite(row.longitude)
  ) {
    throw new Error('The SmartTrack service returned invalid route geometry.');
  }
  return { latitude: row.latitude, longitude: row.longitude };
}

export function parseRouteStop(value: unknown): Stop {
  const row = objectRecord(value);
  if (
    !row ||
    typeof row.sequence !== 'number' ||
    !Number.isInteger(row.sequence) ||
    typeof row.latitude !== 'number' ||
    !Number.isFinite(row.latitude) ||
    typeof row.longitude !== 'number' ||
    !Number.isFinite(row.longitude)
  ) {
    throw new Error('The SmartTrack service returned invalid stop data.');
  }
  return {
    id: requireText(row, 'id'),
    name: requireText(row, 'name'),
    order: row.sequence,
    coordinate: { latitude: row.latitude, longitude: row.longitude },
  };
}

export function userSafeTransportError(error: unknown): string {
  const message =
    objectRecord(error)?.message ??
    (error instanceof Error ? error.message : null);
  if (typeof message !== 'string') {
    return 'The request could not be completed. Check your connection and try again.';
  }
  const safeMessages: Record<string, string> = {
    BUS_INACTIVE: 'This bus is no longer available.',
    RESERVATION_CONFLICT: 'Another driver has reserved this bus.',
    ONE_ACTIVE_RESERVATION: 'You already have an active bus reservation.',
    NOT_OWNER: 'This operation is not available for your account.',
    RESERVATION_NOT_ACTIVE: 'The reservation is no longer active.',
    TRIP_NOT_ACTIVE: 'The trip is no longer active.',
    ACCOUNT_NOT_ELIGIBLE: 'Your account is not eligible for this operation.',
    NOT_DRIVER: 'A provisioned driver account is required.',
  };
  const matchedCode = Object.keys(safeMessages).find((code) =>
    message.includes(code),
  );
  return matchedCode
    ? safeMessages[matchedCode]
    : 'The request could not be completed. Check your connection and try again.';
}
