import assert from 'node:assert/strict';
import test from 'node:test';
import { calculateEta } from './eta.ts';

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
