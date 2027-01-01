BEGIN;

SELECT plan(82);

CREATE TABLE public.smarttrack_default_privilege_probe (id bigint);
CREATE SEQUENCE public.smarttrack_default_privilege_probe_seq;

SELECT ok(to_regtype('public.account_role') IS NOT NULL, 'account_role enum exists');
SELECT ok(to_regtype('public.reservation_status') IS NOT NULL, 'reservation_status enum exists');
SELECT ok(to_regtype('public.trip_status') IS NOT NULL, 'trip_status enum exists');
SELECT ok(to_regtype('public.trip_mode') IS NOT NULL, 'trip_mode enum exists');
SELECT ok(to_regtype('public.completion_request_status') IS NOT NULL, 'completion_request_status enum exists');
SELECT ok(to_regtype('public.smarttrack_environment') IS NOT NULL, 'smarttrack_environment enum exists');
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.account_role'::regtype)
    = ARRAY['student', 'driver', 'maintainer']::text[],
  'account_role labels match the approved roles'
);
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.reservation_status'::regtype)
    = ARRAY['reserved', 'in_trip', 'cancelled', 'completed', 'recovered']::text[],
  'reservation_status labels match the approved lifecycle'
);
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.trip_status'::regtype)
    = ARRAY['active', 'completed', 'cancelled', 'recovered']::text[],
  'trip_status labels match the approved lifecycle'
);
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.trip_mode'::regtype)
    = ARRAY['real', 'simulation']::text[],
  'trip_mode labels match the approved modes'
);
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.completion_request_status'::regtype)
    = ARRAY['pending', 'acknowledged', 'failed']::text[],
  'completion_request_status labels match the approved lifecycle'
);
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.smarttrack_environment'::regtype)
    = ARRAY['demo', 'production']::text[],
  'smarttrack_environment labels match the documented environments'
);
SELECT has_table('public', 'account_profiles', 'account_profiles exists');
SELECT has_table('public', 'college_domains', 'college_domains exists');

SELECT ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.account_profiles'::regclass),
  'account_profiles has RLS enabled'
);
SELECT ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.college_domains'::regclass),
  'college_domains has RLS enabled'
);
SELECT ok(
  (SELECT count(*)::integer = 2 AND bool_and(roles.rolname = 'postgres')
   FROM pg_class AS relations
   JOIN pg_namespace AS namespaces ON namespaces.oid = relations.relnamespace
   JOIN pg_roles AS roles ON roles.oid = relations.relowner
   WHERE namespaces.nspname = 'public'
     AND relations.relname IN ('account_profiles', 'college_domains')),
  'foundation tables are owned by postgres'
);
SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.account_profiles'::regclass
      AND confrelid = 'auth.users'::regclass
      AND contype = 'f'
  ),
  'account_profiles references auth.users'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM pg_default_acl AS defaults
    CROSS JOIN LATERAL aclexplode(defaults.defaclacl) AS acl
    WHERE defaults.defaclrole = 'postgres'::regrole
      AND defaults.defaclnamespace = 'public'::regnamespace
      AND defaults.defaclobjtype IN ('r', 'S', 'f')
      AND (
        acl.grantee = 0
        OR EXISTS (
          SELECT 1
          FROM pg_roles AS grantee_role
          WHERE grantee_role.oid = acl.grantee
            AND grantee_role.rolname IN ('anon', 'authenticated', 'service_role')
        )
      )
  )
  AND EXISTS (
    SELECT 1
    FROM pg_default_acl AS defaults
    WHERE defaults.defaclrole = 'postgres'::regrole
      AND defaults.defaclnamespace = 'public'::regnamespace
      AND defaults.defaclobjtype = 'f'
  ),
  'postgres public-schema default ACL entries contain no explicit PUBLIC or API-role grants'
);
SELECT ok(
  NOT has_table_privilege('anon', 'public.smarttrack_default_privilege_probe', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.smarttrack_default_privilege_probe', 'SELECT')
  AND NOT has_table_privilege('service_role', 'public.smarttrack_default_privilege_probe', 'SELECT')
  AND NOT has_table_privilege('anon', 'public.smarttrack_default_privilege_probe', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.smarttrack_default_privilege_probe', 'INSERT')
  AND NOT has_table_privilege('service_role', 'public.smarttrack_default_privilege_probe', 'INSERT')
  AND NOT has_table_privilege('anon', 'public.smarttrack_default_privilege_probe', 'UPDATE')
  AND NOT has_table_privilege('authenticated', 'public.smarttrack_default_privilege_probe', 'UPDATE')
  AND NOT has_table_privilege('service_role', 'public.smarttrack_default_privilege_probe', 'UPDATE')
  AND NOT has_table_privilege('anon', 'public.smarttrack_default_privilege_probe', 'DELETE')
  AND NOT has_table_privilege('authenticated', 'public.smarttrack_default_privilege_probe', 'DELETE')
  AND NOT has_table_privilege('service_role', 'public.smarttrack_default_privilege_probe', 'DELETE')
  AND NOT has_table_privilege('anon', 'public.smarttrack_default_privilege_probe', 'TRUNCATE')
  AND NOT has_table_privilege('authenticated', 'public.smarttrack_default_privilege_probe', 'TRUNCATE')
  AND NOT has_table_privilege('service_role', 'public.smarttrack_default_privilege_probe', 'TRUNCATE'),
  'new postgres-owned public tables grant no API-role privileges by default'
);
SELECT ok(
  NOT has_sequence_privilege('anon', 'public.smarttrack_default_privilege_probe_seq', 'USAGE')
  AND NOT has_sequence_privilege('authenticated', 'public.smarttrack_default_privilege_probe_seq', 'USAGE')
  AND NOT has_sequence_privilege('service_role', 'public.smarttrack_default_privilege_probe_seq', 'USAGE')
  AND NOT has_sequence_privilege('anon', 'public.smarttrack_default_privilege_probe_seq', 'SELECT')
  AND NOT has_sequence_privilege('authenticated', 'public.smarttrack_default_privilege_probe_seq', 'SELECT')
  AND NOT has_sequence_privilege('service_role', 'public.smarttrack_default_privilege_probe_seq', 'SELECT')
  AND NOT has_sequence_privilege('anon', 'public.smarttrack_default_privilege_probe_seq', 'UPDATE')
  AND NOT has_sequence_privilege('authenticated', 'public.smarttrack_default_privilege_probe_seq', 'UPDATE')
  AND NOT has_sequence_privilege('service_role', 'public.smarttrack_default_privilege_probe_seq', 'UPDATE'),
  'new postgres-owned public sequences grant no API-role access by default'
);
SELECT is(
  (SELECT count(*)::integer FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'account_profiles'),
  1,
  'account_profiles has only its self-read policy'
);
SELECT is(
  (SELECT count(*)::integer FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'college_domains'),
  0,
  'college_domains has no client policies'
);

SELECT ok(has_table_privilege('authenticated', 'public.account_profiles', 'SELECT'),
  'authenticated may select account_profiles subject to RLS');
SELECT ok(NOT has_table_privilege('anon', 'public.account_profiles', 'SELECT'),
  'anon cannot select account_profiles');
SELECT ok(NOT has_table_privilege('authenticated', 'public.account_profiles', 'INSERT'),
  'authenticated cannot insert account_profiles');
SELECT ok(NOT has_table_privilege('authenticated', 'public.account_profiles', 'UPDATE'),
  'authenticated cannot update account_profiles');
SELECT ok(NOT has_table_privilege('authenticated', 'public.account_profiles', 'DELETE'),
  'authenticated cannot delete account_profiles');
SELECT ok(NOT has_table_privilege('service_role', 'public.account_profiles', 'SELECT'),
  'service_role has no direct account_profiles table grant');
SELECT ok(
  NOT has_table_privilege('service_role', 'public.account_profiles', 'INSERT')
  AND NOT has_table_privilege('service_role', 'public.account_profiles', 'UPDATE')
  AND NOT has_table_privilege('service_role', 'public.account_profiles', 'DELETE')
  AND NOT has_table_privilege('service_role', 'public.account_profiles', 'TRUNCATE'),
  'service_role cannot write account_profiles directly'
);
SELECT ok(NOT has_table_privilege('authenticated', 'public.college_domains', 'SELECT'),
  'authenticated cannot read college_domains');
SELECT ok(NOT has_table_privilege('anon', 'public.college_domains', 'SELECT'),
  'anon cannot read college_domains');
SELECT ok(NOT has_table_privilege('service_role', 'public.college_domains', 'SELECT'),
  'service_role has no direct college_domains table grant');
SELECT ok(
  NOT has_table_privilege('service_role', 'public.college_domains', 'INSERT')
  AND NOT has_table_privilege('service_role', 'public.college_domains', 'UPDATE')
  AND NOT has_table_privilege('service_role', 'public.college_domains', 'DELETE')
  AND NOT has_table_privilege('service_role', 'public.college_domains', 'TRUNCATE'),
  'service_role cannot write college_domains directly'
);
SELECT ok(
  NOT has_table_privilege('authenticated', 'public.college_domains', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.college_domains', 'UPDATE')
  AND NOT has_table_privilege('authenticated', 'public.college_domains', 'DELETE'),
  'authenticated has no college_domains write privileges'
);
SELECT ok(
  NOT has_table_privilege('anon', 'public.college_domains', 'INSERT')
  AND NOT has_table_privilege('anon', 'public.college_domains', 'UPDATE')
  AND NOT has_table_privilege('anon', 'public.college_domains', 'DELETE'),
  'anon has no college_domains write privileges'
);
SELECT ok(has_type_privilege('authenticated', 'public.account_role', 'USAGE'),
  'authenticated can decode account role values');
SELECT ok(NOT has_type_privilege('anon', 'public.account_role', 'USAGE'),
  'anon cannot use the account role type');
SELECT ok(NOT has_schema_privilege('authenticated', 'public', 'CREATE'),
  'authenticated cannot create objects in public');
SELECT ok(NOT has_schema_privilege('anon', 'public', 'CREATE'),
  'anon cannot create objects in public');

SELECT ok(has_function_privilege('authenticated', 'public.is_enabled_account()', 'EXECUTE'),
  'authenticated can execute is_enabled_account');
SELECT ok(NOT has_function_privilege('anon', 'public.is_enabled_account()', 'EXECUTE'),
  'anon cannot execute is_enabled_account');
SELECT ok(has_function_privilege('authenticated', 'public.is_verified_student()', 'EXECUTE'),
  'authenticated can execute is_verified_student');
SELECT ok(NOT has_function_privilege('anon', 'public.is_verified_student()', 'EXECUTE'),
  'anon cannot execute is_verified_student');
SELECT ok(has_function_privilege('authenticated', 'public.is_enabled_driver()', 'EXECUTE'),
  'authenticated can execute is_enabled_driver');
SELECT ok(NOT has_function_privilege('anon', 'public.is_enabled_driver()', 'EXECUTE'),
  'anon cannot execute is_enabled_driver');
SELECT ok(has_function_privilege('authenticated', 'public.is_maintainer()', 'EXECUTE'),
  'authenticated can execute is_maintainer');
SELECT ok(NOT has_function_privilege('anon', 'public.is_maintainer()', 'EXECUTE'),
  'anon cannot execute is_maintainer');
SELECT ok(
  NOT has_function_privilege('service_role', 'public.is_enabled_account()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.is_verified_student()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.is_enabled_driver()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.is_maintainer()', 'EXECUTE'),
  'service_role cannot execute account authorization helpers'
);
SELECT ok(
  (SELECT count(*)::integer = 4 AND bool_and(roles.rolname = 'postgres')
   FROM pg_proc AS functions
   JOIN pg_namespace AS namespaces ON namespaces.oid = functions.pronamespace
   JOIN pg_roles AS roles ON roles.oid = functions.proowner
   WHERE namespaces.nspname = 'public'
     AND functions.proname IN (
       'is_enabled_account',
       'is_verified_student',
       'is_enabled_driver',
       'is_maintainer'
     )),
  'all authorization helpers are owned by postgres'
);
SELECT ok(
  (SELECT count(*)::integer = 4 AND bool_and(functions.prosecdef)
   FROM pg_proc AS functions
   JOIN pg_namespace AS namespaces ON namespaces.oid = functions.pronamespace
   WHERE namespaces.nspname = 'public'
     AND functions.proname IN (
       'is_enabled_account',
       'is_verified_student',
       'is_enabled_driver',
       'is_maintainer'
     )),
  'all authorization helpers are SECURITY DEFINER'
);
SELECT ok(
  (SELECT count(*)::integer = 4
      AND bool_and(
        COALESCE(functions.proconfig, ARRAY[]::text[])
          @> ARRAY['search_path=""']::text[]
      )
   FROM pg_proc AS functions
   JOIN pg_namespace AS namespaces ON namespaces.oid = functions.pronamespace
   WHERE namespaces.nspname = 'public'
     AND functions.proname IN (
       'is_enabled_account',
       'is_verified_student',
       'is_enabled_driver',
       'is_maintainer'
     )),
  'all authorization helpers pin an empty search_path'
);

SELECT lives_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('foundation.example.invalid', 'demo')$$,
  'a normalized exact domain can be configured by a privileged operator'
);
SELECT throws_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('foundation.example.invalid', 'demo')$$,
  '23505',
  NULL,
  'duplicate domain in one environment is rejected'
);
SELECT throws_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('Foundation.example.invalid', 'demo')$$,
  '23514',
  NULL,
  'uppercase domain values are rejected'
);
SELECT throws_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('*.example.invalid', 'demo')$$,
  '23514',
  NULL,
  'wildcard domain values are rejected'
);
SELECT throws_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('https://example.invalid', 'demo')$$,
  '23514',
  NULL,
  'URL values are rejected as domains'
);

INSERT INTO auth.users (id, aud, role, email, email_confirmed_at)
VALUES
  ('11111111-1111-4111-8111-111111111111', 'authenticated', 'authenticated',
    'verified-student@example.invalid', now()),
  ('22222222-2222-4222-8222-222222222222', 'authenticated', 'authenticated',
    'unconfirmed-student@example.invalid', NULL),
  ('33333333-3333-4333-8333-333333333333', 'authenticated', 'authenticated',
    'unverified-college-student@example.invalid', now()),
  ('44444444-4444-4444-8444-444444444444', 'authenticated', 'authenticated',
    'enabled-driver@example.invalid', now()),
  ('77777777-7777-4777-8777-777777777777', 'authenticated', 'authenticated',
    'unconfirmed-driver@example.invalid', NULL),
  ('55555555-5555-4555-8555-555555555555', 'authenticated', 'authenticated',
    'enabled-maintainer@example.invalid', now()),
  ('88888888-8888-4888-8888-888888888888', 'authenticated', 'authenticated',
    'unconfirmed-maintainer@example.invalid', NULL),
  ('99999999-9999-4999-8999-999999999999', 'authenticated', 'authenticated',
    'cascade-fixture@example.invalid', now()),
  ('66666666-6666-4666-8666-666666666666', 'authenticated', 'authenticated',
    'disabled-student@example.invalid', now());

INSERT INTO public.account_profiles (id, role, enabled, college_verified)
VALUES
  ('11111111-1111-4111-8111-111111111111', 'student', true, true),
  ('22222222-2222-4222-8222-222222222222', 'student', true, false),
  ('33333333-3333-4333-8333-333333333333', 'student', true, false),
  ('44444444-4444-4444-8444-444444444444', 'driver', true, false),
  ('77777777-7777-4777-8777-777777777777', 'driver', true, false),
  ('55555555-5555-4555-8555-555555555555', 'maintainer', true, false),
  ('88888888-8888-4888-8888-888888888888', 'maintainer', true, false),
  ('99999999-9999-4999-8999-999999999999', 'student', true, false),
  ('66666666-6666-4666-8666-666666666666', 'student', false, true);

SELECT lives_ok(
  $$DELETE FROM auth.users WHERE id = '99999999-9999-4999-8999-999999999999'$$,
  'deleting a synthetic Auth user succeeds'
);
SELECT is(
  (SELECT count(*)::integer FROM public.account_profiles
   WHERE id = '99999999-9999-4999-8999-999999999999'),
  0,
  'Auth-user deletion cascades to its account profile'
);

SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', true);
SELECT set_config(
  'smarttrack.probe_verified_student',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

SELECT set_config('request.jwt.claim.sub', '22222222-2222-4222-8222-222222222222', true);
SELECT set_config(
  'smarttrack.probe_unconfirmed_student',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

SELECT set_config('request.jwt.claim.sub', '33333333-3333-4333-8333-333333333333', true);
SELECT set_config(
  'smarttrack.probe_unverified_college_student',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-8444-444444444444', true);
SELECT set_config(
  'smarttrack.probe_driver',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

SELECT set_config('request.jwt.claim.sub', '77777777-7777-4777-8777-777777777777', true);
SELECT set_config(
  'smarttrack.probe_unconfirmed_driver',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

SELECT set_config('request.jwt.claim.sub', '55555555-5555-4555-8555-555555555555', true);
SELECT set_config(
  'smarttrack.probe_maintainer',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

SELECT set_config('request.jwt.claim.sub', '88888888-8888-4888-8888-888888888888', true);
SELECT set_config(
  'smarttrack.probe_unconfirmed_maintainer',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

SELECT set_config('request.jwt.claim.sub', '66666666-6666-4666-8666-666666666666', true);
SELECT set_config(
  'smarttrack.probe_disabled_student',
  jsonb_build_object(
    'visible_profiles', (SELECT count(*) FROM public.account_profiles),
    'enabled_account', public.is_enabled_account(),
    'verified_student', public.is_verified_student(),
    'enabled_driver', public.is_enabled_driver(),
    'maintainer', public.is_maintainer()
  )::text,
  true
);

RESET ROLE;

SELECT is(
  (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'verified student sees only own profile'
);
SELECT is(
  (current_setting('smarttrack.probe_unconfirmed_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unconfirmed student sees only own profile'
);
SELECT is(
  (current_setting('smarttrack.probe_unverified_college_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unverified college student sees only own profile'
);
SELECT is(
  (current_setting('smarttrack.probe_driver', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'driver sees only own profile'
);
SELECT is(
  (current_setting('smarttrack.probe_unconfirmed_driver', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unconfirmed driver sees only own profile'
);
SELECT is(
  (current_setting('smarttrack.probe_maintainer', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'maintainer sees only own profile'
);
SELECT is(
  (current_setting('smarttrack.probe_unconfirmed_maintainer', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unconfirmed maintainer sees only own profile'
);
SELECT is(
  (current_setting('smarttrack.probe_disabled_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'disabled student sees only own profile'
);

SELECT ok(
  (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'enabled_account')::boolean,
  'enabled student resolves as enabled'
);
SELECT ok(
  (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'verified_student')::boolean,
  'confirmed college-verified student resolves as verified'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'enabled_driver')::boolean,
  'student does not resolve as driver'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'maintainer')::boolean,
  'student does not resolve as maintainer'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_student', true)::jsonb ->> 'verified_student')::boolean,
  'unconfirmed email is not student-verified'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_student', true)::jsonb ->> 'enabled_account')::boolean,
  'unconfirmed student does not resolve as enabled'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_unverified_college_student', true)::jsonb ->> 'verified_student')::boolean,
  'missing college verification blocks student verification'
);
SELECT ok(
  (current_setting('smarttrack.probe_driver', true)::jsonb ->> 'enabled_driver')::boolean,
  'confirmed enabled driver resolves as driver'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_driver', true)::jsonb ->> 'verified_student')::boolean,
  'driver does not resolve as student'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_driver', true)::jsonb ->> 'enabled_account')::boolean,
  'unconfirmed driver does not resolve as enabled'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_driver', true)::jsonb ->> 'enabled_driver')::boolean,
  'unconfirmed driver does not resolve as driver'
);
SELECT ok(
  (current_setting('smarttrack.probe_maintainer', true)::jsonb ->> 'maintainer')::boolean,
  'enabled maintainer resolves as maintainer'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_maintainer', true)::jsonb ->> 'enabled_account')::boolean,
  'unconfirmed maintainer does not resolve as enabled'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_maintainer', true)::jsonb ->> 'maintainer')::boolean,
  'unconfirmed maintainer does not resolve as maintainer'
);
SELECT ok(
  NOT (current_setting('smarttrack.probe_disabled_student', true)::jsonb ->> 'enabled_account')::boolean,
  'disabled account does not resolve as enabled'
);

SELECT * FROM finish();
ROLLBACK;
