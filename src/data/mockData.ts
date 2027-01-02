import type {
  Coordinate,
  DriverTracking,
  Reservation,
  Route,
  Stop,
  Trip,
} from '../models/smartTrack';
import { demoTrackingFreshnessPolicy } from '../logic/trackingFreshness';

const routeStops: Stop[] = [
  {
    id: 'library',
    name: 'Central Library',
    order: 1,
    coordinate: { latitude: 12.9716, longitude: 77.5946 },
  },
  {
    id: 'main-gate',
    name: 'Main Gate',
    order: 2,
    coordinate: { latitude: 12.9762, longitude: 77.6011 },
  },
  {
    id: 'north-hostel',
    name: 'North Hostel',
    order: 3,
    coordinate: { latitude: 12.9824, longitude: 77.6084 },
  },
];

export const mockRoutes: Route[] = [
  {
    id: 'campus-north',
    name: 'Campus North',
    direction: 'Northbound',
    origin: 'Central Library',
    destination: 'North Hostel',
    geometry: [
      { latitude: 12.9716, longitude: 77.5946 },
      { latitude: 12.9731, longitude: 77.5967 },
      { latitude: 12.9762, longitude: 77.6011 },
      { latitude: 12.9794, longitude: 77.6048 },
      { latitude: 12.9824, longitude: 77.6084 },
    ],
    stops: routeStops,
  },
  {
    id: 'campus-east',
    name: 'Campus East',
    direction: 'Eastbound',
    origin: 'Central Library',
    destination: 'East Residence',
    geometry: [
      { latitude: 12.9716, longitude: 77.5946 },
      { latitude: 12.9708, longitude: 77.5984 },
      { latitude: 12.9701, longitude: 77.6022 },
      { latitude: 12.9694, longitude: 77.606 },
    ],
    stops: [
      routeStops[0],
      {
        id: 'east-hall',
        name: 'East Hall',
        order: 2,
        coordinate: { latitude: 12.9701, longitude: 77.6022 },
      },
      {
        id: 'east-residence',
        name: 'East Residence',
        order: 3,
        coordinate: { latitude: 12.9694, longitude: 77.606 },
      },
    ],
  },
];

export const mockReservations: Reservation[] = [
  {
    id: 'reservation-42',
    busNumber: 'ST-42',
    state: 'in_trip',
    ownerLabel: 'Driver demo reservation',
  },
  {
    id: 'reservation-18',
    busNumber: 'ST-18',
    state: 'available',
  },
];

export const mockTrips: Trip[] = [
  {
    id: 'trip-demo-42',
    routeId: 'campus-north',
    reservationId: 'reservation-42',
    state: 'active',
    mode: 'simulation',
    startedAt: Date.now() - 12 * 60 * 1000,
  },
];

export const mockDriverTracking: DriverTracking = {
  coordinate: { latitude: 12.9762, longitude: 77.6011 },
  capturedAt: Date.now(),
  speedKmh: 24,
  mode: 'simulation',
};

export const mockBusRoutes: Record<string, string> = {
  'ST-42': 'campus-north',
  'ST-18': 'campus-east',
};

export const mockEtaPolicy = {
  maxPositionAgeMs: demoTrackingFreshnessPolicy.staleAfterMs,
  routeMatchToleranceMeters: 100,
  stopReachedToleranceMeters: 50,
};

export const mockFreshnessPolicy = {
  delayedAfterMs: demoTrackingFreshnessPolicy.staleAfterMs,
  offlineAfterMs: demoTrackingFreshnessPolicy.unavailableAfterMs,
};

export function getRouteById(routeId: string): Route | undefined {
  return mockRoutes.find((route) => route.id === routeId);
}

export function getStopById(route: Route, stopId: string): Stop | undefined {
  return route.stops.find((stop) => stop.id === stopId);
}

export function getMockLocationForProgress(
  route: Route,
  progressIndex: number,
): Coordinate {
  return route.geometry[progressIndex % route.geometry.length];
}

