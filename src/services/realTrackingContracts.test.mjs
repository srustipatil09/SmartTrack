import assert from 'node:assert/strict';
import test from 'node:test';
import {
  decideRealTrackingLifecycle,
  normalizeGpsSample,
  speedMetersPerSecondToKmh,
} from './realTrackingContracts.ts';

const now = 1_000_000;

function raw(overrides = {}) {
  return {
    latitude: 12.9,
    longitude: 77.6,
    capturedAt: now,
    accuracyMeters: 8,
    speedMetersPerSecond: 5,
    ...overrides,
  };
}

const realTrip = {
  reservationId: 'reservation-1',
  reservationStatus: 'in_trip',
  tripId: 'trip-1',
  tripStatus: 'active',
  mode: 'real',
  busNumber: 'ST-42',
  routeId: 'route-1',
  startedAt: new Date(now).toISOString(),
};

const context = {
  version: 1,
  driverUserId: 'driver-1',
  tripId: 'trip-1',
  reservationId: 'reservation-1',
  locationUpdateIntervalMs: 5_000,
  staleAfterMs: 30_000,
  unavailableAfterMs: 60_000,
  trackingEnabled: true,
  pendingEnd: false,
  endRequestId: null,
  pendingUpload: null,
  lastUploadedSample: null,
  lastError: null,
};

test('converts only finite non-negative reported speeds', () => {
  assert.equal(speedMetersPerSecondToKmh(5), 18);
  assert.equal(speedMetersPerSecondToKmh(0), 0);
  assert.equal(speedMetersPerSecondToKmh(null), null);
  assert.equal(speedMetersPerSecondToKmh(-1), null);
  assert.equal(speedMetersPerSecondToKmh(Number.NaN), null);
});

test('validates actual coordinates and capture time without manufacturing values', () => {
  assert.deepEqual(normalizeGpsSample(raw(), now, 30_000), {
    latitude: 12.9,
    longitude: 77.6,
    capturedAt: now,
    accuracyMeters: 8,
    speedKmh: 18,
  });
  assert.equal(
    normalizeGpsSample(raw({ latitude: 91 }), now, 30_000),
    null,
  );
  assert.equal(
    normalizeGpsSample(raw({ longitude: -181 }), now, 30_000),
    null,
  );
  assert.equal(
    normalizeGpsSample(raw({ capturedAt: now + 1 }), now, 30_000),
    null,
  );
  assert.equal(
    normalizeGpsSample(raw({ capturedAt: now - 30_000 }), now, 30_000),
    null,
  );
  assert.equal(
    normalizeGpsSample(raw({ mocked: true }), now, 30_000),
    null,
  );
});

test('keeps unavailable or invalid optional speed and accuracy null', () => {
  assert.deepEqual(
    normalizeGpsSample(
      raw({ accuracyMeters: Number.NaN, speedMetersPerSecond: null }),
      now,
      30_000,
    ),
    {
      latitude: 12.9,
      longitude: 77.6,
      capturedAt: now,
      accuracyMeters: null,
      speedKmh: null,
    },
  );
});

test('requires a matching authenticated user and authoritative active real trip to resume', () => {
  assert.equal(
    decideRealTrackingLifecycle({
      userId: 'driver-1',
      context,
      serverTrip: realTrip,
    }),
    'tracking-enabled',
  );
  assert.equal(
    decideRealTrackingLifecycle({
      userId: 'other-user',
      context,
      serverTrip: realTrip,
    }),
    'clear-context',
  );
  assert.equal(
    decideRealTrackingLifecycle({
      userId: 'driver-1',
      context: null,
      serverTrip: realTrip,
    }),
    'recover-tracking',
  );
  assert.equal(
    decideRealTrackingLifecycle({
      userId: 'driver-1',
      context: { ...context, trackingEnabled: false },
      serverTrip: realTrip,
    }),
    'resume-tracking',
  );
  assert.equal(
    decideRealTrackingLifecycle({
      userId: 'driver-1',
      context: { ...context, pendingEnd: true },
      serverTrip: realTrip,
    }),
    'pending-end',
  );
});
