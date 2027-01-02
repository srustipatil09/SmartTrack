import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { ActivityIndicator, StyleSheet, Text, View } from 'react-native';
import { InfoCard } from '../components/InfoCard';
import { PrimaryButton } from '../components/PrimaryButton';
import { SmartTrackMap } from '../components/SmartTrackMap';
import { StatusBadge } from '../components/StatusBadge';
import {
  advanceReplayTime,
  getReplayDuration,
  getReplayLocationIndex,
  getReplayProgress,
  nextReplaySpeed,
  type ReplaySpeed,
} from '../logic/tripReplay';
import type { Route } from '../models/smartTrack';
import {
  getMyTripLocationHistoryPage,
  listMyCompletedTrips,
  userSafeTransportError,
  type CompletedTrip,
  type TripHistoryLocation,
} from '../services/transport';

const TRIP_PAGE_SIZE = 25;
const LOCATION_PAGE_SIZE = 500;

function formatTimestamp(value: number | null): string {
  return value === null ? 'Unavailable' : new Date(value).toLocaleString();
}

function formatDuration(seconds: number | null): string {
  if (seconds === null || !Number.isFinite(seconds) || seconds < 0) {
    return 'Unavailable';
  }
  const totalMinutes = Math.floor(seconds / 60);
  const hours = Math.floor(totalMinutes / 60);
  const minutes = totalMinutes % 60;
  return hours > 0 ? `${hours} hr ${minutes} min` : `${minutes} min`;
}

export function DriverTripHistory() {
  const [trips, setTrips] = useState<CompletedTrip[]>([]);
  const [nextOffset, setNextOffset] = useState(0);
  const [hasMoreTrips, setHasMoreTrips] = useState(false);
  const [loadingTrips, setLoadingTrips] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [selectedTrip, setSelectedTrip] = useState<CompletedTrip | null>(null);
  const [locations, setLocations] = useState<TripHistoryLocation[]>([]);
  const [route, setRoute] = useState<Route | null>(null);
  const [loadingReplay, setLoadingReplay] = useState(false);
  const [historyIncomplete, setHistoryIncomplete] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [elapsedMs, setElapsedMs] = useState(0);
  const [playbackSpeed, setPlaybackSpeed] = useState<ReplaySpeed>(1);
  const [playing, setPlaying] = useState(false);
  const tripsRequest = useRef(false);
  const selectionVersion = useRef(0);
  const elapsedRef = useRef(0);
  const mounted = useRef(false);

  const loadTrips = useCallback(async () => {
    setLoadingTrips(true);
    setError(null);
    try {
      const page = await listMyCompletedTrips(TRIP_PAGE_SIZE, 0);
      if (!mounted.current) return;
      setTrips(page);
      setNextOffset(page.length);
      setHasMoreTrips(page.length === TRIP_PAGE_SIZE);
    } catch (loadError) {
      if (mounted.current) setError(userSafeTransportError(loadError));
    } finally {
      if (mounted.current) setLoadingTrips(false);
    }
  }, []);

  useEffect(() => {
    mounted.current = true;
    const timer = setTimeout(() => {
      void loadTrips();
    }, 0);
    return () => {
      clearTimeout(timer);
      mounted.current = false;
      selectionVersion.current += 1;
    };
  }, [loadTrips]);

  const replayDurationMs = useMemo(() => getReplayDuration(locations), [locations]);
  const currentLocationIndex = getReplayLocationIndex(locations, elapsedMs);
  const currentLocation =
    currentLocationIndex >= 0 ? locations[currentLocationIndex] : null;
  const progress = getReplayProgress(elapsedMs, replayDurationMs);

  useEffect(() => {
    if (!playing || replayDurationMs <= 0) return;
    const timer = setInterval(() => {
      const next = advanceReplayTime(
        elapsedRef.current,
        replayDurationMs,
        250 * playbackSpeed,
      );
      elapsedRef.current = next;
      setElapsedMs(next);
      if (next >= replayDurationMs) setPlaying(false);
    }, 250);
    return () => clearInterval(timer);
  }, [playing, playbackSpeed, replayDurationMs]);

  async function loadMoreTrips() {
    if (tripsRequest.current || !hasMoreTrips) return;
    tripsRequest.current = true;
    setLoadingMore(true);
    setError(null);
    try {
      const page = await listMyCompletedTrips(TRIP_PAGE_SIZE, nextOffset);
      if (!mounted.current) return;
      setTrips((current) => [...current, ...page]);
      setNextOffset((current) => current + page.length);
      setHasMoreTrips(page.length === TRIP_PAGE_SIZE);
    } catch (loadError) {
      if (mounted.current) setError(userSafeTransportError(loadError));
    } finally {
      tripsRequest.current = false;
      if (mounted.current) setLoadingMore(false);
    }
  }

  async function selectTrip(trip: CompletedTrip) {
    const version = ++selectionVersion.current;
    setSelectedTrip(trip);
    setLocations([]);
    setRoute(null);
    setHistoryIncomplete(false);
    setLoadingReplay(true);
    setPlaying(false);
    setElapsedMs(0);
    elapsedRef.current = 0;
    setError(null);

    const routeRequest = Promise.resolve({ route: trip.routeSnapshot });
    const historyRequest = (async () => {
      const allLocations: TripHistoryLocation[] = [];
      let offset = 0;
      let afterCapturedAt: number | null = null;
      try {
        while (true) {
          const page = await getMyTripLocationHistoryPage({
            tripId: trip.tripId,
            mode: trip.mode,
            limit: LOCATION_PAGE_SIZE,
            offset,
            afterCapturedAt,
          });
          allLocations.push(...page);
          offset += page.length;
          if (page.length < LOCATION_PAGE_SIZE) break;
          afterCapturedAt = page[page.length - 1].capturedAt;
        }
        return { locations: allLocations, incomplete: false };
      } catch {
        return { locations: allLocations, incomplete: true };
      }
    })();

    const [routeResult, historyResult] = await Promise.all([
      routeRequest,
      historyRequest,
    ]);
    if (version !== selectionVersion.current) return;
    setRoute(routeResult.route);
    setLocations(historyResult.locations);
    setHistoryIncomplete(historyResult.incomplete);
    if (historyResult.incomplete && historyResult.locations.length === 0) {
      setError('Recorded trip locations could not be loaded. Please try again.');
    } else if (historyResult.incomplete) {
      setError('Only part of this trip history loaded; playback may be incomplete.');
    } else if (historyResult.locations.length === 0) {
      setError('No GPS history was recorded for this completed trip.');
    }
    setLoadingReplay(false);
  }

  function startPlayback() {
    if (replayDurationMs <= 0) return;
    if (elapsedRef.current >= replayDurationMs) {
      elapsedRef.current = 0;
      setElapsedMs(0);
    }
    setPlaying(true);
  }

  function pausePlayback() {
    setPlaying(false);
  }

  function restartPlayback() {
    setPlaying(false);
    elapsedRef.current = 0;
    setElapsedMs(0);
  }

  function cyclePlaybackSpeed() {
    setPlaybackSpeed((current) => nextReplaySpeed(current));
  }

  return (
    <>
      <InfoCard
        title="Completed trips"
        subtitle="Your own completed trip records. Historical records are read-only."
      >
        {loadingTrips ? <ActivityIndicator /> : null}
        {!loadingTrips && trips.length === 0 && !error ? (
          <Text style={styles.body}>No completed trips are available.</Text>
        ) : null}
        {trips.map((trip) => (
          <View key={trip.tripId} style={styles.tripRow}>
            <Text style={styles.tripTitle}>
              {trip.busNumber ? `Bus ${trip.busNumber}` : 'Bus unavailable'} •{' '}
              {trip.routeName ?? 'Route unavailable'}
            </Text>
            <Text style={styles.body}>
              {trip.mode === 'simulation' ? 'Simulation' : 'Real GPS'} •{' '}
              {formatTimestamp(trip.startedAt)}
            </Text>
            <Text style={styles.caption}>
              Ended {formatTimestamp(trip.endedAt)} • Duration{' '}
              {formatDuration(trip.durationSeconds)} • {trip.locationCount} recorded locations
            </Text>
            <PrimaryButton
              label={
                selectedTrip?.tripId === trip.tripId
                  ? 'Selected for replay'
                  : 'View trip replay'
              }
              disabled={loadingReplay}
              onPress={() => void selectTrip(trip)}
            />
          </View>
        ))}
        {hasMoreTrips ? (
          <PrimaryButton
            label={loadingMore ? 'Loading...' : 'Load more trips'}
            disabled={loadingMore}
            onPress={() => void loadMoreTrips()}
          />
        ) : null}
        {error && !selectedTrip ? <Text style={styles.error}>{error}</Text> : null}
      </InfoCard>

      {selectedTrip ? (
        <InfoCard
          title="Trip replay"
          subtitle={`${selectedTrip.busNumber ?? 'Bus unavailable'} • ${
            selectedTrip.routeName ?? 'Route unavailable'
          } • ${selectedTrip.direction ?? 'Direction unavailable'}`}
        >
          <StatusBadge
            label={
              selectedTrip.mode === 'simulation'
                ? 'HISTORICAL SIMULATION REPLAY'
                : 'HISTORICAL REAL-GPS REPLAY'
            }
            kind={selectedTrip.mode === 'simulation' ? 'simulation' : 'warning'}
          />
          <Text style={styles.body}>
            Started {formatTimestamp(selectedTrip.startedAt)}
          </Text>
          <Text style={styles.body}>
            Ended {formatTimestamp(selectedTrip.endedAt)} • Journey duration{' '}
            {formatDuration(selectedTrip.durationSeconds)}
          </Text>
          {route ? (
            <>
              <Text style={styles.body}>
                Route details: {route.origin} to {route.destination}
              </Text>
              <Text style={styles.body}>
                Ordered stops:{' '}
                {route.stops.length > 0
                  ? route.stops
                      .map((stop) => `${stop.order}. ${stop.name}`)
                      .join(' > ')
                  : 'Stop list unavailable'}
              </Text>
            </>
          ) : (
            <Text style={styles.caption}>
              Historical route geometry is unavailable; trip and location details remain below.
            </Text>
          )}
          {loadingReplay ? <ActivityIndicator /> : null}
          {historyIncomplete ? (
            <Text style={styles.warning}>
              This replay contains only the historical samples that could be retrieved.
            </Text>
          ) : null}
          {error && selectedTrip ? <Text style={styles.warning}>{error}</Text> : null}
          {!loadingReplay && locations.length === 0 ? (
            <Text style={styles.body}>No recorded GPS history is available to replay.</Text>
          ) : null}
          {currentLocation ? (
            <>
              <SmartTrackMap
                route={route}
                position={{
                  latitude: currentLocation.latitude,
                  longitude: currentLocation.longitude,
                }}
                positionLabel="Historical bus position"
                statusLabel={
                  selectedTrip.mode === 'simulation'
                    ? 'Historical simulation sample'
                    : 'Historical real-GPS sample'
                }
              />
              <Text style={styles.body}>
                Sample {currentLocationIndex + 1} of {locations.length} •{' '}
                {formatTimestamp(currentLocation.capturedAt)}
              </Text>
              <Text style={styles.caption}>
                {currentLocation.latitude.toFixed(6)}, {currentLocation.longitude.toFixed(6)}
                {currentLocation.speedKmh === null
                  ? ' • Speed not recorded'
                  : ` • Recorded speed ${currentLocation.speedKmh.toFixed(1)} km/h`}
              </Text>
              <Text style={styles.caption}>
                Playback progress: {Math.round(progress * 100)}%
              </Text>
              <View style={styles.controls}>
                <PrimaryButton
                  label={playing ? 'Pause' : 'Play'}
                  disabled={replayDurationMs <= 0}
                  onPress={playing ? pausePlayback : startPlayback}
                />
                <PrimaryButton
                  label="Restart"
                  disabled={locations.length === 0}
                  onPress={restartPlayback}
                />
                <PrimaryButton
                  label={`Speed: ${playbackSpeed}x`}
                  disabled={locations.length < 2}
                  onPress={cyclePlaybackSpeed}
                />
              </View>
            </>
          ) : null}
        </InfoCard>
      ) : null}
    </>
  );
}

const styles = StyleSheet.create({
  tripRow: {
    gap: 8,
    borderTopWidth: 1,
    borderTopColor: '#142D4E',
    paddingTop: 12,
  },
  tripTitle: {
    color: '#142D4E',
    fontSize: 15,
    fontWeight: '700',
  },
  body: {
    color: '#142D4E',
    lineHeight: 21,
  },
  caption: {
    color: '#142D4E',
    opacity: 0.75,
    fontSize: 12,
    lineHeight: 18,
  },
  warning: {
    color: '#142D4E',
    fontWeight: '700',
    lineHeight: 20,
  },
  error: {
    color: '#142D4E',
    fontWeight: '700',
  },
  controls: {
    gap: 8,
  },
});
