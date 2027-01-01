import { PropsWithChildren } from 'react';
import {
  SafeAreaView,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import { colors } from '../theme/tokens';

export type AppTab = {
  id: string;
  label: string;
};

type AppScaffoldProps = PropsWithChildren<{
  title: string;
  subtitle: string;
  footerLabel?: string;
  tabs: AppTab[];
  activeTab: string;
  onSelectTab: (tab: string) => void;
}>;

export function AppScaffold({
  title,
  subtitle,
  footerLabel = 'MOCK DATA - No account, GPS, reservation, or backend service is connected.',
  tabs,
  activeTab,
  onSelectTab,
  children,
}: AppScaffoldProps) {
  return (
    <SafeAreaView style={styles.safeArea}>
      <View style={styles.header}>
        <View>
          <Text style={styles.brand}>SmartTrack</Text>
          <Text style={styles.title}>{title}</Text>
          <Text style={styles.subtitle}>{subtitle}</Text>
        </View>
      </View>
      <ScrollView
        contentContainerStyle={styles.content}
        keyboardShouldPersistTaps="handled"
      >
        {children}
        <Text style={styles.mockNotice}>
          {footerLabel}
        </Text>
      </ScrollView>
      <View accessibilityRole="tablist" style={styles.tabs}>
        {tabs.map((tab) => {
          const selected = tab.id === activeTab;
          return (
            <Text
              key={tab.id}
              accessibilityRole="tab"
              accessibilityState={{ selected }}
              onPress={() => onSelectTab(tab.id)}
              style={[styles.tab, selected && styles.selectedTab]}
            >
              {tab.label}
            </Text>
          );
        })}
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safeArea: {
    flex: 1,
    backgroundColor: colors.background,
  },
  header: {
    backgroundColor: colors.primary,
    paddingHorizontal: 20,
    paddingTop: 14,
    paddingBottom: 16,
  },
  brand: {
    color: colors.background,
    fontSize: 12,
    fontWeight: '700',
  },
  title: {
    marginTop: 3,
    color: colors.background,
    fontSize: 22,
    fontWeight: '800',
  },
  subtitle: {
    marginTop: 2,
    color: colors.background,
  },
  content: {
    width: '100%',
    maxWidth: 720,
    alignSelf: 'center',
    gap: 14,
    padding: 16,
    paddingBottom: 24,
  },
  mockNotice: {
    color: colors.primary,
    opacity: 0.75,
    fontSize: 12,
    textAlign: 'center',
    paddingVertical: 6,
  },
  tabs: {
    flexDirection: 'row',
    justifyContent: 'space-around',
    borderTopWidth: 1,
    borderColor: colors.primary,
    backgroundColor: colors.background,
    paddingHorizontal: 8,
    paddingVertical: 10,
  },
  tab: {
    minWidth: 76,
    minHeight: 44,
    textAlign: 'center',
    textAlignVertical: 'center',
    color: colors.primary,
    fontWeight: '600',
    paddingHorizontal: 8,
  },
  selectedTab: {
    color: colors.secondary,
    fontWeight: '800',
  },
});

