BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE INDEX organization_stock_movements_source_time_idx
  ON public.organization_stock_movements (organization_id, product_id, source_branch_id, occurred_at);
CREATE INDEX organization_stock_movements_destination_time_idx
  ON public.organization_stock_movements (organization_id, product_id, destination_branch_id, occurred_at);

COMMIT;
