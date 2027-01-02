import { useEffect, useMemo, useState } from 'react';
import {
  ActivityIndicator,
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { AppScaffold, type AppTab } from '../components/AppScaffold';
import { InfoCard } from '../components/InfoCard';
import { PrimaryButton } from '../components/PrimaryButton';
import { StatusBadge } from '../components/StatusBadge';
import { SmartTrackMap } from '../components/SmartTrackMap';
import {
  calculateHistoryAssistedEta,
  type EtaPolicy,
  type EtaResult,
  type EtaUnavailableReason,
  type HistoricalEtaSegment,
} from '../logic/eta';
import {
  getStudentTrackingDisplayState,
  type TrackingFreshnessPolicy,
} from '../logic/trackingFreshness';
import {
  getRouteDetails,
  getStudentHistoricalEtaSegments,
  getStudentTrackingPolicy,
  getTrackingProjection,
  listPermittedBuses,
  subscribeToTracking,
  userSafeTransportError,
  type PermittedBus,
  type TrackingProjection,
} from '../services/transport';
import type { Route, Stop } from '../models/smartTrack';
import { colors } from '../theme/tokens';

type Props = {
  email: string;
  onSignOut: () => Promise<void>;
};

type ConnectionState = 'idle' | 'connecting' | 'connected' | 'reconnecting';

const EMPTY_HISTORICAL_ETA_SEGMENTS: HistoricalEtaSegment[] = [];

const studentTabs: AppTab[] = [
  { id: 'home', label: 'Home' },
  { id: 'tracking', label: 'Track Bus' },
  { id: 'profile', label: 'Profile' },
];

const liveEtaTolerances: Pick<
  EtaPolicy,
  'routeMatchToleranceMeters' | 'stopReachedToleranceMeters'
> = {
  routeMatchToleranceMeters: 100,
  stopReachedToleranceMeters: 50,
};

function routeCompatibilityKey(route: Route): string {
  return JSON.stringify([
    route.id,
    route.direction,
    route.geometry.map(({ latitude, longitude }) => [latitude, longitude]),
    route.stops.map(({ id, order, coordinate }) => [
      id,
      order,
      coordinate.latitude,
      coordinate.longitude,
    ]),
  ]);
}

export function StudentLiveTracking({ email, onSignOut }: Props) {
  const [activeTab, setActiveTab] = useState('home');
  const [query, setQuery] = useState('');
  const [refreshVersion, setRefreshVersion] = useState(0);
  const [buses, setBuses] = useState<PermittedBus[]>([]);
  const [selectedBus, setSelectedBus] = useState<PermittedBus | null>(null);
  const [busLoading, setBusLoading] = useState(true);
  const [busError, setBusError] = useState<string | null>(null);
  const [route, setRoute] = useState<Route | null>(null);
  const [routeLoading, setRouteLoading] = useState(false);
  const [routeError, setRouteError] = useState<string | null>(null);
  const [projection, setProjection] = useState<TrackingProjection | null>(null);
  const [trackingPolicy, setTrackingPolicy] =
    useState<TrackingFreshnessPolicy | null>(null);
  const [policyError, setPolicyError] = useState(false);
  const [selectedStopId, setSelectedStopId] = useState<string | null>(null);
  const [historicalEtaData, setHistoricalEtaData] = useState<{
    routeKey: string;
    segments: HistoricalEtaSegment[];
  } | null>(null);
  const [historicalEtaErrorKey, setHistoricalEtaErrorKey] =
    useState<string | null>(null);
  const [connection, setConnection] = useState<ConnectionState>('idle');
  const [trackingError, setTrackingError] = useState<string | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const [signingOut, setSigningOut] = useState(false);
  const [signOutError, setSignOutError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    const timer = setTimeout(() => {
      setBusLoading(true);
      setBusError(null);
      void listPermittedBuses(query)
        .then((result) => {
          if (active) setBuses(result);
        })
        .catch((error: unknown) => {
          if (active) setBusError(userSafeTransportError(error));
        })
        .finally(() => {
          if (active) setBusLoading(false);
        });
    }, 250);
    return () => {
      active = false;
      clearTimeout(timer);
    };
  }, [query, refreshVersion]);

  useEffect(() => {
    let active = true;
    void getStudentTrackingPolicy()
      .then((policy) => {
        if (active) {
          setTrackingPolicy(policy);
          setPolicyError(false);
        }
      })
      .catch(() => {
        if (active) {
          setTrackingPolicy(null);
          setPolicyError(true);
        }
      });
    return () => {
      active = false;
    };
  }, []);

  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 1_000);
    return () => clearInterval(timer);
  }, []);

  const selectedBusId = selectedBus?.busId ?? null;
  const selectedRouteId = selectedBus?.routeId ?? null;
  const currentProjection =
    projection?.busId === selectedBusId ? projection : null;
  const currentRoute = route?.id === selectedRouteId ? route : null;

  useEffect(() => {
    let active = true;
    let eventRevision = 0;
    let snapshotSequence = 0;
    let subscriptionGeneration = 0;
    let reconnectAttempts = 0;
    let unsubscribe: (() => Promise<void>) | null = null;
    let retryTimer: ReturnType<typeof setTimeout> | null = null;

    if (!selectedBusId || !selectedRouteId) {
      return () => {
        active = false;
      };
    }

    const busId = selectedBusId;

    void getRouteDetails(selectedRouteId)
      .then((details) => {
        if (active) setRoute(details);
      })
      .catch((error: unknown) => {
        if (active) setRouteError(userSafeTransportError(error));
      })
      .finally(() => {
        if (active) setRouteLoading(false);
      });

    async function refreshProjection() {
      const requestSequence = ++snapshotSequence;
      const observedRevision = eventRevision;
      try {
        const nextProjection = await getTrackingProjection(busId);
        if (
          active &&
          requestSequence === snapshotSequence &&
          observedRevision === eventRevision
        ) {
          setProjection(nextProjection);
          setTrackingError(null);
        }
      } catch (error) {
        if (active && requestSequence === snapshotSequence) {
          setTrackingError(userSafeTransportError(error));
        }
      }
    }

    function scheduleReconnect(generation: number) {
      if (!active || generation !== subscriptionGeneration || retryTimer) return;
      setConnection('reconnecting');
      const delay = Math.min(1_000 * 2 ** reconnectAttempts, 15_000);
      reconnectAttempts += 1;
      retryTimer = setTimeout(() => {
        retryTimer = null;
        void connect();
      }, delay);
    }

    async function connect() {
      const generation = ++subscriptionGeneration;
      const previousSubscription = unsubscribe;
      unsubscribe = null;
      try {
        if (previousSubscription) await previousSubscription();
        if (!active || generation !== subscriptionGeneration) return;
        const removeChannel = await subscribeToTracking(
          busId,
          (nextProjection) => {
            if (!active || nextProjection.busId !== busId) return;
            eventRevision += 1;
            setProjection(nextProjection);
            setTrackingError(null);
          },
          () => {
            if (!active || generation !== subscriptionGeneration) return;
            if (retryTimer) {
              clearTimeout(retryTimer);
              retryTimer = null;
            }
            reconnectAttempts = 0;
            setConnection('connected');
            void refreshProjection();
          },
          () => scheduleReconnect(generation),
        );
        if (!active || generation !== subscriptionGeneration) {
          await removeChannel();
          return;
        }
        unsubscribe = removeChannel;
      } catch {
        scheduleReconnect(generation);
      }
    }

    void connect();
    void refreshProjection();

    return () => {
      active = false;
      subscriptionGeneration += 1;
      snapshotSequence += 1;
      if (retryTimer) clearTimeout(retryTimer);
      if (unsubscribe) void unsubscribe();
    };
  }, [selectedBusId, selectedRouteId]);

  useEffect(() => {
    let active = true;
    if (!currentRoute) {
      return () => {
        active = false;
      };
    }
    const routeKey = routeCompatibilityKey(currentRoute);
    void getStudentHistoricalEtaSegments(currentRoute)
      .then((segments) => {
        if (active) {
          setHistoricalEtaData({ routeKey, segments });
          setHistoricalEtaErrorKey(null);
        }
      })
      .catch(() => {
        if (active) setHistoricalEtaErrorKey(routeKey);
      });
    return () => {
      active = false;
    };
  }, [currentRoute]);

  const selectedStop: Stop | null =
    currentRoute?.stops.find((stop) => stop.id === selectedStopId) ?? null;
  const currentRouteKey = currentRoute
    ? routeCompatibilityKey(currentRoute)
    : null;
  const historicalEtaSegments = useMemo(() => {
    if (!currentRouteKey || historicalEtaData?.routeKey !== currentRouteKey) {
      return EMPTY_HISTORICAL_ETA_SEGMENTS;
    }
    return historicalEtaData.segments;
  }, [currentRouteKey, historicalEtaData]);
  const historicalEtaLoading =
    currentRouteKey !== null &&
    historicalEtaData?.routeKey !== currentRouteKey &&
    historicalEtaErrorKey !== currentRouteKey;

  const eta: EtaResult = useMemo(() => {
    if (!liveEtaTolerances || !trackingPolicy) {
      return { status: 'unavailable', reason: 'configuration-unavailable' };
    }
    const etaInput = {
      tripActive: currentProjection?.activeTrip === true,
      position:
        currentProjection?.latitude !== null &&
        currentProjection?.latitude !== undefined &&
        currentProjection.longitude !== null
          ? {
              latitude: currentProjection.latitude,
              longitude: currentProjection.longitude,
            }
          : null,
      positionCapturedAt: currentProjection?.capturedAt ?? null,
      now,
      speedKmh: currentProjection?.speedKmh ?? null,
      route: currentRoute,
      selectedStop,
      policy: {
        maxPositionAgeMs: trackingPolicy.staleAfterMs,
        ...liveEtaTolerances,
      },
    };
    return calculateHistoryAssistedEta(etaInput, historicalEtaSegments);
  }, [
    currentProjection,
    currentRoute,
    historicalEtaSegments,
    now,
    selectedStop,
    trackingPolicy,
  ]);

  const trackingState = getStudentTrackingDisplayState({
    hasProjection: currentProjection !== null,
    tripActive: currentProjection?.activeTrip === true,
    capturedAt: currentProjection?.capturedAt ?? null,
    now,
    policy: trackingPolicy,
  });

  async function signOut() {
    setSigningOut(true);
    setSignOutError(null);
    try {
      await onSignOut();
    } catch {
      setSignOutError('Sign out failed. Please try again.');
    } finally {
      setSigningOut(false);
    }
  }

  function chooseBus(bus: PermittedBus) {
    setProjection(null);
    setRoute(null);
    setRouteError(null);
    setRouteLoading(true);
    setSelectedStopId(null);
    setTrackingError(null);
    setConnection('connecting');
    setSelectedBus(bus);
    setActiveTab('tracking');
  }

  function clearSelection() {
    setProjection(null);
    setRoute(null);
    setRouteError(null);
    setRouteLoading(false);
    setSelectedStopId(null);
    setTrackingError(null);
    setConnection('idle');
    setSelectedBus(null);
    setActiveTab('home');
  }

  return (
    <AppScaffold
      title={
        activeTab === 'profile'
          ? 'Profile'
          : activeTab === 'tracking'
            ? 'Bus Tracking'
            : 'Student Home'
      }
      subtitle="Authenticated student experience"
      footerLabel="Tracking shows only buses and location data permitted for your account."
      tabs={studentTabs}
      activeTab={activeTab}
      onSelectTab={setActiveTab}
    >
      {activeTab === 'home' ? (
        <>
          <InfoCard
            title="Find a bus"
            subtitle="Search buses currently permitted for your account."
          >
            <TextInput
              accessibilityLabel="Search permitted buses"
              value={query}
              onChangeText={(value) => {
                setBuses([]);
                setQuery(value);
              }}
              placeholder="Search bus number, route, or destination"
              autoCapitalize="none"
              style={styles.search}
            />
            <PrimaryButton
              label="Refresh bus list"
              disabled={busLoading}
              onPress={() => setRefreshVersion((value) => value + 1)}
            />
          </InfoCard>
          {busError ? (
            <InfoCard title="Bus list unavailable">
              <Text style={styles.body}>{busError}</Text>
            </InfoCard>
          ) : null}
          {busLoading ? <ActivityIndicator accessibilityLabel="Loading buses" /> : null}
          {!busLoading && !busError && buses.length === 0 ? (
            <InfoCard
              title={query.trim() ? 'No matching buses' : 'No permitted buses'}
              subtitle={
                query.trim()
                  ? 'Try another bus number, route, or destination.'
                  : 'No buses are available to this account yet.'
              }
            />
          ) : null}
          {buses.map((bus) => (
            <InfoCard
              key={bus.busId}
              title={`Bus ${bus.busNumber}`}
              subtitle={`${bus.routeName} • ${bus.direction}`}
            >
              <Text style={styles.body}>
                {bus.origin} to {bus.destination}
              </Text>
              <Text style={styles.body}>
                {bus.available
                  ? 'Reservation availability: available'
                  : 'Reservation availability: unavailable'}
              </Text>
              <PrimaryButton
                label={selectedBus?.busId === bus.busId ? 'View selected bus' : 'Track this bus'}
                onPress={() => chooseBus(bus)}
              />
            </InfoCard>
          ))}
        </>
      ) : null}

      {activeTab === 'tracking' ? (
        selectedBus ? (
          <>
            <InfoCard
              title={`Bus ${selectedBus.busNumber}`}
              subtitle={`${selectedBus.routeName} • ${selectedBus.direction}`}
            >
              <StatusBadge label={trackingState.label} kind={trackingState.kind} />
              {currentProjection?.mode === 'simulation' ? (
                <StatusBadge
                  label="SIMULATION • Not real vehicle GPS"
                  kind="simulation"
                />
              ) : null}
              <Text style={styles.body}>
                Active trip:                 {currentProjection?.activeTrip
                  ? 'Yes'
                  : currentProjection
                    ? 'No'
                    : 'Status unavailable'}
              </Text>
              {currentProjection?.latitude !== null &&
              currentProjection?.latitude !== undefined &&
              currentProjection.longitude !== null ? (
                <>
                  <Text style={styles.body}>
                    {trackingState.freshness === 'fresh'
                      ? 'Current bus coordinates'
                      : 'Last known bus coordinates'}
                    : {currentProjection.latitude.toFixed(5)}, {currentProjection.longitude.toFixed(5)}
                  </Text>
                  <Text style={styles.body}>
                    Last update:{' '}
                    {currentProjection.capturedAt === null
                      ? 'time unavailable'
                      : new Date(currentProjection.capturedAt).toLocaleString()}
                  </Text>
                </>
              ) : (
                <Text style={styles.body}>No bus coordinates are available.</Text>
              )}
              {connection === 'connecting' ? (
                <Text style={styles.body}>Connecting to live updates…</Text>
              ) : null}
              {connection === 'reconnecting' ? (
                <Text style={styles.warning}>
                  Live updates are reconnecting. The displayed location is not being advanced.
                </Text>
              ) : null}
              {connection === 'connected' ? (
                <Text style={styles.body}>Live update connection: connected</Text>
              ) : null}
              {trackingError ? (
                <Text style={styles.warning}>
                  Unable to refresh tracking data. {trackingError}
                </Text>
              ) : null}
              {policyError ? (
                <Text style={styles.warning}>
                  Tracking freshness policy could not be loaded. Status and ETA are withheld until it is available.
                </Text>
              ) : null}
              <PrimaryButton label="Switch bus" onPress={clearSelection} />
            </InfoCard>

            <InfoCard title="Bus location and route map">
              <SmartTrackMap
                key={currentRoute?.id ?? selectedBus.routeId}
                route={currentRoute}
                position={
                  currentProjection?.latitude !== null &&
                  currentProjection?.latitude !== undefined &&
                  currentProjection.longitude !== null
                    ? {
                        latitude: currentProjection.latitude,
                        longitude: currentProjection.longitude,
                      }
                    : null
                }
                positionLabel={
                  trackingState.freshness === 'fresh'
                    ? 'Current bus location'
                    : 'Last known bus location'
                }
                selectedStopId={selectedStopId}
                statusLabel={trackingState.label}
              />
            </InfoCard>

            <InfoCard
              title="Assigned route and ordered stops"
              subtitle={
                currentRoute
                  ? `${currentRoute.direction}: ${currentRoute.origin} to ${currentRoute.destination}`
                  : 'Textual route information remains available without a map.'
              }
            >
              {routeLoading ? <ActivityIndicator accessibilityLabel="Loading route" /> : null}
              {routeError ? (
                <Text style={styles.warning}>Route details unavailable. {routeError}</Text>
              ) : null}
              {currentRoute?.stops.map((stop) => (
                <Pressable
                  accessibilityRole="button"
                  accessibilityLabel={`Select ${stop.name} as boarding stop`}
                  accessibilityState={{ selected: selectedStopId === stop.id }}
                  key={stop.id}
                  onPress={() => setSelectedStopId(stop.id)}
                  style={[
                    styles.stopRow,
                    selectedStopId === stop.id && styles.selectedStop,
                  ]}
                >
                  <Text style={styles.stopOrder}>{stop.order}</Text>
                  <View style={styles.stopDescription}>
                    <Text style={styles.stopName}>{stop.name}</Text>
                    <Text style={styles.caption}>
                      {stop.coordinate.latitude.toFixed(5)},{' '}
                      {stop.coordinate.longitude.toFixed(5)}
                    </Text>
                  </View>
                  <Text style={styles.link}>
                    {selectedStopId === stop.id ? 'Boarding stop' : 'Select'}
                  </Text>
                </Pressable>
              ))}
              {!routeLoading && currentRoute && currentRoute.stops.length === 0 ? (
                <Text style={styles.body}>No enabled stops are configured for this route.</Text>
              ) : null}
            </InfoCard>

            <InfoCard
              title="Estimated arrival"
              subtitle={selectedStop ? `Boarding stop: ${selectedStop.name}` : 'Select a boarding stop to check arrival status.'}
            >
              {historicalEtaLoading ? (
                <Text style={styles.caption}>
                  Checking whether compatible completed-trip data is available…
                </Text>
              ) : null}
              {historicalEtaErrorKey === currentRouteKey ? (
                <Text style={styles.warning}>
                  Historical ETA data is unavailable. A live-speed estimate will be used when its inputs are valid.
                </Text>
              ) : null}
              {selectedStopId === null ? (
                <Text style={styles.body}>Choose a stop from the ordered route list.</Text>
              ) : eta.status === 'available' ? (
                <>
                  <Text style={styles.eta}>{eta.minutes} min</Text>
                  <Text style={styles.body}>
                    Approximate route distance: {eta.remainingDistanceKm.toFixed(2)} km
                  </Text>
                  <Text style={styles.body}>
                    ETA source:{' '}
                    {eta.source === 'history-assisted'
                      ? `history-assisted (${eta.historicalSegmentsUsed} completed-trip segments)`
                      : 'current reported speed'}
                  </Text>
                  {eta.source === 'history-assisted' ? (
                    <Text style={styles.caption}>
                      Current speed estimates travel to the next stop; compatible completed real trips supply median times for later stop segments.
                    </Text>
                  ) : null}
                </>
              ) : (
                <Text style={styles.body}>{etaUnavailableMessage(eta)}</Text>
              )}
              <Text style={styles.caption}>
                ETA is hidden unless the active trip has a fresh valid position, usable reported speed, route data, and approved route/stop calibration.
              </Text>
            </InfoCard>
          </>
        ) : (
          <InfoCard
            title="Choose a permitted bus"
            subtitle="Search and select a bus from Home to view its route and tracking state."
          >
            <PrimaryButton label="Find a bus" onPress={() => setActiveTab('home')} />
          </InfoCard>
        )
      ) : null}

      {activeTab === 'profile' ? (
        <InfoCard title="Signed-in account">
          <Text style={styles.body}>{email}</Text>
          <Text style={styles.body}>Role: Student</Text>
          <Text style={styles.caption}>
            Authorization is checked by the SmartTrack backend. Student signup remains closed.
          </Text>
          {signOutError ? <Text style={styles.warning}>{signOutError}</Text> : null}
          <PrimaryButton
            label={signingOut ? 'Signing out…' : 'Sign out'}
            disabled={signingOut}
            onPress={() => void signOut()}
          />
        </InfoCard>
      ) : null}
    </AppScaffold>
  );
}

function etaUnavailableMessage(eta: EtaResult): string {
  if (eta.status === 'available') return `${eta.minutes} minutes`;
  const reasons: Record<EtaUnavailableReason, string> = {
    'trip-inactive': 'No active trip. ETA is unavailable.',
    'position-missing': 'Waiting for the first bus location.',
    'position-invalid': 'The bus location is invalid; ETA is hidden.',
    'position-stale': 'The bus location is stale; ETA is hidden.',
    'position-time-invalid': 'The bus update time is invalid; ETA is hidden.',
    'configuration-unavailable': 'ETA calibration is not configured for live tracking.',
    'route-missing': 'Route details are unavailable; ETA is hidden.',
    'route-geometry-missing': 'Route geometry is unavailable; ETA is hidden.',
    'position-off-route': 'The bus position cannot be matched to this route.',
    'stop-not-on-route': 'The selected stop cannot be matched to this route.',
    'stop-reached': 'The bus has reached the selected stop.',
    'stop-passed': 'The bus has passed the selected stop.',
    'speed-unavailable': 'Reported bus speed is unavailable; ETA is hidden.',
  };
  return reasons[eta.reason];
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
  body: {
    color: colors.primary,
    lineHeight: 21,
  },
  warning: {
    color: colors.primary,
    fontWeight: '700',
    lineHeight: 21,
  },
  stopRow: {
    minHeight: 54,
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
    width: 28,
    height: 28,
    borderRadius: 14,
    backgroundColor: colors.primary,
    color: colors.background,
    fontWeight: '700',
    textAlign: 'center',
    textAlignVertical: 'center',
  },
  stopDescription: {
    flex: 1,
    gap: 2,
  },
  stopName: {
    color: colors.primary,
    fontWeight: '700',
  },
  link: {
    color: colors.secondary,
    fontWeight: '700',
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
});
