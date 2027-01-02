import type { Coordinate, Route, Stop } from '../models/smartTrack';

export type EtaUnavailableReason =
  | 'trip-inactive'
  | 'position-missing'
  | 'position-invalid'
  | 'position-stale'
  | 'position-time-invalid'
  | 'configuration-unavailable'
  | 'route-missing'
  | 'route-geometry-missing'
  | 'position-off-route'
  | 'stop-not-on-route'
  | 'stop-reached'
  | 'stop-passed'
  | 'speed-unavailable';

export type EtaResult =
  | {
      status: 'available';
      minutes: number;
      remainingDistanceKm: number;
      source: 'live-speed' | 'history-assisted';
      historicalSegmentsUsed?: number;
    }
  | {
      status: 'unavailable';
      reason: EtaUnavailableReason;
    };

export type HistoricalEtaSegment = {
  routeId: string;
  direction: string;
  fromStopId: string;
  toStopId: string;
  fromSequence: number;
  toSequence: number;
  medianSeconds: number;
  sampleCount: number;
  minimumSampleCount: number;
};

export type EtaPolicy = {
  maxPositionAgeMs: number;
  routeMatchToleranceMeters: number;
  stopReachedToleranceMeters: number;
};

export type EtaInput = {
  tripActive: boolean;
  position: Coordinate | null;
  positionCapturedAt: number | null;
  now: number;
  speedKmh: number | null;
  route: Route | null;
  selectedStop: Stop | null;
  policy: EtaPolicy;
};

type Projection = {
  distanceMeters: number;
  progressMeters: number;
};

const EARTH_RADIUS_METERS = 6_371_000;

function toRadians(degrees: number): number {
  return (degrees * Math.PI) / 180;
}

function isValidCoordinate(coordinate: Coordinate): boolean {
  return (
    Number.isFinite(coordinate.latitude) &&
    coordinate.latitude >= -90 &&
    coordinate.latitude <= 90 &&
    Number.isFinite(coordinate.longitude) &&
    coordinate.longitude >= -180 &&
    coordinate.longitude <= 180
  );
}

function distanceMeters(first: Coordinate, second: Coordinate): number {
  const latitudeDelta = toRadians(second.latitude - first.latitude);
  const longitudeDelta = toRadians(second.longitude - first.longitude);
  const firstLatitude = toRadians(first.latitude);
  const secondLatitude = toRadians(second.latitude);
  const haversine =
    Math.sin(latitudeDelta / 2) ** 2 +
    Math.cos(firstLatitude) *
      Math.cos(secondLatitude) *
      Math.sin(longitudeDelta / 2) ** 2;

  return (
    2 *
    EARTH_RADIUS_METERS *
    Math.atan2(Math.sqrt(haversine), Math.sqrt(1 - haversine))
  );
}

function projectOnSegment(
  point: Coordinate,
  start: Coordinate,
  end: Coordinate,
  progressBeforeSegment: number,
): Projection {
  const referenceLatitude = toRadians(point.latitude);
  const longitudeScale = Math.cos(referenceLatitude) * EARTH_RADIUS_METERS;
  const latitudeScale = EARTH_RADIUS_METERS;
  const startX = toRadians(start.longitude - point.longitude) * longitudeScale;
  const startY = toRadians(start.latitude - point.latitude) * latitudeScale;
  const endX = toRadians(end.longitude - point.longitude) * longitudeScale;
  const endY = toRadians(end.latitude - point.latitude) * latitudeScale;
  const segmentX = endX - startX;
  const segmentY = endY - startY;
  const segmentLengthSquared = segmentX ** 2 + segmentY ** 2;
  const fraction =
    segmentLengthSquared === 0
      ? 0
      : Math.max(
          0,
          Math.min(
            1,
            -(startX * segmentX + startY * segmentY) / segmentLengthSquared,
          ),
        );
  const projected = {
    latitude: start.latitude + (end.latitude - start.latitude) * fraction,
    longitude: start.longitude + (end.longitude - start.longitude) * fraction,
  };
  const segmentLength = distanceMeters(start, end);

  return {
    distanceMeters: distanceMeters(point, projected),
    progressMeters: progressBeforeSegment + segmentLength * fraction,
  };
}

function nearestRouteProjection(
  point: Coordinate,
  geometry: Coordinate[],
): Projection | null {
  if (geometry.length < 2) {
    return null;
  }

  let best: Projection | null = null;
  let progressBeforeSegment = 0;
  for (let index = 0; index < geometry.length - 1; index += 1) {
    const start = geometry[index];
    const end = geometry[index + 1];
    const projection = projectOnSegment(
      point,
      start,
      end,
      progressBeforeSegment,
    );
    if (!best || projection.distanceMeters < best.distanceMeters) {
      best = projection;
    }
    progressBeforeSegment += distanceMeters(start, end);
  }

  return best;
}

function unavailable(reason: EtaUnavailableReason): EtaResult {
  return { status: 'unavailable', reason };
}

type EtaEvaluation = {
  result: EtaResult;
  positionProjection: Projection | null;
};

function evaluateEta(input: EtaInput): EtaEvaluation {
  if (!input.tripActive) {
    return { result: unavailable('trip-inactive'), positionProjection: null };
  }
  if (!input.position) {
    return { result: unavailable('position-missing'), positionProjection: null };
  }
  if (!isValidCoordinate(input.position)) {
    return { result: unavailable('position-invalid'), positionProjection: null };
  }
  if (
    !Number.isFinite(input.now) ||
    !Number.isFinite(input.policy.maxPositionAgeMs) ||
    input.policy.maxPositionAgeMs < 0 ||
    !Number.isFinite(input.policy.routeMatchToleranceMeters) ||
    input.policy.routeMatchToleranceMeters < 0 ||
    !Number.isFinite(input.policy.stopReachedToleranceMeters) ||
    input.policy.stopReachedToleranceMeters < 0
  ) {
    return {
      result: unavailable('configuration-unavailable'),
      positionProjection: null,
    };
  }
  if (
    input.positionCapturedAt === null ||
    !Number.isFinite(input.positionCapturedAt) ||
    input.positionCapturedAt > input.now
  ) {
    return { result: unavailable('position-time-invalid'), positionProjection: null };
  }
  if (input.now - input.positionCapturedAt >= input.policy.maxPositionAgeMs) {
    return { result: unavailable('position-stale'), positionProjection: null };
  }
  if (!input.route) {
    return { result: unavailable('route-missing'), positionProjection: null };
  }
  if (
    input.route.geometry.length < 2 ||
    !input.route.geometry.every(isValidCoordinate)
  ) {
    return {
      result: unavailable('route-geometry-missing'),
      positionProjection: null,
    };
  }
  if (!input.selectedStop) {
    return { result: unavailable('stop-not-on-route'), positionProjection: null };
  }
  if (!isValidCoordinate(input.selectedStop.coordinate)) {
    return { result: unavailable('stop-not-on-route'), positionProjection: null };
  }

  const positionProjection = nearestRouteProjection(
    input.position,
    input.route.geometry,
  );
  if (!positionProjection) {
    return {
      result: unavailable('route-geometry-missing'),
      positionProjection: null,
    };
  }
  if (
    positionProjection.distanceMeters >
    input.policy.routeMatchToleranceMeters
  ) {
    return {
      result: unavailable('position-off-route'),
      positionProjection,
    };
  }

  const stopProjection = nearestRouteProjection(
    input.selectedStop.coordinate,
    input.route.geometry,
  );
  if (!stopProjection) {
    return {
      result: unavailable('route-geometry-missing'),
      positionProjection,
    };
  }
  if (stopProjection.distanceMeters > input.policy.routeMatchToleranceMeters) {
    return {
      result: unavailable('stop-not-on-route'),
      positionProjection,
    };
  }

  const remainingMeters =
    stopProjection.progressMeters - positionProjection.progressMeters;
  if (remainingMeters < -input.policy.stopReachedToleranceMeters) {
    return { result: unavailable('stop-passed'), positionProjection };
  }
  if (remainingMeters <= input.policy.stopReachedToleranceMeters) {
    return { result: unavailable('stop-reached'), positionProjection };
  }
  if (
    input.speedKmh === null ||
    !Number.isFinite(input.speedKmh) ||
    input.speedKmh <= 0
  ) {
    return { result: unavailable('speed-unavailable'), positionProjection };
  }

  const remainingDistanceKm = remainingMeters / 1000;
  return {
    result: {
      status: 'available',
      minutes: Math.round((remainingDistanceKm / input.speedKmh) * 60),
      remainingDistanceKm,
      source: 'live-speed',
    },
    positionProjection,
  };
}

export function calculateEta(input: EtaInput): EtaResult {
  return evaluateEta(input).result;
}

export function calculateHistoryAssistedEta(
  input: EtaInput,
  historicalSegments: HistoricalEtaSegment[],
): EtaResult {
  const evaluation = evaluateEta(input);
  if (
    evaluation.result.status !== 'available' ||
    !evaluation.positionProjection ||
    !input.route ||
    !input.selectedStop ||
    input.speedKmh === null ||
    input.speedKmh <= 0
  ) {
    return evaluation.result;
  }

  const orderedStops = [...input.route.stops].sort(
    (first, second) => first.order - second.order,
  );
  const targetIndex = orderedStops.findIndex(
    (stop) => stop.id === input.selectedStop?.id,
  );
  if (targetIndex < 0) return evaluation.result;

  const stopProjections = orderedStops.map((stop) =>
    nearestRouteProjection(stop.coordinate, input.route!.geometry),
  );
  if (
    stopProjections.some(
      (projection) =>
        !projection ||
        projection.distanceMeters > input.policy.routeMatchToleranceMeters,
    )
  ) {
    return evaluation.result;
  }

  const nextStopIndex = stopProjections.findIndex(
    (projection) =>
      projection !== null &&
      projection.progressMeters >
        evaluation.positionProjection!.progressMeters +
          input.policy.stopReachedToleranceMeters,
  );
  if (nextStopIndex < 0 || targetIndex <= nextStopIndex) {
    return evaluation.result;
  }

  let historicalSeconds = 0;
  for (let index = nextStopIndex; index < targetIndex; index += 1) {
    const fromStop = orderedStops[index];
    const toStop = orderedStops[index + 1];
    const estimate = historicalSegments.find(
      (segment) =>
        segment.routeId === input.route?.id &&
        segment.direction === input.route.direction &&
        segment.fromStopId === fromStop.id &&
        segment.toStopId === toStop.id &&
        segment.fromSequence === fromStop.order &&
        segment.toSequence === toStop.order &&
        segment.toSequence === segment.fromSequence + 1 &&
        Number.isFinite(segment.medianSeconds) &&
        segment.medianSeconds > 0 &&
        Number.isInteger(segment.sampleCount) &&
        segment.minimumSampleCount > 0 &&
        segment.sampleCount >= segment.minimumSampleCount,
    );
    if (!estimate) return evaluation.result;
    historicalSeconds += estimate.medianSeconds;
  }

  const nextStopProjection = stopProjections[nextStopIndex];
  if (!nextStopProjection) return evaluation.result;
  const currentLegDistanceMeters = Math.max(
    0,
    nextStopProjection.progressMeters -
      evaluation.positionProjection.progressMeters,
  );
  const liveSeconds =
    (currentLegDistanceMeters / 1_000 / input.speedKmh) * 3_600;
  const totalSeconds = liveSeconds + historicalSeconds;
  if (!Number.isFinite(totalSeconds) || totalSeconds <= 0) {
    return evaluation.result;
  }

  return {
    ...evaluation.result,
    minutes: Math.round(totalSeconds / 60),
    source: 'history-assisted',
    historicalSegmentsUsed: targetIndex - nextStopIndex,
  };
}

