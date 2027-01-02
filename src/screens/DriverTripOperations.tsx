
import { useCallback, useEffect, useRef, useState } from 'react';
import { ActivityIndicator, Alert, Text } from 'react-native';
import * as Crypto from 'expo-crypto';

import { InfoCard } from '../components/InfoCard';
import { PrimaryButton } from '../components/PrimaryButton';
import type { Route } from '../models/smartTrack';
import { SmartTrackMap } from '../components/SmartTrackMap';
import { getStudentTrackingDisplayState } from '../logic/trackingFreshness';
import type { PersistedRealTripContext } from '../services/realTrackingContracts';
import type { TrackingFreshnessPolicy } from '../logic/trackingFreshness';

import {
  listPermittedBuses,
  getRouteDetails,
  reconcileDriverState,
  reserveBus,
  cancelReservation,
  startSimulationTrip,
  startRealTrip,
  uploadSimulationLocation,
  endTrip,
  userSafeTransportError,
  type PermittedBus,
  type DriverTripState,
} from '../services/transport';
import {
  completeRealTrip,
  requestRealTrackingPrerequisites,
  startOrResumeRealLocationTracking,
  synchronizeLocalRealTracking,
} from '../services/realLocationTracking';

type Props = {
  userId: string;
};

export function DriverTripOperations({ userId }: Props) {
  const [buses, setBuses] = useState<PermittedBus[]>([]);
  const [selectedBus, setSelectedBus] =
    useState<PermittedBus | null>(null);

  const [route, setRoute] = useState<Route | null>(null);
  const [tripState, setTripState] =
    useState<DriverTripState | null>(null);

  const [busy, setBusy] = useState(false);
  const [ready, setReady] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [pointIndex, setPointIndex] = useState(0);
  const [realTracking, setRealTracking] = useState<{
    context: PersistedRealTripContext | null;
    taskRegistered: boolean;
  }>({ context: null, taskRegistered: false });
  const [freshnessNow, setFreshnessNow] = useState(0);

  const operationLock = useRef(false);

  const synchronize = useCallback(async () => {
    setReady(false);

    const current = await reconcileDriverState();
    setTripState(current);

    const tracking = await synchronizeLocalRealTracking({
      userId,
      serverTrip: current,
    });
    setRealTracking(tracking);

    const availableBuses = await listPermittedBuses();
    setBuses(availableBuses);

    if (current) {
      setSelectedBus(null);
      setRoute(await getRouteDetails(current.routeId));
    } else {
      setSelectedBus(null);
      setRoute(null);
      setPointIndex(0);
    }

    setReady(true);
  }, [userId]);

  useEffect(() => {
    if (tripState?.mode !== 'real' || tripState.tripStatus !== 'active') {
      return;
    }
    const timer = setInterval(
      () => setFreshnessNow(Date.now()),
      1_000,
    );
    return () => clearInterval(timer);
  }, [tripState?.mode, tripState?.tripStatus]);

  const refresh = useCallback(async () => {
    if (operationLock.current) return;

    operationLock.current = true;
    setBusy(true);
    setError(null);

    try {
      await synchronize();
    } catch (err) {
      setError(userSafeTransportError(err));
    } finally {
      operationLock.current = false;
      setBusy(false);
    }
  }, [synchronize]);

  useEffect(() => {
  const timer = setTimeout(() => {
    void refresh();
  }, 0);

  return () => clearTimeout(timer);
}, [refresh]);

  async function selectBus(bus: PermittedBus) {
    if (operationLock.current || !ready || tripState) return;

    operationLock.current = true;
    setBusy(true);
    setError(null);
    setMessage(null);
    setSelectedBus(null);
    setRoute(null);

    try {
      const details = await getRouteDetails(bus.routeId);
      setSelectedBus(bus);
      setRoute(details);
    } catch (err) {
      setError(userSafeTransportError(err));
    } finally {
      operationLock.current = false;
      setBusy(false);
    }
  }

  async function performOperation(
    operation: () => Promise<void>,
    successMessage: string,
  ) {
    if (operationLock.current || !ready) return;

    operationLock.current = true;
    setBusy(true);
    setError(null);
    setMessage(null);
    setReady(false);

    try {
      await operation();
      await synchronize();
      setMessage(successMessage);
    } catch (err) {
      setError(userSafeTransportError(err));

      try {
        await synchronize();
      } catch {
        setReady(false);
      }
    } finally {
      operationLock.current = false;
      setBusy(false);
    }
  }

  function reserveSelectedBus() {
    if (!selectedBus || tripState) return;

    const busId = selectedBus.busId;

    void performOperation(
      () => reserveBus(busId, Crypto.randomUUID()),
      'Bus reservation confirmed.',
    );
  }

  function cancelCurrentReservation() {
    if (!tripState || tripState.reservationStatus !== 'reserved') {
      return;
    }

    const reservationId = tripState.reservationId;

    Alert.alert(
      'Cancel reservation?',
      'The bus will become available to other drivers.',
      [
        { text: 'Keep reservation', style: 'cancel' },
        {
          text: 'Cancel reservation',
          style: 'destructive',
          onPress: () => {
            void performOperation(
              () => cancelReservation(
                reservationId,
                Crypto.randomUUID(),
              ),
              'Reservation cancelled.',
            );
          },
        },
      ],
    );
  }

  function startTrip() {
    if (!tripState || tripState.reservationStatus !== 'reserved') {
      return;
    }

    const reservationId = tripState.reservationId;

    setPointIndex(0);

    void performOperation(
      () => startSimulationTrip(
        reservationId,
        Crypto.randomUUID(),
      ),
      'Simulation trip started.',
    );
  }

  function startRealGpsTrip() {
    if (!tripState || tripState.reservationStatus !== 'reserved') return;
    const reservationId = tripState.reservationId;

    void performOperation(async () => {
      const policy = await requestRealTrackingPrerequisites();
      await startRealTrip(reservationId, Crypto.randomUUID());
      const current = await reconcileDriverState();
      if (
        !current ||
        current.tripStatus !== 'active' ||
        current.mode !== 'real'
      ) {
        throw new Error(
          'The server did not confirm the real trip. Refresh server state before retrying.',
        );
      }
      await startOrResumeRealLocationTracking({
        userId,
        tripState: current,
        policy,
      });
    }, 'Real trip and Android GPS tracking started.');
  }

  function retryRealGpsTracking() {
    if (
      !tripState ||
      tripState.tripStatus !== 'active' ||
      tripState.mode !== 'real'
    ) return;

    void performOperation(async () => {
      const policy = await requestRealTrackingPrerequisites();
      await startOrResumeRealLocationTracking({
        userId,
        tripState,
        policy,
      });
    }, 'Android GPS tracking resumed.');
  }

  async function sendNextPosition() {
    if (
      operationLock.current ||
      !ready ||
      !tripState?.tripId ||
      tripState.mode !== 'simulation' ||
      !route ||
      pointIndex >= route.geometry.length
    ) {
      return;
    }

    operationLock.current = true;
    setBusy(true);
    setError(null);
    setMessage(null);

    try {
      await uploadSimulationLocation(
        tripState.tripId,
        route.geometry[pointIndex],
        Crypto.randomUUID(),
      );

      setPointIndex((previous) => previous + 1);
      setMessage(
        `Simulated position ${pointIndex + 1} uploaded successfully.`,
      );
    } catch (err) {
      setError(userSafeTransportError(err));

      try {
        await synchronize();
      } catch {
        setReady(false);
      }
    } finally {
      operationLock.current = false;
      setBusy(false);
    }
  }

  function completeTrip() {
    if (!tripState?.tripId) return;

    const currentTrip = tripState;

    Alert.alert(
      'End trip?',
      currentTrip.mode === 'real'
        ? 'GPS collection will stop. The bus is released only after the server confirms trip completion.'
        : 'The trip will be completed and the bus released.',
      [
        { text: 'Continue trip', style: 'cancel' },
        {
          text: realTracking.context?.pendingEnd ? 'Retry completion' : 'End trip',
          style: 'destructive',
          onPress: () => {
            void performOperation(
              () =>
                currentTrip.mode === 'real'
                  ? completeRealTrip(userId, currentTrip)
                  : endTrip(currentTrip.tripId!, Crypto.randomUUID()),
              'Trip completed. Bus released.',
            );
          },
        },
      ],
    );
  }

  return (
    <>
      <InfoCard
        title="Driver trip operations"
        subtitle="Development trips"
      >
        <Text>
          Simulation uploads stored route coordinates. Real mode requires
          Android location permissions, enabled location services, and a
          current GPS fix. Background updates cannot be guaranteed after a
          force-stop or device reboot.
        </Text>

        <PrimaryButton
          label="Refresh server state"
          disabled={busy}
          onPress={() => void refresh()}
        />

        {busy ? <ActivityIndicator /> : null}
      </InfoCard>

      {error ? (
        <InfoCard title="Operation error">
          <Text>{error}</Text>
        </InfoCard>
      ) : null}

      {message ? (
        <InfoCard title="Server confirmation">
          <Text>{message}</Text>
        </InfoCard>
      ) : null}

      {!ready && !busy ? (
        <InfoCard title="Server state unavailable">
          <Text>
            Refresh server state before performing another operation.
          </Text>
        </InfoCard>
      ) : null}

      {ready && !tripState ? (
        <>
          {buses.length === 0 ? (
            <InfoCard title="No buses configured" />
          ) : null}

          {buses.map((bus) => (
            <InfoCard
              key={bus.busId}
              title={bus.busNumber}
              subtitle={bus.routeName}
            >
              <Text>
                {bus.origin} - {bus.destination}
              </Text>

              <Text>
                {bus.available ? 'Available' : 'Unavailable'}
              </Text>

              <PrimaryButton
                label={
                  selectedBus?.busId === bus.busId
                    ? 'Selected'
                    : 'Select bus'
                }
                disabled={busy || !bus.available}
                onPress={() => void selectBus(bus)}
              />
            </InfoCard>
          ))}
        </>
      ) : null}

      {route ? (
        <InfoCard
          title={route.name}
          subtitle="Assigned route and stops"
        >
          <Text>
            {route.origin} - {route.destination}
          </Text>

          <Text>Direction: {route.direction}</Text>
          <SmartTrackMap
            route={route}
            position={null}
            positionLabel={null}
            statusLabel="Route and ordered stops"
          />

          {route.stops.map((stop) => (
            <Text key={stop.id}>
              {stop.order}. {stop.name}
            </Text>
          ))}

          {ready && selectedBus && !tripState ? (
            <PrimaryButton
              label={`Reserve ${selectedBus.busNumber}`}
              disabled={busy}
              onPress={reserveSelectedBus}
            />
          ) : null}
        </InfoCard>
      ) : null}

      {ready && tripState ? (
        <InfoCard title={`Assigned bus: ${tripState.busNumber}`}>
          <Text>
            Reservation: {tripState.reservationStatus}
          </Text>

          {tripState.reservationStatus === 'reserved' ? (
            <>
              <PrimaryButton
                label="Start simulation trip"
                disabled={busy}
                onPress={startTrip}
              />

              <PrimaryButton
                label="Start real GPS trip"
                disabled={busy}
                onPress={startRealGpsTrip}
              />

              <PrimaryButton
                label="Cancel reservation"
                disabled={busy}
                onPress={cancelCurrentReservation}
              />
            </>
          ) : null}

          {tripState.tripStatus === 'active' ? (
            <>
              <Text>Trip status: Active</Text>
              <Text>Mode: {tripState.mode}</Text>

              {tripState.mode === 'simulation' && route ? (
                <>
                  <Text>Location source: SIMULATION</Text>
                  <Text>
                    Positions uploaded this session: {pointIndex}
                    {' / '}
                    {route.geometry.length}
                  </Text>

                  <PrimaryButton
                    label={
                      pointIndex >= route.geometry.length
                        ? 'All route positions uploaded'
                        : 'Upload next simulated position'
                    }
                    disabled={
                      busy ||
                      pointIndex >= route.geometry.length
                    }
                    onPress={() => void sendNextPosition()}
                  />
                </>
              ) : null}

              {tripState.mode === 'real' ? (
                <>
                  <Text>
                    {realTracking.taskRegistered &&
                    realTracking.context?.trackingEnabled
                      ? getStudentTrackingDisplayState({
                          hasProjection: true,
                          tripActive: true,
                          capturedAt:
                            realTracking.context.lastUploadedSample?.capturedAt ??
                            null,
                          now: freshnessNow,
                          policy: realTracking.context
                            ? ({
                                locationUpdateIntervalMs:
                                  realTracking.context.locationUpdateIntervalMs,
                                staleAfterMs: realTracking.context.staleAfterMs,
                                unavailableAfterMs:
                                  realTracking.context.unavailableAfterMs,
                              } satisfies TrackingFreshnessPolicy)
                            : null,
                        }).label
                      : realTracking.context?.pendingEnd
                        ? 'Trip completion pending server acknowledgment'
                        : 'GPS tracking is not active'}
                  </Text>
                  {realTracking.context?.lastUploadedSample ? (
                    <Text>
                      Last GPS upload:{' '}
                      {new Date(
                        realTracking.context.lastUploadedSample.capturedAt,
                      ).toLocaleTimeString()}
                    </Text>
                  ) : null}
                  {realTracking.context?.lastError ? (
                    <Text>
                      Tracking issue: {realTracking.context.lastError.replace(/_/g, ' ')}
                    </Text>
                  ) : null}
                  <SmartTrackMap
                    route={route}
                    position={
                      realTracking.context?.lastUploadedSample
                        ? {
                            latitude:
                              realTracking.context.lastUploadedSample.latitude,
                            longitude:
                              realTracking.context.lastUploadedSample.longitude,
                          }
                        : null
                    }
                    positionLabel="Last GPS-reported bus location"
                    statusLabel={
                      realTracking.taskRegistered
                        ? 'Real GPS • current sample status shown above'
                        : 'Real GPS tracking unavailable'
                    }
                  />
                  {!realTracking.context?.pendingEnd ? (
                    <PrimaryButton
                      label={
                        realTracking.taskRegistered
                          ? 'Refresh GPS status'
                          : 'Retry / resume GPS tracking'
                      }
                      disabled={busy}
                      onPress={retryRealGpsTracking}
                    />
                  ) : null}
                </>
              ) : null}

              {tripState.mode === 'simulation' && route ? (
                <SmartTrackMap
                  route={route}
                  position={
                    pointIndex > 0
                      ? route.geometry[pointIndex - 1] ?? null
                      : null
                  }
                  positionLabel="Simulated bus position"
                  statusLabel="SIMULATION • route coordinate, not live GPS"
                />
              ) : null}

              <PrimaryButton
                label={
                  realTracking.context?.pendingEnd
                    ? 'Retry trip completion'
                    : 'End trip'
                }
                disabled={busy}
                onPress={completeTrip}
              />
            </>
          ) : null}
        </InfoCard>
      ) : null}
    </>
  );
}
