BEGIN;

CREATE TEMP TABLE dashboard_test_output (
  result_number bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tap_output text NOT NULL
) ON COMMIT DROP;

CREATE TEMP TABLE history_test_trip_ids (
  trip_kind text PRIMARY KEY,
  trip_id uuid NOT NULL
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
  EXECUTE 'GRANT SELECT, INSERT ON TABLE pg_temp.history_test_trip_ids TO authenticated';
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
SELECT plan(30);

INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT has_table(
  'public', 'trip_location_history', 'append-only trip location history exists'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT relrowsecurity
   FROM pg_class
   WHERE oid = 'public.trip_location_history'::regclass),
  'raw trip history has row-level security enabled'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  NOT has_table_privilege('authenticated', 'public.trip_location_history', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.trip_location_history', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.trip_location_history', 'UPDATE')
  AND NOT has_table_privilege('authenticated', 'public.trip_location_history', 'DELETE')
  AND NOT has_table_privilege('authenticated', 'public.trip_location_history', 'TRUNCATE')
  AND NOT has_table_privilege('service_role', 'public.trip_location_history', 'SELECT'),
  'clients and service_role have no direct raw-history privileges'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer
   FROM pg_trigger
   WHERE tgrelid = 'public.trip_location_history'::regclass
     AND NOT tgisinternal
     AND tgname IN (
       'trip_location_history_no_row_mutation',
       'trip_location_history_no_truncate'
     )),
  2,
  'history rows cannot be updated, deleted, or truncated'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.trip_location_history'::regclass
      AND conname = 'trip_location_history_pkey'
      AND contype = 'p'
  ),
  'history primary key deduplicates each trip client-update identifier'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) >= 4
   FROM pg_constraint
   WHERE conrelid = 'public.trip_location_history'::regclass
     AND contype = 'c'),
  'history samples enforce coordinate, accuracy, and speed constraints'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  to_regclass('public.trip_location_history_chronological_idx') IS NOT NULL,
  'trip history has a chronological retrieval index'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer
   FROM pg_attribute
   WHERE attrelid = 'public.trips'::regclass
     AND attname IN (
       'bus_number_snapshot', 'route_name_snapshot',
       'route_direction_snapshot', 'route_geometry_hash', 'route_snapshot'
     )
     AND NOT attisdropped),
  5,
  'new trips preserve bus, route, direction, geometry, and stop snapshots'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid = 'public.trips'::regclass
      AND tgname = 'trips_capture_route_snapshot'
      AND NOT tgisinternal
  ),
  'trip route snapshots are captured when a trip is created'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT prosecdef
      AND proowner = 'postgres'::regrole
      AND COALESCE(proconfig, ARRAY[]::text[])
        @> ARRAY['search_path=""']::text[]
      AND provolatile = 's'
   FROM pg_proc
   WHERE oid = 'public.calculate_route_geometry_hash(uuid)'::regprocedure),
  'route compatibility fingerprint uses a restricted stable helper'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT prosecdef
      AND proowner = 'postgres'::regrole
      AND COALESCE(proconfig, ARRAY[]::text[])
        @> ARRAY['search_path=""']::text[]
      AND provolatile = 'v'
   FROM pg_proc
   WHERE oid = 'public.upload_trip_location(uuid,double precision,double precision,timestamp with time zone,double precision,double precision,public.trip_mode,uuid)'::regprocedure)
  AND has_function_privilege(
    'authenticated',
    'public.upload_trip_location(uuid,double precision,double precision,timestamp with time zone,double precision,double precision,public.trip_mode,uuid)',
    'EXECUTE'
  )
  AND NOT has_function_privilege(
    'anon',
    'public.upload_trip_location(uuid,double precision,double precision,timestamp with time zone,double precision,double precision,public.trip_mode,uuid)',
    'EXECUTE'
  )
  AND NOT has_function_privilege(
    'service_role',
    'public.upload_trip_location(uuid,double precision,double precision,timestamp with time zone,double precision,double precision,public.trip_mode,uuid)',
    'EXECUTE'
  ),
  'location upload remains an authenticated-only atomic volatile RPC'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 5
      AND bool_and(prosecdef)
      AND bool_and(proowner = 'postgres'::regrole)
      AND bool_and(COALESCE(proconfig, ARRAY[]::text[])
        @> ARRAY['search_path=""']::text[])
      AND bool_and(provolatile = 's')
   FROM pg_proc
   WHERE oid IN (
     'public.list_my_completed_trips(integer,integer)'::regprocedure,
     'public.get_my_trip_location_history(uuid,integer,integer)'::regprocedure,
     'public.maintainer_list_trip_history(public.smarttrack_environment,integer,integer)'::regprocedure,
     'public.maintainer_get_trip_location_history(public.smarttrack_environment,uuid,integer,integer)'::regprocedure,
     'public.get_student_historical_eta_segments(uuid)'::regprocedure
   )),
  'history and aggregate ETA reads are stable restricted SECURITY DEFINER RPCs'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  has_function_privilege(
    'authenticated', 'public.list_my_completed_trips(integer,integer)', 'EXECUTE'
  )
  AND has_function_privilege(
    'authenticated', 'public.get_my_trip_location_history(uuid,integer,integer)', 'EXECUTE'
  )
  AND has_function_privilege(
    'authenticated', 'public.maintainer_list_trip_history(public.smarttrack_environment,integer,integer)',
    'EXECUTE'
  )
  AND has_function_privilege(
    'authenticated', 'public.maintainer_get_trip_location_history(public.smarttrack_environment,uuid,integer,integer)',
    'EXECUTE'
  )
  AND has_function_privilege(
    'authenticated', 'public.get_student_historical_eta_segments(uuid)', 'EXECUTE'
  )
  AND NOT has_function_privilege(
    'anon', 'public.get_student_historical_eta_segments(uuid)', 'EXECUTE'
  )
  AND NOT has_function_privilege(
    'service_role', 'public.get_student_historical_eta_segments(uuid)', 'EXECUTE'
  ),
  'history RPCs are executable by authenticated users only'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT relrowsecurity
   FROM pg_class
   WHERE oid = 'public.historical_eta_settings'::regclass)
  AND NOT has_table_privilege('authenticated', 'public.historical_eta_settings', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.historical_eta_settings', 'UPDATE')
  AND (SELECT minimum_segment_sample_count = 5
       FROM public.historical_eta_settings
       WHERE environment = 'demo'),
  'ETA minimum sample setting is private with an explicit development default of five'
);

INSERT INTO auth.users (id, aud, role, email, email_confirmed_at)
VALUES
  ('11111111-1111-4111-8111-111111111111', 'authenticated', 'authenticated',
    'history-driver-one@example.invalid', now()),
  ('22222222-2222-4222-8222-222222222222', 'authenticated', 'authenticated',
    'history-driver-two@example.invalid', now()),
  ('33333333-3333-4333-8333-333333333333', 'authenticated', 'authenticated',
    'history-student@example.invalid', now()),
  ('44444444-4444-4444-8444-444444444444', 'authenticated', 'authenticated',
    'history-maintainer@example.invalid', now());

INSERT INTO public.account_profiles (id, role, enabled, college_verified)
VALUES
  ('11111111-1111-4111-8111-111111111111', 'driver', true, false),
  ('22222222-2222-4222-8222-222222222222', 'driver', true, false),
  ('33333333-3333-4333-8333-333333333333', 'student', true, true),
  ('44444444-4444-4444-8444-444444444444', 'maintainer', true, false);

INSERT INTO public.buses (id, bus_number, environment)
VALUES
  ('55555555-5555-4555-8555-555555555555', 'HISTORY-TEST-BUS', 'demo');
INSERT INTO public.routes (
  id, name, direction, origin, destination, environment
)
VALUES (
  '66666666-6666-4666-8666-666666666666',
  'Synthetic History Route', 'northbound', 'Test Origin', 'Test Destination', 'demo'
);
INSERT INTO public.bus_route_assignments (bus_id, route_id, direction)
VALUES (
  '55555555-5555-4555-8555-555555555555',
  '66666666-6666-4666-8666-666666666666',
  'northbound'
);
INSERT INTO public.route_points (route_id, sequence, latitude, longitude)
VALUES
  ('66666666-6666-4666-8666-666666666666', 1, 12.971600, 77.594600),
  ('66666666-6666-4666-8666-666666666666', 2, 12.972000, 77.595000),
  ('66666666-6666-4666-8666-666666666666', 3, 12.972400, 77.595400);
INSERT INTO public.stops (route_id, name, sequence, latitude, longitude)
VALUES
  ('66666666-6666-4666-8666-666666666666', 'History Stop One', 1, 12.971600, 77.594600),
  ('66666666-6666-4666-8666-666666666666', 'History Stop Two', 2, 12.972000, 77.595000),
  ('66666666-6666-4666-8666-666666666666', 'History Stop Three', 3, 12.972400, 77.595400);

DO $history_fixtures$
DECLARE
  v_reservation_id uuid;
  v_trip_id uuid;
  v_first_real_trip_id uuid;
  v_capture timestamptz;
  v_update_id uuid;
  v_index integer;
BEGIN
  PERFORM set_config(
    'request.jwt.claim.sub',
    '11111111-1111-4111-8111-111111111111',
    true
  );

  FOR v_index IN 1..5 LOOP
    SELECT reservation.reservation_id
    INTO v_reservation_id
    FROM public.reserve_bus(
      '55555555-5555-4555-8555-555555555555',
      gen_random_uuid()
    ) AS reservation;
    SELECT trip.trip_id
    INTO v_trip_id
    FROM public.start_trip(
      v_reservation_id,
      'real',
      gen_random_uuid()
    ) AS trip;
    INSERT INTO pg_temp.history_test_trip_ids (trip_kind, trip_id)
    VALUES ('fixture_real_' || v_index::text, v_trip_id);

    IF v_index = 1 THEN
      v_first_real_trip_id := v_trip_id;
      INSERT INTO pg_temp.history_test_trip_ids (trip_kind, trip_id)
      VALUES ('real', v_trip_id);
    END IF;

    PERFORM pg_sleep(0.002);
    v_capture := clock_timestamp();
    v_update_id := gen_random_uuid();
    PERFORM public.upload_trip_location(
      v_trip_id, 12.971600, 77.594600, v_capture,
      4, 20, 'real', v_update_id
    );

    IF v_index = 1 THEN
      PERFORM public.upload_trip_location(
        v_trip_id, 12.971600, 77.594600, v_capture,
        4, 20, 'real', v_update_id
      );
    END IF;

    PERFORM pg_sleep(0.002);
    PERFORM public.upload_trip_location(
      v_trip_id, 12.972000, 77.595000, clock_timestamp(),
      4, 20, 'real', gen_random_uuid()
    );
    PERFORM pg_sleep(0.002);
    PERFORM public.upload_trip_location(
      v_trip_id, 12.972400, 77.595400, clock_timestamp(),
      4, 20, 'real', gen_random_uuid()
    );
    PERFORM public.end_trip(v_trip_id, gen_random_uuid());
  END LOOP;

  SELECT reservation.reservation_id
  INTO v_reservation_id
  FROM public.reserve_bus(
    '55555555-5555-4555-8555-555555555555',
    gen_random_uuid()
  ) AS reservation;
  SELECT trip.trip_id
  INTO v_trip_id
  FROM public.start_trip(
    v_reservation_id,
    'simulation',
    gen_random_uuid()
  ) AS trip;
  INSERT INTO pg_temp.history_test_trip_ids (trip_kind, trip_id)
  VALUES ('simulation', v_trip_id);
  PERFORM pg_sleep(0.002);
  PERFORM public.upload_trip_location(
    v_trip_id, 12.971600, 77.594600, clock_timestamp(),
    NULL, NULL, 'simulation', gen_random_uuid()
  );
  PERFORM pg_sleep(0.002);
  PERFORM public.upload_trip_location(
    v_trip_id, 12.972000, 77.595000, clock_timestamp(),
    NULL, NULL, 'simulation', gen_random_uuid()
  );
  PERFORM public.end_trip(v_trip_id, gen_random_uuid());
END;
$history_fixtures$;

INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 6 AND bool_and(trip.status = 'completed')
   FROM public.trips AS trip
   WHERE trip.driver_id = '11111111-1111-4111-8111-111111111111')
  AND (SELECT count(*) = 6
       FROM public.trip_latest_locations AS latest
       JOIN public.trips AS trip ON trip.id = latest.trip_id
       WHERE trip.driver_id = '11111111-1111-4111-8111-111111111111')
  AND (SELECT count(*) = 6 AND bool_and(reservation.status = 'completed')
       FROM public.reservations AS reservation
       WHERE reservation.driver_id = '11111111-1111-4111-8111-111111111111'),
  'existing reservation, trip completion, and latest-location operations remain intact'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 6
      AND bool_and(trip.bus_number_snapshot = 'HISTORY-TEST-BUS')
      AND bool_and(trip.route_geometry_hash IS NOT NULL)
      AND bool_and(jsonb_array_length(trip.route_snapshot -> 'geometry') = 3)
      AND bool_and(jsonb_array_length(trip.route_snapshot -> 'stops') = 3)
   FROM public.trips AS trip
   WHERE trip.driver_id = '11111111-1111-4111-8111-111111111111'),
  'new real and simulation trips retain their route and stop snapshot'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 6
      AND count(*) FILTER (WHERE mode = 'real') = 5
      AND count(*) FILTER (WHERE mode = 'simulation') = 1
      AND bool_and(route_snapshot IS NOT NULL)
   FROM public.list_my_completed_trips(100, 0)),
  'completed-trip listing returns only the authenticated driver records and route snapshots'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 3
      AND bool_and(history.mode = 'real')
      AND bool_and(history.captured_at >= trip.started_at)
      AND bool_and(history.captured_at <= trip.ended_at)
   FROM public.trip_location_history AS history
   JOIN public.trips AS trip ON trip.id = history.trip_id
   WHERE history.trip_id = (
     SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'
   )),
  'authorized real-trip uploads are recorded in chronological history'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer
   FROM public.trip_location_history AS history
   WHERE history.trip_id = (
     SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'
   )),
  3,
  'repeated client update identifiers do not create duplicate history samples'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', true);

INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT count(*)::integer
     FROM public.get_my_trip_location_history(
       (SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'),
       500,
       0
     )),
    3,
    'driver can retrieve paginated history for an owned completed trip'
  )$tap$,
  'driver can retrieve paginated history for an owned completed trip',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.upload_trip_location(
      (SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'),
      NULL::double precision,
      77.594600,
      clock_timestamp(),
      4,
      20,
      'real',
      '77777777-7777-4777-8777-777777777777'
    )$$,
    'P0001',
    'INVALID_LOCATION',
    'null latitude is rejected before recording history'
  )$tap$,
  'null coordinates are rejected before recording history',
  true
);
RESET ROLE;INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT is(
  (SELECT count(*)::integer
   FROM public.trip_location_history AS history
   WHERE history.trip_id = (
     SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'
   )),
  3,
  'invalid location input creates no history row'
);

SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claim.sub', '22222222-2222-4222-8222-222222222222', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.get_my_trip_location_history(
      (SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'),
      500,
      0
    )$$,
    'P0001',
    'NOT_OWNER',
    'another driver cannot read a trip history'
  )$tap$,
  'cross-driver trip history access is rejected',
  true
);

SELECT set_config('request.jwt.claim.sub', '33333333-3333-4333-8333-333333333333', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.get_my_trip_location_history(
      (SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'),
      500,
      0
    )$$,
    'P0001',
    'NOT_DRIVER',
    'students cannot request raw historical locations'
  )$tap$,
  'student raw-history RPC access is rejected',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.ok(
    NOT has_table_privilege('authenticated', 'public.trip_location_history', 'SELECT'),
    'students have no direct raw-history table access'
  )$tap$,
  'students have no direct raw-history table access',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.ok(
    (SELECT count(*) = 2
        AND bool_and(segment.sample_count = 5)
        AND bool_and(segment.minimum_sample_count = 5)
     FROM public.get_student_historical_eta_segments(
       '66666666-6666-4666-8666-666666666666'
     ) AS segment),
    'student receives only aggregate real-trip segment medians'
  )$tap$,
  'aggregate ETA includes five compatible real trips and excludes simulation',
  true
);

RESET ROLE;
UPDATE public.historical_eta_settings
SET minimum_segment_sample_count = 6
WHERE environment = 'demo';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '33333333-3333-4333-8333-333333333333', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.is(
    (SELECT count(*)::integer
     FROM public.get_student_historical_eta_segments(
       '66666666-6666-4666-8666-666666666666'
     )),
    0,
    'insufficient observations return no historical ETA segments'
  )$tap$,
  'historical ETA requires the configured minimum observation count',
  true
);
RESET ROLE;
UPDATE public.historical_eta_settings
SET minimum_segment_sample_count = 5
WHERE environment = 'demo';
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-8444-444444444444', true);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT ok(
  (SELECT count(*) = 6
   FROM public.maintainer_list_trip_history('demo', 100, 0) AS listed
    WHERE listed.trip_id IN (
      SELECT trip_id FROM pg_temp.history_test_trip_ids
    ))
  AND (SELECT count(*) = 3
       FROM public.maintainer_get_trip_location_history(
         'demo',
         (SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'),
         500,
         0
       )),
  'maintainer can access raw history within the authorized environment'
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.maintainer_list_trip_history('production', 100, 0)$$,
    'P0001',
    'ENVIRONMENT_NOT_PERMITTED',
    'maintainer cannot list history outside the authorized environment'
  )$tap$,
  'maintainer list access rejects an unauthorized environment',
  true
);
INSERT INTO pg_temp.dashboard_test_output (tap_output)
SELECT pg_temp.smarttrack_checked_test(
  $tap$SELECT extensions.throws_ok(
    $$SELECT * FROM public.maintainer_get_trip_location_history(
      'production',
      (SELECT trip_id FROM pg_temp.history_test_trip_ids WHERE trip_kind = 'real'),
      500,
      0
    )$$,
    'P0001',
    'ENVIRONMENT_NOT_PERMITTED',
    'maintainer cannot read history outside the authorized environment'
  )$tap$,
  'maintainer raw-history access rejects an unauthorized environment',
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
    format('planned=30; assertions=%s; passed=%s; failed=%s',
      totals.assertions, totals.passed, totals.failed)
  FROM totals
)
SELECT
  records.result_number,
  records.result_type,
  records.detail,
  30::integer AS planned_assertions,
  totals.assertions AS reported_assertions,
  totals.passed,
  totals.failed
FROM records
CROSS JOIN totals
ORDER BY records.result_number;

ROLLBACK;

