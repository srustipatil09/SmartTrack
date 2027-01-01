BEGIN;

-- Project migrations must run as postgres. These defaults affect only future
-- postgres-created objects in public; Supabase-managed supabase_admin defaults
-- and existing managed objects are intentionally untouched.
DO $migration_role$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'SmartTrack migrations must run as postgres; current role is %', current_user;
  END IF;
END;
$migration_role$;

REVOKE CREATE ON SCHEMA public FROM PUBLIC, anon, authenticated, service_role;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON TABLES FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated, service_role;

CREATE TYPE public.account_role AS ENUM ('student', 'driver', 'maintainer');
CREATE TYPE public.reservation_status AS ENUM (
  'reserved',
  'in_trip',
  'cancelled',
  'completed',
  'recovered'
);
CREATE TYPE public.trip_status AS ENUM ('active', 'completed', 'cancelled', 'recovered');
CREATE TYPE public.trip_mode AS ENUM ('real', 'simulation');
CREATE TYPE public.completion_request_status AS ENUM ('pending', 'acknowledged', 'failed');
CREATE TYPE public.smarttrack_environment AS ENUM ('demo', 'production');

REVOKE ALL ON TYPE public.account_role FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TYPE public.reservation_status FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TYPE public.trip_status FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TYPE public.trip_mode FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TYPE public.completion_request_status FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON TYPE public.smarttrack_environment FROM PUBLIC, anon, authenticated, service_role;

GRANT USAGE ON TYPE public.account_role TO authenticated;

COMMIT;
