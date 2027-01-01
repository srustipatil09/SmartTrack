import assert from 'node:assert/strict';
import test from 'node:test';
import {
  AuthorizationLookupError,
  resolveMyAuthorization,
} from './authorization.ts';

const verifiedStudent = {
  profile_id: '11111111-1111-4111-8111-111111111111',
  role: 'student',
  enabled: true,
  email_verified: true,
  student_college_verified: true,
  environment: 'demo',
};

function rpcClient(response) {
  return {
    async rpc(functionName) {
      assert.equal(functionName, 'get_my_authorization');
      return response;
    },
  };
}

test('resolves a verified student profile as ready', async () => {
  assert.deepEqual(
    await resolveMyAuthorization(rpcClient({ data: [verifiedStudent], error: null })),
    { status: 'ready', profile: verifiedStudent },
  );
});

test('maps an empty result to a missing profile', async () => {
  assert.deepEqual(
    await resolveMyAuthorization(rpcClient({ data: [], error: null })),
    { status: 'missing_profile' },
  );
});

test('keeps disabled and unverified accounts outside ready state', async () => {
  assert.equal(
    (await resolveMyAuthorization(rpcClient({
      data: [{ ...verifiedStudent, enabled: false }],
      error: null,
    }))).status,
    'disabled',
  );
  assert.equal(
    (await resolveMyAuthorization(rpcClient({
      data: [{ ...verifiedStudent, email_verified: false }],
      error: null,
    }))).status,
    'email_unverified',
  );
  assert.equal(
    (await resolveMyAuthorization(rpcClient({
      data: [{ ...verifiedStudent, student_college_verified: false }],
      error: null,
    }))).status,
    'college_verification_pending',
  );
});

test('maps the trusted unauthenticated RPC error without exposing server text', async () => {
  await assert.rejects(
    resolveMyAuthorization(rpcClient({
      data: null,
      error: { code: 'P0001', message: 'UNAUTHENTICATED: internal details' },
    })),
    (error) =>
      error instanceof AuthorizationLookupError &&
      error.code === 'UNAUTHENTICATED' &&
      error.message === 'A signed-in session is required.',
  );
});

test('rejects malformed or duplicate authorization rows', async () => {
  await assert.rejects(
    resolveMyAuthorization(rpcClient({ data: [{}], error: null })),
    { code: 'INVALID_AUTHORIZATION_RESPONSE' },
  );
  await assert.rejects(
    resolveMyAuthorization(rpcClient({
      data: [verifiedStudent, verifiedStudent],
      error: null,
    })),
    { code: 'INVALID_AUTHORIZATION_RESPONSE' },
  );
});
