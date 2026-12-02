BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE public.organization_memberships
  ADD COLUMN phone_number varchar(16),
  ADD COLUMN photo_public_id varchar(80),
  ADD CONSTRAINT organization_memberships_phone_check
    CHECK (phone_number ~ '^[+][1-9][0-9]{6,14}$'),
  ADD CONSTRAINT organization_memberships_photo_check
    CHECK (photo_public_id IS NULL OR (photo_public_id ~ '^team-[0-9a-f-]{36}$' AND status <> 'revoked'));

CREATE UNIQUE INDEX organization_memberships_photo_public_id_key
  ON public.organization_memberships (photo_public_id);

CREATE TABLE public.team_photo_cleanup (
  public_id varchar(80) NOT NULL,
  organization_id uuid NOT NULL,
  available_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  attempts integer NOT NULL DEFAULT 0,
  CONSTRAINT team_photo_cleanup_pkey PRIMARY KEY (public_id),
  CONSTRAINT team_photo_cleanup_shape_check
    CHECK (public_id ~ '^team-[0-9a-f-]{36}$' AND attempts BETWEEN 0 AND 10)
);
CREATE INDEX team_photo_cleanup_available_idx
  ON public.team_photo_cleanup (available_at, public_id);
REVOKE ALL ON TABLE public.team_photo_cleanup FROM PUBLIC;

CREATE FUNCTION public.queue_detached_team_photo() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.status = 'revoked' THEN
      NEW.photo_public_id := NULL;
      NEW.phone_number := NULL;
    END IF;
    IF OLD.photo_public_id IS NOT NULL AND OLD.photo_public_id IS DISTINCT FROM NEW.photo_public_id THEN
      INSERT INTO public.team_photo_cleanup (public_id, organization_id)
        VALUES (OLD.photo_public_id, OLD.organization_id) ON CONFLICT DO NOTHING;
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.photo_public_id IS NOT NULL THEN
    INSERT INTO public.team_photo_cleanup (public_id, organization_id)
      VALUES (OLD.photo_public_id, OLD.organization_id) ON CONFLICT DO NOTHING;
  END IF;
  RETURN OLD;
END;
$$;
REVOKE ALL ON FUNCTION public.queue_detached_team_photo() FROM PUBLIC;

CREATE TRIGGER organization_memberships_queue_photo_cleanup
  BEFORE UPDATE OF photo_public_id, status OR DELETE ON public.organization_memberships
  FOR EACH ROW EXECUTE FUNCTION public.queue_detached_team_photo();

ALTER TABLE public.organization_authorization_audit_events
  DROP CONSTRAINT organization_authorization_audit_action_check,
  ADD CONSTRAINT organization_authorization_audit_action_check CHECK (
    (target_branch_id IS NULL AND (
      (action IN ('role_created', 'role_details_changed', 'role_permissions_changed', 'role_disabled')
        AND target_role_id IS NOT NULL AND target_membership_id IS NULL)
      OR (action IN ('role_assigned', 'role_revoked')
        AND target_role_id IS NOT NULL AND target_membership_id IS NOT NULL)
      OR (action IN ('membership_suspended', 'membership_reactivated', 'membership_revoked', 'member_profile_changed')
        AND target_role_id IS NULL AND target_membership_id IS NOT NULL)
    ))
    OR (action IN ('branch_created', 'branch_archived')
      AND target_branch_id IS NOT NULL AND target_role_id IS NULL AND target_membership_id IS NULL)
  );

COMMIT;
