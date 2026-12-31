import { useState } from 'react';
import {
  KeyboardAvoidingView,
  Pressable,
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
  onEnterDemo: (role: DemoRole) => void;
};

export function LoginScreen({ onEnterDemo }: LoginScreenProps) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');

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
            placeholder="Account email (mock only)"
          />
          <TextField
            label="Password"
            value={password}
            onChangeText={setPassword}
            secureTextEntry
            placeholder="Password (not sent anywhere)"
          />
          <Text style={styles.mockNotice}>
            Demo access only. These fields are not authenticated or transmitted.
          </Text>
          <PrimaryButton
            label="Preview Student experience (mock)"
            onPress={() => onEnterDemo('student')}
          />
          <PrimaryButton
            label="Preview Driver experience (mock)"
            onPress={() => onEnterDemo('driver')}
          />
          <Text style={styles.placeholder}>
            Signup, verification, and password recovery are not connected.
          </Text>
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
});
