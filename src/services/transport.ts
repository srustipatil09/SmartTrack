import type { RealtimeChannel } from '@supabase/supabase-js';
import type { Coordinate, Route } from '../models/smartTrack';
import { getTrackingPolicy } from './trackingPolicy';
import { supabaseClient } from './supabase';
import {
  parseCompletedTrip,
  parseHistoricalEtaSegments,
  parseTripHistoryLocationPage,
  type CompletedTrip,
  type TripHistoryLocation,
} from './historyContracts';
import type { HistoricalEtaSegment } from '../logic/eta';
import {
  parseDriverTripState,
  parsePermittedBus,
  parseRoutePoint,
  parseRouteStop,
  parseTrackingProjection,
  type DriverTripState,
  type PermittedBus,
  type TrackingProjection,
} from './transportContracts';

export { userSafeTransportError } from './transportContracts';
export type {
  DriverTripState,
  PermittedBus,
  TrackingProjection,
} from './transportContracts';
export type {
  CompletedTrip,
  TripHistoryLocation,
  TripMode,
} from './historyContracts';

function getClient() {
  if (!supabaseClient) {
    throw new Error('Supabase is not configured for this app build.');
  }
  return supabaseClient;
}

function objectRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null
    ? (value as Record<string, unknown>)
    : null;
}

function resultRows(value: unknown): unknown[] {
  if (Array.isArray(value)) {
    return value;
  }
  return value === null || value === undefined ? [] : [value];
}

function requireText(row: Record<string, unknown>, key: string): string {
  const value = row[key];
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error('The SmartTrack service returned invalid data.');
  }
  return value;
}

export async function listPermittedBuses(
  search = '',
): Promise<PermittedBus[]> {
  const { data, error } = await getClient().rpc('list_permitted_buses', {
    p_search: search.trim() || null,
  });
  if (error) {
    throw error;
  }
  return resultRows(data).map(parsePermittedBus);
}

export function getStudentTrackingPolicy() {
  return getTrackingPolicy({
    rpc: () => getClient().rpc('get_tracking_policy'),
  });
}

export async function getRouteDetails(routeId: string): Promise<Route> {
  const client = getClient();
  const [routeResult, pointsResult, stopsResult] = await Promise.all([
    client
      .from('routes')
      .select('id,name,direction,origin,destination,environment,enabled')
      .eq('id', routeId)
      .maybeSingle(),
    client
      .from('route_points')
      .select('sequence,latitude,longitude')
      .eq('route_id', routeId)
      .order('sequence'),
    client
      .from('stops')
      .select('id,name,sequence,latitude,longitude')
      .eq('route_id', routeId)
      .eq('enabled', true)
      .order('sequence'),
  ]);
  if (routeResult.error) throw routeResult.error;
  if (pointsResult.error) throw pointsResult.error;
  if (stopsResult.error) throw stopsResult.error;
  const routeRow = objectRecord(routeResult.data);
  if (
    !routeRow ||
    routeRow.environment !== 'demo' ||
    routeRow.enabled !== true
  ) {
    throw new Error('Route details are unavailable.');
  }
  const geometry = resultRows(pointsResult.data).map(parseRoutePoint);
  const stops = resultRows(stopsResult.data).map(parseRouteStop);
  return {
    id: requireText(routeRow, 'id'),
    name: requireText(routeRow, 'name'),
    direction: requireText(routeRow, 'direction'),
    origin: requireText(routeRow, 'origin'),
    destination: requireText(routeRow, 'destination'),
    geometry,
    stops,
  };
}

export async function getTrackingProjection(
  busId: string,
): Promise<TrackingProjection | null> {
  const { data, error } = await getClient()
    .from('student_bus_tracking')
    .select(
      'bus_id,active_trip,latitude,longitude,captured_at,received_at,mode,speed_kmh',
    )
    .eq('bus_id', busId)
    .maybeSingle();
  if (error) throw error;
  const row = objectRecord(data);
  if (!row) return null;
  return parseTrackingProjection(row);
}

export async function subscribeToTracking(
  busId: string,
  onChange: (projection: TrackingProjection) => void,
  onSubscribed?: () => void,
  onSubscriptionError?: () => void,
): Promise<() => Promise<void>> {
  const client = getClient();
  const channel: RealtimeChannel = client
    .channel(`student-tracking-${busId}`)
    .on(
      'postgres_changes',
      {
        event: '*',
        schema: 'public',
        table: 'student_bus_tracking',
        filter: `bus_id=eq.${busId}`,
      },
      (payload) => {
        const row = objectRecord(payload.new);
        if (!row) return;
        onChange(parseTrackingProjection(row, busId));
      },
    )
    .subscribe((status) => {
      if (status === 'SUBSCRIBED') {
        onSubscribed?.();
      } else if (
        status === 'CHANNEL_ERROR' ||
        status === 'TIMED_OUT' ||
        status === 'CLOSED'
      ) {
        onSubscriptionError?.();
      }
    });
  return async () => {
    await client.removeChannel(channel);
  };
}

export async function reconcileDriverState(): Promise<DriverTripState | null> {
  const { data, error } = await getClient().rpc('reconcile_my_trip_state');
  if (error) throw error;
  const value = resultRows(data)[0];
  return value === undefined ? null : parseDriverTripState(value);
}

function validateHistoryPage(
  limit: number,
  offset: number,
  maximumLimit = 500,
): void {
  if (
    !Number.isInteger(limit) ||
    limit < 1 ||
    limit > maximumLimit ||
    !Number.isSafeInteger(offset) ||
    offset < 0
  ) {
    throw new Error('Trip history page request is invalid.');
  }
}

export async function listMyCompletedTrips(
  limit = 25,
  offset = 0,
): Promise<CompletedTrip[]> {
  validateHistoryPage(limit, offset, 100);
  const { data, error } = await getClient().rpc('list_my_completed_trips', {
    p_limit: limit,
    p_offset: offset,
  });
  if (error) throw error;
  return resultRows(data).map(parseCompletedTrip);
}

export async function getMyTripLocationHistoryPage(input: {
  tripId: string;
  mode: 'real' | 'simulation';
  limit?: number;
  offset?: number;
  afterCapturedAt?: number | null;
}): Promise<TripHistoryLocation[]> {
  const limit = input.limit ?? 500;
  const offset = input.offset ?? 0;
  validateHistoryPage(limit, offset);
  const { data, error } = await getClient().rpc(
    'get_my_trip_location_history',
    {
      p_trip_id: input.tripId,
      p_limit: limit,
      p_offset: offset,
    },
  );
  if (error) throw error;
  return parseTripHistoryLocationPage(data, {
    expectedTripId: input.tripId,
    expectedMode: input.mode,
    afterCapturedAt: input.afterCapturedAt,
  });
}

export async function getStudentHistoricalEtaSegments(
  route: Route,
): Promise<HistoricalEtaSegment[]> {
  const { data, error } = await getClient().rpc(
    'get_student_historical_eta_segments',
    { p_route_id: route.id },
  );
  if (error) throw error;
  return parseHistoricalEtaSegments(resultRows(data), route);
}

async function callMutation<T>(
  name:
    | 'reserve_bus'
    | 'cancel_reservation'
    | 'start_trip'
    | 'end_trip'
    | 'upload_trip_location',
  args: Record<string, unknown>,
  parse: (row: Record<string, unknown>) => T,
): Promise<T> {
  const { data, error } = await getClient().rpc(name, args);
  if (error) throw error;
  const row = objectRecord(resultRows(data)[0]);
  if (!row) {
    throw new Error('The SmartTrack service returned an empty response.');
  }
  return parse(row);
}

export function reserveBus(busId: string, requestId: string) {
  return callMutation(
    'reserve_bus',
    { p_bus_id: busId, p_request_id: requestId },
    (row) => {
      requireText(row, 'reservation_id');
      if (row.status !== 'reserved') {
        throw new Error('The SmartTrack service returned invalid reservation state.');
      }
    },
  );
}

export function cancelReservation(reservationId: string, requestId: string) {
  return callMutation(
    'cancel_reservation',
    { p_reservation_id: reservationId, p_request_id: requestId },
    (row) => {
      if (row.status !== 'cancelled') {
        throw new Error('The SmartTrack service returned invalid cancellation state.');
      }
    },
  );
}

export function startSimulationTrip(reservationId: string, requestId: string) {
  return startTrip(reservationId, 'simulation', requestId);
}

export function startRealTrip(reservationId: string, requestId: string) {
  return startTrip(reservationId, 'real', requestId);
}

function startTrip(
  reservationId: string,
  mode: 'real' | 'simulation',
  requestId: string,
) {
  return callMutation(
    'start_trip',
    {
      p_reservation_id: reservationId,
      p_mode: mode,
      p_request_id: requestId,
    },
    (row) => {
      requireText(row, 'trip_id');
      if (row.status !== 'active' || row.mode !== mode) {
        throw new Error('The SmartTrack service returned invalid trip state.');
      }
    },
  );
}

export function endTrip(tripId: string, requestId: string) {
  return callMutation(
    'end_trip',
    { p_trip_id: tripId, p_idempotency_key: requestId },
    (row) => {
      if (row.status !== 'completed' || row.reservation_released !== true) {
        throw new Error('Trip completion has not been acknowledged by the server.');
      }
    },
  );
}

export function uploadSimulationLocation(
  tripId: string,
  coordinate: Coordinate,
  updateId: string,
) {
  return callMutation(
    'upload_trip_location',
    {
      p_trip_id: tripId,
      p_latitude: coordinate.latitude,
      p_longitude: coordinate.longitude,
      p_captured_at: new Date().toISOString(),
      p_accuracy_meters: null,
      p_speed_kmh: null,
      p_mode: 'simulation',
      p_client_update_id: updateId,
    },
    (row) => {
      if (row.accepted !== true) {
        throw new Error('The server did not acknowledge the demo position.');
      }
    },
  );
}

export function uploadRealTripLocation(
  tripId: string,
  sample: {
    latitude: number;
    longitude: number;
    capturedAt: number;
    accuracyMeters: number | null;
    speedKmh: number | null;
  },
  updateId: string,
) {
  return callMutation(
    'upload_trip_location',
    {
      p_trip_id: tripId,
      p_latitude: sample.latitude,
      p_longitude: sample.longitude,
      p_captured_at: new Date(sample.capturedAt).toISOString(),
      p_accuracy_meters: sample.accuracyMeters,
      p_speed_kmh: sample.speedKmh,
      p_mode: 'real',
      p_client_update_id: updateId,
    },
    (row) => {
      if (row.accepted !== true) {
        throw new Error('The server did not acknowledge the real location.');
      }
    },
  );
}
