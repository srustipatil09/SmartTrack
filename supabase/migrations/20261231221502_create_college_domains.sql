BEGIN;

DO $migration_role$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'SmartTrack migrations must run as postgres; current role is %', current_user;
  END IF;
END;
$migration_role$;

CREATE TABLE public.college_domains (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  domain text NOT NULL,
  environment public.smarttrack_environment NOT NULL,
  enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT college_domains_domain_format_check CHECK (
    domain <> ''
    AND domain = lower(domain)
    AND domain = btrim(domain)
    AND domain !~ '[[:space:]]'
    AND position('@' IN domain) = 0
    AND position('*' IN domain) = 0
    AND position('://' IN domain) = 0
    AND position('/' IN domain) = 0
  )
);

CREATE UNIQUE INDEX college_domains_environment_lower_domain_uidx
  ON public.college_domains (environment, lower(domain));
CREATE INDEX college_domains_environment_enabled_idx
  ON public.college_domains (environment, enabled);

ALTER TABLE public.college_domains ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.college_domains
  FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
