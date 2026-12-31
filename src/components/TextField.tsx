import { StyleSheet, Text, TextInput, TextInputProps, View } from 'react-native';
import { colors } from '../theme/tokens';

type TextFieldProps = TextInputProps & {
  label: string;
  errorText?: string;
};

export function TextField({
  label,
  errorText,
  accessibilityLabel,
  ...inputProps
}: TextFieldProps) {
  return (
    <View style={styles.container}>
      <Text style={styles.label}>{label}</Text>
      <TextInput
        {...inputProps}
        accessibilityLabel={accessibilityLabel ?? label}
        style={[styles.input, errorText ? styles.inputError : null]}
      />
      {errorText ? (
        <Text accessibilityRole="alert" style={styles.error}>
          {errorText}
        </Text>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    gap: 8,
  },
  label: {
    color: colors.primary,
    fontWeight: '600',
  },
  input: {
    minHeight: 52,
    borderWidth: 1,
    borderColor: colors.primary,
    borderRadius: 12,
    backgroundColor: colors.background,
    paddingHorizontal: 16,
    color: colors.primary,
  },
  inputError: {
    borderColor: colors.primary,
  },
  error: {
    color: colors.primary,
  },
});

