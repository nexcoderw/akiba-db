BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE UNIQUE INDEX organization_catalog_items_org_item_key
  ON public.organization_catalog_items (organization_id, id);
DROP INDEX public.organization_catalog_items_org_id_idx;

CREATE TABLE public.organization_stock_balances (
  organization_id uuid NOT NULL,
  product_id uuid NOT NULL,
  branch_id uuid NOT NULL,
  quantity numeric(18,3) NOT NULL CHECK (quantity >= 0 AND quantity <= 999999999999999.999),
  CONSTRAINT organization_stock_balances_pkey PRIMARY KEY (organization_id, product_id, branch_id),
  CONSTRAINT organization_stock_balances_product_fkey FOREIGN KEY (organization_id, product_id)
    REFERENCES public.organization_catalog_items (organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_stock_balances_branch_fkey FOREIGN KEY (organization_id, branch_id)
    REFERENCES public.organization_branches (organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE INDEX organization_stock_balances_branch_idx ON public.organization_stock_balances (organization_id, branch_id);

CREATE TABLE public.organization_stock_movements (
  organization_id uuid NOT NULL,
  id uuid NOT NULL,
  product_id uuid NOT NULL,
  kind varchar(12) NOT NULL,
  source_branch_id uuid,
  destination_branch_id uuid,
  quantity numeric(18,3) NOT NULL CHECK (quantity > 0 AND quantity <= 999999999999999.999),
  reason varchar(160) NOT NULL CHECK (btrim(reason) <> ''),
  actor_membership_id uuid NOT NULL,
  actor_user_id uuid NOT NULL,
  request_hash varchar(64) NOT NULL CHECK (request_hash ~ '^[a-f0-9]{64}$'),
  occurred_at timestamptz(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT organization_stock_movements_pkey PRIMARY KEY (organization_id, id),
  CONSTRAINT organization_stock_movements_direction_check CHECK (
    (kind = 'receipt' AND source_branch_id IS NULL AND destination_branch_id IS NOT NULL) OR
    (kind = 'issue' AND source_branch_id IS NOT NULL AND destination_branch_id IS NULL) OR
    (kind = 'transfer' AND source_branch_id IS NOT NULL AND destination_branch_id IS NOT NULL
      AND source_branch_id <> destination_branch_id)
  ),
  CONSTRAINT organization_stock_movements_product_fkey FOREIGN KEY (organization_id, product_id)
    REFERENCES public.organization_catalog_items (organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_stock_movements_source_fkey FOREIGN KEY (organization_id, source_branch_id)
    REFERENCES public.organization_branches (organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_stock_movements_destination_fkey FOREIGN KEY (organization_id, destination_branch_id)
    REFERENCES public.organization_branches (organization_id, id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT organization_stock_movements_actor_fkey FOREIGN KEY (organization_id, actor_membership_id, actor_user_id)
    REFERENCES public.organization_memberships (organization_id, id, user_id) ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE INDEX organization_stock_movements_product_idx ON public.organization_stock_movements
  (organization_id, product_id, occurred_at DESC, id DESC);

CREATE TRIGGER organization_stock_movements_append_only
  BEFORE UPDATE OR DELETE OR TRUNCATE ON public.organization_stock_movements
  FOR EACH STATEMENT EXECUTE FUNCTION public.reject_organization_business_audit_change();

REVOKE ALL ON public.organization_stock_balances, public.organization_stock_movements FROM PUBLIC;

INSERT INTO public.organization_permissions (id, key, description) VALUES
  ('00000000-0000-4000-8000-000000000123', 'organization.stock.read', 'Read stock balances and movement history.'),
  ('00000000-0000-4000-8000-000000000124', 'organization.stock.manage', 'Post stock receipts, issues and transfers.');

COMMIT;
