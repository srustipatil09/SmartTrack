BEGIN;

DO $migration_role$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'SmartTrack migrations must run as postgres; current role is %', current_user;
  END IF;
END;
$migration_role$;

CREATE OR REPLACE FUNCTION public.get_my_authorization()
RETURNS TABLE (
  profile_id uuid,
  role public.account_role,
  enabled boolean,
  email_verified boolean,
  student_college_verified boolean,
  environment public.smarttrack_environment
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'UNAUTHENTICATED';
  END IF;

  RETURN QUERY
  SELECT profile.id, profile.role, profile.enabled,
         auth_user.email_confirmed_at IS NOT NULL,
         profile.college_verified,
         'demo'::public.smarttrack_environment
  FROM public.account_profiles AS profile
  JOIN auth.users AS auth_user ON auth_user.id = profile.id
  WHERE profile.id = auth.uid();
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_tracking_policy()
RETURNS TABLE (
  environment public.smarttrack_environment,
  location_update_interval_seconds smallint,
  stale_location_threshold_seconds smallint,
  tracking_unavailable_seconds smallint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL
     OR NOT (public.is_enabled_driver() OR public.is_verified_student()) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ACCOUNT_NOT_ELIGIBLE';
  END IF;

  RETURN QUERY
  SELECT settings.environment,
         settings.location_update_interval_seconds,
         settings.stale_location_threshold_seconds,
         settings.tracking_unavailable_seconds
  FROM public.smarttrack_runtime_settings AS settings
  WHERE settings.environment = 'demo';
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_permitted_buses(p_search text DEFAULT NULL)
RETURNS TABLE (
  bus_id uuid,
  bus_number text,
  route_id uuid,
  route_name text,
  direction text,
  origin text,
  destination text,
  is_available boolean,
  environment public.smarttrack_environment
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT (public.is_verified_student() OR public.is_enabled_driver()) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ACCOUNT_NOT_ELIGIBLE';
  END IF;

  RETURN QUERY
  SELECT bus.id, bus.bus_number, route.id, route.name, assignment.direction,
         route.origin, route.destination,
         NOT EXISTS (
           SELECT 1 FROM public.reservations AS reservation
           WHERE reservation.bus_id = bus.id
             AND reservation.status IN ('reserved', 'in_trip')
         ),
         bus.environment
  FROM public.buses AS bus
  JOIN public.bus_route_assignments AS assignment
    ON assignment.bus_id = bus.id
   AND assignment.enabled
   AND assignment.effective_to IS NULL
  JOIN public.routes AS route
    ON route.id = assignment.route_id
   AND route.enabled
   AND route.environment = bus.environment
  WHERE bus.enabled
    AND bus.environment = 'demo'
    AND (
      p_search IS NULL
      OR bus.bus_number ILIKE '%' || btrim(p_search) || '%'
    )
  ORDER BY bus.bus_number;
END;
$function$;

CREATE OR REPLACE FUNCTION public.reserve_bus(
  p_bus_id uuid,
  p_request_id uuid
)
RETURNS TABLE (
  reservation_id uuid,
  bus_id uuid,
  route_id uuid,
  status public.reservation_status,
  reserved_at timestamptz,
  idempotent_retry boolean
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_driver_id uuid := auth.uid();
  v_bus public.buses%ROWTYPE;
  v_reservation public.reservations%ROWTYPE;
  v_route_id uuid;
BEGIN
  IF v_driver_id IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_bus_id IS NULL OR p_request_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;

  PERFORM 1 FROM public.account_profiles
  WHERE id = v_driver_id
  FOR UPDATE;
  IF NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  SELECT * INTO v_reservation
  FROM public.reservations
  WHERE driver_id = v_driver_id
    AND reserve_request_id = p_request_id;
  IF FOUND THEN
    IF v_reservation.bus_id <> p_bus_id THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IDEMPOTENCY_CONFLICT';
    END IF;
    RETURN QUERY SELECT v_reservation.id, v_reservation.bus_id,
      v_reservation.route_id, v_reservation.status, v_reservation.reserved_at, true;
    RETURN;
  END IF;

  SELECT * INTO v_bus
  FROM public.buses
  WHERE id = p_bus_id
  FOR UPDATE;
  IF NOT FOUND OR NOT v_bus.enabled OR v_bus.environment <> 'demo' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_INACTIVE';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.reservations
    WHERE driver_id = v_driver_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ONE_ACTIVE_RESERVATION';
  END IF;

  SELECT assignment.route_id INTO v_route_id
  FROM public.bus_route_assignments AS assignment
  JOIN public.routes AS route
    ON route.id = assignment.route_id
   AND route.environment = v_bus.environment
   AND route.enabled
  WHERE assignment.bus_id = p_bus_id
    AND assignment.enabled
    AND assignment.effective_to IS NULL
  FOR SHARE OF assignment, route;
  IF v_route_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_NOT_ASSIGNED';
  END IF;

  INSERT INTO public.reservations (
    bus_id, driver_id, route_id, reserve_request_id
  )
  VALUES (p_bus_id, v_driver_id, v_route_id, p_request_id)
  RETURNING * INTO v_reservation;

  RETURN QUERY SELECT v_reservation.id, v_reservation.bus_id,
    v_reservation.route_id, v_reservation.status, v_reservation.reserved_at, false;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'RESERVATION_CONFLICT';
END;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_reservation(
  p_reservation_id uuid,
  p_request_id uuid
)
RETURNS TABLE (
  reservation_id uuid,
  status public.reservation_status,
  released_at timestamptz,
  idempotent_retry boolean
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_driver_id uuid := auth.uid();
  v_reservation public.reservations%ROWTYPE;
BEGIN
  IF v_driver_id IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_reservation_id IS NULL OR p_request_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;

  PERFORM 1 FROM public.account_profiles
  WHERE id = v_driver_id
  FOR SHARE;
  IF NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  SELECT * INTO v_reservation
  FROM public.reservations
  WHERE id = p_reservation_id
  FOR UPDATE;
  IF NOT FOUND OR v_reservation.driver_id <> v_driver_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_OWNER';
  END IF;
  IF v_reservation.status = 'cancelled'
     AND v_reservation.cancel_request_id = p_request_id THEN
    RETURN QUERY SELECT v_reservation.id, v_reservation.status,
      v_reservation.released_at, true;
    RETURN;
  END IF;
  IF v_reservation.status <> 'reserved' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'RESERVATION_NOT_CANCELLABLE';
  END IF;

  UPDATE public.reservations
  SET status = 'cancelled',
      cancel_request_id = p_request_id,
      released_at = clock_timestamp()
  WHERE id = p_reservation_id
  RETURNING * INTO v_reservation;

  RETURN QUERY SELECT v_reservation.id, v_reservation.status,
    v_reservation.released_at, false;
END;
$function$;

CREATE OR REPLACE FUNCTION public.start_trip(
  p_reservation_id uuid,
  p_mode public.trip_mode,
  p_request_id uuid
)
RETURNS TABLE (
  trip_id uuid,
  reservation_id uuid,
  bus_id uuid,
  route_id uuid,
  status public.trip_status,
  mode public.trip_mode,
  started_at timestamptz,
  idempotent_retry boolean
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_driver_id uuid := auth.uid();
  v_reservation public.reservations%ROWTYPE;
  v_trip public.trips%ROWTYPE;
  v_bus public.buses%ROWTYPE;
BEGIN
  IF v_driver_id IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_reservation_id IS NULL OR p_request_id IS NULL OR p_mode IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;

  PERFORM 1 FROM public.account_profiles
  WHERE id = v_driver_id
  FOR UPDATE;
  IF NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  SELECT * INTO v_trip FROM public.trips
  WHERE driver_id = v_driver_id AND start_request_id = p_request_id;
  IF FOUND THEN
    IF v_trip.reservation_id <> p_reservation_id THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IDEMPOTENCY_CONFLICT';
    END IF;
    RETURN QUERY SELECT v_trip.id, v_trip.reservation_id, v_trip.bus_id,
      v_trip.route_id, v_trip.status, v_trip.mode, v_trip.started_at, true;
    RETURN;
  END IF;

  SELECT * INTO v_reservation FROM public.reservations
  WHERE id = p_reservation_id FOR UPDATE;
  IF NOT FOUND OR v_reservation.driver_id <> v_driver_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_OWNER';
  END IF;

  SELECT * INTO v_trip FROM public.trips
  WHERE reservation_id = p_reservation_id;
  IF FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TRIP_ALREADY_CREATED';
  END IF;
  IF v_reservation.status <> 'reserved' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'RESERVATION_NOT_ACTIVE';
  END IF;

  SELECT * INTO v_bus FROM public.buses
  WHERE id = v_reservation.bus_id FOR UPDATE;
  IF NOT FOUND OR NOT v_bus.enabled OR v_bus.environment <> 'demo' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_INACTIVE';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.bus_route_assignments AS assignment
    JOIN public.routes AS route
      ON route.id = assignment.route_id
     AND route.environment = v_bus.environment
     AND route.enabled
    WHERE assignment.bus_id = v_bus.id
      AND assignment.route_id = v_reservation.route_id
      AND assignment.enabled
      AND assignment.effective_to IS NULL
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_NOT_ASSIGNED';
  END IF;
  PERFORM 1 FROM public.routes
  WHERE id = v_reservation.route_id
    AND environment = v_bus.environment
    AND enabled
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_NOT_ASSIGNED';
  END IF;
  IF p_mode = 'simulation' AND v_bus.environment <> 'demo' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'SIMULATION_PRODUCTION_MISMATCH';
  END IF;

  INSERT INTO public.trips (
    reservation_id, bus_id, driver_id, route_id, mode, start_request_id
  )
  VALUES (
    v_reservation.id, v_reservation.bus_id, v_driver_id,
    v_reservation.route_id, p_mode, p_request_id
  )
  RETURNING * INTO v_trip;

  UPDATE public.reservations
  SET status = 'in_trip'
  WHERE id = v_reservation.id;

  INSERT INTO public.student_bus_tracking (
    bus_id, bus_number, route_id, active_trip, mode, environment
  )
  VALUES (
    v_bus.id, v_bus.bus_number, v_reservation.route_id, true, p_mode, v_bus.environment
  )
  ON CONFLICT (bus_id) DO UPDATE
  SET bus_number = EXCLUDED.bus_number,
      route_id = EXCLUDED.route_id,
      active_trip = true,
      latitude = NULL,
      longitude = NULL,
      captured_at = NULL,
      received_at = NULL,
      mode = EXCLUDED.mode,
      speed_kmh = NULL,
      environment = EXCLUDED.environment,
      updated_at = clock_timestamp();

  RETURN QUERY SELECT v_trip.id, v_trip.reservation_id, v_trip.bus_id,
    v_trip.route_id, v_trip.status, v_trip.mode, v_trip.started_at, false;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ACTIVE_TRIP_CONFLICT';
END;
$function$;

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
  v_stale_location_seconds smallint;
  v_received_at timestamptz := clock_timestamp();
BEGIN
  IF v_driver_id IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_trip_id IS NULL OR p_client_update_id IS NULL OR p_captured_at IS NULL
     OR p_mode IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90
     OR p_longitude NOT BETWEEN -180 AND 180
     OR (p_accuracy_meters IS NOT NULL AND
         (p_accuracy_meters < 0 OR p_accuracy_meters >= 'Infinity'::double precision))
     OR (p_speed_kmh IS NOT NULL AND
         (p_speed_kmh < 0 OR p_speed_kmh >= 'Infinity'::double precision)) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_LOCATION';
  END IF;
  IF p_captured_at > v_received_at THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'FUTURE_LOCATION';
  END IF;

  PERFORM 1 FROM public.account_profiles
  WHERE id = v_driver_id
  FOR SHARE;
  IF NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  SELECT * INTO v_trip FROM public.trips
  WHERE id = p_trip_id FOR UPDATE;
  IF NOT FOUND OR v_trip.driver_id <> v_driver_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_OWNER';
  END IF;
  IF v_trip.status <> 'active' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TRIP_NOT_ACTIVE';
  END IF;
  IF v_trip.mode <> p_mode THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_MODE';
  END IF;

  SELECT * INTO v_receipt FROM public.location_upload_receipts
  WHERE trip_id = p_trip_id AND client_update_id = p_client_update_id;
  IF FOUND THEN
    RETURN QUERY SELECT true, true, v_receipt.captured_at, v_receipt.accepted_at;
    RETURN;
  END IF;

  SELECT settings.stale_location_threshold_seconds
  INTO v_stale_location_seconds
  FROM public.smarttrack_runtime_settings AS settings
  WHERE settings.environment = 'demo';
  IF v_stale_location_seconds IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TRACKING_POLICY_UNAVAILABLE';
  END IF;
  IF p_captured_at <= v_received_at
      - make_interval(secs => v_stale_location_seconds::double precision) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_LOCATION';
  END IF;

  SELECT * INTO v_latest FROM public.trip_latest_locations
  WHERE trip_id = p_trip_id FOR UPDATE;
  IF FOUND AND p_captured_at <= v_latest.captured_at THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'OUT_OF_ORDER_LOCATION';
  END IF;

  INSERT INTO public.trip_latest_locations (
    trip_id, latitude, longitude, captured_at, received_at,
    accuracy_meters, speed_kmh, client_update_id
  )
  VALUES (
    p_trip_id, p_latitude, p_longitude, p_captured_at, v_received_at,
    p_accuracy_meters, p_speed_kmh, p_client_update_id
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
    trip_id, client_update_id, captured_at, accepted_at
  )
  VALUES (p_trip_id, p_client_update_id, p_captured_at, v_received_at);

  UPDATE public.student_bus_tracking
  SET latitude = p_latitude,
      longitude = p_longitude,
      captured_at = p_captured_at,
      received_at = v_received_at,
      speed_kmh = p_speed_kmh,
      updated_at = v_received_at
  WHERE bus_id = v_trip.bus_id
    AND active_trip;

  RETURN QUERY SELECT true, false, p_captured_at, v_received_at;
END;
$function$;

CREATE OR REPLACE FUNCTION public.end_trip(
  p_trip_id uuid,
  p_idempotency_key uuid
)
RETURNS TABLE (
  trip_id uuid,
  reservation_id uuid,
  bus_id uuid,
  status public.trip_status,
  ended_at timestamptz,
  reservation_released boolean,
  idempotent_retry boolean
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_driver_id uuid := auth.uid();
  v_trip public.trips%ROWTYPE;
  v_reservation public.reservations%ROWTYPE;
  v_request public.trip_completion_requests%ROWTYPE;
  v_ended_at timestamptz := clock_timestamp();
BEGIN
  IF v_driver_id IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;
  IF p_trip_id IS NULL OR p_idempotency_key IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;

  PERFORM 1 FROM public.account_profiles
  WHERE id = v_driver_id
  FOR SHARE;
  IF NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  SELECT * INTO v_trip FROM public.trips
  WHERE id = p_trip_id FOR UPDATE;
  IF NOT FOUND OR v_trip.driver_id <> v_driver_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_OWNER';
  END IF;

  SELECT * INTO v_request FROM public.trip_completion_requests
  WHERE trip_id = p_trip_id;
  IF FOUND THEN
    IF v_request.idempotency_key <> p_idempotency_key
       OR v_request.status <> 'acknowledged' THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'COMPLETION_REQUEST_CONFLICT';
    END IF;
    RETURN QUERY SELECT v_trip.id, v_trip.reservation_id, v_trip.bus_id,
      v_trip.status, v_trip.ended_at, true, true;
    RETURN;
  END IF;
  IF v_trip.status <> 'active' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TRIP_NOT_ACTIVE';
  END IF;

  PERFORM 1 FROM public.buses WHERE id = v_trip.bus_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_NOT_FOUND';
  END IF;

  SELECT * INTO v_reservation FROM public.reservations
  WHERE id = v_trip.reservation_id FOR UPDATE;
  IF NOT FOUND OR v_reservation.driver_id <> v_driver_id
     OR v_reservation.status <> 'in_trip' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'RESERVATION_MISMATCH';
  END IF;

  INSERT INTO public.trip_completion_requests (
    trip_id, reservation_id, idempotency_key
  )
  VALUES (v_trip.id, v_reservation.id, p_idempotency_key);

  UPDATE public.trips SET status = 'completed', ended_at = v_ended_at
  WHERE id = v_trip.id
  RETURNING * INTO v_trip;
  UPDATE public.reservations
  SET status = 'completed', released_at = v_ended_at
  WHERE id = v_reservation.id;
  UPDATE public.student_bus_tracking
  SET active_trip = false, updated_at = v_ended_at
  WHERE bus_id = v_trip.bus_id;
  UPDATE public.trip_completion_requests
  SET status = 'acknowledged', acknowledged_at = v_ended_at
  WHERE trip_id = v_trip.id
  RETURNING * INTO v_request;

  RETURN QUERY SELECT v_trip.id, v_trip.reservation_id, v_trip.bus_id,
    v_trip.status, v_trip.ended_at, true, false;
END;
$function$;

CREATE OR REPLACE FUNCTION public.retry_end_trip(
  p_trip_id uuid,
  p_idempotency_key uuid
)
RETURNS TABLE (
  trip_id uuid,
  reservation_id uuid,
  bus_id uuid,
  status public.trip_status,
  ended_at timestamptz,
  reservation_released boolean,
  idempotent_retry boolean
)
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT * FROM public.end_trip(p_trip_id, p_idempotency_key);
$function$;

CREATE OR REPLACE FUNCTION public.reconcile_my_trip_state()
RETURNS TABLE (
  reservation_id uuid,
  reservation_status public.reservation_status,
  trip_id uuid,
  trip_status public.trip_status,
  mode public.trip_mode,
  bus_number text,
  route_id uuid,
  started_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  PERFORM 1 FROM public.account_profiles
  WHERE id = auth.uid()
  FOR SHARE;
  IF NOT public.is_enabled_driver() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_DRIVER';
  END IF;

  RETURN QUERY
  SELECT reservation.id, reservation.status, trip.id, trip.status, trip.mode,
         bus.bus_number, reservation.route_id, trip.started_at
  FROM public.reservations AS reservation
  JOIN public.buses AS bus ON bus.id = reservation.bus_id
  LEFT JOIN public.trips AS trip ON trip.reservation_id = reservation.id
  WHERE reservation.driver_id = auth.uid()
    AND reservation.status IN ('reserved', 'in_trip')
  ORDER BY reservation.reserved_at DESC
  LIMIT 1;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_provision_driver(
  p_auth_user_id uuid,
  p_display_name text
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_auth_user_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM auth.users WHERE id = p_auth_user_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'AUTH_USER_NOT_FOUND';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.account_profiles WHERE id = p_auth_user_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'PROFILE_ALREADY_EXISTS';
  END IF;

  INSERT INTO public.account_profiles (id, display_name, role, enabled, college_verified)
  VALUES (p_auth_user_id, p_display_name, 'driver', true, false);
  RETURN p_auth_user_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_set_account_enabled(
  p_profile_id uuid,
  p_enabled boolean
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_profile_id IS NULL OR p_enabled IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  UPDATE public.account_profiles
  SET enabled = p_enabled, updated_at = clock_timestamp()
  WHERE id = p_profile_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'PROFILE_NOT_FOUND';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_add_college_domain(
  p_domain text,
  p_environment public.smarttrack_environment
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_domain IS NULL OR p_environment IS DISTINCT FROM 'demo' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  INSERT INTO public.college_domains (domain, environment)
  VALUES (p_domain, p_environment)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_set_college_domain_enabled(
  p_domain_id uuid,
  p_enabled boolean
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_domain_id IS NULL OR p_enabled IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  UPDATE public.college_domains
  SET enabled = p_enabled
  WHERE id = p_domain_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'DOMAIN_NOT_FOUND';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_create_bus(
  p_bus_number text,
  p_environment public.smarttrack_environment
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_bus_number IS NULL OR btrim(p_bus_number) = ''
     OR p_environment IS DISTINCT FROM 'demo' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  INSERT INTO public.buses (bus_number, environment)
  VALUES (btrim(p_bus_number), p_environment)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_update_bus_number(
  p_bus_id uuid,
  p_bus_number text
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_bus_number IS NULL OR btrim(p_bus_number) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  PERFORM 1 FROM public.buses WHERE id = p_bus_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_NOT_FOUND';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.trips WHERE bus_id = p_bus_id AND status = 'active'
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_IN_ACTIVE_TRIP';
  END IF;
  UPDATE public.buses
  SET bus_number = btrim(p_bus_number), updated_at = clock_timestamp()
  WHERE id = p_bus_id;
  UPDATE public.student_bus_tracking
  SET bus_number = btrim(p_bus_number), updated_at = clock_timestamp()
  WHERE bus_id = p_bus_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_create_route(
  p_name text,
  p_direction text,
  p_origin text,
  p_destination text,
  p_environment public.smarttrack_environment
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_name IS NULL OR btrim(p_name) = ''
     OR p_direction IS NULL OR btrim(p_direction) = ''
     OR p_origin IS NULL OR btrim(p_origin) = ''
     OR p_destination IS NULL OR btrim(p_destination) = ''
     OR p_environment IS DISTINCT FROM 'demo' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  INSERT INTO public.routes (name, direction, origin, destination, environment)
  VALUES (btrim(p_name), btrim(p_direction), btrim(p_origin),
          btrim(p_destination), p_environment)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_update_route_metadata(
  p_route_id uuid,
  p_name text,
  p_direction text,
  p_origin text,
  p_destination text
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_current_direction text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_name IS NULL OR btrim(p_name) = ''
     OR p_direction IS NULL OR btrim(p_direction) = ''
     OR p_origin IS NULL OR btrim(p_origin) = ''
     OR p_destination IS NULL OR btrim(p_destination) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  SELECT direction INTO v_current_direction FROM public.routes
  WHERE id = p_route_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_NOT_FOUND';
  END IF;
  IF btrim(p_direction) <> v_current_direction AND EXISTS (
    SELECT 1 FROM public.bus_route_assignments
    WHERE route_id = p_route_id AND enabled AND effective_to IS NULL
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_DIRECTION_ASSIGNED';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.reservations
    WHERE route_id = p_route_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_HAS_ACTIVE_RESERVATION';
  END IF;
  UPDATE public.routes
  SET name = btrim(p_name), direction = btrim(p_direction),
      origin = btrim(p_origin), destination = btrim(p_destination),
      updated_at = clock_timestamp()
  WHERE id = p_route_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_add_route_point(
  p_route_id uuid,
  p_sequence integer,
  p_latitude double precision,
  p_longitude double precision
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  PERFORM 1 FROM public.routes WHERE id = p_route_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_NOT_FOUND';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.reservations
    WHERE route_id = p_route_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_HAS_ACTIVE_RESERVATION';
  END IF;
  INSERT INTO public.route_points (route_id, sequence, latitude, longitude)
  VALUES (p_route_id, p_sequence, p_latitude, p_longitude)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_add_stop(
  p_route_id uuid,
  p_name text,
  p_sequence integer,
  p_latitude double precision,
  p_longitude double precision
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  PERFORM 1 FROM public.routes WHERE id = p_route_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_NOT_FOUND';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.reservations
    WHERE route_id = p_route_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_HAS_ACTIVE_RESERVATION';
  END IF;
  INSERT INTO public.stops (route_id, name, sequence, latitude, longitude)
  VALUES (p_route_id, btrim(p_name), p_sequence, p_latitude, p_longitude)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_set_stop_enabled(
  p_stop_id uuid,
  p_enabled boolean
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_route_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_enabled IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  SELECT route_id INTO v_route_id FROM public.stops
  WHERE id = p_stop_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STOP_NOT_FOUND';
  END IF;
  PERFORM 1 FROM public.routes WHERE id = v_route_id FOR UPDATE;
  IF EXISTS (
    SELECT 1 FROM public.reservations
    WHERE route_id = v_route_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_HAS_ACTIVE_RESERVATION';
  END IF;
  UPDATE public.stops SET enabled = p_enabled WHERE id = p_stop_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_assign_bus_route(
  p_bus_id uuid,
  p_route_id uuid,
  p_direction text
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_bus public.buses%ROWTYPE;
  v_route public.routes%ROWTYPE;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_direction IS NULL OR btrim(p_direction) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  SELECT * INTO v_bus FROM public.buses WHERE id = p_bus_id FOR UPDATE;
  SELECT * INTO v_route FROM public.routes WHERE id = p_route_id FOR UPDATE;
  IF v_bus.id IS NULL OR v_route.id IS NULL OR v_bus.environment <> 'demo'
     OR v_route.environment <> 'demo' OR v_bus.environment <> v_route.environment
     OR NOT v_route.enabled OR v_route.direction <> btrim(p_direction) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ENVIRONMENT_OR_RECORD_MISMATCH';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.reservations
    WHERE bus_id = p_bus_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_HAS_ACTIVE_RESERVATION';
  END IF;

  UPDATE public.bus_route_assignments
  SET effective_to = clock_timestamp(), enabled = false
  WHERE bus_id = p_bus_id AND enabled AND effective_to IS NULL;

  INSERT INTO public.bus_route_assignments (bus_id, route_id, direction)
  VALUES (p_bus_id, p_route_id, btrim(p_direction))
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_set_bus_enabled(
  p_bus_id uuid,
  p_enabled boolean
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_enabled IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  PERFORM 1 FROM public.buses WHERE id = p_bus_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_NOT_FOUND';
  END IF;
  IF NOT p_enabled AND EXISTS (
    SELECT 1 FROM public.reservations
    WHERE bus_id = p_bus_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_HAS_ACTIVE_RESERVATION';
  END IF;
  UPDATE public.buses SET enabled = p_enabled, updated_at = clock_timestamp()
  WHERE id = p_bus_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_set_route_enabled(
  p_route_id uuid,
  p_enabled boolean
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_enabled IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST';
  END IF;
  PERFORM 1 FROM public.routes WHERE id = p_route_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_NOT_FOUND';
  END IF;
  IF NOT p_enabled AND EXISTS (
    SELECT 1 FROM public.reservations
    WHERE route_id = p_route_id AND status IN ('reserved', 'in_trip')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ROUTE_HAS_ACTIVE_RESERVATION';
  END IF;
  UPDATE public.routes SET enabled = p_enabled, updated_at = clock_timestamp()
  WHERE id = p_route_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_recover_abandoned_reservation(
  p_reservation_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_reservation public.reservations%ROWTYPE;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'RECOVERY_REASON_REQUIRED';
  END IF;
  SELECT * INTO v_reservation FROM public.reservations
  WHERE id = p_reservation_id FOR UPDATE;
  IF NOT FOUND OR v_reservation.status <> 'reserved' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'RESERVATION_NOT_RECOVERABLE';
  END IF;
  UPDATE public.reservations
  SET status = 'recovered', released_at = v_now, recovered_at = v_now,
      recovery_reason = btrim(p_reason)
  WHERE id = p_reservation_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.maintainer_recover_abandoned_trip(
  p_trip_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_trip public.trips%ROWTYPE;
  v_reservation public.reservations%ROWTYPE;
  v_now timestamptz := clock_timestamp();
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_maintainer() THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_MAINTAINER';
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'RECOVERY_REASON_REQUIRED';
  END IF;
  SELECT * INTO v_trip FROM public.trips
  WHERE id = p_trip_id FOR UPDATE;
  IF NOT FOUND OR v_trip.status <> 'active' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TRIP_NOT_RECOVERABLE';
  END IF;
  PERFORM 1 FROM public.buses WHERE id = v_trip.bus_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'BUS_NOT_FOUND';
  END IF;
  SELECT * INTO v_reservation FROM public.reservations
  WHERE id = v_trip.reservation_id FOR UPDATE;
  IF NOT FOUND OR v_reservation.status <> 'in_trip' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'RESERVATION_MISMATCH';
  END IF;

  UPDATE public.trips
  SET status = 'recovered', ended_at = v_now, recovered_at = v_now,
      recovery_reason = btrim(p_reason)
  WHERE id = p_trip_id;
  UPDATE public.reservations
  SET status = 'recovered', released_at = v_now, recovered_at = v_now,
      recovery_reason = btrim(p_reason)
  WHERE id = v_reservation.id;
  UPDATE public.student_bus_tracking
  SET active_trip = false, updated_at = v_now
  WHERE bus_id = v_trip.bus_id;
  UPDATE public.trip_completion_requests
  SET status = 'failed'
  WHERE trip_id = p_trip_id AND status = 'pending';
END;
$function$;

ALTER FUNCTION public.get_my_authorization() OWNER TO postgres;
ALTER FUNCTION public.get_tracking_policy() OWNER TO postgres;
ALTER FUNCTION public.list_permitted_buses(text) OWNER TO postgres;
ALTER FUNCTION public.reserve_bus(uuid, uuid) OWNER TO postgres;
ALTER FUNCTION public.cancel_reservation(uuid, uuid) OWNER TO postgres;
ALTER FUNCTION public.start_trip(uuid, public.trip_mode, uuid) OWNER TO postgres;
ALTER FUNCTION public.upload_trip_location(uuid, double precision, double precision, timestamptz, double precision, double precision, public.trip_mode, uuid) OWNER TO postgres;
ALTER FUNCTION public.end_trip(uuid, uuid) OWNER TO postgres;
ALTER FUNCTION public.retry_end_trip(uuid, uuid) OWNER TO postgres;
ALTER FUNCTION public.reconcile_my_trip_state() OWNER TO postgres;
ALTER FUNCTION public.maintainer_provision_driver(uuid, text) OWNER TO postgres;
ALTER FUNCTION public.maintainer_set_account_enabled(uuid, boolean) OWNER TO postgres;
ALTER FUNCTION public.maintainer_add_college_domain(text, public.smarttrack_environment) OWNER TO postgres;
ALTER FUNCTION public.maintainer_set_college_domain_enabled(uuid, boolean) OWNER TO postgres;
ALTER FUNCTION public.maintainer_create_bus(text, public.smarttrack_environment) OWNER TO postgres;
ALTER FUNCTION public.maintainer_update_bus_number(uuid, text) OWNER TO postgres;
ALTER FUNCTION public.maintainer_create_route(text, text, text, text, public.smarttrack_environment) OWNER TO postgres;
ALTER FUNCTION public.maintainer_update_route_metadata(uuid, text, text, text, text) OWNER TO postgres;
ALTER FUNCTION public.maintainer_add_route_point(uuid, integer, double precision, double precision) OWNER TO postgres;
ALTER FUNCTION public.maintainer_add_stop(uuid, text, integer, double precision, double precision) OWNER TO postgres;
ALTER FUNCTION public.maintainer_set_stop_enabled(uuid, boolean) OWNER TO postgres;
ALTER FUNCTION public.maintainer_assign_bus_route(uuid, uuid, text) OWNER TO postgres;
ALTER FUNCTION public.maintainer_set_bus_enabled(uuid, boolean) OWNER TO postgres;
ALTER FUNCTION public.maintainer_set_route_enabled(uuid, boolean) OWNER TO postgres;
ALTER FUNCTION public.maintainer_recover_abandoned_reservation(uuid, text) OWNER TO postgres;
ALTER FUNCTION public.maintainer_recover_abandoned_trip(uuid, text) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.get_my_authorization() FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.get_tracking_policy() FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.list_permitted_buses(text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.reserve_bus(uuid, uuid) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.cancel_reservation(uuid, uuid) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.start_trip(uuid, public.trip_mode, uuid) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.upload_trip_location(uuid, double precision, double precision, timestamptz, double precision, double precision, public.trip_mode, uuid) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.end_trip(uuid, uuid) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.retry_end_trip(uuid, uuid) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.reconcile_my_trip_state() FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_provision_driver(uuid, text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_set_account_enabled(uuid, boolean) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_add_college_domain(text, public.smarttrack_environment) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_set_college_domain_enabled(uuid, boolean) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_create_bus(text, public.smarttrack_environment) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_update_bus_number(uuid, text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_create_route(text, text, text, text, public.smarttrack_environment) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_update_route_metadata(uuid, text, text, text, text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_add_route_point(uuid, integer, double precision, double precision) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_add_stop(uuid, text, integer, double precision, double precision) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_set_stop_enabled(uuid, boolean) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_assign_bus_route(uuid, uuid, text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_set_bus_enabled(uuid, boolean) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_set_route_enabled(uuid, boolean) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_recover_abandoned_reservation(uuid, text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.maintainer_recover_abandoned_trip(uuid, text) FROM PUBLIC, anon, service_role;

GRANT EXECUTE ON FUNCTION public.get_my_authorization() TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_tracking_policy() TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_permitted_buses(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_bus(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_reservation(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.start_trip(uuid, public.trip_mode, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.upload_trip_location(uuid, double precision, double precision, timestamptz, double precision, double precision, public.trip_mode, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.end_trip(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.retry_end_trip(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reconcile_my_trip_state() TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_provision_driver(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_set_account_enabled(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_add_college_domain(text, public.smarttrack_environment) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_set_college_domain_enabled(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_create_bus(text, public.smarttrack_environment) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_update_bus_number(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_create_route(text, text, text, text, public.smarttrack_environment) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_update_route_metadata(uuid, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_add_route_point(uuid, integer, double precision, double precision) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_add_stop(uuid, text, integer, double precision, double precision) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_set_stop_enabled(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_assign_bus_route(uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_set_bus_enabled(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_set_route_enabled(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_recover_abandoned_reservation(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.maintainer_recover_abandoned_trip(uuid, text) TO authenticated;

COMMIT;
