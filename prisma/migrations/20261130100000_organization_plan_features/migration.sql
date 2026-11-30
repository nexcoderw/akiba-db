-- Add opt-in plan features without changing any plan version or active assignment.
BEGIN;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '60s';

INSERT INTO public.platform_subscription_features (key, name, description) VALUES
  ('organization.advanced_reports', 'Advanced reports', 'View organization membership, role and access activity summaries.'),
  ('organization.branches', 'Branches', 'Create and archive entries in the organization branch directory.'),
  ('organization.audit_exports', 'Audit log exports', 'Review and download organization access and branch activity.');

INSERT INTO public.organization_permissions (id, key, description) VALUES
  ('00000000-0000-4000-8000-000000000109', 'organization.reports.read', 'View aggregate organization access reports.'),
  ('00000000-0000-4000-8000-000000000110', 'organization.branches.read', 'View the organization branch directory.'),
  ('00000000-0000-4000-8000-000000000111', 'organization.branches.create', 'Create entries in the organization branch directory.'),
  ('00000000-0000-4000-8000-000000000112', 'organization.branches.archive', 'Archive organization branches.'),
  ('00000000-0000-4000-8000-000000000113', 'organization.audit.export', 'Review and export scoped organization activity.');

CREATE TABLE public.organization_branches (
  id UUID NOT NULL,
  organization_id UUID NOT NULL,
  name VARCHAR(120) NOT NULL,
  code VARCHAR(48) NOT NULL,
  archived_at TIMESTAMPTZ(6),
  created_at TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ(6) NOT NULL,
  CONSTRAINT organization_branches_pkey PRIMARY KEY (id),
  CONSTRAINT organization_branches_organization_fkey FOREIGN KEY (organization_id)
    REFERENCES public.organizations(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_branches_name_check CHECK (char_length(btrim(name)) > 0),
  CONSTRAINT organization_branches_code_check CHECK (
    code COLLATE "C" ~ '^[a-z][a-z0-9]*(-[a-z0-9]+)*$'
  )
);
CREATE UNIQUE INDEX organization_branches_org_id_key
  ON public.organization_branches(organization_id, id);
CREATE UNIQUE INDEX organization_branches_org_code_key
  ON public.organization_branches(organization_id, code);

ALTER TABLE public.organization_authorization_audit_events
  ADD COLUMN target_branch_id UUID,
  ADD CONSTRAINT organization_authorization_audit_target_branch_fkey FOREIGN KEY
    (organization_id, target_branch_id) REFERENCES public.organization_branches(organization_id, id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  DROP CONSTRAINT organization_authorization_audit_action_check,
  ADD CONSTRAINT organization_authorization_audit_action_check CHECK (
    (target_branch_id IS NULL AND (
      (action IN ('role_created', 'role_details_changed', 'role_permissions_changed', 'role_disabled')
        AND target_role_id IS NOT NULL AND target_membership_id IS NULL)
      OR (action IN ('role_assigned', 'role_revoked')
        AND target_role_id IS NOT NULL AND target_membership_id IS NOT NULL)
      OR (action IN ('membership_suspended', 'membership_reactivated', 'membership_revoked')
        AND target_role_id IS NULL AND target_membership_id IS NOT NULL)
    ))
    OR (action IN ('branch_created', 'branch_archived')
      AND target_branch_id IS NOT NULL AND target_role_id IS NULL AND target_membership_id IS NULL)
  );

REVOKE ALL ON TABLE public.organization_branches FROM PUBLIC;
COMMIT;
