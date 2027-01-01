import assert from 'node:assert/strict';
import test from 'node:test';
import {
  parseDriverTripState,
  parsePermittedBus,
  parseTrackingProjection,
  userSafeTransportError,
} from './transportContracts.ts';

test('accepts only permitted development bus rows and maps availability', () => {
  assert.deepEqual(
    parsePermittedBus({
      bus_id: 'bus-1',
      bus_number: 'ST-01',
      route_id: 'route-1',
      route_name: 'North Route',
      direction: 'Northbound',
      origin: 'Library',
      destination: 'Residence',
      is_available: false,
      environment: 'demo',
    }),
    {
      busId: 'bus-1',
      busNumber: 'ST-01',
      routeId: 'route-1',
      routeName: 'North Route',
      direction: 'Northbound',
      origin: 'Library',
      destination: 'Residence',
      available: false,
    },
  );
  assert.throws(
    () => parsePermittedBus({ environment: 'production' }),
    /invalid bus data/i,
  );
});

test('rejects invalid tracking timestamps and non-boolean trip state', () => {
  assert.throws(
    () =>
      parseTrackingProjection({
        bus_id: 'bus-1',
        active_trip: true,
        latitude: 12,
        longitude: 77,
        captured_at: 'not-a-date',
        received_at: null,
        mode: 'real',
        speed_kmh: null,
      }),
    /invalid timestamp/i,
  );
  assert.throws(
    () =>
      parseTrackingProjection({
        bus_id: 'bus-1',
        active_trip: 'true',
        latitude: null,
        longitude: null,
        captured_at: null,
        received_at: null,
        mode: null,
        speed_kmh: null,
      }),
    /invalid tracking data/i,
  );
});

test('rejects malformed reconciled state and masks unknown backend details', () => {
  assert.throws(
    () =>
      parseDriverTripState({
        reservation_id: 'r1',
        reservation_status: 'cancelled',
        trip_id: null,
        trip_status: null,
        mode: null,
        bus_number: 'ST-01',
        route_id: 'route-1',
        started_at: null,
      }),
    /invalid trip state/i,
  );
  assert.equal(
    userSafeTransportError({ message: 'RESERVATION_CONFLICT' }),
    'Another driver has reserved this bus.',
  );
  assert.equal(
    userSafeTransportError({ message: 'sensitive internal detail' }),
    'The request could not be completed. Check your connection and try again.',
  );
});
