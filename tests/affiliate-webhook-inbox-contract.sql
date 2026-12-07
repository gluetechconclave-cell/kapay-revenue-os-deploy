-- Disposable PostgreSQL contract for provider callback inbox.
-- No production tables, credentials or real customer data.
BEGIN;
CREATE SCHEMA webhook_contract;
CREATE TABLE webhook_contract.workspaces(id uuid primary key);
CREATE TABLE webhook_contract.clicks(
  id uuid primary key,
  workspace_id uuid not null references webhook_contract.workspaces(id),
  click_ref text not null,
  created_at timestamptz not null default now(),
  unique(workspace_id,id)
);
CREATE UNIQUE INDEX clicks_click_ref_unique ON webhook_contract.clicks(click_ref);
CREATE TABLE webhook_contract.inbox(
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  click_id uuid not null,
  provider_key text not null,
  external_event_id text not null,
  body_sha256 text not null,
  state text not null default 'received',
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  failure_code text,
  unique(provider_key,external_event_id),
  foreign key(workspace_id,click_id)
    references webhook_contract.clicks(workspace_id,id)
);
CREATE TABLE webhook_contract.conflicts(
  provider_key text not null,
  external_event_id text not null,
  accepted_body_sha256 text not null,
  conflicting_body_sha256 text not null,
  unique(provider_key,external_event_id,conflicting_body_sha256)
);

CREATE FUNCTION webhook_contract.receive_event(
  p_provider text,p_event text,p_digest text,p_click_ref text
) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_ws uuid; v_click uuid; v_old webhook_contract.inbox%rowtype; v_id uuid;
BEGIN
  SELECT workspace_id,id INTO v_ws,v_click
  FROM webhook_contract.clicks WHERE click_ref=p_click_ref;
  IF NOT FOUND THEN RETURN 'unmatched_click'; END IF;
  INSERT INTO webhook_contract.inbox(workspace_id,click_id,provider_key,external_event_id,body_sha256)
  VALUES(v_ws,v_click,p_provider,p_event,p_digest)
  ON CONFLICT(provider_key,external_event_id) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NOT NULL THEN RETURN 'accepted'; END IF;
  SELECT * INTO v_old FROM webhook_contract.inbox
  WHERE provider_key=p_provider AND external_event_id=p_event FOR UPDATE;
  IF v_old.body_sha256=p_digest AND v_old.workspace_id=v_ws AND v_old.click_id=v_click THEN
    RETURN 'duplicate';
  END IF;
  INSERT INTO webhook_contract.conflicts VALUES(p_provider,p_event,v_old.body_sha256,p_digest)
  ON CONFLICT DO NOTHING;
  UPDATE webhook_contract.inbox SET state='quarantined',failure_code='event_identity_payload_conflict'
  WHERE id=v_old.id AND state IN ('received','processing');
  RETURN 'conflict_quarantined';
END $$;

INSERT INTO webhook_contract.workspaces VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
INSERT INTO webhook_contract.clicks(id,workspace_id,click_ref) VALUES
('aaaa0000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','click-A'),
('bbbb0000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','click-B');

DO $$
BEGIN
  IF webhook_contract.receive_event('network_a','evt-1',repeat('a',64),'click-A') <> 'accepted' THEN
    RAISE EXCEPTION 'first event must be accepted';
  END IF;
  IF webhook_contract.receive_event('network_a','evt-1',repeat('a',64),'click-A') <> 'duplicate' THEN
    RAISE EXCEPTION 'same event and digest must be idempotent';
  END IF;
  IF (SELECT count(*) FROM webhook_contract.inbox) <> 1 THEN
    RAISE EXCEPTION 'duplicate delivery created a second inbox row';
  END IF;
  IF webhook_contract.receive_event('network_a','evt-1',repeat('b',64),'click-A') <> 'conflict_quarantined' THEN
    RAISE EXCEPTION 'same event ID with different body must quarantine';
  END IF;
  IF (SELECT state FROM webhook_contract.inbox WHERE provider_key='network_a' AND external_event_id='evt-1') <> 'quarantined' THEN
    RAISE EXCEPTION 'conflicting event did not quarantine original';
  END IF;
  IF (SELECT count(*) FROM webhook_contract.conflicts) <> 1 THEN
    RAISE EXCEPTION 'conflict digest was not preserved';
  END IF;
  IF webhook_contract.receive_event('network_a','evt-2',repeat('c',64),'missing-click') <> 'unmatched_click' THEN
    RAISE EXCEPTION 'unknown click must fail closed';
  END IF;
  IF webhook_contract.receive_event('network_b','evt-1',repeat('a',64),'click-B') <> 'accepted' THEN
    RAISE EXCEPTION 'event IDs must be provider scoped';
  END IF;
  IF (SELECT workspace_id FROM webhook_contract.inbox WHERE provider_key='network_b' AND external_event_id='evt-1')
     <> 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' THEN
    RAISE EXCEPTION 'workspace must be derived from resolved click';
  END IF;
  BEGIN
    INSERT INTO webhook_contract.inbox(workspace_id,click_id,provider_key,external_event_id,body_sha256)
    VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
           'bbbb0000-0000-4000-8000-000000000001','network_a','evt-cross',repeat('d',64));
    RAISE EXCEPTION 'cross-workspace click reference unexpectedly succeeded';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;
END $$;

ROLLBACK;
