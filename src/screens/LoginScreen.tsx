import { useState } from 'react';
import {
  KeyboardAvoidingView,
  SafeAreaView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import { PrimaryButton } from '../components/PrimaryButton';
import { TextField } from '../components/TextField';
import { colors } from '../theme/tokens';

export type DemoRole = 'student' | 'driver';

type LoginScreenProps = {
  backendConfigured: boolean;
  busy: boolean;
  error: string | null;
  onSignIn: (email: string, password: string) => Promise<void>;
  onEnterDemo: (role: DemoRole) => void;
};

export function LoginScreen({
  backendConfigured,
  busy,
  error,
  onSignIn,
  onEnterDemo,
}: LoginScreenProps) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');

  async function submit() {
    if (!email.trim() || !password) {
      return;
    }
    await onSignIn(email.trim(), password);
  }

  return (
    <SafeAreaView style={styles.safeArea}>
      <KeyboardAvoidingView style={styles.container}>
        <View style={styles.brand}>
          <Text style={styles.brandMark}>ST</Text>
          <Text style={styles.title}>SmartTrack</Text>
          <Text style={styles.subtitle}>College bus tracking</Text>
        </View>

        <View style={styles.form}>
          <Text style={styles.heading}>Welcome to SmartTrack</Text>
          <TextField
            label="Email"
            value={email}
            onChangeText={setEmail}
            autoCapitalize="none"
            autoCorrect={false}
            keyboardType="email-address"
            placeholder="Account email"
          />
          <TextField
            label="Password"
            value={password}
            onChangeText={setPassword}
            secureTextEntry
            placeholder="Password"
          />
          <Text style={styles.mockNotice}>
            {backendConfigured
              ? 'Sign in with an account created and approved for SmartTrack development.'
              : 'Backend sign-in is unavailable until public Supabase configuration is added to this build.'}
          </Text>
          {error ? <Text style={styles.error}>{error}</Text> : null}
          <PrimaryButton
            label={busy ? 'Signing in...' : 'Sign in'}
            onPress={() => void submit()}
            disabled={!backendConfigured || busy || !email.trim() || !password}
          />

          <Text style={styles.mockNotice}>
            The following previews use synthetic mock data and do not authenticate.
          </Text>
          <PrimaryButton
            label="Preview Student experience (mock)"
            onPress={() => onEnterDemo('student')}
          />
          <PrimaryButton
            label="Preview Driver experience (mock)"
            onPress={() => onEnterDemo('driver')}
          />
        </View>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safeArea: {
    flex: 1,
    backgroundColor: colors.primary,
  },
  container: {
    flex: 1,
    justifyContent: 'center',
    paddingHorizontal: 20,
    paddingVertical: 24,
  },
  brand: {
    alignItems: 'center',
    marginBottom: 24,
  },
  brandMark: {
    width: 56,
    height: 56,
    borderRadius: 28,
    overflow: 'hidden',
    textAlign: 'center',
    textAlignVertical: 'center',
    backgroundColor: colors.secondary,
    color: colors.background,
    fontWeight: '800',
  },
  title: {
    marginTop: 8,
    color: colors.background,
    fontSize: 24,
    fontWeight: '800',
  },
  subtitle: {
    marginTop: 4,
    color: colors.background,
  },
  form: {
    gap: 16,
    borderRadius: 16,
    backgroundColor: colors.background,
    padding: 20,
  },
  heading: {
    color: colors.primary,
    fontSize: 20,
    fontWeight: '700',
  },
  mockNotice: {
    color: colors.primary,
    lineHeight: 20,
  },
  placeholder: {
    color: colors.primary,
    opacity: 0.75,
    fontSize: 12,
    lineHeight: 18,
    textAlign: 'center',
  },
  error: {
    color: '#A61B1B',
    fontSize: 13,
    lineHeight: 18,
  },
});
