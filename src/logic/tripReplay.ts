import type { TripHistoryLocation } from '../services/historyContracts';

export type ReplaySpeed = 0.5 | 1 | 2 | 4;

const REPLAY_SPEEDS: ReplaySpeed[] = [0.5, 1, 2, 4];

export function getReplayDuration(
  locations: TripHistoryLocation[],
): number {
  if (locations.length < 2) return 0;
  const duration =
    locations[locations.length - 1].capturedAt - locations[0].capturedAt;
  return Number.isFinite(duration) && duration > 0 ? duration : 0;
}

export function advanceReplayTime(
  elapsedMs: number,
  durationMs: number,
  deltaMs: number,
): number {
  if (
    !Number.isFinite(elapsedMs) ||
    !Number.isFinite(durationMs) ||
    !Number.isFinite(deltaMs) ||
    durationMs <= 0 ||
    deltaMs < 0
  ) {
    return 0;
  }
  return Math.max(0, Math.min(durationMs, elapsedMs + deltaMs));
}

export function getReplayLocationIndex(
  locations: TripHistoryLocation[],
  elapsedMs: number,
): number {
  if (locations.length === 0 || !Number.isFinite(elapsedMs)) return -1;
  const targetTime = locations[0].capturedAt + Math.max(0, elapsedMs);
  let low = 0;
  let high = locations.length - 1;
  while (low < high) {
    const middle = Math.ceil((low + high) / 2);
    if (locations[middle].capturedAt <= targetTime) {
      low = middle;
    } else {
      high = middle - 1;
    }
  }
  return low;
}

export function getReplayProgress(
  elapsedMs: number,
  durationMs: number,
): number {
  if (
    !Number.isFinite(elapsedMs) ||
    !Number.isFinite(durationMs) ||
    durationMs <= 0
  ) {
    return 0;
  }
  return Math.max(0, Math.min(1, elapsedMs / durationMs));
}

export function nextReplaySpeed(speed: ReplaySpeed): ReplaySpeed {
  const index = REPLAY_SPEEDS.indexOf(speed);
  return REPLAY_SPEEDS[(index + 1) % REPLAY_SPEEDS.length];
}
