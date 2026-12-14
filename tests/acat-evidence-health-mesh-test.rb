# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-evidence-health-mesh"

class ACATEvidenceHealthMeshTest < Minitest::Test
  NOW = "2026-12-14T12:00:00Z"
  def input
    {"provider"=>"supabase","resource"=>"project","observed_state"=>"active","evidence_at"=>"2026-12-14T11:30:00Z","capabilities"=>["schema.read","project.read"],"scopes"=>["project:read"],"read_only"=>true,"cost_class"=>"existing_quota","metadata"=>{"name"=>"kapay-revenue-os","region"=>"ap-southeast-1","runtime_version"=>"17.12.0.002","secret"=>"never-copy","access_token"=>"secret"}}
  end
  def test_normalizes_allowlisted_evidence
    item=ACAT::EvidenceMesh.normalize(input,now:NOW)
    assert_equal "fresh",item["freshness"]
    assert_equal ["project.read","schema.read"],item["capabilities"]
    refute item["metadata"].key?("secret")
    refute item["metadata"].key?("access_token")
    assert ACAT::EvidenceMesh.verify(item)
  end
  def test_stale_evidence_marked_stale
    item=ACAT::EvidenceMesh.normalize(input.merge("evidence_at"=>"2026-12-10T00:00:00Z"),now:NOW)
    assert_equal "stale",item["freshness"]
  end
  def test_future_evidence_marked_future
    item=ACAT::EvidenceMesh.normalize(input.merge("evidence_at"=>"2026-12-15T00:00:00Z"),now:NOW)
    assert_equal "future_dated",item["freshness"]
  end
  def test_unknown_provider_rejected
    assert_raises(ArgumentError){ACAT::EvidenceMesh.normalize(input.merge("provider"=>"unknown_vendor"),now:NOW)}
  end
  def test_unknown_resource_rejected
    assert_raises(ArgumentError){ACAT::EvidenceMesh.normalize(input.merge("resource"=>"arbitrary_dump"),now:NOW)}
  end
  def test_unknown_state_rejected
    assert_raises(ArgumentError){ACAT::EvidenceMesh.normalize(input.merge("observed_state"=>"connected"),now:NOW)}
  end
  def test_tampering_detected
    item=ACAT::EvidenceMesh.normalize(input,now:NOW)
    item["metadata"]["region"]="eu"
    assert_raises(ArgumentError){ACAT::EvidenceMesh.verify(item)}
  end
  def test_health_does_not_infer_connection
    items=[ACAT::EvidenceMesh.normalize(input,now:NOW),ACAT::EvidenceMesh.normalize(input.merge("evidence_at"=>"2026-12-01T00:00:00Z"),now:NOW)]
    report=ACAT::EvidenceMesh.health(items)
    assert_equal "aging",report["health_state"]
    refute report["provider_connection_status_inferred"]
    refute report["production_authorized"]
  end
  def test_empty_health_is_unknown
    assert_equal "unknown",ACAT::EvidenceMesh.health([])["health_state"]
  end
  def test_digest_is_deterministic
    a=ACAT::EvidenceMesh.normalize(input,now:NOW)
    b=ACAT::EvidenceMesh.normalize(input,now:NOW)
    assert_equal a["observation_sha256"],b["observation_sha256"]
  end
end
