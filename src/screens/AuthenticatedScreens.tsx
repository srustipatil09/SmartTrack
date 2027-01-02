
import { useCallback, useEffect, useState } from 'react';
import { ActivityIndicator, Text } from 'react-native';
import { AppScaffold } from '../components/AppScaffold';
import { InfoCard } from '../components/InfoCard';
import { PrimaryButton } from '../components/PrimaryButton';
import { DriverTripOperations } from './DriverTripOperations';
import { DriverTripHistory } from './DriverTripHistory';
import { StudentLiveTracking } from './StudentLiveTracking';
import type { AuthorizationProfile } from '../services/authorization';
import {
  listPermittedBuses,
  userSafeTransportError,
  type PermittedBus,
} from '../services/transport';

type Props = {
  profile: AuthorizationProfile;
  email: string;
  onSignOut: () => Promise<void>;
};

export function AuthenticatedScreens({
  profile,
  email,
  onSignOut,
}: Props) {
  if (profile.role === 'student') {
    return (
      <StudentLiveTracking
        email={email}
        onSignOut={onSignOut}
      />
    );
  }

  return (
    <AuthenticatedDriverScreens
      profile={profile}
      email={email}
      onSignOut={onSignOut}
    />
  );
}

function AuthenticatedDriverScreens({
  profile,
  email,
  onSignOut,
}: Props) {
  const [tab, setTab] = useState('home');
  const [buses, setBuses] = useState<PermittedBus[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [signingOut, setSigningOut] = useState(false);

  const loadBuses = useCallback(async () => {
    setLoading(true);
    setError(null);

    try {
      const result = await listPermittedBuses();
      setBuses(result);
    } catch (err) {
      setError(userSafeTransportError(err));
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    listPermittedBuses()
      .then((result) => {
        if (active) setBuses(result);
      })
      .catch((err: unknown) => {
        if (active) setError(userSafeTransportError(err));
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, []);

  async function signOut() {
    setSigningOut(true);
    setError(null);

    try {
      await onSignOut();
    } catch {
      setError('Sign out failed. Please try again.');
    } finally {
      setSigningOut(false);
    }
  }

  return (
    <AppScaffold
      title={
        profile.role === 'driver'
          ? 'Driver Dashboard'
          : 'Student Dashboard'
      }
      subtitle="College bus transportation"
      footerLabel="SmartTrack development environment. GPS tracking is not enabled yet."
      tabs={[
        { id: 'buses', label: 'Buses' },
        ...(profile.role === 'driver'
          ? [
              { id: 'trips', label: 'Trips' },
              { id: 'history', label: 'History' },
            ]
          : []),
        { id: 'profile', label: 'Profile' },
      ]}
      activeTab={tab}
      onSelectTab={setTab}
    >
      {error ? (
        <InfoCard title="Something went wrong">
          <Text>{error}</Text>
        </InfoCard>
      ) : null}
      {tab === 'trips' && profile.role === 'driver' ? (
        <DriverTripOperations userId={profile.profile_id} />
      ) : null}
      {tab === 'history' && profile.role === 'driver' ? (
        <DriverTripHistory />
      ) : null}
      {tab === 'home' ? (
        <>
          <InfoCard title="Welcome to SmartTrack">
            <Text>Signed in as {profile.role}</Text>
            <Text>Account verified</Text>
            <Text>Connected to SmartTrack backend</Text>
          </InfoCard>

          <InfoCard title="Transportation">
            <Text>
              {loading
                ? 'Loading buses...'
                : `${buses.length} buses found`}
            </Text>
            <PrimaryButton
              label="View buses"
              onPress={() => setTab('buses')}
            />
          </InfoCard>
        </>
      ) : null}

      {tab === 'buses' ? (
        <>
          <PrimaryButton
            label="Refresh buses"
            disabled={loading}
            onPress={() => void loadBuses()}
          />

          {loading ? <ActivityIndicator /> : null}

          {!loading && !error && buses.length === 0 ? (
            <InfoCard
              title="No buses available"
              subtitle="No permitted buses have been configured yet."
            />
          ) : null}

          {buses.map((bus) => (
            <InfoCard
              key={bus.busId}
              title={`Bus ${bus.busNumber}`}
              subtitle={bus.routeName}
            >
              <Text>
                {bus.origin} - {bus.destination}
              </Text>
              <Text>Direction: {bus.direction}</Text>
              <Text>
                {bus.available
                  ? 'Available'
                  : 'Currently unavailable'}
              </Text>
            </InfoCard>
          ))}
        </>
      ) : null}

      {tab === 'profile' ? (
        <InfoCard title="Account">
          <Text>Email: {email}</Text>
          <Text>Role: {profile.role}</Text>
          <Text>
            Status: {profile.enabled ? 'Active' : 'Disabled'}
          </Text>
          <Text>
            Email verified: {profile.email_verified ? 'Yes' : 'No'}
          </Text>
          <PrimaryButton
            label={signingOut ? 'Signing out...' : 'Sign out'}
            disabled={signingOut}
            onPress={() => void signOut()}
          />
        </InfoCard>
      ) : null}
    </AppScaffold>
  );
}
