import assert from 'node:assert/strict';
import test from 'node:test';
import {
  parseCompletedTrip,
  parseHistoricalEtaSegments,
  parseTripHistoryLocationPage,
} from './historyContracts.ts';

const routeId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const stopOneId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const stopTwoId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const tripId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const updateOneId = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
const updateTwoId = 'ffffffff-ffff-4fff-8fff-ffffffffffff';

const route = {
  id: routeId,
  name: 'North Route',
  direction: 'northbound',
  origin: 'Origin',
  destination: 'Destination',
  geometry: [
    { latitude: 0, longitude: 0 },
    { latitude: 0, longitude: 0.02 },
  ],
  stops: [
    {
      id: stopOneId,
      name: 'Stop One',
      order: 1,
      coordinate: { latitude: 0, longitude: 0.01 },
    },
    {
      id: stopTwoId,
      name: 'Stop Two',
      order: 2,
      coordinate: { latitude: 0, longitude: 0.02 },
    },
  ],
};

test('validates completed trip records and their immutable route snapshot', () => {
  const parsed = parseCompletedTrip({
    trip_id: tripId,
    bus_number: 'BUS-7',
    route_id: routeId,
    route_name: route.name,
    route_direction: route.direction,
    mode: 'real',
    started_at: '2027-01-02T10:00:00.000Z',
    ended_at: '2027-01-02T10:15:00.000Z',
    duration_seconds: '900',
    location_count: 2,
    route_snapshot: {
      name: route.name,
      direction: route.direction,
      origin: route.origin,
      destination: route.destination,
      geometry: route.geometry,
      stops: route.stops,
    },
  });
  assert.equal(parsed.durationSeconds, 900);
  assert.deepEqual(parsed.routeSnapshot, route);
  assert.throws(
    () =>
      parseCompletedTrip({
        trip_id: tripId,
        bus_number: 'BUS-7',
        route_id: routeId,
        route_name: route.name,
        route_direction: route.direction,
        mode: 'real',
        started_at: null,
        ended_at: null,
        duration_seconds: null,
        location_count: 0,
        route_snapshot: {
          name: route.name,
          direction: route.direction,
          origin: route.origin,
          destination: route.destination,
          geometry: [{ latitude: 91, longitude: 0 }],
          stops: [],
        },
      }),
    /response is invalid/,
  );
});

test('validates ordered history pages and rejects invalid or cross-trip samples', () => {
  const sample = (clientUpdateId, capturedAt, latitude = 0) => ({
    trip_id: tripId,
    client_update_id: clientUpdateId,
    latitude,
    longitude: 0.01,
    captured_at: capturedAt,
    received_at: '2027-01-02T10:00:01.000Z',
    accuracy_meters: 5,
    speed_kmh: null,
    mode: 'simulation',
  });
  const parsed = parseTripHistoryLocationPage(
    [
      sample(updateOneId, '2027-01-02T10:00:00.000Z'),
      sample(updateTwoId, '2027-01-02T10:00:00.000Z'),
    ],
    { expectedTripId: tripId, expectedMode: 'simulation' },
  );
  assert.equal(parsed.length, 2);
  assert.throws(
    () =>
      parseTripHistoryLocationPage(
        [sample(updateOneId, '2027-01-02T10:00:00.000Z', 91)],
        { expectedTripId: tripId, expectedMode: 'simulation' },
      ),
    /response is invalid/,
  );
  assert.throws(
    () =>
      parseTripHistoryLocationPage(
        [sample(updateOneId, '2027-01-02T10:00:00.000Z')],
        { expectedTripId: tripId, expectedMode: 'real' },
      ),
    /response is invalid/,
  );
});

test('accepts only compatible adjacent-stop aggregate ETA observations', () => {
  const parsed = parseHistoricalEtaSegments(
    [
      {
        route_id: routeId,
        route_direction: route.direction,
        from_stop_id: stopOneId,
        to_stop_id: stopTwoId,
        from_sequence: 1,
        to_sequence: 2,
        median_seconds: 95.5,
        sample_count: 5,
        minimum_sample_count: 5,
      },
    ],
    route,
  );
  assert.equal(parsed[0].medianSeconds, 95.5);
  assert.throws(
    () =>
      parseHistoricalEtaSegments(
        [
          {
            route_id: routeId,
            route_direction: 'southbound',
            from_stop_id: stopOneId,
            to_stop_id: stopTwoId,
            from_sequence: 1,
            to_sequence: 2,
            median_seconds: 95,
            sample_count: 5,
            minimum_sample_count: 5,
          },
        ],
        route,
      ),
    /ETA response is invalid/,
  );
});
