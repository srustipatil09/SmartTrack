import { useEffect, useMemo, useState } from 'react';
import {
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { AppScaffold, AppTab } from '../components/AppScaffold';
import { InfoCard } from '../components/InfoCard';
import { PrimaryButton } from '../components/PrimaryButton';
import { StatusBadge } from '../components/StatusBadge';
import {
  getRouteById,
  getStopById,
  mockBusRoutes,
  mockDriverTracking,
  mockEtaPolicy,
  mockReservations,
  mockTrips,
} from '../data/mockData';
import { calculateEta } from '../logic/eta';
import {
  demoTrackingFreshnessPolicy,
  getTrackingFreshness,
} from '../logic/trackingFreshness';
import type { Route } from '../models/smartTrack';
import { ProfileScreen } from './ProfileScreen';
import { colors } from '../theme/tokens';

const studentTabs: AppTab[] = [
  { id: 'home', label: 'Home' },
  { id: 'tracking', label: 'Track Bus' },
  { id: 'profile', label: 'Profile' },
];

type StudentScreensProps = {
  onExit: () => void;
};

export function StudentScreens({ onExit }: StudentScreensProps) {
  const [activeTab, setActiveTab] = useState('home');
  const [selectedBus, setSelectedBus] = useState('ST-42');

  return (
    <AppScaffold
      title={activeTab === 'home' ? 'Student Home' : activeTab === 'profile' ? 'Profile' : 'Bus Tracking'}
      subtitle="Student experience • mock preview"
      tabs={studentTabs}
      activeTab={activeTab}
      onSelectTab={setActiveTab}
    >
      {activeTab === 'home' ? (
        <StudentDashboard
          selectedBus={selectedBus}
          onSelectBus={(busNumber) => {
            setSelectedBus(busNumber);
            setActiveTab('tracking');
          }}
          onTrack={() => setActiveTab('tracking')}
        />
      ) : null}
      {activeTab === 'tracking' ? (
        <StudentTracking
          busNumber={selectedBus}
          onSwitchBus={() => setActiveTab('home')}
        />
      ) : null}
      {activeTab === 'profile' ? (
        <ProfileScreen role="Student" onExit={onExit} />
      ) : null}
    </AppScaffold>
  );
}

type StudentDashboardProps = {
  selectedBus: string;
  onSelectBus: (busNumber: string) => void;
  onTrack: () => void;
};

function StudentDashboard({
  selectedBus,
  onSelectBus,
  onTrack,
}: StudentDashboardProps) {
  const [query, setQuery] = useState('');
  const buses = mockReservations.filter((reservation) =>
    reservation.busNumber.toLowerCase().includes(query.trim().toLowerCase()),
  );

  return (
    <>
      <InfoCard title="Welcome to SmartTrack" subtitle="Choose a bus to view its configured route and tracking state.">
        <TextInput
          accessibilityLabel="Search bus number"
          value={query}
          onChangeText={setQuery}
          placeholder="Search bus number"
          style={styles.search}
        />
      </InfoCard>
      <InfoCard title="Available buses">
        {buses.length === 0 ? (
          <Text style={styles.body}>No buses match this search.</Text>
        ) : (
          buses.map((reservation) => {
            const route = getRouteById(mockBusRoutes[reservation.busNumber]);
            return (
              <Pressable
                accessibilityRole="button"
                key={reservation.id}
                onPress={() => onSelectBus(reservation.busNumber)}
                style={styles.busRow}
              >
                <View style={styles.busDetails}>
                  <Text style={styles.busNumber}>{reservation.busNumber}</Text>
                  <Text style={styles.body}>
                    {route?.name ?? 'Route unavailable'} • {route?.origin ?? 'TBD'} to{' '}
                    {route?.destination ?? 'TBD'}
                  </Text>
                  <ServiceState state={reservation.state} />
                </View>
                <Text style={styles.link}>
                  {selectedBus === reservation.busNumber ? 'Selected' : 'View'}
                </Text>
              </Pressable>
            );
          })
        )}
      </InfoCard>
      <InfoCard
        title="Bus service status"
        subtitle="This is the driver-owned bus reservation state, not a student or seat reservation."
      >
        <ServiceState
          state={
            mockReservations.find((reservation) => reservation.busNumber === selectedBus)
              ?.state ?? 'available'
          }
        />
        <PrimaryButton label="Open bus tracking" onPress={onTrack} />
      </InfoCard>
    </>
  );
}

type StudentTrackingProps = {
  busNumber: string;
  onSwitchBus: () => void;
};

function StudentTracking({ busNumber, onSwitchBus }: StudentTrackingProps) {
  const [now, setNow] = useState(() => Date.now());
  const routeId = mockBusRoutes[busNumber];
  const route = getRouteById(routeId) ?? null;
  const [selectedStopId, setSelectedStopId] = useState(
    route?.stops[route.stops.length - 1]?.id ?? '',
  );
  const selectedStop = route ? getStopById(route, selectedStopId) ?? null : null;
  const trip = mockTrips.find((mockTrip) => mockTrip.routeId === route?.id);
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);
  const eta = useMemo(
    () =>
      calculateEta({
        tripActive: trip?.state === 'active',
        position: mockDriverTracking.coordinate,
        positionCapturedAt: mockDriverTracking.capturedAt,
        now,
        speedKmh: mockDriverTracking.speedKmh,
        route,
        selectedStop,
        policy: mockEtaPolicy,
      }),
    [now, route, selectedStop, trip],
  );
  const freshness = getTrackingFreshness({
    tripActive: trip?.state === 'active',
    capturedAt: mockDriverTracking.capturedAt,
    now,
    policy: demoTrackingFreshnessPolicy,
  });
  const trackingState =
    freshness === 'inactive'
      ? { label: 'Inactive • Trip ended (mock)', kind: 'inactive' as const }
      : freshness === 'waiting'
        ? { label: 'Waiting for first mock position', kind: 'warning' as const }
        : freshness === 'fresh'
          ? { label: 'Recent mock position • Not live', kind: 'simulation' as const }
          : freshness === 'stale'
            ? { label: 'Signal delayed (mock fixture)', kind: 'warning' as const }
            : { label: 'Offline • Last known mock position', kind: 'inactive' as const };
  const reservation = mockReservations.find((item) => item.busNumber === busNumber);

  return (
    <>
      <InfoCard title={`Bus ${busNumber}`} subtitle={route?.name ?? 'Route unavailable'}>
        <StatusBadge label="SIMULATION • Seeded demo position" kind="simulation" />
        <StatusBadge label={trackingState.label} kind={trackingState.kind} />
        <ServiceState state={reservation?.state ?? 'available'} />
        <Text style={styles.body}>
          {route ? `${route.direction}: ${route.origin} to ${route.destination}` : 'Route details unavailable.'}
        </Text>
        <PrimaryButton label="Switch bus" onPress={onSwitchBus} />
      </InfoCard>
      <MapPlaceholder route={route} />
      <InfoCard title="Choose a stop" subtitle="Select an ordered route stop to see the mock ETA result.">
        {route?.stops.map((stop) => (
          <Pressable
            accessibilityRole="button"
            accessibilityState={{ selected: selectedStopId === stop.id }}
            key={stop.id}
            onPress={() => setSelectedStopId(stop.id)}
            style={[
              styles.stopRow,
              selectedStopId === stop.id && styles.selectedStop,
            ]}
          >
            <Text style={styles.stopOrder}>{stop.order}</Text>
            <Text style={styles.stopName}>{stop.name}</Text>
            {selectedStopId === stop.id ? (
              <Text style={styles.link}>Selected</Text>
            ) : null}
          </Pressable>
        ))}
        {!route ? <Text style={styles.body}>Stop data is unavailable.</Text> : null}
      </InfoCard>
      <InfoCard title="Approximate ETA">
        {eta.status === 'available' ? (
          <>
            <Text style={styles.eta}>{eta.minutes} min</Text>
            <Text style={styles.body}>
              Mock route distance: {eta.remainingDistanceKm.toFixed(2)} km
            </Text>
          </>
        ) : (
          <Text style={styles.body}>
            ETA unavailable: {eta.reason.replaceAll('-', ' ')}.
          </Text>
        )}
        <Text style={styles.caption}>
          Demo-only route and speed inputs. This is not a real vehicle estimate.
        </Text>
      </InfoCard>
    </>
  );
}

function MapPlaceholder({ route }: { route: Route | null }) {
  return (
    <InfoCard title="Route and bus position">
      <View style={styles.mapPlaceholder}>
        <StatusBadge label="MOCK MAP • Google Maps not configured" kind="warning" />
        <Text style={styles.mapTitle}>
          {route ? `${route.origin} → ${route.destination}` : 'Route unavailable'}
        </Text>
        <Text style={styles.body}>
          {route
            ? `${route.geometry.length} seeded route points • ${route.stops.length} configured stops`
            : 'Textual route details are unavailable.'}
        </Text>
        <Text style={styles.caption}>
          No native map, live location, or map attribution is available in this preview.
        </Text>
      </View>
    </InfoCard>
  );
}

function ServiceState({ state }: { state: 'available' | 'reserved' | 'in_trip' }) {
  const labels = {
    available: { label: 'Service available', kind: 'inactive' as const },
    reserved: { label: 'Driver reservation active', kind: 'warning' as const },
    in_trip: { label: 'Driver trip active', kind: 'live' as const },
  };
  const status = labels[state];
  return <StatusBadge label={status.label} kind={status.kind} />;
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
  busRow: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: 10,
    borderTopWidth: 1,
    borderColor: colors.primary,
    paddingVertical: 12,
  },
  busDetails: {
    flex: 1,
    gap: 6,
  },
  busNumber: {
    color: colors.primary,
    fontSize: 17,
    fontWeight: '800',
  },
  body: {
    color: colors.primary,
    lineHeight: 21,
  },
  link: {
    color: colors.secondary,
    fontWeight: '700',
  },
  stopRow: {
    minHeight: 48,
    flexDirection: 'row',
    alignItems: 'center',
    gap: 12,
    borderRadius: 10,
    paddingHorizontal: 10,
  },
  selectedStop: {
    borderWidth: 1,
    borderColor: colors.secondary,
  },
  stopOrder: {
    width: 26,
    height: 26,
    overflow: 'hidden',
    borderRadius: 13,
    backgroundColor: colors.primary,
    color: colors.background,
    fontWeight: '700',
    textAlign: 'center',
    textAlignVertical: 'center',
  },
  stopName: {
    flex: 1,
    color: colors.primary,
    fontWeight: '600',
  },
  eta: {
    color: colors.primary,
    fontSize: 30,
    fontWeight: '800',
  },
  caption: {
    color: colors.primary,
    opacity: 0.75,
    fontSize: 12,
    lineHeight: 18,
  },
  mapPlaceholder: {
    minHeight: 180,
    justifyContent: 'center',
    alignItems: 'flex-start',
    gap: 12,
    borderRadius: 12,
    backgroundColor: colors.background,
    borderWidth: 1,
    borderColor: colors.primary,
    padding: 16,
  },
  mapTitle: {
    color: colors.primary,
    fontSize: 18,
    fontWeight: '700',
  },
});
