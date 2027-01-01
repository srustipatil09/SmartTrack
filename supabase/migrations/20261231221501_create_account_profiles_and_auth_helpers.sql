BEGIN;

DO $migration_role$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'SmartTrack migrations must run as postgres; current role is %', current_user;
  END IF;
END;
$migration_role$;

CREATE TABLE public.account_profiles (
  id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  display_name text,
  role public.account_role NOT NULL,
  enabled boolean NOT NULL DEFAULT true,
  college_verified boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX account_profiles_role_enabled_idx
  ON public.account_profiles (role, enabled);

ALTER TABLE public.account_profiles ENABLE ROW LEVEL SECURITY;

CREATE POLICY account_profiles_select_own
  ON public.account_profiles
  FOR SELECT
  TO authenticated
  USING (id = (SELECT auth.uid()));

REVOKE ALL ON TABLE public.account_profiles
  FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.account_profiles TO authenticated;

CREATE OR REPLACE FUNCTION public.is_enabled_account()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.account_profiles AS profile
    JOIN auth.users AS auth_user
      ON auth_user.id = profile.id
    WHERE profile.id = (SELECT auth.uid())
      AND profile.enabled
      AND auth_user.email_confirmed_at IS NOT NULL
  );
$function$;

CREATE OR REPLACE FUNCTION public.is_verified_student()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.account_profiles AS profile
    JOIN auth.users AS auth_user
      ON auth_user.id = profile.id
    WHERE profile.id = (SELECT auth.uid())
      AND profile.role = 'student'::public.account_role
      AND profile.enabled
      AND profile.college_verified
      AND auth_user.email_confirmed_at IS NOT NULL
  );
$function$;

CREATE OR REPLACE FUNCTION public.is_enabled_driver()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.account_profiles AS profile
    JOIN auth.users AS auth_user
      ON auth_user.id = profile.id
    WHERE profile.id = (SELECT auth.uid())
      AND profile.role = 'driver'::public.account_role
      AND profile.enabled
      AND auth_user.email_confirmed_at IS NOT NULL
  );
$function$;

CREATE OR REPLACE FUNCTION public.is_maintainer()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.account_profiles AS profile
    JOIN auth.users AS auth_user
      ON auth_user.id = profile.id
    WHERE profile.id = (SELECT auth.uid())
      AND profile.role = 'maintainer'::public.account_role
      AND profile.enabled
      AND auth_user.email_confirmed_at IS NOT NULL
  );
$function$;

ALTER FUNCTION public.is_enabled_account() OWNER TO postgres;
ALTER FUNCTION public.is_verified_student() OWNER TO postgres;
ALTER FUNCTION public.is_enabled_driver() OWNER TO postgres;
ALTER FUNCTION public.is_maintainer() OWNER TO postgres;

REVOKE ALL ON FUNCTION public.is_enabled_account()
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.is_verified_student()
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.is_enabled_driver()
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.is_maintainer()
  FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.is_enabled_account() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_verified_student() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_enabled_driver() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_maintainer() TO authenticated;

COMMIT;
