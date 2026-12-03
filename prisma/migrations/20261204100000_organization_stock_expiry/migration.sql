BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE public.organization_stock_balances
  ADD COLUMN low_stock_threshold numeric(18,3)
    CHECK (low_stock_threshold >= 0 AND low_stock_threshold <= 999999999999999.999);

ALTER TABLE public.organization_stock_movements
  DROP CONSTRAINT organization_stock_movements_direction_check,
  ADD CONSTRAINT organization_stock_movements_direction_check CHECK (
    (kind = 'receipt' AND source_branch_id IS NULL AND destination_branch_id IS NOT NULL) OR
    (kind IN ('issue', 'waste') AND source_branch_id IS NOT NULL AND destination_branch_id IS NULL) OR
    (kind = 'transfer' AND source_branch_id IS NOT NULL AND destination_branch_id IS NOT NULL
      AND source_branch_id <> destination_branch_id)
  );

CREATE TABLE public.organization_stock_expiry_balances (
  organization_id uuid NOT NULL,
  product_id uuid NOT NULL,
  branch_id uuid NOT NULL,
  expires_on date NOT NULL CHECK (expires_on BETWEEN DATE '0001-01-01' AND DATE '9999-12-31'),
  quantity numeric(18,3) NOT NULL CHECK (quantity >= 0 AND quantity <= 999999999999999.999),
  CONSTRAINT organization_stock_expiry_balances_pkey
    PRIMARY KEY (organization_id, product_id, branch_id, expires_on),
  CONSTRAINT organization_stock_expiry_balance_fkey
    FOREIGN KEY (organization_id, product_id, branch_id)
    REFERENCES public.organization_stock_balances (organization_id, product_id, branch_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE INDEX organization_stock_expiry_positive_idx ON public.organization_stock_expiry_balances
  (organization_id, product_id, branch_id, expires_on) WHERE quantity > 0;

CREATE TABLE public.organization_stock_expiry_allocations (
  organization_id uuid NOT NULL,
  movement_id uuid NOT NULL,
  expires_on date NOT NULL CHECK (expires_on BETWEEN DATE '0001-01-01' AND DATE '9999-12-31'),
  quantity numeric(18,3) NOT NULL CHECK (quantity > 0 AND quantity <= 999999999999999.999),
  CONSTRAINT organization_stock_expiry_allocations_pkey
    PRIMARY KEY (organization_id, movement_id, expires_on),
  CONSTRAINT organization_stock_expiry_movement_fkey
    FOREIGN KEY (organization_id, movement_id)
    REFERENCES public.organization_stock_movements (organization_id, id)
    ON DELETE RESTRICT ON UPDATE RESTRICT
);

CREATE TRIGGER organization_stock_expiry_allocations_append_only
  BEFORE UPDATE OR DELETE OR TRUNCATE ON public.organization_stock_expiry_allocations
  FOR EACH STATEMENT EXECUTE FUNCTION public.reject_organization_business_audit_change();

REVOKE ALL ON public.organization_stock_expiry_balances, public.organization_stock_expiry_allocations FROM PUBLIC;

COMMIT;
