import { useState } from 'react';
import { Alert, StyleSheet, Text, TextInput } from 'react-native';
import { AppScaffold, AppTab } from '../components/AppScaffold';
import { InfoCard } from '../components/InfoCard';
import { PrimaryButton } from '../components/PrimaryButton';
import { StatusBadge } from '../components/StatusBadge';
import {
  getMockLocationForProgress,
  getRouteById,
  mockBusRoutes,
  mockDriverTracking,
  mockReservations,
} from '../data/mockData';
import type {
  Coordinate,
  ReservationState,
  TripState,
} from '../models/smartTrack';
import { ProfileScreen } from './ProfileScreen';
import { colors } from '../theme/tokens';

const driverTabs: AppTab[] = [
  { id: 'home', label: 'Home' },
  { id: 'trip', label: 'Trip' },
  { id: 'profile', label: 'Profile' },
];

type DriverScreensProps = {
  onExit: () => void;
};

export function DriverScreens({ onExit }: DriverScreensProps) {
  const [activeTab, setActiveTab] = useState('home');
  const [reservationState, setReservationState] =
    useState<ReservationState>('available');
  const [tripState, setTripState] = useState<TripState>('not_started');
  const [busNumber, setBusNumber] = useState('ST-18');
  const route = getRouteById(mockBusRoutes[busNumber]) ?? null;
  const [positionIndex, setPositionIndex] = useState(1);
  const [coordinate, setCoordinate] = useState<Coordinate>(
    getRouteById(mockBusRoutes['ST-18'])?.geometry[1] ??
      mockDriverTracking.coordinate,
  );

  function selectBus(nextBusNumber: string) {
    if (reservationState !== 'available') {
      return;
    }
    const nextRoute = getRouteById(mockBusRoutes[nextBusNumber]);
    if (!nextRoute) {
      return;
    }
    setBusNumber(nextBusNumber);
    setPositionIndex(1);
    setCoordinate(getMockLocationForProgress(nextRoute, 1));
  }

  function reserveBus() {
    Alert.alert(
      'Reserve bus?',
      `Confirm the mock reservation for bus ${busNumber}.`,
      [
        { text: 'Cancel', style: 'cancel' },
        {
          text: 'Reserve',
          onPress: () => {
            setReservationState('reserved');
            setTripState('not_started');
          },
        },
      ],
    );
  }

  function startTrip() {
    setTripState('active');
    setReservationState('in_trip');
    setPositionIndex(1);
    if (route) {
      setCoordinate(getMockLocationForProgress(route, 1));
    }
  }

  function advancePosition() {
    if (!route) {
      return;
    }
    const nextIndex = (positionIndex + 1) % route.geometry.length;
    setPositionIndex(nextIndex);
    setCoordinate(getMockLocationForProgress(route, nextIndex));
  }

  function endTrip() {
    Alert.alert('End simulated trip?', 'This stops the mock demonstration only.', [
      { text: 'Keep trip active', style: 'cancel' },
      {
        text: 'End simulation',
        style: 'destructive',
        onPress: () => {
          setTripState('completed');
          setReservationState('available');
        },
      },
    ]);
  }

  function cancelReservation() {
    setReservationState('available');
    setTripState('not_started');
  }

  return (
    <AppScaffold
      title={activeTab === 'home' ? 'Driver Home' : activeTab === 'profile' ? 'Profile' : 'Trip'}
      subtitle="Driver experience • mock preview"
      tabs={driverTabs}
      activeTab={activeTab}
      onSelectTab={setActiveTab}
    >
      {activeTab === 'home' ? (
        <DriverDashboard
          busNumber={busNumber}
          reservationState={reservationState}
          tripState={tripState}
          routeName={route?.name ?? 'Route unavailable'}
          routeDirection={route?.direction ?? 'Direction unavailable'}
          onReserve={reserveBus}
          onSelectBus={selectBus}
          onCancel={cancelReservation}
          onOpenTrip={() => setActiveTab('trip')}
          onResume={() => setActiveTab('trip')}
        />
      ) : null}
      {activeTab === 'trip' ? (
        <DriverTrip
          busNumber={busNumber}
          routeName={route?.name ?? 'Route unavailable'}
          routeDirection={route?.direction ?? 'Direction unavailable'}
          stops={route?.stops.map((stop) => stop.name) ?? []}
          destination={route?.destination ?? 'Destination unavailable'}
          tripState={tripState}
          reservationState={reservationState}
          coordinate={coordinate}
          onReserve={reserveBus}
          onStart={startTrip}
          onCancel={cancelReservation}
          onAdvance={advancePosition}
          onEnd={endTrip}
        />
      ) : null}
      {activeTab === 'profile' ? (
        <ProfileScreen role="Driver" onExit={onExit} />
      ) : null}
    </AppScaffold>
  );
}

function DriverDashboard({
  busNumber,
  reservationState,
  tripState,
  routeName,
  routeDirection,
  onReserve,
  onSelectBus,
  onCancel,
  onOpenTrip,
  onResume,
}: {
  busNumber: string;
  reservationState: ReservationState;
  tripState: TripState;
  routeName: string;
  routeDirection: string;
  onReserve: () => void;
  onSelectBus: (busNumber: string) => void;
  onCancel: () => void;
  onOpenTrip: () => void;
  onResume: () => void;
}) {
  const [query, setQuery] = useState('');
  const matchingReservations = mockReservations.filter((reservation) =>
    reservation.busNumber.toLowerCase().includes(query.trim().toLowerCase()),
  );

  return (
    <>
      <InfoCard title="Assigned route">
        <Text style={styles.value}>{routeName}</Text>
        <Text style={styles.body}>Bus {busNumber} • {routeDirection}</Text>
        <StatusBadge
          label={reservationLabel(reservationState)}
          kind={reservationState === 'in_trip' ? 'live' : reservationState === 'reserved' ? 'warning' : 'inactive'}
        />
        <StatusBadge
          label={tripLabel(tripState)}
          kind={tripState === 'active' ? 'simulation' : 'inactive'}
        />
      </InfoCard>
      <InfoCard title="Bus selection">
        <TextInput
          accessibilityLabel="Search bus number"
          value={query}
          onChangeText={setQuery}
          placeholder="Search bus number"
          style={styles.search}
        />
        {matchingReservations.length === 0 ? (
          <Text style={styles.body}>No buses match this search.</Text>
        ) : (
          matchingReservations.map((reservation) => {
            const route = getRouteById(mockBusRoutes[reservation.busNumber]);
            const selected = reservation.busNumber === busNumber;
            const unavailable =
              reservation.state !== 'available' && !selected;
            return (
              <PrimaryButton
                key={reservation.id}
                disabled={
                  unavailable || (selected && reservationState !== 'available')
                }
                label={`${reservation.busNumber} • ${route?.name ?? 'Route unavailable'}${
                  selected
                    ? ' • Selected'
                    : unavailable
                      ? ' • In use'
                      : ' • Available'
                }`}
                onPress={() => onSelectBus(reservation.busNumber)}
              />
            );
          })
        )}
        {reservationState === 'available' ? (
          <>
            <Text style={styles.body}>Reserve the configured demo bus before trip preparation.</Text>
            <PrimaryButton
              label={`Reserve bus ${busNumber} (mock)`}
              onPress={onReserve}
            />
          </>
        ) : null}
      </InfoCard>
      {reservationState !== 'available' ? (
        <InfoCard title="Trip workflow">
          <PrimaryButton
            label={tripState === 'active' ? 'Resume active trip (mock)' : 'Open trip preparation'}
            onPress={tripState === 'active' ? onResume : onOpenTrip}
          />
          {reservationState === 'reserved' ? (
            <PrimaryButton label="Cancel unstarted reservation (mock)" onPress={onCancel} />
          ) : null}
        </InfoCard>
      ) : null}
    </>
  );
}

function DriverTrip({
  busNumber,
  routeName,
  routeDirection,
  stops,
  destination,
  tripState,
  reservationState,
  coordinate,
  onReserve,
  onStart,
  onCancel,
  onAdvance,
  onEnd,
}: {
  busNumber: string;
  routeName: string;
  routeDirection: string;
  stops: string[];
  destination: string;
  tripState: TripState;
  reservationState: ReservationState;
  coordinate: Coordinate;
  onReserve: () => void;
  onStart: () => void;
  onCancel: () => void;
  onAdvance: () => void;
  onEnd: () => void;
}) {
  return (
    <>
      <InfoCard title="Trip preparation" subtitle={`${routeName} • ${routeDirection}`}>
        <Text style={styles.value}>Bus {busNumber}</Text>
        <Text style={styles.body}>Destination: {destination}</Text>
        <StatusBadge
          label={reservationLabel(reservationState)}
          kind={reservationState === 'in_trip' ? 'live' : reservationState === 'reserved' ? 'warning' : 'inactive'}
        />
        <StatusBadge label={tripLabel(tripState)} kind={tripState === 'active' ? 'simulation' : 'inactive'} />
        <Text style={styles.body}>
          Ordered stops: {stops.length > 0 ? stops.join(' → ') : 'Unavailable'}
        </Text>
        {reservationState === 'available' ? (
          <PrimaryButton label="Reserve bus (mock)" onPress={onReserve} />
        ) : null}
        {reservationState === 'reserved' && tripState === 'not_started' ? (
          <>
            <PrimaryButton label="Start simulated trip" onPress={onStart} />
            <PrimaryButton
              label="Cancel reservation (mock)"
              onPress={onCancel}
            />
          </>
        ) : null}
      </InfoCard>
      {tripState === 'active' ? (
        <InfoCard title="Location and tracking">
          <StatusBadge label="SIMULATION • No real GPS is collected" kind="simulation" />
          <Text style={styles.body}>
            Mock position: {coordinate.latitude.toFixed(5)}, {coordinate.longitude.toFixed(5)}
          </Text>
          <Text style={styles.body}>Background tracking: not configured in this preview.</Text>
          <Text style={styles.body}>Map preview unavailable • Google Maps is not configured.</Text>
          <PrimaryButton label="Advance demo position" onPress={onAdvance} />
          <PrimaryButton label="End simulated trip" onPress={onEnd} />
        </InfoCard>
      ) : null}
      {tripState === 'completed' ? (
        <InfoCard title="Trip status">
          <StatusBadge label="Simulation ended • No backend completion" kind="inactive" />
          <Text style={styles.body}>The bus reservation state is shown as mock data only.</Text>
          <PrimaryButton label="Reserve bus again (mock)" onPress={onReserve} />
        </InfoCard>
      ) : null}
      {tripState === 'not_started' && reservationState === 'available' ? (
        <InfoCard title="Tracking state">
          <Text style={styles.body}>No trip is active. Location collection is off.</Text>
        </InfoCard>
      ) : null}
    </>
  );
}

function reservationLabel(state: ReservationState): string {
  if (state === 'in_trip') {
    return 'Reserved • In trip (mock)';
  }
  if (state === 'reserved') {
    return 'Reserved • Not started (mock)';
  }
  return 'Available (mock)';
}

function tripLabel(state: TripState): string {
  if (state === 'active') {
    return 'Trip active • Simulation';
  }
  if (state === 'completed') {
    return 'Trip ended • Simulation';
  }
  return 'No active trip';
}

const styles = StyleSheet.create({
  search: {
    minHeight: 48,
    borderWidth: 1,
    borderColor: colors.primary,
    borderRadius: 12,
    paddingHorizontal: 14,
    color: colors.primary,
    backgroundColor: colors.background,
  },
  value: {
    color: colors.primary,
    fontSize: 19,
    fontWeight: '800',
  },
  body: {
    color: colors.primary,
    lineHeight: 21,
  },
});
