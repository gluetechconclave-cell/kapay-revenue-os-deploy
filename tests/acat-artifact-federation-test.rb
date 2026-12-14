# frozen_string_literal: true
require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../scripts/acat-artifact-federation"

class ACATArtifactFederationTest < Minitest::Test
  SHA_A = "a" * 40
  SHA_B = "b" * 40

  def with_tree(files)
    Dir.mktmpdir do |dir|
      files.each do |path, content|
        full = File.join(dir, path)
        FileUtils.mkdir_p(File.dirname(full))
        File.binwrite(full, content)
      end
      yield dir
    end
  end

  def manifest(files = nil, commit: SHA_A, label: "q-lean", **file_entries)
    files = file_entries if files.nil? || !file_entries.empty?
    with_tree(files) do |root|
      ACAT::ArtifactFederation.build_manifest(root: root, source_commit: commit, artifact_label: label)
    end
  end

  def test_manifest_is_sorted_and_deterministic
    a = manifest("z.txt" => "z", "nested/a.txt" => "a")
    b = manifest("nested/a.txt" => "a", "z.txt" => "z")
    assert_equal a, b
    assert_equal ["nested/a.txt", "z.txt"], a["files"].map { |f| f["path"] }
  end

  def test_file_digest_and_size_are_recorded
    m = manifest("index.html" => "abc")
    assert_equal 3, m["files"][0]["size_bytes"]
    assert_equal Digest::SHA256.hexdigest("abc"), m["files"][0]["sha256"]
  end

  def test_manifest_digest_verifies
    m = manifest("index.html" => "abc")
    assert ACAT::ArtifactFederation.validate_manifest(m)
  end

  def test_tampered_manifest_is_rejected
    m = manifest("index.html" => "abc")
    m["files"][0]["size_bytes"] = 999
    assert_raises(ArgumentError) { ACAT::ArtifactFederation.validate_manifest(m) }
  end

  def test_duplicate_paths_are_rejected
    m = manifest("index.html" => "abc")
    m["files"] << m["files"][0]
    m["file_count"] += 1
    unsigned = m.reject { |k, _| k == "manifest_sha256" }
    m["manifest_sha256"] = Digest::SHA256.hexdigest(ACAT::ArtifactFederation.canonical_json(unsigned))
    assert_raises(ArgumentError) { ACAT::ArtifactFederation.validate_manifest(m) }
  end

  def test_unsafe_paths_are_rejected
    m = manifest("index.html" => "abc")
    m["files"][0]["path"] = "../escape"
    unsigned = m.reject { |k, _| k == "manifest_sha256" }
    m["manifest_sha256"] = Digest::SHA256.hexdigest(ACAT::ArtifactFederation.canonical_json(unsigned))
    assert_raises(ArgumentError) { ACAT::ArtifactFederation.validate_manifest(m) }
  end

  def test_symlink_is_rejected
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "real.txt"), "safe")
      File.symlink(File.join(dir, "real.txt"), File.join(dir, "link.txt"))
      assert_raises(ArgumentError) { ACAT::ArtifactFederation.build_manifest(root: dir, source_commit: SHA_A) }
    end
  end

  def test_invalid_commit_is_rejected
    with_tree("index.html" => "abc") do |root|
      assert_raises(ArgumentError) { ACAT::ArtifactFederation.build_manifest(root: root, source_commit: "main") }
    end
  end

  def test_q_branches_with_identical_outputs_are_release_eligible
    a = manifest("index.html" => "same", label: "q-lean")
    b = manifest("index.html" => "same", label: "q-integrity")
    c = manifest("index.html" => "same", label: "q-resilient")
    result = ACAT::ArtifactFederation.compare_manifests("lean" => a, "integrity" => b, "resilient" => c)
    assert_equal "identical", result["status"]
    assert_equal true, result["release_eligible"]
  end

  def test_artifact_label_does_not_change_content_identity
    a = manifest({ "index.html" => "same" }, label: "q-lean")
    b = manifest({ "index.html" => "same" }, label: "q-integrity")
    assert_equal a["manifest_sha256"], b["manifest_sha256"]
  end

  def test_q_branch_drift_blocks_release
    a = manifest("index.html" => "same", label: "q-lean")
    b = manifest("index.html" => "changed", label: "q-integrity")
    result = ACAT::ArtifactFederation.compare_manifests("lean" => a, "integrity" => b)
    assert_equal "drift_detected", result["status"]
    assert_equal false, result["release_eligible"]
    assert_equal ["index.html"], result["differences"].map { |d| d["path"] }
  end

  def test_commit_identity_is_part_of_manifest
    a = manifest("index.html" => "same", commit: SHA_A)
    b = manifest("index.html" => "same", commit: SHA_B)
    result = ACAT::ArtifactFederation.compare_manifests("a" => a, "b" => b)
    assert_equal "drift_detected", result["status"]
  end

  def test_empty_manifest_is_valid_and_reproducible
    m = manifest({})
    assert_equal 0, m["file_count"]
    assert ACAT::ArtifactFederation.validate_manifest(m)
  end

  def test_safety_flags_are_false
    a = manifest("index.html" => "same")
    result = ACAT::ArtifactFederation.compare_manifests("a" => a, "b" => a)
    result["safety"].each_value { |v| assert_equal false, v }
  end
end
