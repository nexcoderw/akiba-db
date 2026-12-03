BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE public.organization_catalog_items (
  id uuid NOT NULL,
  organization_id uuid NOT NULL,
  name varchar(160) NOT NULL CHECK (btrim(name) <> ''),
  kind varchar(12) NOT NULL CHECK (kind IN ('product', 'service')),
  sku varchar(48) CHECK (sku ~ '^[A-Z0-9][A-Z0-9._-]{0,47}$'),
  unit varchar(32) NOT NULL CHECK (btrim(unit) <> ''),
  price numeric(15,2) NOT NULL CHECK (price >= 0),
  currency varchar(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  archived_at timestamptz(6),
  created_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamptz(6) NOT NULL,
  CONSTRAINT organization_catalog_items_pkey PRIMARY KEY (id),
  CONSTRAINT organization_catalog_items_org_fkey FOREIGN KEY (organization_id)
    REFERENCES public.organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT
);

CREATE UNIQUE INDEX organization_catalog_items_org_sku_key
  ON public.organization_catalog_items (organization_id, sku);
CREATE INDEX organization_catalog_items_org_id_idx
  ON public.organization_catalog_items (organization_id, id);
CREATE INDEX organization_catalog_items_active_idx
  ON public.organization_catalog_items (organization_id, archived_at, id);
CREATE INDEX organization_catalog_items_name_prefix_idx
  ON public.organization_catalog_items (organization_id, lower(name) text_pattern_ops);
CREATE INDEX organization_catalog_items_sku_prefix_idx
  ON public.organization_catalog_items (organization_id, sku varchar_pattern_ops);

CREATE TABLE public.organization_business_audit_events (
  id uuid NOT NULL,
  organization_id uuid NOT NULL,
  actor_membership_id uuid NOT NULL,
  actor_user_id uuid NOT NULL,
  actor_name varchar(160) NOT NULL CHECK (btrim(actor_name) <> ''),
  action varchar(48) NOT NULL CHECK (action ~ '^[a-z][a-z0-9_]{1,47}$'),
  resource_id uuid NOT NULL,
  resource_name varchar(160) NOT NULL CHECK (btrim(resource_name) <> ''),
  changes jsonb NOT NULL CHECK (jsonb_typeof(changes) = 'object' AND octet_length(changes::text) <= 4096),
  request_id varchar(80) NOT NULL,
  occurred_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT organization_business_audit_events_pkey PRIMARY KEY (id),
  CONSTRAINT organization_business_audit_actor_fkey
    FOREIGN KEY (organization_id, actor_membership_id, actor_user_id)
    REFERENCES public.organization_memberships (organization_id, id, user_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT
);

CREATE INDEX organization_business_audit_org_time_idx
  ON public.organization_business_audit_events (organization_id, occurred_at DESC, id DESC);
CREATE INDEX organization_business_audit_org_resource_idx
  ON public.organization_business_audit_events (organization_id, resource_id, occurred_at DESC, id DESC);
CREATE INDEX organization_business_audit_item_prefix_idx
  ON public.organization_business_audit_events (organization_id, lower(resource_name) text_pattern_ops);
CREATE INDEX organization_business_audit_actor_prefix_idx
  ON public.organization_business_audit_events (organization_id, lower(actor_name) text_pattern_ops);

REVOKE ALL ON public.organization_catalog_items, public.organization_business_audit_events FROM PUBLIC;

CREATE FUNCTION public.reject_organization_business_audit_change() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  RAISE EXCEPTION 'Organization business audit events are append-only';
END;
$$;
REVOKE ALL ON FUNCTION public.reject_organization_business_audit_change() FROM PUBLIC;
CREATE TRIGGER organization_business_audit_append_only
  BEFORE UPDATE OR DELETE OR TRUNCATE ON public.organization_business_audit_events
  FOR EACH STATEMENT EXECUTE FUNCTION public.reject_organization_business_audit_change();

INSERT INTO public.organization_permissions (id, key, description) VALUES
  ('00000000-0000-4000-8000-000000000120', 'organization.catalog.read', 'Read the product and service catalog.'),
  ('00000000-0000-4000-8000-000000000121', 'organization.catalog.manage', 'Create, edit and archive catalog items.'),
  ('00000000-0000-4000-8000-000000000122', 'organization.audit.business.read', 'Read organization business activity.');

COMMIT;
