BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE public.organization_memberships
  ADD COLUMN display_name varchar(160),
  ADD CONSTRAINT organization_memberships_display_name_check
    CHECK (btrim(display_name) <> '');

ALTER TABLE public.organization_team_invitations
  ADD COLUMN phone_number varchar(16),
  ADD CONSTRAINT organization_team_invitations_phone_check
    CHECK (phone_number ~ '^[+][1-9][0-9]{6,14}$');

COMMIT;
