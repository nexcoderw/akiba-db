BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE public.organization_team_invitations (
  id uuid NOT NULL,
  organization_id uuid NOT NULL,
  role_id uuid NOT NULL,
  role_version integer NOT NULL,
  invited_by_membership_id uuid NOT NULL,
  accepted_membership_id uuid,
  revoked_by_membership_id uuid,
  email citext NOT NULL,
  display_name varchar(160) NOT NULL,
  portal_origin varchar(255) NOT NULL,
  token_digest varchar(64) NOT NULL,
  status varchar(24) NOT NULL,
  created_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at timestamptz(6) NOT NULL,
  accepted_at timestamptz(6),
  revoked_at timestamptz(6),
  CONSTRAINT organization_team_invitations_pkey PRIMARY KEY (id),
  CONSTRAINT organization_team_invites_digest_key UNIQUE (token_digest),
  CONSTRAINT organization_team_invites_org_fk FOREIGN KEY (organization_id)
    REFERENCES public.organizations(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_team_invites_role_fk FOREIGN KEY (organization_id, role_id)
    REFERENCES public.organization_roles(organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_team_invites_issuer_fk FOREIGN KEY (organization_id, invited_by_membership_id)
    REFERENCES public.organization_memberships(organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_team_invites_acceptor_fk FOREIGN KEY (organization_id, accepted_membership_id)
    REFERENCES public.organization_memberships(organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_team_invites_revoker_fk FOREIGN KEY (organization_id, revoked_by_membership_id)
    REFERENCES public.organization_memberships(organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_team_invites_shape CHECK (
    role_version > 0 AND length(email::text) BETWEEN 3 AND 254
    AND btrim(display_name) <> '' AND token_digest ~ '^[a-f0-9]{64}$'
    AND expires_at > created_at
    AND status IN ('queued', 'sent', 'delivery_unconfirmed', 'accepted', 'revoked', 'expired')
    AND (status = 'accepted') = (accepted_at IS NOT NULL AND accepted_membership_id IS NOT NULL)
    AND (status = 'revoked') = (revoked_at IS NOT NULL AND revoked_by_membership_id IS NOT NULL)
    AND (accepted_at IS NULL) = (accepted_membership_id IS NULL)
    AND (revoked_at IS NULL) = (revoked_by_membership_id IS NULL)
  )
);

CREATE INDEX organization_team_invites_org_id_idx
  ON public.organization_team_invitations (organization_id, id);
CREATE INDEX organization_team_invites_org_created_idx
  ON public.organization_team_invitations (organization_id, created_at DESC);
CREATE UNIQUE INDEX organization_team_invites_outstanding_email_key
  ON public.organization_team_invitations (organization_id, email)
  WHERE status IN ('queued', 'sent');

REVOKE ALL ON public.organization_team_invitations FROM PUBLIC;

COMMIT;
