BEGIN;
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
    SELECT 1 FROM public.reservations AS active_reservation
    WHERE active_reservation.driver_id = v_driver_id
      AND active_reservation.status IN ('reserved', 'in_trip')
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

ALTER FUNCTION public.reserve_bus(uuid, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.reserve_bus(uuid, uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.reserve_bus(uuid, uuid) TO authenticated;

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

  SELECT * INTO v_trip FROM public.trips AS reservation_trip
  WHERE reservation_trip.reservation_id = p_reservation_id;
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

ALTER FUNCTION public.start_trip(uuid, public.trip_mode, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.start_trip(uuid, public.trip_mode, uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.start_trip(uuid, public.trip_mode, uuid) TO authenticated;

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

  SELECT * INTO v_request FROM public.trip_completion_requests AS completion_request
  WHERE completion_request.trip_id = p_trip_id;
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
  UPDATE public.student_bus_tracking AS tracking
  SET active_trip = false, updated_at = v_ended_at
  WHERE tracking.bus_id = v_trip.bus_id;
  UPDATE public.trip_completion_requests AS completion_request
  SET status = 'acknowledged', acknowledged_at = v_ended_at
  WHERE completion_request.trip_id = v_trip.id
  RETURNING completion_request.* INTO v_request;

  RETURN QUERY SELECT v_trip.id, v_trip.reservation_id, v_trip.bus_id,
    v_trip.status, v_trip.ended_at, true, false;
END;
$function$;

ALTER FUNCTION public.end_trip(uuid, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.end_trip(uuid, uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.end_trip(uuid, uuid) TO authenticated;

COMMIT;
