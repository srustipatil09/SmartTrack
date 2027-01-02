import { useMemo, useRef } from 'react';
import { Platform, StyleSheet, Text, View } from 'react-native';
import MapView, {
  Marker,
  Polyline,
  PROVIDER_GOOGLE,
  type Region,
} from 'react-native-maps';
import type { Coordinate, Route } from '../models/smartTrack';
import { colors } from '../theme/tokens';
import { StatusBadge } from './StatusBadge';

type Props = {
  route: Route | null;
  position: Coordinate | null;
  positionLabel: string | null;
  selectedStopId?: string | null;
  statusLabel: string;
};

const mapsConfigured = Boolean(
  process.env.EXPO_PUBLIC_GOOGLE_MAPS_ANDROID_API_KEY?.trim(),
);

function isCoordinate(value: Coordinate): boolean {
  return (
    Number.isFinite(value.latitude) &&
    value.latitude >= -90 &&
    value.latitude <= 90 &&
    Number.isFinite(value.longitude) &&
    value.longitude >= -180 &&
    value.longitude <= 180
  );
}

function initialRegion(coordinates: Coordinate[]): Region {
  const latitudes = coordinates.map((coordinate) => coordinate.latitude);
  const longitudes = coordinates.map((coordinate) => coordinate.longitude);
  const minLatitude = Math.min(...latitudes);
  const maxLatitude = Math.max(...latitudes);
  const minLongitude = Math.min(...longitudes);
  const maxLongitude = Math.max(...longitudes);
  return {
    latitude: (minLatitude + maxLatitude) / 2,
    longitude: (minLongitude + maxLongitude) / 2,
    latitudeDelta: Math.max((maxLatitude - minLatitude) * 1.4, 0.008),
    longitudeDelta: Math.max((maxLongitude - minLongitude) * 1.4, 0.008),
  };
}

export function SmartTrackMap({
  route,
  position,
  positionLabel,
  selectedStopId = null,
  statusLabel,
}: Props) {
  const mapRef = useRef<MapView | null>(null);
  const didFitRoute = useRef(false);
  const routeCoordinates = useMemo(
    () => route?.geometry.filter(isCoordinate) ?? [],
    [route],
  );
  const stopCoordinates = useMemo(
    () => route?.stops.filter((stop) => isCoordinate(stop.coordinate)) ?? [],
    [route],
  );
  const validPosition = position && isCoordinate(position) ? position : null;
  const cameraCoordinates = [
    ...routeCoordinates,
    ...stopCoordinates.map((stop) => stop.coordinate),
  ];
  if (cameraCoordinates.length === 0 && validPosition) {
    cameraCoordinates.push(validPosition);
  }

  if (Platform.OS !== 'android' || !mapsConfigured) {
    return (
      <View style={styles.fallback}>
        <StatusBadge label="MAP UNAVAILABLE" kind="warning" />
        <Text style={styles.fallbackTitle}>
          {Platform.OS !== 'android'
            ? 'SmartTrack maps are configured for Android only.'
            : 'Configure an Android-restricted Google Maps API key and rebuild.'}
        </Text>
        <Text style={styles.body}>{statusLabel}</Text>
        <Text style={styles.caption}>
          Route, stop, and tracking details remain available as text.
        </Text>
      </View>
    );
  }

  if (cameraCoordinates.length === 0) {
    return (
      <View style={styles.fallback}>
        <StatusBadge label="MAP UNAVAILABLE" kind="warning" />
        <Text style={styles.body}>
          Route geometry and bus coordinates are not available to position the map.
        </Text>
        <Text style={styles.caption}>{statusLabel}</Text>
      </View>
    );
  }

  function fitRouteOnce() {
    if (didFitRoute.current) return;
    didFitRoute.current = true;
    if (routeCoordinates.length < 2) return;
    mapRef.current?.fitToCoordinates(
      cameraCoordinates,
      {
        edgePadding: { top: 44, right: 36, bottom: 44, left: 36 },
        animated: false,
      },
    );
  }

  return (
    <View style={styles.container}>
      <MapView
        ref={mapRef}
        provider={PROVIDER_GOOGLE}
        style={styles.map}
        initialRegion={initialRegion(cameraCoordinates)}
        onMapReady={fitRouteOnce}
        accessibilityLabel="SmartTrack bus route and location map"
      >
        {routeCoordinates.length > 1 ? (
          <Polyline
            coordinates={routeCoordinates}
            strokeColor={colors.secondary}
            strokeWidth={4}
          />
        ) : null}
        {stopCoordinates.map((stop) => (
          <Marker
            key={stop.id}
            coordinate={stop.coordinate}
            title={`${stop.order}. ${stop.name}`}
            description={
              stop.id === selectedStopId
                ? 'Selected boarding stop'
                : 'Route stop'
            }
            pinColor={
              stop.id === selectedStopId ? colors.secondary : colors.primary
            }
          />
        ))}
        {validPosition ? (
          <Marker
            coordinate={validPosition}
            title={positionLabel ?? 'Bus location'}
            description={statusLabel}
            pinColor={colors.secondary}
          />
        ) : null}
      </MapView>
      <Text style={styles.attribution}>
        Google Maps • Route and stop data supplied by SmartTrack
      </Text>
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    gap: 6,
  },
  map: {
    height: 280,
    borderRadius: 12,
  },
  fallback: {
    minHeight: 160,
    justifyContent: 'center',
    gap: 10,
    borderWidth: 1,
    borderColor: colors.primary,
    borderRadius: 12,
    padding: 16,
  },
  fallbackTitle: {
    color: colors.primary,
    fontWeight: '700',
    lineHeight: 21,
  },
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
  attribution: {
    color: colors.primary,
    opacity: 0.75,
    fontSize: 11,
    textAlign: 'right',
  },
});
