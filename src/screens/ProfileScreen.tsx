import { StyleSheet, Text } from 'react-native';
import { InfoCard } from '../components/InfoCard';
import { PrimaryButton } from '../components/PrimaryButton';
import { colors } from '../theme/tokens';

type ProfileScreenProps = {
  role: 'Student' | 'Driver';
  onExit: () => void;
};

export function ProfileScreen({ role, onExit }: ProfileScreenProps) {
  return (
    <InfoCard title="Profile and settings">
      <Text style={styles.body}>Account: {role.toLowerCase()}-demo@example.invalid</Text>
      <Text style={styles.body}>Role: {role} (mock demo role)</Text>
      <Text style={styles.caption}>
        Profile data and password recovery are not connected to an account service.
      </Text>
      <PrimaryButton label="Exit demo" onPress={onExit} />
    </InfoCard>
  );
}

const styles = StyleSheet.create({
  body: {
    color: colors.primary,
    lineHeight: 21,
  },
  caption: {
    color: colors.primary,
    opacity: 0.75,
    fontSize: 12,
    lineHeight: 18,
  },
});
