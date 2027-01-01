export type AccountRole = 'student' | 'driver' | 'maintainer';
export type SmartTrackEnvironment = 'demo' | 'production';

export type AuthorizationProfile = {
  profile_id: string;
  role: AccountRole;
  enabled: boolean;
  email_verified: boolean;
  student_college_verified: boolean;
  environment: SmartTrackEnvironment;
};

export type AuthorizationState =
  | { status: 'ready'; profile: AuthorizationProfile }
  | { status: 'missing_profile' }
  | { status: 'disabled'; profile: AuthorizationProfile }
  | { status: 'email_unverified'; profile: AuthorizationProfile }
  | { status: 'college_verification_pending'; profile: AuthorizationProfile };

export type AuthorizationRpcClient = {
  rpc: (
    functionName: 'get_my_authorization',
  ) => PromiseLike<{
    data: unknown;
    error: { code?: string; message: string } | null;
  }>;
};

export type AuthorizationLookupErrorCode =
  | 'UNAUTHENTICATED'
  | 'AUTHORIZATION_LOOKUP_FAILED'
  | 'INVALID_AUTHORIZATION_RESPONSE';

export class AuthorizationLookupError extends Error {
  readonly code: AuthorizationLookupErrorCode;

  constructor(
    code: AuthorizationLookupErrorCode,
    message: string,
  ) {
    super(message);
    this.name = 'AuthorizationLookupError';
    this.code = code;
  }
}

function isAuthorizationProfile(value: unknown): value is AuthorizationProfile {
  if (typeof value !== 'object' || value === null) {
    return false;
  }
  const row = value as Record<string, unknown>;
  return (
    typeof row.profile_id === 'string' &&
    (row.role === 'student' || row.role === 'driver' || row.role === 'maintainer') &&
    typeof row.enabled === 'boolean' &&
    typeof row.email_verified === 'boolean' &&
    typeof row.student_college_verified === 'boolean' &&
    (row.environment === 'demo' || row.environment === 'production')
  );
}

export async function resolveMyAuthorization(
  client: AuthorizationRpcClient,
): Promise<AuthorizationState> {
  const { data, error } = await client.rpc('get_my_authorization');
  if (error) {
    const unauthenticated =
      error.code === 'P0001' && error.message.includes('UNAUTHENTICATED');
    throw new AuthorizationLookupError(
      unauthenticated ? 'UNAUTHENTICATED' : 'AUTHORIZATION_LOOKUP_FAILED',
      unauthenticated
        ? 'A signed-in session is required.'
        : 'Authorization could not be resolved.',
    );
  }
  if (!Array.isArray(data) || data.length > 1) {
    throw new AuthorizationLookupError(
      'INVALID_AUTHORIZATION_RESPONSE',
      'The authorization response has an invalid shape.',
    );
  }
  if (data.length === 0) {
    return { status: 'missing_profile' };
  }

  const profile: unknown = data[0];
  if (!isAuthorizationProfile(profile)) {
    throw new AuthorizationLookupError(
      'INVALID_AUTHORIZATION_RESPONSE',
      'The authorization response has invalid profile fields.',
    );
  }
  if (!profile.enabled) {
    return { status: 'disabled', profile };
  }
  if (!profile.email_verified) {
    return { status: 'email_unverified', profile };
  }
  if (profile.role === 'student' && !profile.student_college_verified) {
    return { status: 'college_verification_pending', profile };
  }
  return { status: 'ready', profile };
}
