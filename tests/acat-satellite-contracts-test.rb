# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-satellite-contracts"
class ACATSatelliteContractsTest < Minitest::Test
  PATH = File.expand_path("../docs/contracts/acat-cognitive-satellites.v1.json", __dir__)
  def doc; JSON.parse(File.read(PATH)); end
  def test_catalog_is_valid
    result = ACAT::SatelliteContracts.validate(doc)
    assert_equal true, result["valid"]
    assert_equal 9, result["satellite_count"]
  end
  def test_duplicate_ids_rejected
    data=doc; data["satellites"] << data["satellites"].first.dup
    assert_raises(ACAT::SatelliteContracts::ContractError) { ACAT::SatelliteContracts.validate(data) }
  end
  def test_authority_replication_rejected
    data=doc; data["policy"]["authority_transfer"]=true
    assert_raises(ACAT::SatelliteContracts::ContractError) { ACAT::SatelliteContracts.validate(data) }
  end
  def test_write_capability_rejected
    data=doc; data["satellites"][0]["writes"]=true
    assert_raises(ACAT::SatelliteContracts::ContractError) { ACAT::SatelliteContracts.validate(data) }
  end
  def test_human_review_cannot_be_disabled
    data=doc; data["satellites"][0]["human_review"]=false
    assert_raises(ACAT::SatelliteContracts::ContractError) { ACAT::SatelliteContracts.validate(data) }
  end
  def test_unknown_cost_cannot_enable_read_only_tool_execution
    data=doc; data["satellites"][0]["execution"]="read_only_external_tooling"
    assert_raises(ACAT::SatelliteContracts::ContractError) { ACAT::SatelliteContracts.validate(data) }
  end
  def test_market_data_explicitly_denies_trading
    data=doc; data["satellites"].last["explicit_denials"].delete("trading")
    assert_raises(ACAT::SatelliteContracts::ContractError) { ACAT::SatelliteContracts.validate(data) }
  end
  def test_candidate_does_not_claim_runtime_integration
    result=ACAT::SatelliteContracts.validate(doc)
    candidate=doc["satellites"].find { |x| x["id"]=="exa.research" }
    assert_equal "candidate_unverified_in_runtime", candidate["status"]
    assert_includes result["ids"], "exa.research"
  end
end
