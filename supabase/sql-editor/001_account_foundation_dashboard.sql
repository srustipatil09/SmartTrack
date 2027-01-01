BEGIN;

CREATE TEMP TABLE dashboard_test_output (
  result_number bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tap_output text NOT NULL
) ON COMMIT DROP;

DO $dashboard_grants$
DECLARE
  v_temp_schema name;
  v_output_sequence regclass;
BEGIN
  SELECT nspname INTO v_temp_schema
  FROM pg_namespace
  WHERE oid = pg_my_temp_schema();
  EXECUTE format('GRANT USAGE ON SCHEMA %I TO authenticated', v_temp_schema);
  EXECUTE 'GRANT INSERT ON TABLE pg_temp.dashboard_test_output TO authenticated';
  v_output_sequence := pg_get_serial_sequence(
    'pg_temp.dashboard_test_output', 'result_number'
  )::regclass;
  EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE %s TO authenticated', v_output_sequence);
END;
$dashboard_grants$;


INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT plan(82);

CREATE TABLE public.smarttrack_default_privilege_probe (id bigint);
CREATE SEQUENCE public.smarttrack_default_privilege_probe_seq;
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(to_regtype('public.account_role') IS NOT NULL, 'account_role enum exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(to_regtype('public.reservation_status') IS NOT NULL, 'reservation_status enum exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(to_regtype('public.trip_status') IS NOT NULL, 'trip_status enum exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(to_regtype('public.trip_mode') IS NOT NULL, 'trip_mode enum exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(to_regtype('public.completion_request_status') IS NOT NULL, 'completion_request_status enum exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(to_regtype('public.smarttrack_environment') IS NOT NULL, 'smarttrack_environment enum exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.account_role'::regtype)
    = ARRAY['student', 'driver', 'maintainer']::text[],
  'account_role labels match the approved roles'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.reservation_status'::regtype)
    = ARRAY['reserved', 'in_trip', 'cancelled', 'completed', 'recovered']::text[],
  'reservation_status labels match the approved lifecycle'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.trip_status'::regtype)
    = ARRAY['active', 'completed', 'cancelled', 'recovered']::text[],
  'trip_status labels match the approved lifecycle'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.trip_mode'::regtype)
    = ARRAY['real', 'simulation']::text[],
  'trip_mode labels match the approved modes'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.completion_request_status'::regtype)
    = ARRAY['pending', 'acknowledged', 'failed']::text[],
  'completion_request_status labels match the approved lifecycle'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT array_agg(enumlabel::text ORDER BY enumsortorder)
   FROM pg_enum WHERE enumtypid = 'public.smarttrack_environment'::regtype)
    = ARRAY['demo', 'production']::text[],
  'smarttrack_environment labels match the documented environments'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'account_profiles', 'account_profiles exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'college_domains', 'college_domains exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.account_profiles'::regclass),
  'account_profiles has RLS enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.college_domains'::regclass),
  'college_domains has RLS enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*)::integer = 2 AND bool_and(roles.rolname = 'postgres')
   FROM pg_class AS relations
   JOIN pg_namespace AS namespaces ON namespaces.oid = relations.relnamespace
   JOIN pg_roles AS roles ON roles.oid = relations.relowner
   WHERE namespaces.nspname = 'public'
     AND relations.relname IN ('account_profiles', 'college_domains')),
  'foundation tables are owned by postgres'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'account_profiles'),
  1,
  'account_profiles has only its self-read policy'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'college_domains'),
  0,
  'college_domains has no client policies'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(has_table_privilege('authenticated', 'public.account_profiles', 'SELECT'),
  'authenticated may select account_profiles subject to RLS');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('anon', 'public.account_profiles', 'SELECT'),
  'anon cannot select account_profiles');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('authenticated', 'public.account_profiles', 'INSERT'),
  'authenticated cannot insert account_profiles');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('authenticated', 'public.account_profiles', 'UPDATE'),
  'authenticated cannot update account_profiles');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('authenticated', 'public.account_profiles', 'DELETE'),
  'authenticated cannot delete account_profiles');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('service_role', 'public.account_profiles', 'SELECT'),
  'service_role has no direct account_profiles table grant');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT has_table_privilege('service_role', 'public.account_profiles', 'INSERT')
  AND NOT has_table_privilege('service_role', 'public.account_profiles', 'UPDATE')
  AND NOT has_table_privilege('service_role', 'public.account_profiles', 'DELETE')
  AND NOT has_table_privilege('service_role', 'public.account_profiles', 'TRUNCATE'),
  'service_role cannot write account_profiles directly'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('authenticated', 'public.college_domains', 'SELECT'),
  'authenticated cannot read college_domains');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('anon', 'public.college_domains', 'SELECT'),
  'anon cannot read college_domains');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_table_privilege('service_role', 'public.college_domains', 'SELECT'),
  'service_role has no direct college_domains table grant');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT has_table_privilege('service_role', 'public.college_domains', 'INSERT')
  AND NOT has_table_privilege('service_role', 'public.college_domains', 'UPDATE')
  AND NOT has_table_privilege('service_role', 'public.college_domains', 'DELETE')
  AND NOT has_table_privilege('service_role', 'public.college_domains', 'TRUNCATE'),
  'service_role cannot write college_domains directly'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT has_table_privilege('authenticated', 'public.college_domains', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.college_domains', 'UPDATE')
  AND NOT has_table_privilege('authenticated', 'public.college_domains', 'DELETE'),
  'authenticated has no college_domains write privileges'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT has_table_privilege('anon', 'public.college_domains', 'INSERT')
  AND NOT has_table_privilege('anon', 'public.college_domains', 'UPDATE')
  AND NOT has_table_privilege('anon', 'public.college_domains', 'DELETE'),
  'anon has no college_domains write privileges'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(has_type_privilege('authenticated', 'public.account_role', 'USAGE'),
  'authenticated can decode account role values');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_type_privilege('anon', 'public.account_role', 'USAGE'),
  'anon cannot use the account role type');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_schema_privilege('authenticated', 'public', 'CREATE'),
  'authenticated cannot create objects in public');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_schema_privilege('anon', 'public', 'CREATE'),
  'anon cannot create objects in public');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(has_function_privilege('authenticated', 'public.is_enabled_account()', 'EXECUTE'),
  'authenticated can execute is_enabled_account');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_function_privilege('anon', 'public.is_enabled_account()', 'EXECUTE'),
  'anon cannot execute is_enabled_account');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(has_function_privilege('authenticated', 'public.is_verified_student()', 'EXECUTE'),
  'authenticated can execute is_verified_student');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_function_privilege('anon', 'public.is_verified_student()', 'EXECUTE'),
  'anon cannot execute is_verified_student');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(has_function_privilege('authenticated', 'public.is_enabled_driver()', 'EXECUTE'),
  'authenticated can execute is_enabled_driver');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_function_privilege('anon', 'public.is_enabled_driver()', 'EXECUTE'),
  'anon cannot execute is_enabled_driver');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(has_function_privilege('authenticated', 'public.is_maintainer()', 'EXECUTE'),
  'authenticated can execute is_maintainer');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(NOT has_function_privilege('anon', 'public.is_maintainer()', 'EXECUTE'),
  'anon cannot execute is_maintainer');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT has_function_privilege('service_role', 'public.is_enabled_account()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.is_verified_student()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.is_enabled_driver()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.is_maintainer()', 'EXECUTE'),
  'service_role cannot execute account authorization helpers'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT lives_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('foundation.example.invalid', 'demo')$$,
  'a normalized exact domain can be configured by a privileged operator'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT throws_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('foundation.example.invalid', 'demo')$$,
  '23505',
  NULL,
  'duplicate domain in one environment is rejected'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT throws_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('Foundation.example.invalid', 'demo')$$,
  '23514',
  NULL,
  'uppercase domain values are rejected'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT throws_ok(
  $$INSERT INTO public.college_domains (domain, environment)
    VALUES ('*.example.invalid', 'demo')$$,
  '23514',
  NULL,
  'wildcard domain values are rejected'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT lives_ok(
  $$DELETE FROM auth.users WHERE id = '99999999-9999-4999-8999-999999999999'$$,
  'deleting a synthetic Auth user succeeds'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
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
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'verified student sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_unconfirmed_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unconfirmed student sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_unverified_college_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unverified college student sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_driver', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'driver sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_unconfirmed_driver', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unconfirmed driver sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_maintainer', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'maintainer sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_unconfirmed_maintainer', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'unconfirmed maintainer sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (current_setting('smarttrack.probe_disabled_student', true)::jsonb ->> 'visible_profiles')::integer,
  1, 'disabled student sees only own profile'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'enabled_account')::boolean,
  'enabled student resolves as enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'verified_student')::boolean,
  'confirmed college-verified student resolves as verified'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'enabled_driver')::boolean,
  'student does not resolve as driver'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_verified_student', true)::jsonb ->> 'maintainer')::boolean,
  'student does not resolve as maintainer'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_student', true)::jsonb ->> 'verified_student')::boolean,
  'unconfirmed email is not student-verified'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_student', true)::jsonb ->> 'enabled_account')::boolean,
  'unconfirmed student does not resolve as enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_unverified_college_student', true)::jsonb ->> 'verified_student')::boolean,
  'missing college verification blocks student verification'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (current_setting('smarttrack.probe_driver', true)::jsonb ->> 'enabled_driver')::boolean,
  'confirmed enabled driver resolves as driver'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_driver', true)::jsonb ->> 'verified_student')::boolean,
  'driver does not resolve as student'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_driver', true)::jsonb ->> 'enabled_account')::boolean,
  'unconfirmed driver does not resolve as enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_driver', true)::jsonb ->> 'enabled_driver')::boolean,
  'unconfirmed driver does not resolve as driver'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (current_setting('smarttrack.probe_maintainer', true)::jsonb ->> 'maintainer')::boolean,
  'enabled maintainer resolves as maintainer'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_maintainer', true)::jsonb ->> 'enabled_account')::boolean,
  'unconfirmed maintainer does not resolve as enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_unconfirmed_maintainer', true)::jsonb ->> 'maintainer')::boolean,
  'unconfirmed maintainer does not resolve as maintainer'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT (current_setting('smarttrack.probe_disabled_student', true)::jsonb ->> 'enabled_account')::boolean,
  'disabled account does not resolve as enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT finish FROM finish();
WITH totals AS (
  SELECT
    count(*) FILTER (WHERE tap_output ~ '^ok [0-9]+')::integer AS passed,
    count(*) FILTER (WHERE tap_output ~ '^not ok [0-9]+')::integer AS failed,
    count(*) FILTER (WHERE tap_output ~ '^(ok|not ok) [0-9]+')::integer AS assertions
  FROM pg_temp.dashboard_test_output
),
records AS (
  SELECT
    output.result_number,
    CASE
      WHEN output.tap_output ~ '^(ok|not ok) [0-9]+' THEN 'ASSERTION'
      WHEN output.tap_output ~ '^1\\.\\.' THEN 'PLAN'
      ELSE 'PGTAP_DIAGNOSTIC'
    END AS result_type,
    output.tap_output AS detail
  FROM pg_temp.dashboard_test_output AS output
  UNION ALL
  SELECT
    COALESCE((SELECT max(result_number) FROM pg_temp.dashboard_test_output), 0) + 1,
    'SUMMARY',
    format('planned=82; assertions=%s; passed=%s; failed=%s',
      totals.assertions, totals.passed, totals.failed)
  FROM totals
)
SELECT
  records.result_number,
  records.result_type,
  records.detail,
  82::integer AS planned_assertions,
  totals.assertions AS reported_assertions,
  totals.passed,
  totals.failed
FROM records
CROSS JOIN totals
ORDER BY records.result_number;

ROLLBACK;
