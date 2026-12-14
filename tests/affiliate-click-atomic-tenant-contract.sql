-- Disposable PostgreSQL 17 contract model only.
-- This is NOT a Production schema reconstruction or a deployable migration.
BEGIN;
CREATE ROLE fixture_anon NOLOGIN;
CREATE ROLE fixture_authenticated NOLOGIN;
CREATE ROLE fixture_service NOLOGIN;
CREATE SCHEMA fixture;
CREATE SCHEMA private;
CREATE TABLE fixture.workspaces(id uuid PRIMARY KEY);
CREATE TABLE fixture.directions(id uuid PRIMARY KEY);
CREATE TABLE fixture.workspace_direction_access(
  workspace_id uuid NOT NULL REFERENCES fixture.workspaces,
  direction_id uuid NOT NULL REFERENCES fixture.directions,
  enabled boolean NOT NULL,
  PRIMARY KEY(workspace_id,direction_id)
);
CREATE TABLE fixture.campaigns(
  id uuid PRIMARY KEY, workspace_id uuid NOT NULL REFERENCES fixture.workspaces,
  direction_id uuid NOT NULL REFERENCES fixture.directions, active boolean NOT NULL DEFAULT true,
  UNIQUE(id,workspace_id,direction_id)
);
CREATE TABLE fixture.offers(
  id uuid PRIMARY KEY, workspace_id uuid NOT NULL REFERENCES fixture.workspaces,
  direction_id uuid NOT NULL REFERENCES fixture.directions, active boolean NOT NULL DEFAULT true,
  UNIQUE(id,workspace_id,direction_id)
);
CREATE TABLE fixture.affiliate_tracking_links(
  id uuid PRIMARY KEY, workspace_id uuid NOT NULL REFERENCES fixture.workspaces,
  direction_id uuid NOT NULL REFERENCES fixture.directions,
  campaign_id uuid, offer_id uuid,
  tracking_id text NOT NULL UNIQUE,
  destination_url text NOT NULL,
  status text NOT NULL CHECK(status IN ('active','paused','disabled')),
  FOREIGN KEY(campaign_id,workspace_id,direction_id)
    REFERENCES fixture.campaigns(id,workspace_id,direction_id),
  FOREIGN KEY(offer_id,workspace_id,direction_id)
    REFERENCES fixture.offers(id,workspace_id,direction_id)
);
CREATE TABLE fixture.affiliate_clicks(
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tracking_link_id uuid NOT NULL REFERENCES fixture.affiliate_tracking_links(id),
  workspace_id uuid NOT NULL REFERENCES fixture.workspaces,
  direction_id uuid NOT NULL REFERENCES fixture.directions,
  campaign_id uuid, offer_id uuid,
  click_ref text NOT NULL UNIQUE,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY(campaign_id,workspace_id,direction_id)
    REFERENCES fixture.campaigns(id,workspace_id,direction_id),
  FOREIGN KEY(offer_id,workspace_id,direction_id)
    REFERENCES fixture.offers(id,workspace_id,direction_id),
  CHECK (NOT (metadata ?| ARRAY['workspace_id','direction_id','campaign_id','offer_id','destination_url','tracking_link_id']))
);

CREATE OR REPLACE FUNCTION private.create_affiliate_click(
  p_tracking_id text,
  p_metadata jsonb DEFAULT '{}'::jsonb
) RETURNS TABLE(click_ref text, destination_url text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, fixture, private
AS $$
DECLARE
  v_link fixture.affiliate_tracking_links%ROWTYPE;
  v_ref text;
BEGIN
  IF p_tracking_id IS NULL OR length(p_tracking_id) < 8 OR length(p_tracking_id) > 64
     OR p_tracking_id !~ '^[A-Za-z0-9_-]+$' THEN
    RAISE EXCEPTION 'invalid_tracking_id' USING ERRCODE='22023';
  END IF;
  IF p_metadata IS NULL OR jsonb_typeof(p_metadata) <> 'object'
     OR octet_length(p_metadata::text) > 2048
     OR EXISTS (
       SELECT 1 FROM jsonb_each(CASE WHEN jsonb_typeof(p_metadata) = 'object' THEN p_metadata ELSE '{}'::jsonb END) AS item(key, value)
       WHERE item.key NOT IN ('device','country','referrer_host','landing_path')
          OR jsonb_typeof(item.value) <> 'string'
          OR length(item.value #>> '{}') > 256
     ) THEN
    RAISE EXCEPTION 'invalid_click_metadata' USING ERRCODE='22023';
  END IF;
  SELECT l.* INTO v_link
  FROM fixture.affiliate_tracking_links l
  WHERE l.tracking_id=p_tracking_id
  FOR SHARE;
  IF NOT FOUND OR v_link.status <> 'active' THEN
    RAISE EXCEPTION 'tracking_link_unavailable' USING ERRCODE='P0002';
  END IF;
  IF v_link.destination_url !~ '^https://[^[:space:]]+$'
     OR v_link.destination_url ~ '^https://[^/]*@' THEN
    RAISE EXCEPTION 'invalid_destination' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM fixture.workspace_direction_access a
    WHERE a.workspace_id=v_link.workspace_id
      AND a.direction_id=v_link.direction_id AND a.enabled
  ) THEN
    RAISE EXCEPTION 'workspace_direction_disabled' USING ERRCODE='23514';
  END IF;
  IF v_link.campaign_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM fixture.campaigns c
    WHERE c.id=v_link.campaign_id AND c.workspace_id=v_link.workspace_id
      AND c.direction_id=v_link.direction_id AND c.active
  ) THEN RAISE EXCEPTION 'campaign_scope_invalid' USING ERRCODE='23514'; END IF;
  IF v_link.offer_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM fixture.offers o
    WHERE o.id=v_link.offer_id AND o.workspace_id=v_link.workspace_id
      AND o.direction_id=v_link.direction_id AND o.active
  ) THEN RAISE EXCEPTION 'offer_scope_invalid' USING ERRCODE='23514'; END IF;
  v_ref := replace(gen_random_uuid()::text,'-','');
  INSERT INTO fixture.affiliate_clicks(
    tracking_link_id,workspace_id,direction_id,campaign_id,offer_id,click_ref,metadata
  ) VALUES (
    v_link.id,v_link.workspace_id,v_link.direction_id,v_link.campaign_id,
    v_link.offer_id,v_ref,p_metadata
  );
  RETURN QUERY SELECT v_ref,v_link.destination_url;
END;
$$;
REVOKE ALL ON FUNCTION private.create_affiliate_click(text,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.create_affiliate_click(text,jsonb) FROM fixture_anon, fixture_authenticated;
GRANT USAGE ON SCHEMA private TO fixture_service;
GRANT EXECUTE ON FUNCTION private.create_affiliate_click(text,jsonb) TO fixture_service;

DO $$
DECLARE
  w1 uuid := '10000000-0000-0000-0000-000000000001';
  w2 uuid := '10000000-0000-0000-0000-000000000002';
  d1 uuid := '20000000-0000-0000-0000-000000000001';
  d2 uuid := '20000000-0000-0000-0000-000000000002';
  c1 uuid := '30000000-0000-0000-0000-000000000001';
  o1 uuid := '40000000-0000-0000-0000-000000000001';
  l1 uuid := '50000000-0000-0000-0000-000000000001';
  v_ref text;
  v_dest text;
  v_count integer;
BEGIN
  INSERT INTO fixture.workspaces VALUES(w1),(w2);
  INSERT INTO fixture.directions VALUES(d1),(d2);
  INSERT INTO fixture.workspace_direction_access VALUES(w1,d1,true),(w2,d2,true),(w1,d2,false);
  INSERT INTO fixture.campaigns(id,workspace_id,direction_id) VALUES(c1,w1,d1);
  INSERT INTO fixture.offers(id,workspace_id,direction_id) VALUES(o1,w1,d1);
  INSERT INTO fixture.affiliate_tracking_links VALUES
    (l1,w1,d1,c1,o1,'validTid_123','https://merchant.example/landing','active');

  SELECT x.click_ref,x.destination_url INTO v_ref,v_dest
  FROM private.create_affiliate_click('validTid_123','{"device":"mobile","country":"ID"}') x;
  IF v_ref IS NULL OR v_dest <> 'https://merchant.example/landing' THEN
    RAISE EXCEPTION 'positive click did not return expected ref/destination';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM fixture.affiliate_clicks
    WHERE click_ref=v_ref AND tracking_link_id=l1 AND workspace_id=w1
      AND direction_id=d1 AND campaign_id=c1 AND offer_id=o1
  ) THEN RAISE EXCEPTION 'trusted attribution lineage was not derived'; END IF;

  -- Client-supplied ownership and redirect fields are rejected, never trusted.
  BEGIN
    PERFORM * FROM private.create_affiliate_click(
      'validTid_123','{"workspace_id":"10000000-0000-0000-0000-000000000002"}'
    );
    RAISE EXCEPTION 'forged workspace metadata unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;

  -- Metadata is allowlisted; IP, contact details, raw referrer and unknown keys are rejected.
  BEGIN
    PERFORM * FROM private.create_affiliate_click('validTid_123','{"ip":"203.0.113.4"}');
    RAISE EXCEPTION 'raw IP metadata unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('validTid_123','{"email":"person@example.test"}');
    RAISE EXCEPTION 'contact metadata unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('validTid_123','{"referer":"https://example.test/path?secret=x"}');
    RAISE EXCEPTION 'raw referrer metadata unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('validTid_123','{"unreviewed":"value"}');
    RAISE EXCEPTION 'unreviewed metadata key unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('validTid_123','["mobile"]');
    RAISE EXCEPTION 'non-object metadata unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('validTid_123', jsonb_build_object('device', repeat('x',257)));
    RAISE EXCEPTION 'oversized metadata value unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;

  INSERT INTO fixture.affiliate_tracking_links VALUES
    ('50000000-0000-0000-0000-000000000002',w1,d1,NULL,NULL,'pausedTid_123','https://merchant.example/x','paused'),
    ('50000000-0000-0000-0000-000000000003',w1,d2,NULL,NULL,'disabledTid_123','https://merchant.example/x','active'),
    ('50000000-0000-0000-0000-000000000004',w1,d1,NULL,NULL,'badUrlTid_123','http://merchant.example/x','active');

  BEGIN
    PERFORM * FROM private.create_affiliate_click('unknownTid_123');
    RAISE EXCEPTION 'unknown link unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('pausedTid_123');
    RAISE EXCEPTION 'inactive link unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('disabledTid_123');
    RAISE EXCEPTION 'disabled workspace direction unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
  BEGIN
    PERFORM * FROM private.create_affiliate_click('badUrlTid_123');
    RAISE EXCEPTION 'non-HTTPS destination unexpectedly accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;

  -- Parent direction/workspace mismatch is prevented by composite foreign keys.
  BEGIN
    INSERT INTO fixture.affiliate_tracking_links VALUES
      ('50000000-0000-0000-0000-000000000005',w1,d2,c1,NULL,'mismatchTid_123','https://merchant.example/x','active');
    RAISE EXCEPTION 'cross-direction campaign link unexpectedly inserted';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;

  SELECT count(*) INTO v_count FROM fixture.affiliate_clicks;
  IF v_count <> 1 THEN RAISE EXCEPTION 'failed requests created click rows: %',v_count; END IF;
  IF EXISTS (
    SELECT 1 FROM fixture.affiliate_clicks
    WHERE metadata ?| ARRAY['ip','email','phone','referer','referer_query','workspace_id','direction_id']
  ) THEN RAISE EXCEPTION 'sensitive or untrusted metadata persisted'; END IF;

  -- Public/browser roles cannot execute the private RPC; only the server role can.
  IF has_function_privilege('fixture_anon','private.create_affiliate_click(text,jsonb)','EXECUTE')
     OR has_function_privilege('fixture_authenticated','private.create_affiliate_click(text,jsonb)','EXECUTE')
     OR NOT has_function_privilege('fixture_service','private.create_affiliate_click(text,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'affiliate click RPC execution grants are not least-privilege';
  END IF;

  -- No implicit dedupe: retry creates a distinct event. The caller must define
  -- an idempotency nonce only if the upstream contract later requires it.
  PERFORM * FROM private.create_affiliate_click('validTid_123','{"device":"mobile"}');
  SELECT count(*) INTO v_count FROM fixture.affiliate_clicks;
  IF v_count <> 2 THEN RAISE EXCEPTION 'retry event semantics changed unexpectedly'; END IF;
END $$;
ROLLBACK;
