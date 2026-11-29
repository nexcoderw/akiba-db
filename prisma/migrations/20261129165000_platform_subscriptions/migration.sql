BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO public.platform_permissions (id, key, description, updated_at) VALUES
  ('d5818c90-1a71-4ecc-aa73-9eaf20d4fb42', 'platform.subscriptions.read', 'Inspect platform plans and organization subscriptions.', CURRENT_TIMESTAMP),
  ('8e832c2e-2693-4f55-aba8-d066aae96f04', 'platform.subscriptions.manage', 'Create, publish and assign platform subscription plans.', CURRENT_TIMESTAMP);

CREATE TABLE public.platform_subscription_features (
  key varchar(96) PRIMARY KEY,
  name varchar(120) NOT NULL,
  description varchar(320) NOT NULL
);

INSERT INTO public.platform_subscription_features (key, name, description)
VALUES ('organization.roles_management', 'Roles & Permissions',
  'Create and assign custom organization roles when the module is released.');

CREATE TABLE public.platform_subscription_plans (
  id uuid PRIMARY KEY,
  slug varchar(63) NOT NULL UNIQUE,
  created_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT platform_subscription_plans_slug_check
    CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$')
);

CREATE TABLE public.platform_subscription_plan_versions (
  id uuid PRIMARY KEY,
  plan_id uuid NOT NULL REFERENCES public.platform_subscription_plans(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  version integer NOT NULL CHECK (version > 0),
  revision integer NOT NULL DEFAULT 1 CHECK (revision > 0),
  name varchar(120) NOT NULL CHECK (btrim(name) <> ''),
  description varchar(320) NOT NULL,
  created_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  published_at timestamptz(6),
  CONSTRAINT platform_subscription_plan_versions_plan_version_key UNIQUE (plan_id, version),
  CONSTRAINT platform_subscription_plan_versions_published_at_check
    CHECK (published_at IS NULL OR published_at >= created_at)
);

CREATE UNIQUE INDEX platform_subscription_plans_one_draft_idx
  ON public.platform_subscription_plan_versions(plan_id) WHERE published_at IS NULL;

CREATE TABLE public.platform_subscription_plan_features (
  plan_version_id uuid NOT NULL REFERENCES public.platform_subscription_plan_versions(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  feature_key varchar(96) NOT NULL REFERENCES public.platform_subscription_features(key) ON DELETE RESTRICT ON UPDATE RESTRICT,
  PRIMARY KEY (plan_version_id, feature_key)
);

CREATE TABLE public.organization_subscription_assignments (
  id uuid PRIMARY KEY,
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  plan_version_id uuid NOT NULL REFERENCES public.platform_subscription_plan_versions(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  effective_at timestamptz(6) NOT NULL,
  expires_at timestamptz(6),
  created_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT organization_subscription_assignments_effective_key UNIQUE (organization_id, effective_at),
  CONSTRAINT organization_subscription_assignments_window_check
    CHECK (expires_at IS NULL OR expires_at > effective_at)
);

CREATE TABLE public.platform_subscription_audit_events (
  id uuid PRIMARY KEY,
  actor_platform_staff_id uuid NOT NULL REFERENCES public.platform_staff(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  request_id varchar(80) NOT NULL,
  action varchar(32) NOT NULL,
  plan_version_id uuid REFERENCES public.platform_subscription_plan_versions(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  assignment_id uuid REFERENCES public.organization_subscription_assignments(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  created_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT platform_subscription_audit_events_target_check CHECK (
    (action IN ('draft_created', 'draft_updated', 'version_published') AND plan_version_id IS NOT NULL AND assignment_id IS NULL)
    OR (action = 'subscription_assigned' AND assignment_id IS NOT NULL AND plan_version_id IS NULL)
  )
);

CREATE INDEX platform_subscription_audit_events_version_idx
  ON public.platform_subscription_audit_events(plan_version_id, created_at);
CREATE INDEX platform_subscription_audit_events_assignment_idx
  ON public.platform_subscription_audit_events(assignment_id, created_at);

CREATE FUNCTION public.guard_subscription_plan_version() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  IF OLD.published_at IS NOT NULL THEN
    RAISE EXCEPTION 'Published subscription plan versions are immutable' USING ERRCODE = '23514';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

CREATE FUNCTION public.guard_subscription_plan_feature() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
  target_version uuid;
  published timestamptz;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    RAISE EXCEPTION 'Replace draft feature links with insert or delete' USING ERRCODE = '23514';
  END IF;
  target_version := CASE WHEN TG_OP = 'DELETE' THEN OLD.plan_version_id ELSE NEW.plan_version_id END;
  SELECT published_at INTO published FROM public.platform_subscription_plan_versions
    WHERE id = target_version FOR UPDATE;
  IF published IS NOT NULL THEN
    RAISE EXCEPTION 'Published subscription feature links are immutable' USING ERRCODE = '23514';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

CREATE FUNCTION public.guard_subscription_assignment() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.platform_subscription_plan_versions
    WHERE id = NEW.plan_version_id AND published_at IS NOT NULL) THEN
    RAISE EXCEPTION 'A subscription requires a published plan version' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE FUNCTION public.reject_subscription_history_mutation() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  RAISE EXCEPTION 'Subscription history is append-only' USING ERRCODE = '23514';
END;
$$;

CREATE TRIGGER platform_subscription_plan_version_guard
  BEFORE UPDATE OR DELETE ON public.platform_subscription_plan_versions
  FOR EACH ROW EXECUTE FUNCTION public.guard_subscription_plan_version();
CREATE TRIGGER platform_subscription_plan_feature_guard
  BEFORE INSERT OR UPDATE OR DELETE ON public.platform_subscription_plan_features
  FOR EACH ROW EXECUTE FUNCTION public.guard_subscription_plan_feature();
CREATE TRIGGER organization_subscription_assignment_guard
  BEFORE INSERT ON public.organization_subscription_assignments
  FOR EACH ROW EXECUTE FUNCTION public.guard_subscription_assignment();
CREATE TRIGGER organization_subscription_assignment_immutable
  BEFORE UPDATE OR DELETE ON public.organization_subscription_assignments
  FOR EACH ROW EXECUTE FUNCTION public.reject_subscription_history_mutation();
CREATE TRIGGER platform_subscription_audit_immutable
  BEFORE UPDATE OR DELETE ON public.platform_subscription_audit_events
  FOR EACH ROW EXECUTE FUNCTION public.reject_subscription_history_mutation();

CREATE TRIGGER subscription_versions_no_truncate
  BEFORE TRUNCATE ON public.platform_subscription_plan_versions
  FOR EACH STATEMENT EXECUTE FUNCTION public.reject_subscription_history_mutation();
CREATE TRIGGER subscription_plan_features_no_truncate
  BEFORE TRUNCATE ON public.platform_subscription_plan_features
  FOR EACH STATEMENT EXECUTE FUNCTION public.reject_subscription_history_mutation();
CREATE TRIGGER subscription_assignments_no_truncate
  BEFORE TRUNCATE ON public.organization_subscription_assignments
  FOR EACH STATEMENT EXECUTE FUNCTION public.reject_subscription_history_mutation();
CREATE TRIGGER subscription_audit_no_truncate
  BEFORE TRUNCATE ON public.platform_subscription_audit_events
  FOR EACH STATEMENT EXECUTE FUNCTION public.reject_subscription_history_mutation();

REVOKE ALL ON TABLE public.platform_subscription_features, public.platform_subscription_plans,
  public.platform_subscription_plan_versions, public.platform_subscription_plan_features,
  public.organization_subscription_assignments, public.platform_subscription_audit_events FROM PUBLIC;
REVOKE ALL ON FUNCTION public.guard_subscription_plan_version(), public.guard_subscription_plan_feature(),
  public.guard_subscription_assignment(), public.reject_subscription_history_mutation() FROM PUBLIC;

COMMIT;
