import type { TrackingFreshnessPolicy } from '../logic/trackingFreshness';

export type TrackingPolicyRpcClient = {
  rpc: (
    functionName: 'get_tracking_policy',
  ) => PromiseLike<{
    data: unknown;
    error: { code?: string; message: string } | null;
  }>;
};

export class TrackingPolicyLookupError extends Error {
  readonly code: 'TRACKING_POLICY_UNAVAILABLE' | 'INVALID_TRACKING_POLICY';

  constructor(
    code: 'TRACKING_POLICY_UNAVAILABLE' | 'INVALID_TRACKING_POLICY',
    message: string,
  ) {
    super(message);
    this.name = 'TrackingPolicyLookupError';
    this.code = code;
  }
}

function isPositiveInteger(value: unknown): value is number {
  return Number.isInteger(value) && typeof value === 'number' && value > 0;
}

export async function getTrackingPolicy(
  client: TrackingPolicyRpcClient,
): Promise<TrackingFreshnessPolicy> {
  const { data, error } = await client.rpc('get_tracking_policy');
  if (error) {
    throw new TrackingPolicyLookupError(
      'TRACKING_POLICY_UNAVAILABLE',
      'Tracking policy could not be loaded.',
    );
  }
  if (!Array.isArray(data) || data.length !== 1) {
    throw new TrackingPolicyLookupError(
      'INVALID_TRACKING_POLICY',
      'Tracking policy response has an invalid shape.',
    );
  }

  const row: unknown = data[0];
  if (typeof row !== 'object' || row === null) {
    throw new TrackingPolicyLookupError(
      'INVALID_TRACKING_POLICY',
      'Tracking policy response has invalid fields.',
    );
  }
  const settings = row as Record<string, unknown>;
  const intervalSeconds = settings.location_update_interval_seconds;
  const staleSeconds = settings.stale_location_threshold_seconds;
  const unavailableSeconds = settings.tracking_unavailable_seconds;
  if (
    settings.environment !== 'demo' ||
    !isPositiveInteger(intervalSeconds) ||
    !isPositiveInteger(staleSeconds) ||
    !isPositiveInteger(unavailableSeconds) ||
    intervalSeconds >= staleSeconds ||
    staleSeconds >= unavailableSeconds
  ) {
    throw new TrackingPolicyLookupError(
      'INVALID_TRACKING_POLICY',
      'Tracking policy values are invalid.',
    );
  }

  return {
    locationUpdateIntervalMs: intervalSeconds * 1_000,
    staleAfterMs: staleSeconds * 1_000,
    unavailableAfterMs: unavailableSeconds * 1_000,
  };
}
