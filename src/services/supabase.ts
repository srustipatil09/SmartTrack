import 'react-native-url-polyfill/auto';
import * as SecureStore from 'expo-secure-store';
import { AppState } from 'react-native';
import { createClient } from '@supabase/supabase-js';

const storage = {
  getItem: (key: string) => SecureStore.getItemAsync(key),
  setItem: (key: string, value: string) =>
    SecureStore.setItemAsync(key, value),
  removeItem: (key: string) => SecureStore.deleteItemAsync(key),
};

const projectUrl = process.env.EXPO_PUBLIC_SUPABASE_URL?.trim();
const publishableKey =
  process.env.EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY?.trim();
const expectedProjectHost = 'bdinqnoxrguzkkqrdesp.supabase.co';
const validProjectUrl = (() => {
  if (!projectUrl) return false;
  try {
    const parsedUrl = new URL(projectUrl);
    return (
      parsedUrl.protocol === 'https:' &&
      parsedUrl.hostname === expectedProjectHost
    );
  } catch {
    return false;
  }
})();

export const supabaseConfigurationError: string | null =
  !projectUrl || !publishableKey
    ? 'Supabase development configuration is missing from this app build.'
    : !publishableKey.startsWith('sb_publishable_')
      ? 'Use a Supabase publishable key. Privileged and legacy keys are not accepted by this client.'
      : !validProjectUrl
        ? 'This app build accepts only the approved SmartTrack development project URL over HTTPS.'
        : null;

export const supabaseClient =
  projectUrl &&
  publishableKey &&
  publishableKey.startsWith('sb_publishable_') &&
  validProjectUrl
    ? createClient(projectUrl, publishableKey, {
        auth: {
          storage,
          autoRefreshToken: true,
          persistSession: true,
          detectSessionInUrl: false,
        },
      })
    : null;

export function startSupabaseAutoRefresh(): () => void {
  if (!supabaseClient) {
    return () => undefined;
  }
  const updateRefreshState = (state: string | null | undefined) => {
    if (state === 'active') {
      supabaseClient.auth.startAutoRefresh();
    } else {
      supabaseClient.auth.stopAutoRefresh();
    }
  };
  updateRefreshState(AppState.currentState);
  const listener = AppState.addEventListener('change', updateRefreshState);
  return () => listener.remove();
}
