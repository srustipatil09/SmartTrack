import assert from 'node:assert/strict';
import test from 'node:test';
import {
  demoTrackingFreshnessPolicy,
  getTrackingFreshness,
} from './trackingFreshness.ts';

const now = 100_000;

function freshness(overrides = {}) {
  return getTrackingFreshness({
    tripActive: true,
    capturedAt: now,
    now,
    policy: demoTrackingFreshnessPolicy,
    ...overrides,
  });
}

test('uses the approved initial update, stale, and unavailable thresholds', () => {
  assert.deepEqual(demoTrackingFreshnessPolicy, {
    locationUpdateIntervalMs: 5_000,
    staleAfterMs: 30_000,
    unavailableAfterMs: 60_000,
  });
});

test('marks a position stale at 30 seconds and unavailable at 60 seconds', () => {
  assert.equal(freshness({ capturedAt: now - 29_999 }), 'fresh');
  assert.equal(freshness({ capturedAt: now - 30_000 }), 'stale');
  assert.equal(freshness({ capturedAt: now - 59_999 }), 'stale');
  assert.equal(freshness({ capturedAt: now - 60_000 }), 'unavailable');
});

test('does not present missing, future, or invalid timestamps as fresh', () => {
  assert.equal(freshness({ capturedAt: null }), 'waiting');
  assert.equal(freshness({ capturedAt: now + 1 }), 'unavailable');
  assert.equal(freshness({ capturedAt: Number.NaN }), 'unavailable');
});

test('an ended trip is inactive regardless of the last location age', () => {
  assert.equal(
    freshness({ tripActive: false, capturedAt: now - 100_000 }),
    'inactive',
  );
});
