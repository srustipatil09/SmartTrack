import assert from 'node:assert/strict';
import test from 'node:test';
import {
  demoTrackingFreshnessPolicy,
  getStudentTrackingDisplayState,
} from './trackingFreshness.ts';

const now = 100_000;

test('distinguishes missing projection, inactive trip, and missing policy', () => {
  assert.equal(
    getStudentTrackingDisplayState({
      hasProjection: false,
      tripActive: false,
      capturedAt: null,
      now,
      policy: demoTrackingFreshnessPolicy,
    }).label,
    'Tracking data unavailable',
  );
  assert.equal(
    getStudentTrackingDisplayState({
      hasProjection: true,
      tripActive: false,
      capturedAt: now,
      now,
      policy: demoTrackingFreshnessPolicy,
    }).label,
    'Inactive • No active trip',
  );
  assert.equal(
    getStudentTrackingDisplayState({
      hasProjection: true,
      tripActive: true,
      capturedAt: now,
      now,
      policy: null,
    }).label,
    'Tracking policy unavailable',
  );
});

test('ages an active trip through waiting, live, delayed, and unavailable states', () => {
  const stateAt = (capturedAt) =>
    getStudentTrackingDisplayState({
      hasProjection: true,
      tripActive: true,
      capturedAt,
      now,
      policy: demoTrackingFreshnessPolicy,
    });

  assert.equal(stateAt(null).freshness, 'waiting');
  assert.equal(stateAt(now - 29_999).freshness, 'fresh');
  assert.equal(stateAt(now - 30_000).freshness, 'stale');
  assert.equal(stateAt(now - 60_000).freshness, 'unavailable');
});

test('invalid future timestamps are never displayed as live', () => {
  assert.equal(
    getStudentTrackingDisplayState({
      hasProjection: true,
      tripActive: true,
      capturedAt: now + 1,
      now,
      policy: demoTrackingFreshnessPolicy,
    }).freshness,
    'unavailable',
  );
});
