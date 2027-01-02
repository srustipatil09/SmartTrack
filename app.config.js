const staticConfig = require('./app.json').expo;
const googleMapsApiKey = process.env.EXPO_PUBLIC_GOOGLE_MAPS_ANDROID_API_KEY?.trim();

const plugins = (staticConfig.plugins ?? []).filter(
  (plugin) =>
    !(
      Array.isArray(plugin) &&
      plugin[0] === 'react-native-maps'
    ),
);

if (googleMapsApiKey) {
  plugins.push([
    'react-native-maps',
    { androidGoogleMapsApiKey: googleMapsApiKey },
  ]);
}

module.exports = {
  ...staticConfig,
  android: {
    ...staticConfig.android,
    package: staticConfig.android?.package ?? 'com.smarttrack.app',
  },
  plugins,
};
