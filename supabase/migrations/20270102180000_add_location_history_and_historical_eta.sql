BEGIN;

DO $migration_role$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION
      'SmartTrack migrations must run as postgres; current role is %',
      current_user;
  END IF;
END;
$migration_role$;

ALTER TABLE public.trips
  ADD COLUMN bus_number_snapshot text,
  ADD COLUMN route_name_snapshot text,
  ADD COLUMN route_direction_snapshot text,
  ADD COLUMN route_geometry_hash text,
  ADD COLUMN route_snapshot jsonb;

CREATE OR REPLACE FUNCTION public.calculate_route_geometry_hash(
  p_route_id uuid
)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT md5(
    COALESCE((
      SELECT route.direction || '|' ||
        COALESCE((
          SELECT jsonb_agg(
            jsonb_build_array(point.sequence, point.latitude, point.longitude)
            ORDER BY point.sequence
          )::text
          FROM public.route_points AS point
          WHERE point.route_id = route.id
        ), '[]') || '|' ||
        COALESCE((
          SELECT jsonb_agg(
            jsonb_build_array(
              stop.id, stop.sequence, stop.latitude, stop.longitude, stop.enabled
            )
            ORDER BY stop.sequence
          )::text
          FROM public.stops AS stop
          WHERE stop.route_id = route.id
        ), '[]')
      FROM public.routes AS route
      WHERE route.id = p_route_id
    ), 'missing-route')
  );
$function$;

ALTER FUNCTION public.calculate_route_geometry_hash(uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.calculate_route_geometry_hash(uuid)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.capture_trip_route_snapshot()
RETURNS trigger
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  SELECT bus.bus_number
  INTO NEW.bus_number_snapshot
  FROM public.buses AS bus
  WHERE bus.id = NEW.bus_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '23503', MESSAGE = 'TRIP_BUS_NOT_FOUND';
  END IF;

  SELECT route.name, route.direction
  INTO NEW.route_name_snapshot, NEW.route_direction_snapshot
  FROM public.routes AS route
  WHERE route.id = NEW.route_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '23503', MESSAGE = 'TRIP_ROUTE_NOT_FOUND';
  END IF;

  NEW.route_geometry_hash :=
    public.calculate_route_geometry_hash(NEW.route_id);
  SELECT jsonb_build_object(
    'name', route.name,
    'direction', route.direction,
    'origin', route.origin,
    'destination', route.destination,
    'geometry', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'latitude', point.latitude,
          'longitude', point.longitude
        )
        ORDER BY point.sequence
      )
      FROM public.route_points AS point
      WHERE point.route_id = route.id
    ), '[]'::jsonb),
    'stops', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', stop.id,
          'name', stop.name,
          'order', stop.sequence,
          'coordinate', jsonb_build_object(
            'latitude', stop.latitude,
            'longitude', stop.longitude
          )
        )
        ORDER BY stop.sequence
      )
      FROM public.stops AS stop
      WHERE stop.route_id = route.id
        AND stop.enabled
    ), '[]'::jsonb)
  )
  INTO NEW.route_snapshot
  FROM public.routes AS route
  WHERE route.id = NEW.route_id;
  RETURN NEW;
END;
$function$;

ALTER FUNCTION public.capture_trip_route_snapshot() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.capture_trip_route_snapshot()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER trips_capture_route_snapshot
BEFORE INSERT ON public.trips
FOR EACH ROW
EXECUTE FUNCTION public.capture_trip_route_snapshot();

CREATE TABLE public.trip_location_history (
  trip_id uuid NOT NULL REFERENCES public.trips (id),
  client_update_id uuid NOT NULL,
  latitude double precision NOT NULL
    CHECK (latitude BETWEEN -90 AND 90),
  longitude double precision NOT NULL
    CHECK (longitude BETWEEN -180 AND 180),
  captured_at timestamptz NOT NULL,
  received_at timestamptz NOT NULL,
  accuracy_meters double precision
    CHECK (
      accuracy_meters IS NULL
      OR (
        accuracy_meters >= 0
        AND accuracy_meters < 'Infinity'::double precision
      )
    ),
  speed_kmh double precision
    CHECK (
      speed_kmh IS NULL
      OR (speed_kmh >= 0 AND speed_kmh < 'Infinity'::double precision)
    ),
  mode public.trip_mode NOT NULL,
  CONSTRAINT trip_location_history_pkey
    PRIMARY KEY (trip_id, client_update_id)
);

CREATE INDEX trip_location_history_chronological_idx
  ON public.trip_location_history (trip_id, captured_at, client_update_id);
CREATE INDEX trips_history_owner_completed_idx
  ON public.trips (driver_id, ended_at DESC)
  WHERE status = 'completed';
CREATE INDEX trips_history_route_completed_idx
  ON public.trips (route_id, mode, ended_at)
  WHERE status = 'completed';

ALTER TABLE public.trip_location_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.trip_location_history
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.prevent_trip_location_history_mutation()
RETURNS trigger
LANGUAGE plpgsql
VOLATILE
SET search_path = ''
AS $function$
BEGIN
  RAISE EXCEPTION USING ERRCODE = '55000',
    MESSAGE = 'TRIP_LOCATION_HISTORY_APPEND_ONLY';
END;
$function$;

ALTER FUNCTION public.prevent_trip_location_history_mutation() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.prevent_trip_location_history_mutation()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER trip_location_history_no_row_mutation
BEFORE UPDATE OR DELETE ON public.trip_location_history
FOR EACH ROW
EXECUTE FUNCTION public.prevent_trip_location_history_mutation();

CREATE TRIGGER trip_location_history_no_truncate
BEFORE TRUNCATE ON public.trip_location_history
FOR EACH STATEMENT
EXECUTE FUNCTION public.prevent_trip_location_history_mutation();

CREATE TABLE public.historical_eta_settings (
  environment public.smarttrack_environment PRIMARY KEY,
  minimum_segment_sample_count smallint NOT NULL
    CHECK (minimum_segment_sample_count > 0),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.historical_eta_settings (
  environment,
  minimum_segment_sample_count
)
VALUES ('demo', 5);

ALTER TABLE public.historical_eta_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.historical_eta_settings
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.upload_trip_location(
  p_trip_id uuid,
  p_latitude double precision,
  p_longitude double precision,
  p_captured_at timestamptz,
  p_accuracy_meters double precision,
  p_speed_kmh double precision,
  p_mode public.trip_mode,
  p_client_update_id uuid
)
RETURNS TABLE (
  accepted boolean,
  idempotent_retry boolean,
  captured_at timestamptz,
  received_at timestamptz
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_driver_id uuid := auth.uid();
  v_trip public.trips%ROWTYPE;
  v_latest public.trip_latest_locations%ROWTYPE;
  v_receipt public.location_upload_receipts%ROWTYPE;
  v_history public.trip_location_history%ROWTYPE;
  v_stale_location_seconds smallint;
  v_received_at timestamptz := clock_timestamp();
BEGIN
  IF v_driver_id IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_trip_id IS NULL
     OR p_client_update_id IS NULL
     OR p_captured_at IS NULL
     OR p_mode IS NULL
     OR p_latitude IS NULL
     OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90
     OR p_longitude NOT BETWEEN -180 AND 180
     OR (
       p_accuracy_meters IS NOT NULL
       AND (
         p_accuracy_meters < 0
         OR p_accuracy_meters >= 'Infinity'::double precision
       )
     )
     OR (
       p_speed_kmh IS NOT NULL
       AND (
         p_speed_kmh < 0
         OR p_speed_kmh >= 'Infinity'::double precision
       )
     ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_LOCATION';
  END IF;
  IF p_captured_at > v_received_at THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'FUTURE_LOCATION';
  END IF;

  PERFORM 1
  FROM public.account_profiles AS profile
  WHERE profile.id = v_driver_id
  FOR SHARE;
  IF NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  SELECT trip.*
  INTO v_trip
  FROM public.trips AS trip
  WHERE trip.id = p_trip_id
  FOR UPDATE;
  IF NOT FOUND OR v_trip.driver_id <> v_driver_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_OWNER';
  END IF;
  IF v_trip.status <> 'active' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TRIP_NOT_ACTIVE';
  END IF;
  IF v_trip.mode <> p_mode THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_MODE';
  END IF;

  SELECT history.*
  INTO v_history
  FROM public.trip_location_history AS history
  WHERE history.trip_id = p_trip_id
    AND history.client_update_id = p_client_update_id;
  IF FOUND THEN
    RETURN QUERY
    SELECT true, true, v_history.captured_at, v_history.received_at;
    RETURN;
  END IF;

  SELECT receipt.*
  INTO v_receipt
  FROM public.location_upload_receipts AS receipt
  WHERE receipt.trip_id = p_trip_id
    AND receipt.client_update_id = p_client_update_id;
  IF FOUND THEN
    RETURN QUERY
    SELECT true, true, v_receipt.captured_at, v_receipt.accepted_at;
    RETURN;
  END IF;

  SELECT settings.stale_location_threshold_seconds
  INTO v_stale_location_seconds
  FROM public.smarttrack_runtime_settings AS settings
  JOIN public.buses AS bus
    ON bus.environment = settings.environment
  WHERE bus.id = v_trip.bus_id;
  IF v_stale_location_seconds IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'TRACKING_POLICY_UNAVAILABLE';
  END IF;
  IF p_captured_at <= v_received_at
      - make_interval(secs => v_stale_location_seconds::double precision) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_LOCATION';
  END IF;

  SELECT latest.*
  INTO v_latest
  FROM public.trip_latest_locations AS latest
  WHERE latest.trip_id = p_trip_id
  FOR UPDATE;
  IF FOUND AND p_captured_at <= v_latest.captured_at THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'OUT_OF_ORDER_LOCATION';
  END IF;

  INSERT INTO public.trip_latest_locations (
    trip_id,
    latitude,
    longitude,
    captured_at,
    received_at,
    accuracy_meters,
    speed_kmh,
    client_update_id
  )
  VALUES (
    p_trip_id,
    p_latitude,
    p_longitude,
    p_captured_at,
    v_received_at,
    p_accuracy_meters,
    p_speed_kmh,
    p_client_update_id
  )
  ON CONFLICT (trip_id) DO UPDATE
  SET latitude = EXCLUDED.latitude,
      longitude = EXCLUDED.longitude,
      captured_at = EXCLUDED.captured_at,
      received_at = EXCLUDED.received_at,
      accuracy_meters = EXCLUDED.accuracy_meters,
      speed_kmh = EXCLUDED.speed_kmh,
      client_update_id = EXCLUDED.client_update_id;

  INSERT INTO public.location_upload_receipts (
    trip_id,
    client_update_id,
    captured_at,
    accepted_at
  )
  VALUES (p_trip_id, p_client_update_id, p_captured_at, v_received_at);

  INSERT INTO public.trip_location_history (
    trip_id,
    client_update_id,
    latitude,
    longitude,
    captured_at,
    received_at,
    accuracy_meters,
    speed_kmh,
    mode
  )
  VALUES (
    p_trip_id,
    p_client_update_id,
    p_latitude,
    p_longitude,
    p_captured_at,
    v_received_at,
    p_accuracy_meters,
    p_speed_kmh,
    v_trip.mode
  );

  UPDATE public.student_bus_tracking AS tracking
  SET latitude = p_latitude,
      longitude = p_longitude,
      captured_at = p_captured_at,
      received_at = v_received_at,
      speed_kmh = p_speed_kmh,
      updated_at = v_received_at
  WHERE tracking.bus_id = v_trip.bus_id
    AND tracking.active_trip;

  RETURN QUERY SELECT true, false, p_captured_at, v_received_at;
END;
$function$;

ALTER FUNCTION public.upload_trip_location(
  uuid, double precision, double precision, timestamptz,
  double precision, double precision, public.trip_mode, uuid
) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.upload_trip_location(
  uuid, double precision, double precision, timestamptz,
  double precision, double precision, public.trip_mode, uuid
) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.upload_trip_location(
  uuid, double precision, double precision, timestamptz,
  double precision, double precision, public.trip_mode, uuid
) TO authenticated;

CREATE OR REPLACE FUNCTION public.list_my_completed_trips(
  p_limit integer DEFAULT 25,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  trip_id uuid,
  bus_number text,
  route_id uuid,
  route_name text,
  route_direction text,
  route_snapshot jsonb,
  mode public.trip_mode,
  started_at timestamptz,
  ended_at timestamptz,
  duration_seconds bigint,
  location_count bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_environment public.smarttrack_environment;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100
     OR p_offset IS NULL OR p_offset < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_HISTORY_PAGE';
  END IF;
  SELECT authorization_row.environment
  INTO v_environment
  FROM public.get_my_authorization() AS authorization_row;
  IF v_environment IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ENVIRONMENT_UNAVAILABLE';
  END IF;

  RETURN QUERY
  SELECT trip.id,
         trip.bus_number_snapshot,
         trip.route_id,
         trip.route_name_snapshot,
         trip.route_direction_snapshot,
         trip.route_snapshot,
         trip.mode,
         trip.started_at,
         trip.ended_at,
         CASE
           WHEN trip.started_at IS NOT NULL AND trip.ended_at IS NOT NULL
           THEN floor(extract(epoch FROM (trip.ended_at - trip.started_at)))::bigint
           ELSE NULL
         END,
         (SELECT count(*)::bigint
          FROM public.trip_location_history AS history
          WHERE history.trip_id = trip.id)
  FROM public.trips AS trip
  JOIN public.buses AS bus ON bus.id = trip.bus_id
  JOIN public.routes AS route ON route.id = trip.route_id
  WHERE trip.driver_id = auth.uid()
    AND trip.status = 'completed'
    AND bus.environment = v_environment
    AND route.environment = v_environment
  ORDER BY trip.ended_at DESC NULLS LAST, trip.id
  LIMIT p_limit
  OFFSET p_offset;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_trip_location_history(
  p_trip_id uuid,
  p_limit integer DEFAULT 500,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  trip_id uuid,
  client_update_id uuid,
  latitude double precision,
  longitude double precision,
  captured_at timestamptz,
  received_at timestamptz,
  accuracy_meters double precision,
  speed_kmh double precision,
  mode public.trip_mode
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_environment public.smarttrack_environment;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_trip_id IS NULL OR p_limit IS NULL OR p_limit < 1 OR p_limit > 500
     OR p_offset IS NULL OR p_offset < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_HISTORY_PAGE';
  END IF;
  SELECT authorization_row.environment
  INTO v_environment
  FROM public.get_my_authorization() AS authorization_row;
  IF v_environment IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ENVIRONMENT_UNAVAILABLE';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.trips AS trip
    JOIN public.buses AS bus ON bus.id = trip.bus_id
    WHERE trip.id = p_trip_id
      AND trip.driver_id = auth.uid()
      AND trip.status = 'completed'
      AND bus.environment = v_environment
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_OWNER';
  END IF;

  RETURN QUERY
  SELECT history.trip_id,
         history.client_update_id,
         history.latitude,
         history.longitude,
         history.captured_at,
         history.received_at,
         history.accuracy_meters,
         history.speed_kmh,
         history.mode
  FROM public.trip_location_history AS history
  WHERE history.trip_id = p_trip_id
  ORDER BY history.captured_at, history.client_update_id
  LIMIT p_limit
  OFFSET p_offset;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_list_trip_history(
  p_environment public.smarttrack_environment,
  p_limit integer DEFAULT 25,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  trip_id uuid,
  bus_number text,
  route_id uuid,
  route_name text,
  route_direction text,
  route_snapshot jsonb,
  mode public.trip_mode,
  started_at timestamptz,
  ended_at timestamptz,
  duration_seconds bigint,
  location_count bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_authorized_environment public.smarttrack_environment;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_environment IS NULL OR p_limit IS NULL OR p_limit < 1 OR p_limit > 100
     OR p_offset IS NULL OR p_offset < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_HISTORY_PAGE';
  END IF;
  SELECT authorization_row.environment
  INTO v_authorized_environment
  FROM public.get_my_authorization() AS authorization_row;
  IF p_environment IS DISTINCT FROM v_authorized_environment THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'ENVIRONMENT_NOT_PERMITTED';
  END IF;

  RETURN QUERY
  SELECT trip.id,
         trip.bus_number_snapshot,
         trip.route_id,
         trip.route_name_snapshot,
         trip.route_direction_snapshot,
         trip.route_snapshot,
         trip.mode,
         trip.started_at,
         trip.ended_at,
         CASE
           WHEN trip.started_at IS NOT NULL AND trip.ended_at IS NOT NULL
           THEN floor(extract(epoch FROM (trip.ended_at - trip.started_at)))::bigint
           ELSE NULL
         END,
         (SELECT count(*)::bigint
          FROM public.trip_location_history AS history
          WHERE history.trip_id = trip.id)
  FROM public.trips AS trip
  JOIN public.buses AS bus ON bus.id = trip.bus_id
  JOIN public.routes AS route ON route.id = trip.route_id
  WHERE trip.status = 'completed'
    AND bus.environment = p_environment
    AND route.environment = p_environment
  ORDER BY trip.ended_at DESC NULLS LAST, trip.id
  LIMIT p_limit
  OFFSET p_offset;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_get_trip_location_history(
  p_environment public.smarttrack_environment,
  p_trip_id uuid,
  p_limit integer DEFAULT 500,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  trip_id uuid,
  client_update_id uuid,
  latitude double precision,
  longitude double precision,
  captured_at timestamptz,
  received_at timestamptz,
  accuracy_meters double precision,
  speed_kmh double precision,
  mode public.trip_mode
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_authorized_environment public.smarttrack_environment;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_environment IS NULL OR p_trip_id IS NULL
     OR p_limit IS NULL OR p_limit < 1 OR p_limit > 500
     OR p_offset IS NULL OR p_offset < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_HISTORY_PAGE';
  END IF;
  SELECT authorization_row.environment
  INTO v_authorized_environment
  FROM public.get_my_authorization() AS authorization_row;
  IF p_environment IS DISTINCT FROM v_authorized_environment THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'ENVIRONMENT_NOT_PERMITTED';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.trips AS trip
    JOIN public.buses AS bus ON bus.id = trip.bus_id
    WHERE trip.id = p_trip_id
      AND bus.environment = p_environment
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TRIP_NOT_FOUND';
  END IF;

  RETURN QUERY
  SELECT history.trip_id,
         history.client_update_id,
         history.latitude,
         history.longitude,
         history.captured_at,
         history.received_at,
         history.accuracy_meters,
         history.speed_kmh,
         history.mode
  FROM public.trip_location_history AS history
  WHERE history.trip_id = p_trip_id
  ORDER BY history.captured_at, history.client_update_id
  LIMIT p_limit
  OFFSET p_offset;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_set_historical_eta_min_samples(
  p_environment public.smarttrack_environment,
  p_minimum_sample_count smallint
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_authorized_environment public.smarttrack_environment;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_environment IS NULL OR p_minimum_sample_count IS NULL
     OR p_minimum_sample_count < 1 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ETA_POLICY';
  END IF;
  SELECT authorization_row.environment
  INTO v_authorized_environment
  FROM public.get_my_authorization() AS authorization_row;
  IF p_environment IS DISTINCT FROM v_authorized_environment THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'ENVIRONMENT_NOT_PERMITTED';
  END IF;

  INSERT INTO public.historical_eta_settings (
    environment,
    minimum_segment_sample_count,
    updated_at
  )
  VALUES (p_environment, p_minimum_sample_count, clock_timestamp())
  ON CONFLICT (environment) DO UPDATE
  SET minimum_segment_sample_count = EXCLUDED.minimum_segment_sample_count,
      updated_at = EXCLUDED.updated_at;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_student_historical_eta_segments(
  p_route_id uuid
)
RETURNS TABLE (
  route_id uuid,
  route_direction text,
  from_stop_id uuid,
  to_stop_id uuid,
  from_sequence integer,
  to_sequence integer,
  median_seconds double precision,
  sample_count bigint,
  minimum_sample_count smallint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_minimum_sample_count smallint;
  v_environment public.smarttrack_environment;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_verified_student() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'UNVERIFIED_STUDENT';
  END IF;
  IF p_route_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ROUTE';
  END IF;
  SELECT authorization_row.environment
  INTO v_environment
  FROM public.get_my_authorization() AS authorization_row;
  IF v_environment IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ENVIRONMENT_UNAVAILABLE';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.routes AS route
    JOIN public.bus_route_assignments AS assignment
      ON assignment.route_id = route.id
     AND assignment.enabled
     AND assignment.effective_to IS NULL
    JOIN public.buses AS bus
      ON bus.id = assignment.bus_id
     AND bus.enabled
     AND bus.environment = v_environment
    WHERE route.id = p_route_id
      AND route.enabled
      AND route.environment = v_environment
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'ROUTE_NOT_PERMITTED';
  END IF;

  SELECT settings.minimum_segment_sample_count
  INTO v_minimum_sample_count
  FROM public.historical_eta_settings AS settings
  WHERE settings.environment = v_environment;
  IF v_minimum_sample_count IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001',
      MESSAGE = 'HISTORICAL_ETA_POLICY_UNAVAILABLE';
  END IF;

  RETURN QUERY
  WITH current_route AS (
    SELECT route.id, route.direction
    FROM public.routes AS route
    WHERE route.id = p_route_id
      AND route.enabled
      AND route.environment = v_environment
  ),
  eligible_trips AS (
    SELECT trip.id,
           trip.started_at,
           trip.ended_at,
           trip.route_id
    FROM public.trips AS trip
    JOIN public.buses AS bus ON bus.id = trip.bus_id
    JOIN current_route AS route ON route.id = trip.route_id
    WHERE trip.route_id = p_route_id
      AND trip.status = 'completed'
      AND trip.mode = 'real'
      AND trip.ended_at IS NOT NULL
      AND trip.ended_at > trip.started_at
      AND bus.environment = v_environment
      AND trip.route_geometry_hash =
        public.calculate_route_geometry_hash(trip.route_id)
      AND trip.route_direction_snapshot = route.direction
      AND (SELECT count(*)
           FROM public.route_points AS point
           WHERE point.route_id = trip.route_id) >= 2
  ),
  valid_locations AS (
    SELECT history.trip_id,
           history.latitude,
           history.longitude,
           history.captured_at
    FROM public.trip_location_history AS history
    JOIN eligible_trips AS trip ON trip.id = history.trip_id
    WHERE history.mode = 'real'
      AND history.captured_at >= trip.started_at
      AND history.captured_at <= trip.ended_at
      AND history.latitude BETWEEN -90 AND 90
      AND history.longitude BETWEEN -180 AND 180
      AND (
        history.accuracy_meters IS NULL
        OR (
          history.accuracy_meters >= 0
          AND history.accuracy_meters < 'Infinity'::double precision
        )
      )
      AND (
        history.speed_kmh IS NULL
        OR (
          history.speed_kmh >= 0
          AND history.speed_kmh < 'Infinity'::double precision
        )
      )
  ),
  stop_arrivals AS (
    SELECT DISTINCT ON (location.trip_id, stop.id)
           location.trip_id,
           stop.id AS stop_id,
           stop.sequence,
           location.captured_at
    FROM valid_locations AS location
    JOIN public.stops AS stop
      ON stop.route_id = p_route_id
     AND stop.enabled
    WHERE 6371000.0 * 2.0 * asin(sqrt(
      power(sin(radians(location.latitude - stop.latitude) / 2.0), 2)
      + cos(radians(stop.latitude)) * cos(radians(location.latitude))
        * power(sin(radians(location.longitude - stop.longitude) / 2.0), 2)
    )) <= 50.0
    ORDER BY location.trip_id, stop.id, location.captured_at
  ),
  segment_observations AS (
    SELECT arrival_from.stop_id AS from_stop_id,
           arrival_to.stop_id AS to_stop_id,
           arrival_from.sequence AS from_sequence,
           arrival_to.sequence AS to_sequence,
           extract(epoch FROM (
             arrival_to.captured_at - arrival_from.captured_at
           ))::double precision AS duration_seconds
    FROM stop_arrivals AS arrival_from
    JOIN stop_arrivals AS arrival_to
      ON arrival_to.trip_id = arrival_from.trip_id
     AND arrival_to.sequence = arrival_from.sequence + 1
     AND arrival_to.captured_at > arrival_from.captured_at
  )
  SELECT p_route_id,
         route.direction,
         observation.from_stop_id,
         observation.to_stop_id,
         observation.from_sequence,
         observation.to_sequence,
         percentile_cont(0.5) WITHIN GROUP (
           ORDER BY observation.duration_seconds
         ),
         count(*)::bigint,
         v_minimum_sample_count
  FROM segment_observations AS observation
  CROSS JOIN current_route AS route
  GROUP BY route.id,
           route.direction,
           observation.from_stop_id,
           observation.to_stop_id,
           observation.from_sequence,
           observation.to_sequence
  HAVING count(*) >= v_minimum_sample_count
  ORDER BY observation.from_sequence;
END;
$function$;

ALTER FUNCTION public.list_my_completed_trips(integer, integer) OWNER TO postgres;
ALTER FUNCTION public.get_my_trip_location_history(uuid, integer, integer) OWNER TO postgres;
ALTER FUNCTION public.maintainer_list_trip_history(
  public.smarttrack_environment, integer, integer
) OWNER TO postgres;
ALTER FUNCTION public.maintainer_get_trip_location_history(
  public.smarttrack_environment, uuid, integer, integer
) OWNER TO postgres;
ALTER FUNCTION public.maintainer_set_historical_eta_min_samples(
  public.smarttrack_environment, smallint
) OWNER TO postgres;
ALTER FUNCTION public.get_student_historical_eta_segments(uuid) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.list_my_completed_trips(integer, integer)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.get_my_trip_location_history(uuid, integer, integer)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_list_trip_history(
  public.smarttrack_environment, integer, integer
) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_get_trip_location_history(
  public.smarttrack_environment, uuid, integer, integer
) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_set_historical_eta_min_samples(
  public.smarttrack_environment, smallint
) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.get_student_historical_eta_segments(uuid)
  FROM PUBLIC, anon, service_role;

GRANT EXECUTE ON FUNCTION public.list_my_completed_trips(integer, integer)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_trip_location_history(uuid, integer, integer)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_list_trip_history(
  public.smarttrack_environment, integer, integer
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_get_trip_location_history(
  public.smarttrack_environment, uuid, integer, integer
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_set_historical_eta_min_samples(
  public.smarttrack_environment, smallint
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_student_historical_eta_segments(uuid)
  TO authenticated;

COMMIT;
