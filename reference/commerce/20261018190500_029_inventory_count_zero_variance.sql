-- CYPMBX FASE 4 — zero-variance stock counts do not require an adjustment movement
alter table inventory.stock_counts drop constraint stock_counts_posted_shape;
alter table inventory.stock_counts add constraint stock_counts_posted_shape
  check (status<>'POSTED' or (posted_at is not null and posted_by is not null));
