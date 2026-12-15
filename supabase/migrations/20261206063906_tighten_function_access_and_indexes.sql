
drop policy directions_admin_write on public.directions;
create policy directions_admin_insert on public.directions for insert to authenticated with check ((select private.is_admin()));
create policy directions_admin_update on public.directions for update to authenticated using ((select private.is_admin())) with check ((select private.is_admin()));
create policy directions_admin_delete on public.directions for delete to authenticated using ((select private.is_admin()));

revoke execute on function public.handle_new_user() from public, anon, authenticated;

create index if not exists direction_memberships_direction_idx on private.direction_memberships(direction_id);
create index if not exists accounts_created_by_idx on public.accounts(created_by);
create index if not exists contacts_created_by_idx on public.contacts(created_by);
create index if not exists leads_account_idx on public.leads(account_id);
create index if not exists leads_contact_idx on public.leads(contact_id);
create index if not exists activities_account_idx on public.activities(account_id);
create index if not exists activities_contact_idx on public.activities(contact_id);
create index if not exists activities_opportunity_idx on public.activities(opportunity_id);
create index if not exists activities_created_by_idx on public.activities(created_by);
create index if not exists audit_log_actor_idx on public.audit_log(actor_id);
create index if not exists audit_log_direction_idx on public.audit_log(direction_id);
create index if not exists contacts_account_id_idx on public.contacts(account_id);
create index if not exists delivery_projects_account_idx on public.delivery_projects(account_id);
create index if not exists delivery_projects_offer_idx on public.delivery_projects(offer_id);
create index if not exists delivery_projects_opportunity_idx on public.delivery_projects(opportunity_id);
create index if not exists delivery_projects_owner_idx on public.delivery_projects(owner_id);
create index if not exists offers_direction_idx on public.offers(direction_id);
create index if not exists opportunities_contact_idx on public.opportunities(contact_id);
create index if not exists opportunities_owner_idx on public.opportunities(owner_id);
create index if not exists tasks_account_idx on public.tasks(account_id);
create index if not exists tasks_created_by_idx on public.tasks(created_by);
create index if not exists touchpoints_account_idx on public.touchpoints(account_id);
create index if not exists touchpoints_contact_idx on public.touchpoints(contact_id);
