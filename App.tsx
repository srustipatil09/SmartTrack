import { useState } from 'react';
import type { DemoRole } from './src/screens/LoginScreen';
import { LoginScreen } from './src/screens/LoginScreen';
import { DriverScreens } from './src/screens/DriverScreens';
import { StudentScreens } from './src/screens/StudentScreens';

export default function App() {
  const [role, setRole] = useState<DemoRole | null>(null);

  if (role === 'student') {
    return <StudentScreens onExit={() => setRole(null)} />;
  }
  if (role === 'driver') {
    return <DriverScreens onExit={() => setRole(null)} />;
  }

  return <LoginScreen onEnterDemo={setRole} />;
}
