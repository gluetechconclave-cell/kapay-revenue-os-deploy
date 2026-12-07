-- DIR-06 / CRM performance: cover the tasks → opportunities foreign key.
-- Safe additive index; no data or constraint changes.
create index if not exists tasks_opportunity_id_fk_idx
  on public.tasks (opportunity_id);
