import assert from 'node:assert/strict';
import test from 'node:test';
import {
  calculateEta,
  calculateHistoryAssistedEta,
} from './eta.ts';

const route = {
  id: 'north',
  name: 'Northbound',
  direction: 'Northbound',
  origin: 'Stop A',
  destination: 'Stop C',
  geometry: [
    { latitude: 0, longitude: 0 },
    { latitude: 0, longitude: 0.01 },
    { latitude: 0, longitude: 0.02 },
  ],
  stops: [],
};
const stop = {
  id: 'stop-c',
  name: 'Stop C',
  order: 3,
  coordinate: { latitude: 0, longitude: 0.02 },
};
const policy = {
  maxPositionAgeMs: 20_000,
  routeMatchToleranceMeters: 100,
  stopReachedToleranceMeters: 50,
};
const now = 1_000_000;

function input(overrides = {}) {
  return {
    tripActive: true,
    position: { latitude: 0, longitude: 0.01 },
    positionCapturedAt: now,
    now,
    speedKmh: 30,
    route,
    selectedStop: stop,
    policy,
    ...overrides,
  };
}

test('calculates route-distance ETA and rounds to approximate minutes', () => {
  const result = calculateEta(input());

  assert.equal(result.status, 'available');
  assert.equal(result.minutes, 2);
  assert.ok(result.remainingDistanceKm > 1 && result.remainingDistanceKm < 1.2);
});

test('does not return an ETA for a stale position', () => {
  assert.deepEqual(
    calculateEta(input({ positionCapturedAt: now - policy.maxPositionAgeMs })),
    { status: 'unavailable', reason: 'position-stale' },
  );
  assert.deepEqual(
    calculateEta(input({ positionCapturedAt: now - policy.maxPositionAgeMs - 1 })),
    { status: 'unavailable', reason: 'position-stale' },
  );
});

test('does not return an ETA when the position is off-route', () => {
  assert.deepEqual(
    calculateEta(input({ position: { latitude: 0.02, longitude: 0.01 } })),
    { status: 'unavailable', reason: 'position-off-route' },
  );
});

test('does not return an ETA for missing or unusable speed', () => {
  assert.deepEqual(calculateEta(input({ speedKmh: null })), {
    status: 'unavailable',
    reason: 'speed-unavailable',
  });
  assert.deepEqual(calculateEta(input({ speedKmh: 0 })), {
    status: 'unavailable',
    reason: 'speed-unavailable',
  });
  assert.deepEqual(calculateEta(input({ speedKmh: -5 })), {
    status: 'unavailable',
    reason: 'speed-unavailable',
  });
});

test('rejects invalid coordinates and future-dated position samples', () => {
  assert.deepEqual(
    calculateEta(input({ position: { latitude: 91, longitude: 0 } })),
    { status: 'unavailable', reason: 'position-invalid' },
  );
  assert.deepEqual(
    calculateEta(input({ positionCapturedAt: now + 1 })),
    { status: 'unavailable', reason: 'position-time-invalid' },
  );
});

test('distinguishes a passed stop from a stop that has been reached', () => {
  assert.deepEqual(
    calculateEta(
      input({
        selectedStop: {
          ...stop,
          coordinate: { latitude: 0, longitude: 0.01 },
        },
        position: { latitude: 0, longitude: 0.01 },
      }),
    ),
    { status: 'unavailable', reason: 'stop-reached' },
  );
  assert.deepEqual(
    calculateEta(
      input({
        selectedStop: {
          ...stop,
          coordinate: { latitude: 0, longitude: 0.01 },
        },
        position: { latitude: 0, longitude: 0.011 },
      }),
    ),
    { status: 'unavailable', reason: 'stop-passed' },
  );
});

test('does not expose ETA when no active trip or route geometry exists', () => {
  assert.deepEqual(calculateEta(input({ tripActive: false })), {
    status: 'unavailable',
    reason: 'trip-inactive',
  });
  assert.deepEqual(
    calculateEta(input({ route: { ...route, geometry: [] } })),
    { status: 'unavailable', reason: 'route-geometry-missing' },
  );
});

test('assists a later-stop ETA with validated historical segment medians', () => {
  const historyRoute = {
    ...route,
    stops: [
      {
        id: 'stop-b',
        name: 'Stop B',
        order: 2,
        coordinate: { latitude: 0, longitude: 0.01 },
      },
      stop,
    ],
  };
  const result = calculateHistoryAssistedEta(
    input({
      position: { latitude: 0, longitude: 0.005 },
      route: historyRoute,
    }),
    [
      {
        routeId: historyRoute.id,
        direction: historyRoute.direction,
        fromStopId: 'stop-b',
        toStopId: stop.id,
        fromSequence: 2,
        toSequence: 3,
        medianSeconds: 120.5,
        sampleCount: 5,
        minimumSampleCount: 5,
      },
    ],
  );

  assert.equal(result.status, 'available');
  assert.equal(result.source, 'history-assisted');
  assert.equal(result.historicalSegmentsUsed, 1);
  assert.equal(result.minutes, 3);
});

test('falls back to live-speed ETA when history is insufficient or incompatible', () => {
  const historyRoute = {
    ...route,
    stops: [
      {
        id: 'stop-b',
        name: 'Stop B',
        order: 2,
        coordinate: { latitude: 0, longitude: 0.01 },
      },
      stop,
    ],
  };
  const etaInput = input({
    position: { latitude: 0, longitude: 0.005 },
    route: historyRoute,
  });
  const segment = {
    routeId: historyRoute.id,
    direction: historyRoute.direction,
    fromStopId: 'stop-b',
    toStopId: stop.id,
    fromSequence: 2,
    toSequence: 3,
    medianSeconds: 120,
    sampleCount: 4,
    minimumSampleCount: 5,
  };

  const insufficient = calculateHistoryAssistedEta(etaInput, [segment]);
  assert.equal(insufficient.status, 'available');
  assert.equal(insufficient.source, 'live-speed');

  const incompatible = calculateHistoryAssistedEta(etaInput, [
    { ...segment, direction: 'reverse', sampleCount: 5 },
  ]);
  assert.equal(incompatible.status, 'available');
  assert.equal(incompatible.source, 'live-speed');
});

test('history does not override unavailable live position or speed states', () => {
  const historyRoute = {
    ...route,
    stops: [
      {
        id: 'stop-b',
        name: 'Stop B',
        order: 2,
        coordinate: { latitude: 0, longitude: 0.01 },
      },
      stop,
    ],
  };
  const segment = {
    routeId: historyRoute.id,
    direction: historyRoute.direction,
    fromStopId: 'stop-b',
    toStopId: stop.id,
    fromSequence: 2,
    toSequence: 3,
    medianSeconds: 120,
    sampleCount: 5,
    minimumSampleCount: 5,
  };
  assert.deepEqual(
    calculateHistoryAssistedEta(
      input({
        route: historyRoute,
        positionCapturedAt: now - policy.maxPositionAgeMs,
      }),
      [segment],
    ),
    { status: 'unavailable', reason: 'position-stale' },
  );
  assert.deepEqual(
    calculateHistoryAssistedEta(
      input({
        route: historyRoute,
        position: { latitude: 0, longitude: 0.005 },
        speedKmh: null,
      }),
      [segment],
    ),
    { status: 'unavailable', reason: 'speed-unavailable' },
  );
});
