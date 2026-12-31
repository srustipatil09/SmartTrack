import { StyleSheet, Text, View } from 'react-native';
import { colors } from '../theme/tokens';

type StatusKind = 'live' | 'warning' | 'inactive' | 'simulation' | 'error';

type StatusBadgeProps = {
  label: string;
  kind: StatusKind;
};

const statusColors: Record<StatusKind, string> = {
  live: colors.primary,
  warning: colors.primary,
  inactive: colors.primary,
  simulation: colors.secondary,
  error: colors.primary,
};

export function StatusBadge({ label, kind }: StatusBadgeProps) {
  return (
    <View style={[styles.badge, { borderColor: statusColors[kind] }]}>
      <Text style={[styles.label, { color: statusColors[kind] }]}>{label}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  badge: {
    alignSelf: 'flex-start',
    borderWidth: 1,
    borderRadius: 999,
    paddingHorizontal: 10,
    paddingVertical: 5,
  },
  label: {
    fontSize: 12,
    fontWeight: '700',
  },
});

