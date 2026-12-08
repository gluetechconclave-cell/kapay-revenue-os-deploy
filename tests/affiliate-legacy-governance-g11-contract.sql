-- G11 append-only decision history, two-workspace isolation, and relationship contracts.
-- Disposable PostgreSQL only. Entire test rolls back.
BEGIN;
CREATE SCHEMA g11;
CREATE TABLE g11.workspaces(id uuid PRIMARY KEY, name text NOT NULL);
INSERT INTO g11.workspaces VALUES
 ('10000000-0000-4000-8000-000000000001','legacy'),
 ('20000000-0000-4000-8000-000000000002','workspace-b');
CREATE TABLE g11.source_rows(
 source_table text NOT NULL CHECK(source_table IN ('affiliate_programs','affiliate_offers','affiliate_advertisers','affiliate_networks','affiliate_campaigns','affiliate_content','affiliate_applications','affiliate_payout_routes')),
 source_id uuid NOT NULL,
 direction_code text NOT NULL,
 PRIMARY KEY(source_table,source_id)
);
INSERT INTO g11.source_rows VALUES
 ('affiliate_programs','30000000-0000-4000-8000-000000000003','DIR-06'),
 ('affiliate_offers','40000000-0000-4000-8000-000000000004','DIR-06'),
 ('affiliate_campaigns','50000000-0000-4000-8000-000000000005','DIR-06');
CREATE TABLE g11.mapping_decisions(
 source_table text NOT NULL, source_id uuid NOT NULL,
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','approved','rejected')),
 target_workspace_id uuid REFERENCES g11.workspaces(id),
 reason text, evidence_ref text, reviewer_id uuid, reviewed_at timestamptz,
 PRIMARY KEY(source_table,source_id),
 FOREIGN KEY(source_table,source_id) REFERENCES g11.source_rows(source_table,source_id),
 CHECK (
  (status='pending' AND target_workspace_id IS NULL AND reason IS NULL AND evidence_ref IS NULL AND reviewer_id IS NULL AND reviewed_at IS NULL)
  OR
  (status IN ('approved','rejected') AND target_workspace_id IS NOT NULL
   AND length(trim(coalesce(reason,'')))>0 AND length(trim(coalesce(evidence_ref,'')))>0
   AND reviewer_id IS NOT NULL AND reviewed_at IS NOT NULL)
 )
);
CREATE TABLE g11.decision_history(
 history_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 source_table text NOT NULL, source_id uuid NOT NULL,
 old_status text, new_status text NOT NULL,
 old_target_workspace_id uuid, new_target_workspace_id uuid,
 reason text NOT NULL, evidence_ref text NOT NULL,
 actor_id uuid NOT NULL, recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE FUNCTION g11.reject_history_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'decision_history_is_append_only'; END $$;
CREATE TRIGGER decision_history_no_update_delete
 BEFORE UPDATE OR DELETE ON g11.decision_history
 FOR EACH ROW EXECUTE FUNCTION g11.reject_history_mutation();
CREATE FUNCTION g11.record_decision() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE actor uuid;
BEGIN
 actor := nullif(current_setting('g11.actor_id',true),'')::uuid;
 IF actor IS NULL OR NEW.reviewer_id IS DISTINCT FROM actor THEN
  RAISE EXCEPTION 'reviewer_actor_mismatch';
 END IF;
 IF TG_OP='UPDATE' AND (
  NEW.source_table IS DISTINCT FROM OLD.source_table OR
  NEW.source_id IS DISTINCT FROM OLD.source_id OR
  (OLD.status IN ('approved','rejected') AND NEW.status IS DISTINCT FROM OLD.status)
 ) THEN RAISE EXCEPTION 'decision_identity_or_terminal_state_immutable'; END IF;
 IF NEW.status NOT IN ('approved','rejected') THEN
  RAISE EXCEPTION 'only_human_review_decisions_are_audited';
 END IF;
 INSERT INTO g11.decision_history(source_table,source_id,old_status,new_status,
  old_target_workspace_id,new_target_workspace_id,reason,evidence_ref,actor_id)
 VALUES(NEW.source_table,NEW.source_id,CASE WHEN TG_OP='INSERT' THEN NULL ELSE OLD.status END,
  NEW.status,CASE WHEN TG_OP='INSERT' THEN NULL ELSE OLD.target_workspace_id END,
  NEW.target_workspace_id,NEW.reason,NEW.evidence_ref,actor);
 RETURN NEW;
END $$;
CREATE TRIGGER mapping_decision_audit
 BEFORE INSERT OR UPDATE ON g11.mapping_decisions
 FOR EACH ROW WHEN (NEW.status IN ('approved','rejected'))
 EXECUTE FUNCTION g11.record_decision();
CREATE TABLE g11.tenant_records(
 workspace_id uuid NOT NULL REFERENCES g11.workspaces(id),
 source_table text NOT NULL, source_id uuid NOT NULL,
 PRIMARY KEY(workspace_id,source_table,source_id),
 FOREIGN KEY(source_table,source_id) REFERENCES g11.source_rows(source_table,source_id)
);
ALTER TABLE g11.tenant_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE g11.tenant_records FORCE ROW LEVEL SECURITY;
CREATE ROLE g11_member NOLOGIN;
GRANT USAGE ON SCHEMA g11 TO g11_member;
GRANT SELECT ON g11.tenant_records TO g11_member;
CREATE POLICY tenant_read ON g11.tenant_records
 FOR SELECT USING (workspace_id::text=current_setting('g11.workspace_id',true));
INSERT INTO g11.mapping_decisions(source_table,source_id) VALUES
 ('affiliate_programs','30000000-0000-4000-8000-000000000003'),
 ('affiliate_offers','40000000-0000-4000-8000-000000000004'),
 ('affiliate_campaigns','50000000-0000-4000-8000-000000000005');
SELECT set_config('g11.actor_id','90000000-0000-4000-8000-000000000009',true);
UPDATE g11.mapping_decisions SET status='approved',
 target_workspace_id='10000000-0000-4000-8000-000000000001',
 reason='steward verified ownership evidence', evidence_ref='evidence://record-a',
 reviewer_id='90000000-0000-4000-8000-000000000009', reviewed_at=now()
WHERE source_table='affiliate_programs';
INSERT INTO g11.tenant_records VALUES
 ('10000000-0000-4000-8000-000000000001','affiliate_programs','30000000-0000-4000-8000-000000000003');
DO $$
BEGIN
 IF (SELECT count(*) FROM g11.decision_history)<>1 THEN RAISE EXCEPTION 'missing_decision_history'; END IF;
 BEGIN UPDATE g11.decision_history SET reason='tampered' WHERE history_id=1;
  RAISE EXCEPTION 'history_update_was_allowed';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='history_update_was_allowed' THEN RAISE; END IF; END;
 BEGIN DELETE FROM g11.decision_history WHERE history_id=1;
  RAISE EXCEPTION 'history_delete_was_allowed';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='history_delete_was_allowed' THEN RAISE; END IF; END;
 BEGIN
  UPDATE g11.mapping_decisions SET status='rejected'
  WHERE source_table='affiliate_programs';
  RAISE EXCEPTION 'terminal_decision_was_reversed';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='terminal_decision_was_reversed' THEN RAISE; END IF; END;
END $$;
SELECT set_config('g11.workspace_id','10000000-0000-4000-8000-000000000001',true);
SET LOCAL ROLE g11_member;
DO $g11$ BEGIN
 IF (SELECT count(*) FROM g11.tenant_records)<>1 THEN RAISE EXCEPTION 'workspace_a_cannot_read_own_record'; END IF;
END $g11$;
RESET ROLE;
SELECT set_config('g11.workspace_id','20000000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE g11_member;
DO $g11$ BEGIN
 IF (SELECT count(*) FROM g11.tenant_records)<>0 THEN RAISE EXCEPTION 'cross_workspace_read_leak'; END IF;
END $g11$;
RESET ROLE;
-- Composite workspace foreign keys reject a cross-tenant relationship.
CREATE TABLE g11.tenant_programs(
 workspace_id uuid NOT NULL REFERENCES g11.workspaces(id),
 id uuid NOT NULL,
 PRIMARY KEY(workspace_id,id)
);
CREATE TABLE g11.tenant_offers(
 workspace_id uuid NOT NULL,
 id uuid NOT NULL,
 program_id uuid NOT NULL,
 PRIMARY KEY(workspace_id,id),
 FOREIGN KEY(workspace_id,program_id) REFERENCES g11.tenant_programs(workspace_id,id)
);
INSERT INTO g11.tenant_programs VALUES
 ('10000000-0000-4000-8000-000000000001','80000000-0000-4000-8000-000000000008');
DO $g11$ BEGIN
 BEGIN
  INSERT INTO g11.tenant_offers VALUES
   ('20000000-0000-4000-8000-000000000002','81000000-0000-4000-8000-000000000008',
    '80000000-0000-4000-8000-000000000008');
  RAISE EXCEPTION 'cross_workspace_fk_was_allowed';
 EXCEPTION WHEN foreign_key_violation THEN NULL;
 END;
END $g11$;
-- Same-direction relationship edges pass; mismatched direction edges fail.
CREATE TABLE g11.programs(id uuid PRIMARY KEY,direction_code text NOT NULL);
CREATE TABLE g11.offers(id uuid PRIMARY KEY,direction_code text NOT NULL,program_id uuid NOT NULL REFERENCES g11.programs(id));
INSERT INTO g11.programs VALUES('60000000-0000-4000-8000-000000000006','DIR-06');
INSERT INTO g11.offers VALUES('70000000-0000-4000-8000-000000000007','DIR-06','60000000-0000-4000-8000-000000000006');
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM g11.offers o JOIN g11.programs p ON p.id=o.program_id WHERE o.direction_code<>p.direction_code) THEN
  RAISE EXCEPTION 'unexpected_direction_mismatch';
 END IF;
END $$;
ROLLBACK;
