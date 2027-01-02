
import { useEffect, useState } from 'react';
import {
  ActivityIndicator,
  View,
  Text,
} from 'react-native';
import type { Session } from '@supabase/supabase-js';

import {
  LoginScreen,
  type DemoRole,
} from './src/screens/LoginScreen';

import { DriverScreens } from './src/screens/DriverScreens';
import { StudentScreens } from './src/screens/StudentScreens';
import { AuthenticatedScreens } from './src/screens/AuthenticatedScreens';

import {
  supabaseClient,
  supabaseConfigurationError,
  startSupabaseAutoRefresh,
} from './src/services/supabase';

import {
  resolveMyAuthorization,
  type AuthorizationProfile,
} from './src/services/authorization';
import { reconcileDriverState } from './src/services/transport';
import { stopAndClearRealTracking } from './src/services/realLocationTracking';

export default function App() {
  const [demoRole, setDemoRole] = useState<DemoRole | null>(null);
  const [session, setSession] = useState<Session | null>(null);
  const [profile, setProfile] =
    useState<AuthorizationProfile | null>(null);

  const [initializing, setInitializing] = useState(true);
  const [authorizing, setAuthorizing] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(
    supabaseConfigurationError,
  );

  useEffect(() => {
    const client = supabaseClient;

    if (!client) {
      setInitializing(false);
      return;
    }

    let active = true;
    const stopAutoRefresh = startSupabaseAutoRefresh();

    const { data: listener } =
      client.auth.onAuthStateChange((event, nextSession) => {
        if (!active) return;
        setSession(nextSession);
        setInitializing(false);
        if (!nextSession) {
          if (event !== 'INITIAL_SESSION') {
            setError(
              'Your session ended and local GPS was stopped. Sign in again to reconcile any active trip with the server.',
            );
          }
          void stopAndClearRealTracking().catch(() => {
            if (active) {
              setError('SmartTrack could not safely stop local GPS tracking.');
            }
          });
        }
      });

    return () => {
      active = false;
      listener.subscription.unsubscribe();
      stopAutoRefresh();
      client.auth.stopAutoRefresh();
    };
  }, []);

  const userId = session?.user.id;

  useEffect(() => {
    const client = supabaseClient;
    let active = true;

    setProfile(null);

    if (!client || !userId) {
      setAuthorizing(false);
      return;
    }

    setAuthorizing(true);

    async function authorize() {
      if (!client) return;

      try {
        const result = await resolveMyAuthorization(client);

        if (!active) return;

        if (result.status !== 'ready') {
          const messages = {
            missing_profile: 'Your account has not been provisioned.',
            disabled: 'Your account is disabled.',
            email_unverified: 'Please verify your email.',
            college_verification_pending:
              'Your student account is not yet verified.',
          };

          setError(messages[result.status]);

          const { error: signOutError } =
            await client.auth.signOut({ scope: 'local' });

          if (signOutError && active) {
            setError('Account access denied. Please restart the app.');
          }
          return;
        }

        if (
          result.profile.profile_id !== userId ||
          result.profile.environment !== 'demo' ||
          result.profile.role === 'maintainer'
        ) {
          setError('This account cannot access the Android app.');
          await client.auth.signOut({ scope: 'local' });
          return;
        }

        setProfile(result.profile);
        setError(null);
      } catch {
        if (!active) return;
        setError('Account authorization failed. Please try again.');
        await client.auth.signOut({ scope: 'local' });
      } finally {
        if (active) setAuthorizing(false);
      }
    }

    void authorize();

    return () => {
      active = false;
    };
  }, [userId]);

  async function signIn(email: string, password: string) {
    const client = supabaseClient;

    if (!client) {
      setError(supabaseConfigurationError);
      return;
    }

    setBusy(true);
    setError(null);

    try {
      const { error: authError } =
        await client.auth.signInWithPassword({
          email,
          password,
        });

      if (authError) {
        setError(
          authError.code === 'invalid_credentials'
            ? 'Incorrect email or password.'
            : 'Sign in failed. Check your connection and account.',
        );
      }
    } catch {
      setError('Unable to connect. Please try again.');
    } finally {
      setBusy(false);
    }
  }

  async function signOut() {
    if (!supabaseClient) return;

    if (profile?.role === 'driver') {
      const currentTrip = await reconcileDriverState();
      if (
        currentTrip?.tripStatus === 'active' &&
        currentTrip.mode === 'real'
      ) {
        throw new Error('End the active real trip before signing out.');
      }
    }

    await stopAndClearRealTracking();
    const { error: signOutError } =
      await supabaseClient.auth.signOut({ scope: 'local' });

    if (signOutError) throw signOutError;

    setSession(null);
    setProfile(null);
    setError(null);
  }

  if (initializing || authorizing) {
    return (
      <View
        style={{
          flex: 1,
          alignItems: 'center',
          justifyContent: 'center',
          gap: 12,
        }}
      >
        <ActivityIndicator size="large" />
        <Text>Connecting to SmartTrack...</Text>
      </View>
    );
  }

  if (
    session &&
    profile &&
    profile.profile_id === session.user.id
  ) {
    return (
      <AuthenticatedScreens
        key={session.user.id}
        profile={profile}
        email={session.user.email ?? ''}
        onSignOut={signOut}
      />
    );
  }

  if (demoRole === 'student') {
    return <StudentScreens onExit={() => setDemoRole(null)} />;
  }

  if (demoRole === 'driver') {
    return <DriverScreens onExit={() => setDemoRole(null)} />;
  }

  return (
    <LoginScreen
      backendConfigured={supabaseClient !== null}
      busy={busy}
      error={error}
      onSignIn={signIn}
      onEnterDemo={setDemoRole}
    />
  );
}
