import assert from 'node:assert/strict';
import test from 'node:test';
import {
  getTrackingPolicy,
  TrackingPolicyLookupError,
} from './trackingPolicy.ts';

function rpcClient(response) {
  return {
    async rpc(functionName) {
      assert.equal(functionName, 'get_tracking_policy');
      return response;
    },
  };
}

test('converts the approved database policy seconds to milliseconds', async () => {
  assert.deepEqual(
    await getTrackingPolicy(rpcClient({
      data: [{
        environment: 'demo',
        location_update_interval_seconds: 5,
        stale_location_threshold_seconds: 30,
        tracking_unavailable_seconds: 60,
      }],
      error: null,
    })),
    {
      locationUpdateIntervalMs: 5_000,
      staleAfterMs: 30_000,
      unavailableAfterMs: 60_000,
    },
  );
});

test('fails explicitly when policy is unavailable or malformed', async () => {
  await assert.rejects(
    getTrackingPolicy(rpcClient({
      data: null,
      error: { code: 'P0001', message: 'not eligible' },
    })),
    (error) =>
      error instanceof TrackingPolicyLookupError &&
      error.code === 'TRACKING_POLICY_UNAVAILABLE',
  );
  await assert.rejects(
    getTrackingPolicy(rpcClient({ data: [], error: null })),
    { code: 'INVALID_TRACKING_POLICY' },
  );
  await assert.rejects(
    getTrackingPolicy(rpcClient({
      data: [{
        environment: 'demo',
        location_update_interval_seconds: 30,
        stale_location_threshold_seconds: 30,
        tracking_unavailable_seconds: 60,
      }],
      error: null,
    })),
    { code: 'INVALID_TRACKING_POLICY' },
  );
});
