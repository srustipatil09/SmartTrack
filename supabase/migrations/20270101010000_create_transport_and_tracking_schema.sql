BEGIN;

DO $migration_role$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'SmartTrack migrations must run as postgres; current role is %', current_user;
  END IF;
END;
$migration_role$;

CREATE TABLE public.smarttrack_runtime_settings (
  environment public.smarttrack_environment PRIMARY KEY,
  location_update_interval_seconds smallint NOT NULL
    CHECK (location_update_interval_seconds > 0),
  stale_location_threshold_seconds smallint NOT NULL
    CHECK (stale_location_threshold_seconds > 0),
  tracking_unavailable_seconds smallint NOT NULL,
  CHECK (tracking_unavailable_seconds > stale_location_threshold_seconds)
);

INSERT INTO public.smarttrack_runtime_settings (
  environment,
  location_update_interval_seconds,
  stale_location_threshold_seconds,
  tracking_unavailable_seconds
)
VALUES ('demo', 5, 30, 60);

CREATE TABLE public.buses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bus_number text NOT NULL UNIQUE CHECK (btrim(bus_number) <> ''),
  environment public.smarttrack_environment NOT NULL,
  enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.routes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (btrim(name) <> ''),
  direction text NOT NULL CHECK (btrim(direction) <> ''),
  origin text NOT NULL CHECK (btrim(origin) <> ''),
  destination text NOT NULL CHECK (btrim(destination) <> ''),
  environment public.smarttrack_environment NOT NULL,
  enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX routes_environment_enabled_idx
  ON public.routes (environment, enabled);

CREATE TABLE public.route_points (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  route_id uuid NOT NULL REFERENCES public.routes (id),
  sequence integer NOT NULL CHECK (sequence > 0),
  latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  UNIQUE (route_id, sequence)
);

CREATE TABLE public.stops (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  route_id uuid NOT NULL REFERENCES public.routes (id),
  name text NOT NULL CHECK (btrim(name) <> ''),
  sequence integer NOT NULL CHECK (sequence > 0),
  latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  enabled boolean NOT NULL DEFAULT true,
  UNIQUE (route_id, sequence)
);

CREATE INDEX stops_route_enabled_idx ON public.stops (route_id, enabled);

CREATE TABLE public.bus_route_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bus_id uuid NOT NULL REFERENCES public.buses (id),
  route_id uuid NOT NULL REFERENCES public.routes (id),
  direction text NOT NULL CHECK (btrim(direction) <> ''),
  enabled boolean NOT NULL DEFAULT true,
  effective_from timestamptz NOT NULL DEFAULT now(),
  effective_to timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (effective_to IS NULL OR effective_to > effective_from)
);

CREATE UNIQUE INDEX bus_route_assignments_one_active_per_bus_uidx
  ON public.bus_route_assignments (bus_id)
  WHERE enabled AND effective_to IS NULL;
CREATE INDEX bus_route_assignments_route_active_idx
  ON public.bus_route_assignments (route_id, bus_id)
  WHERE enabled AND effective_to IS NULL;

CREATE TABLE public.reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bus_id uuid NOT NULL REFERENCES public.buses (id),
  driver_id uuid NOT NULL REFERENCES public.account_profiles (id),
  route_id uuid NOT NULL REFERENCES public.routes (id),
  status public.reservation_status NOT NULL DEFAULT 'reserved',
  reserve_request_id uuid NOT NULL,
  cancel_request_id uuid,
  reserved_at timestamptz NOT NULL DEFAULT now(),
  released_at timestamptz,
  recovered_at timestamptz,
  recovery_reason text,
  CONSTRAINT reservations_id_bus_driver_route_key
    UNIQUE (id, bus_id, driver_id, route_id),
  CONSTRAINT reservations_driver_request_key UNIQUE (driver_id, reserve_request_id),
  CHECK (
    (status IN ('reserved', 'in_trip') AND released_at IS NULL)
    OR (status IN ('cancelled', 'completed', 'recovered') AND released_at IS NOT NULL)
  ),
  CHECK (
    (status = 'recovered' AND recovered_at IS NOT NULL AND recovery_reason IS NOT NULL)
    OR (status <> 'recovered' AND recovered_at IS NULL)
  )
);

CREATE UNIQUE INDEX reservations_one_active_per_bus_uidx
  ON public.reservations (bus_id)
  WHERE status IN ('reserved', 'in_trip');
CREATE UNIQUE INDEX reservations_one_active_per_driver_uidx
  ON public.reservations (driver_id)
  WHERE status IN ('reserved', 'in_trip');
CREATE INDEX reservations_driver_status_idx ON public.reservations (driver_id, status);
CREATE INDEX reservations_bus_status_idx ON public.reservations (bus_id, status);

CREATE TABLE public.trips (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reservation_id uuid NOT NULL UNIQUE,
  bus_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  route_id uuid NOT NULL,
  mode public.trip_mode NOT NULL,
  status public.trip_status NOT NULL DEFAULT 'active',
  start_request_id uuid NOT NULL,
  started_at timestamptz NOT NULL DEFAULT now(),
  ended_at timestamptz,
  recovered_at timestamptz,
  recovery_reason text,
  CONSTRAINT trips_reservation_owner_route_fkey
    FOREIGN KEY (reservation_id, bus_id, driver_id, route_id)
    REFERENCES public.reservations (id, bus_id, driver_id, route_id),
  CONSTRAINT trips_id_reservation_key UNIQUE (id, reservation_id),
  CONSTRAINT trips_driver_request_key UNIQUE (driver_id, start_request_id),
  CHECK (
    (status = 'active' AND ended_at IS NULL)
    OR (status <> 'active' AND ended_at IS NOT NULL)
  ),
  CHECK (
    (status = 'recovered' AND recovered_at IS NOT NULL AND recovery_reason IS NOT NULL)
    OR (status <> 'recovered' AND recovered_at IS NULL)
  )
);

CREATE UNIQUE INDEX trips_one_active_per_bus_uidx
  ON public.trips (bus_id)
  WHERE status = 'active';
CREATE UNIQUE INDEX trips_one_active_per_driver_uidx
  ON public.trips (driver_id)
  WHERE status = 'active';
CREATE INDEX trips_driver_status_idx ON public.trips (driver_id, status);
CREATE INDEX trips_bus_status_idx ON public.trips (bus_id, status);

CREATE TABLE public.trip_latest_locations (
  trip_id uuid PRIMARY KEY REFERENCES public.trips (id),
  latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  captured_at timestamptz NOT NULL,
  received_at timestamptz NOT NULL DEFAULT now(),
  accuracy_meters double precision CHECK (
    accuracy_meters IS NULL
    OR (accuracy_meters >= 0 AND accuracy_meters < 'Infinity'::double precision)
  ),
  speed_kmh double precision CHECK (
    speed_kmh IS NULL
    OR (speed_kmh >= 0 AND speed_kmh < 'Infinity'::double precision)
  ),
  client_update_id uuid NOT NULL
);

CREATE TABLE public.location_upload_receipts (
  trip_id uuid NOT NULL REFERENCES public.trips (id),
  client_update_id uuid NOT NULL,
  captured_at timestamptz NOT NULL,
  accepted_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (trip_id, client_update_id)
);

CREATE INDEX location_upload_receipts_accepted_at_idx
  ON public.location_upload_receipts (accepted_at);

CREATE TABLE public.trip_completion_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL UNIQUE,
  reservation_id uuid NOT NULL,
  idempotency_key uuid NOT NULL,
  status public.completion_request_status NOT NULL DEFAULT 'pending',
  requested_at timestamptz NOT NULL DEFAULT now(),
  acknowledged_at timestamptz,
  FOREIGN KEY (trip_id, reservation_id)
    REFERENCES public.trips (id, reservation_id),
  CHECK (
    (status = 'acknowledged' AND acknowledged_at IS NOT NULL)
    OR (status <> 'acknowledged' AND acknowledged_at IS NULL)
  )
);

CREATE TABLE public.student_bus_tracking (
  bus_id uuid PRIMARY KEY REFERENCES public.buses (id),
  bus_number text NOT NULL,
  route_id uuid REFERENCES public.routes (id),
  active_trip boolean NOT NULL DEFAULT false,
  latitude double precision CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
  longitude double precision CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
  captured_at timestamptz,
  received_at timestamptz,
  mode public.trip_mode,
  speed_kmh double precision CHECK (
    speed_kmh IS NULL
    OR (speed_kmh >= 0 AND speed_kmh < 'Infinity'::double precision)
  ),
  environment public.smarttrack_environment NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((latitude IS NULL) = (longitude IS NULL)),
  CHECK ((captured_at IS NULL) = (received_at IS NULL))
);

CREATE INDEX student_bus_tracking_environment_idx
  ON public.student_bus_tracking (environment, active_trip);

ALTER TABLE public.buses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.smarttrack_runtime_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.routes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.route_points ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stops ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bus_route_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reservations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trips ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trip_latest_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.location_upload_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trip_completion_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_bus_tracking ENABLE ROW LEVEL SECURITY;

CREATE POLICY buses_read_permitted
  ON public.buses FOR SELECT TO authenticated
  USING (
    enabled
    AND environment = 'demo'
    AND (public.is_enabled_driver() OR public.is_verified_student())
  );

CREATE POLICY routes_read_assigned
  ON public.routes FOR SELECT TO authenticated
  USING (
    enabled
    AND environment = 'demo'
    AND (public.is_enabled_driver() OR public.is_verified_student())
    AND EXISTS (
      SELECT 1
      FROM public.bus_route_assignments AS assignment
      JOIN public.buses AS bus ON bus.id = assignment.bus_id
      WHERE assignment.route_id = routes.id
        AND assignment.enabled
        AND assignment.effective_to IS NULL
        AND bus.enabled
        AND bus.environment = 'demo'
    )
  );

CREATE POLICY route_points_read_permitted
  ON public.route_points FOR SELECT TO authenticated
  USING (
    (public.is_enabled_driver() OR public.is_verified_student())
    AND EXISTS (
      SELECT 1
      FROM public.routes AS route
      JOIN public.bus_route_assignments AS assignment
        ON assignment.route_id = route.id
       AND assignment.enabled
       AND assignment.effective_to IS NULL
      JOIN public.buses AS bus
        ON bus.id = assignment.bus_id
       AND bus.enabled
       AND bus.environment = 'demo'
      WHERE route.id = route_points.route_id
        AND route.enabled
        AND route.environment = 'demo'
    )
  );

CREATE POLICY stops_read_permitted
  ON public.stops FOR SELECT TO authenticated
  USING (
    enabled
    AND (public.is_enabled_driver() OR public.is_verified_student())
    AND EXISTS (
      SELECT 1
      FROM public.routes AS route
      JOIN public.bus_route_assignments AS assignment
        ON assignment.route_id = route.id
       AND assignment.enabled
       AND assignment.effective_to IS NULL
      JOIN public.buses AS bus
        ON bus.id = assignment.bus_id
       AND bus.enabled
       AND bus.environment = 'demo'
      WHERE route.id = stops.route_id
        AND route.enabled
        AND route.environment = 'demo'
    )
  );

CREATE POLICY bus_route_assignments_read_permitted
  ON public.bus_route_assignments FOR SELECT TO authenticated
  USING (
    enabled
    AND effective_to IS NULL
    AND EXISTS (
      SELECT 1 FROM public.buses AS bus
      WHERE bus.id = bus_route_assignments.bus_id
        AND bus.enabled
        AND bus.environment = 'demo'
    )
    AND (public.is_enabled_driver() OR public.is_verified_student())
  );

CREATE POLICY reservations_read_owner_or_maintainer
  ON public.reservations FOR SELECT TO authenticated
  USING (
    (driver_id = (SELECT auth.uid()) AND public.is_enabled_driver())
    OR public.is_maintainer()
  );

CREATE POLICY trips_read_owner_or_maintainer
  ON public.trips FOR SELECT TO authenticated
  USING (
    (driver_id = (SELECT auth.uid()) AND public.is_enabled_driver())
    OR public.is_maintainer()
  );

CREATE POLICY student_tracking_read_verified_students
  ON public.student_bus_tracking FOR SELECT TO authenticated
  USING (
    public.is_verified_student()
    AND environment = 'demo'
    AND EXISTS (
      SELECT 1 FROM public.buses AS bus
      WHERE bus.id = student_bus_tracking.bus_id AND bus.enabled
    )
  );

REVOKE ALL ON TABLE
  public.buses,
  public.smarttrack_runtime_settings,
  public.routes,
  public.route_points,
  public.stops,
  public.bus_route_assignments,
  public.reservations,
  public.trips,
  public.trip_latest_locations,
  public.location_upload_receipts,
  public.trip_completion_requests,
  public.student_bus_tracking
FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT ON TABLE
  public.buses,
  public.routes,
  public.route_points,
  public.stops,
  public.bus_route_assignments
TO authenticated;
GRANT SELECT ON TABLE public.reservations, public.trips TO authenticated;
GRANT SELECT ON TABLE public.student_bus_tracking TO authenticated;

GRANT USAGE ON TYPE
  public.reservation_status,
  public.trip_status,
  public.trip_mode,
  public.completion_request_status,
  public.smarttrack_environment
TO authenticated;

DO $publication$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'student_bus_tracking'
  ) THEN
    ALTER PUBLICATION supabase_realtime
      ADD TABLE public.student_bus_tracking;
  END IF;
END;
$publication$;

COMMIT;
