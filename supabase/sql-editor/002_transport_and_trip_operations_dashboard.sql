BEGIN;

CREATE TEMP TABLE dashboard_test_output (
  result_number bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tap_output text NOT NULL
) ON COMMIT DROP;

CREATE FUNCTION pg_temp.smarttrack_checked_test(
  p_query text,
  p_description text,
  p_returns_tap boolean
)
RETURNS text
LANGUAGE plpgsql
AS $function$
DECLARE
  v_result text;
  v_state text;
  v_message text;
  v_detail text;
  v_hint text;
  v_context text;
BEGIN
  BEGIN
    IF p_returns_tap THEN
      EXECUTE p_query INTO v_result;
    ELSE
      EXECUTE p_query;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS
      v_state = RETURNED_SQLSTATE,
      v_message = MESSAGE_TEXT,
      v_detail = PG_EXCEPTION_DETAIL,
      v_hint = PG_EXCEPTION_HINT,
      v_context = PG_EXCEPTION_CONTEXT;
    RETURN extensions.ok(false, p_description) || E'\n' || extensions.diag(
      format(
        'SQLSTATE %s: %s; DETAIL=%s; HINT=%s; CONTEXT=%s',
        COALESCE(v_state, 'unknown'),
        COALESCE(v_message, ''),
        COALESCE(v_detail, ''),
        COALESCE(v_hint, ''),
        COALESCE(replace(v_context, E'\n', ' | '), '')
      )
    );
  END;
  IF p_returns_tap THEN
    RETURN v_result;
  END IF;
  RETURN extensions.ok(true, p_description);
END;
$function$;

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
  EXECUTE format(
    'GRANT EXECUTE ON FUNCTION %I.smarttrack_checked_test(text, text, boolean) TO authenticated',
    v_temp_schema
  );
  v_output_sequence := pg_get_serial_sequence(
    'pg_temp.dashboard_test_output', 'result_number'
  )::regclass;
  EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE %s TO authenticated', v_output_sequence);
END;
$dashboard_grants$;


INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT plan(41);

INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table(
  'public', 'smarttrack_runtime_settings', 'runtime tracking settings table exists'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'buses', 'buses table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'routes', 'routes table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'route_points', 'route_points table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'stops', 'stops table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'bus_route_assignments', 'bus_route_assignments table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'reservations', 'reservations table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'trips', 'trips table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'trip_latest_locations', 'trip_latest_locations table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'location_upload_receipts', 'location receipts table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'trip_completion_requests', 'trip completion requests table exists');
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table('public', 'student_bus_tracking', 'student tracking projection exists');

INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer FROM pg_class AS relation
   JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
   WHERE namespace.nspname = 'public'
     AND relation.relname IN (
       'smarttrack_runtime_settings', 'buses', 'routes', 'route_points',
       'stops', 'bus_route_assignments',
       'reservations', 'trips', 'trip_latest_locations', 'location_upload_receipts',
       'trip_completion_requests', 'student_bus_tracking'
     )
     AND relation.relrowsecurity),
  12,
  'RLS is enabled on every transport and tracking table'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 5 FROM pg_indexes
   WHERE schemaname = 'public'
     AND indexname IN (
       'bus_route_assignments_one_active_per_bus_uidx',
       'reservations_one_active_per_bus_uidx',
       'reservations_one_active_per_driver_uidx',
       'trips_one_active_per_bus_uidx',
       'trips_one_active_per_driver_uidx'
     )
     AND indexdef ILIKE '%WHERE%'),
  'partial unique indexes enforce one active route, reservation and trip'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.trips'::regclass
      AND conname = 'trips_reservation_owner_route_fkey'
      AND contype = 'f'
  ),
  'trip bus, driver and route must match its reservation'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*)::integer = 26 AND bool_and(prosecdef)
      AND bool_and(proowner = 'postgres'::regrole)
      AND bool_and(COALESCE(proconfig, ARRAY[]::text[]) @> ARRAY['search_path=""']::text[])
   FROM pg_proc
   WHERE pronamespace = 'public'::regnamespace
     AND proname IN (
       'get_my_authorization', 'get_tracking_policy',
       'list_permitted_buses', 'reserve_bus',
       'cancel_reservation', 'start_trip',
       'upload_trip_location', 'end_trip', 'retry_end_trip', 'reconcile_my_trip_state',
       'maintainer_provision_driver', 'maintainer_set_account_enabled',
       'maintainer_add_college_domain', 'maintainer_set_college_domain_enabled',
       'maintainer_create_bus', 'maintainer_update_bus_number',
       'maintainer_create_route', 'maintainer_update_route_metadata',
       'maintainer_add_route_point', 'maintainer_add_stop', 'maintainer_set_stop_enabled',
       'maintainer_assign_bus_route', 'maintainer_set_bus_enabled',
       'maintainer_set_route_enabled', 'maintainer_recover_abandoned_reservation',
       'maintainer_recover_abandoned_trip'
     )),
  'transport and maintainer functions are postgres-owned SECURITY DEFINER with empty search paths'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  has_function_privilege('authenticated', 'public.get_tracking_policy()', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.get_tracking_policy()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.get_tracking_policy()', 'EXECUTE')
  AND
  has_function_privilege('authenticated', 'public.get_my_authorization()', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.get_my_authorization()', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.get_my_authorization()', 'EXECUTE')
  AND has_function_privilege('authenticated', 'public.reserve_bus(uuid,uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.reserve_bus(uuid,uuid)', 'EXECUTE')
  AND NOT has_function_privilege('service_role', 'public.reserve_bus(uuid,uuid)', 'EXECUTE')
  AND has_function_privilege(
    'authenticated', 'public.maintainer_provision_driver(uuid,text)', 'EXECUTE'
  )
  AND NOT has_function_privilege(
    'anon', 'public.maintainer_provision_driver(uuid,text)', 'EXECUTE'
  )
  AND NOT has_function_privilege(
    'service_role', 'public.maintainer_provision_driver(uuid,text)', 'EXECUTE'
  ),
  'RPC execution is restricted to authenticated callers and checked inside functions'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  has_table_privilege('authenticated', 'public.student_bus_tracking', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.student_bus_tracking', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.smarttrack_runtime_settings', 'SELECT')
  AND NOT has_table_privilege('service_role', 'public.smarttrack_runtime_settings', 'SELECT')
  AND NOT has_table_privilege('service_role', 'public.student_bus_tracking', 'SELECT')
  AND NOT has_table_privilege('service_role', 'public.reservations', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.trip_latest_locations', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.location_upload_receipts', 'SELECT'),
  'direct writes and private location/receipt reads are denied'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'student_bus_tracking'
  )
  AND NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename <> 'student_bus_tracking'
      AND tablename IN ('reservations', 'trips', 'trip_latest_locations')
  ),
  'Realtime publishes the restricted tracking projection, not private lifecycle tables'
);

INSERT INTO auth.users (id, aud, role, email, email_confirmed_at)
VALUES
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'authenticated', 'authenticated',
    'transport-driver-one@example.invalid', now()),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'authenticated', 'authenticated',
    'transport-driver-two@example.invalid', now());

INSERT INTO public.account_profiles (id, role, enabled, college_verified)
VALUES
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'driver', true, false),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'driver', true, false);

INSERT INTO public.buses (id, bus_number, environment)
VALUES
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'TEST-BUS-01', 'demo'),
  ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 'TEST-BUS-02', 'production');
INSERT INTO public.routes (id, name, direction, origin, destination, environment)
VALUES (
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
  'Synthetic Test Route', 'northbound', 'Test Origin', 'Test Destination', 'demo'
), (
  'ffffffff-ffff-4fff-8fff-ffffffffffff',
  'Synthetic Production Route', 'southbound', 'Other Origin', 'Other Destination',
  'production'
);
INSERT INTO public.bus_route_assignments (bus_id, route_id, direction)
VALUES (
  'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
  'northbound'
), (
  'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',
  'ffffffff-ffff-4fff-8fff-ffffffffffff',
  'southbound'
);
INSERT INTO public.route_points (route_id, sequence, latitude, longitude)
VALUES
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 1, 12.9716, 77.5946),
  ('ffffffff-ffff-4fff-8fff-ffffffffffff', 1, 13.0827, 80.2707);
INSERT INTO public.stops (route_id, name, sequence, latitude, longitude)
VALUES
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'Demo Stop', 1, 12.9716, 77.5946),
  ('ffffffff-ffff-4fff-8fff-ffffffffffff', 'Production Stop', 1, 13.0827, 80.2707);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 1
      AND bool_and(environment = 'demo'
        AND location_update_interval_seconds = 5
        AND stale_location_threshold_seconds = 30
        AND tracking_unavailable_seconds = 60)
   FROM public.get_tracking_policy()),
  'eligible caller receives the approved demo tracking thresholds'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer FROM public.route_points),
  1,
  'driver route geometry is limited to assigned demo routes'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer FROM public.stops),
  1,
  'driver stops are limited to assigned demo routes'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 1
      AND bool_and(role = 'driver'
        AND enabled
        AND email_verified
        AND NOT student_college_verified
        AND environment = 'demo')
   FROM public.get_my_authorization()),
  'authorization resolution returns only the caller trusted profile state'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $$SELECT * FROM public.reserve_bus(
    'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
    '10000000-0000-4000-8000-000000000001'
  )$$,
  'enabled driver can reserve an available assigned bus',
  false
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT idempotent_retry FROM public.reserve_bus(
      'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
      '10000000-0000-4000-8000-000000000001'
    )),
    true,
    'reservation replay with the same request key returns the existing reservation'
  )$tap$,
  'reservation replay with the same request key returns the existing reservation',
  true
);

SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT is_available FROM public.list_permitted_buses()
     WHERE bus_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'),
    false,
    'permitted bus list reports an active reservation without exposing its owner'
  )$tap$,
  'permitted bus list reports an active reservation without exposing its owner',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.reserve_bus(
      'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
      '20000000-0000-4000-8000-000000000001'
    )$$,
    'P0001',
    'RESERVATION_CONFLICT',
    'competing driver cannot reserve an already-reserved bus'
  )$tap$,
  'competing driver cannot reserve an already-reserved bus',
  true
);

SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $$SELECT * FROM public.start_trip(
    (SELECT id FROM public.reservations
     WHERE driver_id = auth.uid() AND status = 'reserved'),
    'real',
    '30000000-0000-4000-8000-000000000001'
  )$$,
  'reservation owner can start one trip',
  false
);

INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $$SELECT * FROM public.upload_trip_location(
    (SELECT id FROM public.trips
     WHERE driver_id = auth.uid() AND status = 'active'),
    12.9716, 77.5946, clock_timestamp() - interval '10 seconds',
    5, 24, 'real', '40000000-0000-4000-8000-000000000001'
  )$$,
  'active trip owner can upload a valid latest location',
  false
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT idempotent_retry FROM public.upload_trip_location(
      (SELECT id FROM public.trips
       WHERE driver_id = auth.uid() AND status = 'active'),
      12.9716, 77.5946, clock_timestamp() - interval '10 seconds',
      5, 24, 'real', '40000000-0000-4000-8000-000000000001'
    )),
    true,
    'replayed location update returns its original receipt'
  )$tap$,
  'replayed location update returns its original receipt',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.upload_trip_location(
      (SELECT id FROM public.trips
       WHERE driver_id = auth.uid() AND status = 'active'),
      12.9717, 77.5947, clock_timestamp() - interval '20 seconds',
      5, 24, 'real', '40000000-0000-4000-8000-000000000002'
    )$$,
    'P0001',
    'OUT_OF_ORDER_LOCATION',
    'older location cannot replace the accepted latest position'
  )$tap$,
  'older location cannot replace the accepted latest position',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.upload_trip_location(
      (SELECT id FROM public.trips
       WHERE driver_id = auth.uid() AND status = 'active'),
      12.9718, 77.5948, clock_timestamp() - interval '31 seconds',
      5, 24, 'real', '40000000-0000-4000-8000-000000000004'
    )$$,
    'P0001',
    'STALE_LOCATION',
    'location older than the configured stale threshold is rejected'
  )$tap$,
  'location older than the configured stale threshold is rejected',
  true
);

INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $$SELECT * FROM public.end_trip(
    (SELECT id FROM public.trips
     WHERE driver_id = auth.uid() AND status = 'active'),
    '50000000-0000-4000-8000-000000000001'
  )$$,
  'owner can end a trip and release its reservation atomically',
  false
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT status::text FROM public.trips WHERE driver_id = auth.uid()),
    'completed',
    'end operation leaves trip terminal'
  )$tap$,
  'end operation leaves trip terminal',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT status::text FROM public.reservations WHERE driver_id = auth.uid()),
    'completed',
    'end operation leaves reservation terminal'
  )$tap$,
  'end operation leaves reservation terminal',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT idempotent_retry FROM public.retry_end_trip(
      (SELECT id FROM public.trips WHERE driver_id = auth.uid()),
      '50000000-0000-4000-8000-000000000001'
    )),
    true,
    'repeated end with the same idempotency key is safe'
  )$tap$,
  'repeated end with the same idempotency key is safe',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.upload_trip_location(
      (SELECT id FROM public.trips WHERE driver_id = auth.uid()),
      12.9718, 77.5948, clock_timestamp(),
      5, 24, 'real', '40000000-0000-4000-8000-000000000003'
    )$$,
    'P0001',
    'TRIP_NOT_ACTIVE',
    'terminal trip rejects subsequent location updates'
  )$tap$,
  'terminal trip rejects subsequent location updates',
  true
);

SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $$SELECT * FROM public.reserve_bus(
    'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
    '20000000-0000-4000-8000-000000000002'
  )$$,
  'released bus can be reserved by another enabled driver',
  false
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $$SELECT * FROM public.cancel_reservation(
    (SELECT id FROM public.reservations
     WHERE driver_id = auth.uid() AND status = 'reserved'),
    '60000000-0000-4000-8000-000000000001'
  )$$,
  'owner can cancel an unstarted reservation',
  false
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT status::text FROM public.reservations WHERE driver_id = auth.uid()),
    'cancelled',
    'cancellation marks reservation terminal'
  )$tap$,
  'cancellation marks reservation terminal',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT idempotent_retry FROM public.cancel_reservation(
      (SELECT id FROM public.reservations WHERE driver_id = auth.uid()),
      '60000000-0000-4000-8000-000000000001'
    )),
    true,
    'repeated cancellation with the same key is safe'
  )$tap$,
  'repeated cancellation with the same key is safe',
  true
);
RESET ROLE;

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
      WHEN output.tap_output ~ '^1\.\.' THEN 'PLAN'
      ELSE 'PGTAP_DIAGNOSTIC'
    END AS result_type,
    output.tap_output AS detail
  FROM pg_temp.dashboard_test_output AS output
  UNION ALL
  SELECT
    COALESCE((SELECT max(result_number) FROM pg_temp.dashboard_test_output), 0) + 1,
    'SUMMARY',
    format('planned=41; assertions=%s; passed=%s; failed=%s',
      totals.assertions, totals.passed, totals.failed)
  FROM totals
)
SELECT
  records.result_number,
  records.result_type,
  records.detail,
  41::integer AS planned_assertions,
  totals.assertions AS reported_assertions,
  totals.passed,
  totals.failed
FROM records
CROSS JOIN totals
ORDER BY records.result_number;

ROLLBACK;
