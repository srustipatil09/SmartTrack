import assert from 'node:assert/strict';
import test from 'node:test';
import {
  advanceReplayTime,
  getReplayDuration,
  getReplayLocationIndex,
  getReplayProgress,
  nextReplaySpeed,
} from './tripReplay.ts';

const locations = [
  { capturedAt: 1_000 },
  { capturedAt: 2_500 },
  { capturedAt: 5_000 },
];

test('reports duration and advances replay time without exceeding its bounds', () => {
  assert.equal(getReplayDuration(locations), 4_000);
  assert.equal(advanceReplayTime(500, 4_000, 1_000), 1_500);
  assert.equal(advanceReplayTime(3_900, 4_000, 1_000), 4_000);
  assert.equal(advanceReplayTime(0, 0, 1_000), 0);
  assert.equal(getReplayDuration([{ capturedAt: 1_000 }]), 0);
});

test('selects the most recent recorded sample for playback progress', () => {
  assert.equal(getReplayLocationIndex(locations, 0), 0);
  assert.equal(getReplayLocationIndex(locations, 1_500), 1);
  assert.equal(getReplayLocationIndex(locations, 10_000), 2);
  assert.equal(getReplayLocationIndex([], 1_000), -1);
  assert.equal(getReplayProgress(2_000, 4_000), 0.5);
  assert.equal(getReplayProgress(10_000, 4_000), 1);
});

test('cycles through supported playback speeds', () => {
  assert.equal(nextReplaySpeed(0.5), 1);
  assert.equal(nextReplaySpeed(1), 2);
  assert.equal(nextReplaySpeed(2), 4);
  assert.equal(nextReplaySpeed(4), 0.5);
});
