import * as Location from 'expo-location';
import * as TaskManager from 'expo-task-manager';
import { REAL_LOCATION_TASK_NAME, handleRealLocationTask } from './realLocationTracking';

TaskManager.defineTask<{ locations: Location.LocationObject[] }>(
  REAL_LOCATION_TASK_NAME,
  async ({ data, error }) => {
    await handleRealLocationTask(
      Array.isArray(data?.locations) ? data.locations : [],
      error ? { message: error.message } : null,
    );
  },
);
