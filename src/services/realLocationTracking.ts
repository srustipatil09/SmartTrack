import * as Crypto from 'expo-crypto';
import * as Location from 'expo-location';
import * as SecureStore from 'expo-secure-store';
import * as TaskManager from 'expo-task-manager';
import { Platform } from 'react-native';
import type { LocationObject } from 'expo-location';
import type { TrackingFreshnessPolicy } from '../logic/trackingFreshness';
import type { DriverTripState } from './transportContracts';
import {
  decideRealTrackingLifecycle,
  normalizeGpsSample,
  type PersistedRealTripContext,
} from './realTrackingContracts';
import {
  endTrip,
  getStudentTrackingPolicy,
  reconcileDriverState,
  uploadRealTripLocation,
} from './transport';
import { supabaseClient } from './supabase';

export const REAL_LOCATION_TASK_NAME = 'smarttrack-authorized-real-trip-location';

const CONTEXT_KEY = 'smarttrack.active-real-trip.v1';

export class RealTrackingError extends Error {
  readonly code:
    | 'ANDROID_ONLY'
    | 'DEVELOPMENT_BUILD_REQUIRED'
    | 'LOCATION_PERMISSION_REQUIRED'
    | 'BACKGROUND_PERMISSION_REQUIRED'
    | 'LOCATION_SERVICES_DISABLED'
    | 'NO_VALID_CURRENT_LOCATION'
    | 'TRACKING_POLICY_UNAVAILABLE'
    | 'AUTHORIZATION_MISMATCH'
    | 'NO_ACTIVE_REAL_TRIP'
    | 'TRACKING_ALREADY_ENDING'
    | 'TRACKING_START_FAILED';

  constructor(
    code: RealTrackingError['code'],
    message: string,
  ) {
    super(message);
    this.name = 'RealTrackingError';
    this.code = code;
  }
}

let taskProcessing = false;
let taskStartPromise: Promise<void> | null = null;

function isActiveRealTrip(
  state: DriverTripState | null,
): state is DriverTripState & {
  tripId: string;
  tripStatus: 'active';
  mode: 'real';
} {
  return Boolean(
    state?.tripId &&
      state.tripStatus === 'active' &&
      state.reservationStatus === 'in_trip' &&
      state.mode === 'real',
  );
}

function getClient() {
  if (!supabaseClient) {
    throw new RealTrackingError(
      'DEVELOPMENT_BUILD_REQUIRED',
      'SmartTrack is not configured for authenticated location uploads.',
    );
  }
  return supabaseClient;
}

async function readContext(): Promise<PersistedRealTripContext | null> {
  const raw = await SecureStore.getItemAsync(CONTEXT_KEY);
  if (!raw) return null;
  const value: unknown = JSON.parse(raw);
  if (
    typeof value !== 'object' ||
    value === null ||
    !('version' in value) ||
    value.version !== 1 ||
    !('driverUserId' in value) ||
    typeof value.driverUserId !== 'string' ||
    !('tripId' in value) ||
    typeof value.tripId !== 'string' ||
    !('reservationId' in value) ||
    typeof value.reservationId !== 'string' ||
    !('locationUpdateIntervalMs' in value) ||
    typeof value.locationUpdateIntervalMs !== 'number' ||
    !('staleAfterMs' in value) ||
    typeof value.staleAfterMs !== 'number' ||
    !('unavailableAfterMs' in value) ||
    typeof value.unavailableAfterMs !== 'number' ||
    !('trackingEnabled' in value) ||
    typeof value.trackingEnabled !== 'boolean' ||
    !('pendingEnd' in value) ||
    typeof value.pendingEnd !== 'boolean' ||
    !('endRequestId' in value) ||
    !(typeof value.endRequestId === 'string' || value.endRequestId === null) ||
    !('pendingUpload' in value) ||
    !('lastUploadedSample' in value) ||
    !('lastError' in value)
  ) {
    throw new Error('Stored real-trip context is invalid.');
  }
  return value as PersistedRealTripContext;
}

async function writeContext(context: PersistedRealTripContext): Promise<void> {
  await SecureStore.setItemAsync(CONTEXT_KEY, JSON.stringify(context));
}

async function stopNativeLocationTask(): Promise<void> {
  if (
    Platform.OS !== 'android' ||
    !(await TaskManager.isAvailableAsync()) ||
    !TaskManager.isTaskDefined(REAL_LOCATION_TASK_NAME)
  ) {
    return;
  }
  if (await Location.hasStartedLocationUpdatesAsync(REAL_LOCATION_TASK_NAME)) {
    await Location.stopLocationUpdatesAsync(REAL_LOCATION_TASK_NAME);
  }
}

async function stopAndClearContext(): Promise<void> {
  await stopNativeLocationTask();
  await SecureStore.deleteItemAsync(CONTEXT_KEY);
}

function toRawSample(location: LocationObject) {
  return {
    latitude: location.coords.latitude,
    longitude: location.coords.longitude,
    capturedAt: location.timestamp,
    accuracyMeters: location.coords.accuracy,
    speedMetersPerSecond: location.coords.speed,
    mocked: location.mocked,
  };
}

function assertTaskRuntime(): void {
  if (Platform.OS !== 'android') {
    throw new RealTrackingError(
      'ANDROID_ONLY',
      'Real trip location tracking is available only on Android.',
    );
  }
  if (!TaskManager.isTaskDefined(REAL_LOCATION_TASK_NAME)) {
    throw new RealTrackingError(
      'DEVELOPMENT_BUILD_REQUIRED',
      'The background location task is not registered in this app build.',
    );
  }
}

export async function requestRealTrackingPrerequisites(): Promise<TrackingFreshnessPolicy> {
  assertTaskRuntime();
  if (!(await TaskManager.isAvailableAsync())) {
    throw new RealTrackingError(
      'DEVELOPMENT_BUILD_REQUIRED',
      'Background location requires the installed Android development build, not Expo Go.',
    );
  }

  const foreground = await Location.requestForegroundPermissionsAsync();
  if (foreground.status !== 'granted') {
    throw new RealTrackingError(
      'LOCATION_PERMISSION_REQUIRED',
      'Allow location access while using SmartTrack before starting a real trip.',
    );
  }

  const background = await Location.requestBackgroundPermissionsAsync();
  if (background.status !== 'granted') {
    throw new RealTrackingError(
      'BACKGROUND_PERMISSION_REQUIRED',
      'Allow background location in Android settings to continue a real trip while SmartTrack is minimized.',
    );
  }

  if (!(await Location.hasServicesEnabledAsync())) {
    throw new RealTrackingError(
      'LOCATION_SERVICES_DISABLED',
      'Turn on Android location services before starting a real trip.',
    );
  }

  let policy: TrackingFreshnessPolicy;
  try {
    policy = await getStudentTrackingPolicy();
  } catch {
    throw new RealTrackingError(
      'TRACKING_POLICY_UNAVAILABLE',
      'SmartTrack could not load the approved location update policy.',
    );
  }

  let currentLocation: LocationObject;
  try {
    currentLocation = await Location.getCurrentPositionAsync({
      accuracy: Location.Accuracy.High,
    });
  } catch {
    throw new RealTrackingError(
      'NO_VALID_CURRENT_LOCATION',
      'A current GPS position is not available. Check location services and try again.',
    );
  }
  if (
    !normalizeGpsSample(
      toRawSample(currentLocation),
      Date.now(),
      policy.staleAfterMs,
    )
  ) {
    throw new RealTrackingError(
      'NO_VALID_CURRENT_LOCATION',
      'SmartTrack did not receive a valid, recent GPS position.',
    );
  }

  return policy;
}

async function assertExistingLocationPermissions(): Promise<void> {
  const [foreground, background, servicesEnabled] = await Promise.all([
    Location.getForegroundPermissionsAsync(),
    Location.getBackgroundPermissionsAsync(),
    Location.hasServicesEnabledAsync(),
  ]);
  if (foreground.status !== 'granted') {
    throw new RealTrackingError(
      'LOCATION_PERMISSION_REQUIRED',
      'Foreground location permission is no longer available.',
    );
  }
  if (background.status !== 'granted') {
    throw new RealTrackingError(
      'BACKGROUND_PERMISSION_REQUIRED',
      'Background location permission is no longer available.',
    );
  }
  if (!servicesEnabled) {
    throw new RealTrackingError(
      'LOCATION_SERVICES_DISABLED',
      'Android location services are turned off.',
    );
  }
}

async function assertOwnedServerTrip(
  userId: string,
  expected: DriverTripState,
): Promise<void> {
  const client = getClient();
  const { data: sessionResult, error: sessionError } =
    await client.auth.getSession();
  if (
    sessionError ||
    !sessionResult.session ||
    sessionResult.session.user.id !== userId
  ) {
    throw new RealTrackingError(
      'AUTHORIZATION_MISMATCH',
      'The signed-in Driver session does not match the active trip.',
    );
  }
  const serverState = await reconcileDriverState();
  if (
    !isActiveRealTrip(serverState) ||
    serverState.tripId !== expected.tripId ||
    serverState.reservationId !== expected.reservationId
  ) {
    throw new RealTrackingError(
      'NO_ACTIVE_REAL_TRIP',
      'The server no longer confirms this active real trip.',
    );
  }
}

function initialContext(
  userId: string,
  state: DriverTripState & {
    tripId: string;
    tripStatus: 'active';
    mode: 'real';
  },
  policy: TrackingFreshnessPolicy,
): PersistedRealTripContext {
  return {
    version: 1,
    driverUserId: userId,
    tripId: state.tripId,
    reservationId: state.reservationId,
    locationUpdateIntervalMs: policy.locationUpdateIntervalMs,
    staleAfterMs: policy.staleAfterMs,
    unavailableAfterMs: policy.unavailableAfterMs,
    trackingEnabled: true,
    pendingEnd: false,
    endRequestId: null,
    pendingUpload: null,
    lastUploadedSample: null,
    lastError: null,
  };
}

async function startNativeLocationTask(
  context: PersistedRealTripContext,
  policy: TrackingFreshnessPolicy,
): Promise<void> {
  assertTaskRuntime();
  if (!(await TaskManager.isAvailableAsync())) {
    throw new RealTrackingError(
      'DEVELOPMENT_BUILD_REQUIRED',
      'Background location is unavailable in this runtime. Install the Android development build.',
    );
  }
  await assertExistingLocationPermissions();

  const currentContext = await readContext();
  const sameTrip =
    currentContext?.driverUserId === context.driverUserId &&
    currentContext.tripId === context.tripId &&
    currentContext.reservationId === context.reservationId;

  if (await Location.hasStartedLocationUpdatesAsync(REAL_LOCATION_TASK_NAME)) {
    if (sameTrip && currentContext.trackingEnabled && !currentContext.pendingEnd) {
      return;
    }
    await Location.stopLocationUpdatesAsync(REAL_LOCATION_TASK_NAME);
  }

  const nextContext: PersistedRealTripContext = sameTrip && currentContext
    ? {
        ...currentContext,
        locationUpdateIntervalMs: policy.locationUpdateIntervalMs,
        staleAfterMs: policy.staleAfterMs,
        unavailableAfterMs: policy.unavailableAfterMs,
        trackingEnabled: true,
        pendingEnd: false,
        endRequestId: null,
        lastError: null,
      }
    : context;
  await writeContext(nextContext);

  try {
    await Location.startLocationUpdatesAsync(REAL_LOCATION_TASK_NAME, {
      accuracy: Location.Accuracy.High,
      timeInterval: policy.locationUpdateIntervalMs,
      distanceInterval: 0,
      foregroundService: {
        notificationTitle: 'SmartTrack real trip is active',
        notificationBody: 'Location is shared with permitted students until the trip ends.',
        notificationColor: '#142D4E',
        killServiceOnDestroy: true,
      },
    });
  } catch {
    await stopNativeLocationTask();
    await writeContext({
      ...nextContext,
      trackingEnabled: false,
      lastError: 'tracking_start_failed',
    });
    throw new RealTrackingError(
      'TRACKING_START_FAILED',
      'The server trip is active, but Android could not start background GPS. Use Retry GPS tracking; do not start a second trip.',
    );
  }
}

export async function startOrResumeRealLocationTracking(input: {
  userId: string;
  tripState: DriverTripState;
  policy: TrackingFreshnessPolicy;
}): Promise<void> {
  const tripState = input.tripState;
  if (!isActiveRealTrip(tripState)) {
    throw new RealTrackingError(
      'NO_ACTIVE_REAL_TRIP',
      'Tracking requires a server-confirmed active real trip.',
    );
  }
  const activeTrip = tripState;
  if (taskStartPromise) return taskStartPromise;
  taskStartPromise = (async () => {
    await assertOwnedServerTrip(input.userId, activeTrip);
    const context = initialContext(
      input.userId,
      activeTrip,
      input.policy,
    );
    await startNativeLocationTask(context, input.policy);
  })();
  try {
    await taskStartPromise;
  } finally {
    taskStartPromise = null;
  }
}

export async function synchronizeLocalRealTracking(input: {
  userId: string;
  serverTrip: DriverTripState | null;
}): Promise<{
  context: PersistedRealTripContext | null;
  taskRegistered: boolean;
}> {
  const context = await readContext();
  const decision = decideRealTrackingLifecycle({
    userId: input.userId,
    context,
    serverTrip: input.serverTrip,
  });

  if (decision === 'clear-context') {
    await stopAndClearContext();
    return { context: null, taskRegistered: false };
  }
  if (decision === 'inactive') {
    return { context: null, taskRegistered: false };
  }
  if (!context) {
    return { context: null, taskRegistered: false };
  }
  if (decision === 'pending-end' || decision === 'resume-tracking') {
    if (await Location.hasStartedLocationUpdatesAsync(REAL_LOCATION_TASK_NAME)) {
      await Location.stopLocationUpdatesAsync(REAL_LOCATION_TASK_NAME);
    }
    if (context.trackingEnabled) {
      const stoppedContext = { ...context, trackingEnabled: false };
      await writeContext(stoppedContext);
      return { context: stoppedContext, taskRegistered: false };
    }
  }
  const taskRegistered = await Location.hasStartedLocationUpdatesAsync(
    REAL_LOCATION_TASK_NAME,
  );
  if (decision === 'tracking-enabled' && !taskRegistered) {
    const stoppedContext = { ...context, trackingEnabled: false };
    await writeContext(stoppedContext);
    return { context: stoppedContext, taskRegistered: false };
  }
  if (taskRegistered) {
    const [foreground, background, servicesEnabled] = await Promise.all([
      Location.getForegroundPermissionsAsync(),
      Location.getBackgroundPermissionsAsync(),
      Location.hasServicesEnabledAsync(),
    ]);
    if (
      foreground.status !== 'granted' ||
      background.status !== 'granted' ||
      !servicesEnabled
    ) {
      await stopNativeLocationTask();
      const stoppedContext = {
        ...context,
        trackingEnabled: false,
        lastError: 'location_unavailable' as const,
      };
      await writeContext(stoppedContext);
      return { context: stoppedContext, taskRegistered: false };
    }
  }
  return {
    context,
    taskRegistered,
  };
}

async function stopForPendingEnd(
  userId: string,
  state: DriverTripState,
): Promise<string> {
  if (!isActiveRealTrip(state)) {
    throw new RealTrackingError(
      'NO_ACTIVE_REAL_TRIP',
      'The server does not report an active real trip.',
    );
  }
  let context = await readContext();
  const matching =
    context?.driverUserId === userId &&
    context.tripId === state.tripId &&
    context.reservationId === state.reservationId;
  if (!matching) {
    await stopNativeLocationTask();
    const policy = await getStudentTrackingPolicy();
    context = initialContext(userId, state, policy);
  }
  if (!context) {
    throw new Error('Unable to prepare trip completion state.');
  }
  const endRequestId = context.endRequestId ?? Crypto.randomUUID();
  await writeContext({
    ...context,
    trackingEnabled: false,
    pendingEnd: true,
    endRequestId,
  });
  await stopNativeLocationTask();
  return endRequestId;
}

export async function completeRealTrip(
  userId: string,
  state: DriverTripState,
): Promise<void> {
  const requestId = await stopForPendingEnd(userId, state);
  if (!state.tripId) {
    throw new RealTrackingError(
      'NO_ACTIVE_REAL_TRIP',
      'The server trip identifier is unavailable.',
    );
  }
  await endTrip(state.tripId, requestId);
  await stopAndClearContext();
}

export async function stopAndClearRealTracking(): Promise<void> {
  await stopAndClearContext();
}

function isAuthorizationFailure(error: unknown): boolean {
  const message =
    typeof error === 'object' && error !== null && 'message' in error
      ? String(error.message).toUpperCase()
      : '';
  return (
    message.includes('UNAUTHENTICATED') ||
    message.includes('ACCOUNT_DISABLED') ||
    message.includes('NOT_DRIVER') ||
    message.includes('NOT_OWNER') ||
    message.includes('TRIP_NOT_ACTIVE') ||
    message.includes('JWT EXPIRED') ||
    message.includes('401')
  );
}

function isRejectedSample(error: unknown): boolean {
  const message =
    typeof error === 'object' && error !== null && 'message' in error
      ? String(error.message).toUpperCase()
      : '';
  return (
    message.includes('STALE_LOCATION') ||
    message.includes('OUT_OF_ORDER_LOCATION') ||
    message.includes('INVALID_LOCATION') ||
    message.includes('INVALID_TIMESTAMP')
  );
}

async function uploadPendingSample(
  context: PersistedRealTripContext,
): Promise<PersistedRealTripContext> {
  const pending = context.pendingUpload;
  if (!pending) return context;
  await uploadRealTripLocation(
    context.tripId,
    pending.sample,
    pending.clientUpdateId,
  );
  const updated: PersistedRealTripContext = {
    ...context,
    pendingUpload: null,
    lastUploadedSample: pending.sample,
    lastError: null,
  };
  await writeContext(updated);
  return updated;
}

export async function handleRealLocationTask(
  locations: LocationObject[],
  taskError: { message: string } | null,
): Promise<void> {
  if (taskProcessing) return;
  taskProcessing = true;
  try {
    let context = await readContext();
    if (!context) {
      await stopNativeLocationTask();
      return;
    }
    if (taskError) {
      const [foreground, background, servicesEnabled] = await Promise.all([
        Location.getForegroundPermissionsAsync(),
        Location.getBackgroundPermissionsAsync(),
        Location.hasServicesEnabledAsync(),
      ]);
      if (
        foreground.status !== 'granted' ||
        background.status !== 'granted' ||
        !servicesEnabled
      ) {
        await stopNativeLocationTask();
        await writeContext({
          ...context,
          trackingEnabled: false,
          lastError: 'location_unavailable',
        });
      } else {
        await writeContext({ ...context, lastError: 'location_unavailable' });
      }
      return;
    }
    if (!context.trackingEnabled || context.pendingEnd) {
      await stopNativeLocationTask();
      return;
    }

    const client = getClient();
    const { data: sessionResult, error: sessionError } =
      await client.auth.getSession();
    let session = sessionResult.session;
    if (sessionError) {
      await stopNativeLocationTask();
      await writeContext({
        ...context,
        trackingEnabled: false,
        lastError: 'network',
      });
      return;
    }
    if (!session || session.user.id !== context.driverUserId) {
      await stopAndClearContext();
      return;
    }
    if (session.expires_at && session.expires_at * 1_000 <= Date.now() + 30_000) {
      const { data: refreshed, error: refreshError } =
        await client.auth.refreshSession();
      session = refreshed.session;
      if (refreshError) {
        if (isAuthorizationFailure(refreshError)) {
          await stopAndClearContext();
        } else {
          await stopNativeLocationTask();
          await writeContext({
            ...context,
            trackingEnabled: false,
            lastError: 'network',
          });
        }
        return;
      }
      if (!session || session.user.id !== context.driverUserId) {
        await stopAndClearContext();
        return;
      }
    }

    const latestLocation = locations[locations.length - 1];
    const latestSample = latestLocation
      ? normalizeGpsSample(toRawSample(latestLocation), Date.now(), context.staleAfterMs)
      : null;

    if (context.pendingUpload) {
      const pendingAge = Date.now() - context.pendingUpload.sample.capturedAt;
      if (pendingAge >= context.staleAfterMs) {
        context = {
          ...context,
          pendingUpload: null,
          lastError: 'stale_sample',
        };
        await writeContext(context);
      } else {
        try {
          await uploadPendingSample(context);
        } catch (error) {
          if (isAuthorizationFailure(error)) {
            await stopAndClearContext();
          } else if (isRejectedSample(error)) {
            await writeContext({
              ...context,
              pendingUpload: null,
              lastError: 'stale_sample',
            });
          } else {
            await writeContext({ ...context, lastError: 'network' });
          }
          return;
        }
        return;
      }
    }

    if (!latestLocation || !latestSample) {
      await writeContext({ ...context, lastError: 'invalid_sample' });
      return;
    }
    if (
      context.lastUploadedSample &&
      latestSample.capturedAt <= context.lastUploadedSample.capturedAt
    ) {
      return;
    }

    const pending = {
      clientUpdateId: Crypto.randomUUID(),
      sample: latestSample,
    };
    context = { ...context, pendingUpload: pending, lastError: null };
    await writeContext(context);
    try {
      await uploadPendingSample(context);
    } catch (error) {
      if (isAuthorizationFailure(error)) {
        await stopAndClearContext();
      } else if (isRejectedSample(error)) {
        await writeContext({
          ...context,
          pendingUpload: null,
          lastError: 'stale_sample',
        });
      } else {
        await writeContext({ ...context, lastError: 'network' });
      }
    }
  } finally {
    taskProcessing = false;
  }
}
