BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE public.organization_employees (
  id uuid NOT NULL,
  organization_id uuid NOT NULL,
  email citext NOT NULL,
  display_name varchar(160) NOT NULL,
  phone_number varchar(16),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT organization_employees_pkey PRIMARY KEY (id),
  CONSTRAINT organization_employees_organization_fkey FOREIGN KEY (organization_id)
    REFERENCES public.organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_employees_display_name_check CHECK (btrim(display_name) <> ''),
  CONSTRAINT organization_employees_phone_check CHECK (phone_number ~ '^[+][1-9][0-9]{6,14}$'),
  CONSTRAINT organization_employees_version_check CHECK (version > 0)
);

CREATE UNIQUE INDEX organization_employees_organization_email_key
  ON public.organization_employees (organization_id, email);
CREATE INDEX organization_employees_organization_id_idx
  ON public.organization_employees (organization_id, id);
REVOKE ALL ON TABLE public.organization_employees FROM PUBLIC;

COMMIT;
