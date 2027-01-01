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
    }
  | {
      status: 'unavailable';
      reason: EtaUnavailableReason;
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

export function calculateEta(input: EtaInput): EtaResult {
  if (!input.tripActive) {
    return unavailable('trip-inactive');
  }
  if (!input.position) {
    return unavailable('position-missing');
  }
  if (!isValidCoordinate(input.position)) {
    return unavailable('position-invalid');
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
    return unavailable('configuration-unavailable');
  }
  if (
    input.positionCapturedAt === null ||
    !Number.isFinite(input.positionCapturedAt) ||
    input.positionCapturedAt > input.now
  ) {
    return unavailable('position-time-invalid');
  }
  if (input.now - input.positionCapturedAt >= input.policy.maxPositionAgeMs) {
    return unavailable('position-stale');
  }
  if (!input.route) {
    return unavailable('route-missing');
  }
  if (
    input.route.geometry.length < 2 ||
    !input.route.geometry.every(isValidCoordinate)
  ) {
    return unavailable('route-geometry-missing');
  }
  if (!input.selectedStop) {
    return unavailable('stop-not-on-route');
  }
  if (!isValidCoordinate(input.selectedStop.coordinate)) {
    return unavailable('stop-not-on-route');
  }

  const positionProjection = nearestRouteProjection(
    input.position,
    input.route.geometry,
  );
  if (!positionProjection) {
    return unavailable('route-geometry-missing');
  }
  if (
    positionProjection.distanceMeters >
    input.policy.routeMatchToleranceMeters
  ) {
    return unavailable('position-off-route');
  }

  const stopProjection = nearestRouteProjection(
    input.selectedStop.coordinate,
    input.route.geometry,
  );
  if (!stopProjection) {
    return unavailable('route-geometry-missing');
  }
  if (stopProjection.distanceMeters > input.policy.routeMatchToleranceMeters) {
    return unavailable('stop-not-on-route');
  }

  const remainingMeters =
    stopProjection.progressMeters - positionProjection.progressMeters;
  if (remainingMeters < -input.policy.stopReachedToleranceMeters) {
    return unavailable('stop-passed');
  }
  if (remainingMeters <= input.policy.stopReachedToleranceMeters) {
    return unavailable('stop-reached');
  }
  if (
    input.speedKmh === null ||
    !Number.isFinite(input.speedKmh) ||
    input.speedKmh <= 0
  ) {
    return unavailable('speed-unavailable');
  }

  const remainingDistanceKm = remainingMeters / 1000;
  return {
    status: 'available',
    minutes: Math.round((remainingDistanceKm / input.speedKmh) * 60),
    remainingDistanceKm,
  };
}

