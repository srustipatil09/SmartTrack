export type Coordinate = {
  latitude: number;
  longitude: number;
};

export type Stop = {
  id: string;
  name: string;
  order: number;
  coordinate: Coordinate;
};

export type Route = {
  id: string;
  name: string;
  direction: string;
  origin: string;
  destination: string;
  geometry: Coordinate[];
  stops: Stop[];
};

export type ReservationState = 'available' | 'reserved' | 'in_trip';

export type Reservation = {
  id: string;
  busNumber: string;
  state: ReservationState;
  ownerLabel?: string;
};

export type TripState = 'not_started' | 'active' | 'completed';

export type Trip = {
  id: string;
  routeId: string;
  reservationId: string;
  state: TripState;
  mode: 'real' | 'simulation';
  startedAt?: number;
};

export type DriverTracking = {
  coordinate: Coordinate;
  capturedAt: number;
  speedKmh: number | null;
  mode: 'real' | 'simulation';
};

