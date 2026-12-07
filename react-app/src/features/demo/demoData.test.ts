import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const migrationPath = new URL('../../../../supabase/migrations/20261207100000_user_demo_workspaces.sql', import.meta.url);
const migration = readFileSync(fileURLToPath(migrationPath), 'utf8');

describe('versioned account demo snapshots', () => {
  it('stores one compact shared template with one connected record per product category', () => {
    expect(migration).toContain("('2026.12.07.1'");
    expect(migration).toContain('create table if not exists public.demo_templates');
    expect(migration).toContain('create table if not exists public.demo_template_records');
    expect(migration).toContain('unique (template_id, category)');
    expect(migration).toContain("'accounts-01'");
    expect(migration).toContain("'payouts-01'");
    expect(migration).not.toContain('create table if not exists public.demo_records');
  });

  it('assigns a snapshot reference on signup instead of copying demo rows', () => {
    expect(migration).toContain('after insert on auth.users');
    expect(migration).toContain('private.assign_demo_template(new.id, new.created_at)');
    expect(migration).toContain('on conflict (owner_id) do nothing');
    expect(migration).not.toContain('insert into public.demo_records');
  });

  it('pins each account to its registration-time template and supports latest-version restore', () => {
    expect(migration).toContain('template_version text not null');
    expect(migration).toContain('registered_at timestamptz not null');
    expect(migration).toContain('where is_current');
    expect(migration).toContain('public.restore_demo_workspace()');
    expect(migration).toContain('public.get_demo_workspace_bundle()');
    expect(migration).toContain('Demo provisioning is non-critical');
    expect(migration).toContain('must never block the primary Auth signup transaction');
  });

  it('keeps snapshots read-only and limits access to the assigned account', () => {
    expect(migration).toContain('revoke insert, update, delete on public.demo_templates, public.demo_template_records');
    expect(migration).toContain('w.owner_id = (select auth.uid())');
    expect(migration).toContain('security invoker');
  });
});
