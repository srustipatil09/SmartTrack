BEGIN;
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
  ON CONFLICT ON CONSTRAINT student_bus_tracking_pkey DO UPDATE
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

COMMIT;
