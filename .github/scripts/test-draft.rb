require "tmpdir"
require_relative "verify-draft"

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    File.write("download", "verified")
    asset = { "name" => "download", "digest" => "sha256:#{Digest::SHA256.file("download").hexdigest}", "state" => "uploaded" }
    release = { "tag_name" => "v1.0.0", "draft" => true, "assets" => [asset], "id" => 42 }
    check = ->(draft) { verify_draft(draft, "v1.0.0", ["download"]) }
    abort "Expected the verified draft ID" unless check.call(release) == 42

    [
      { "draft" => false }, { "tag_name" => "v2.0.0" }, { "assets" => [] },
      { "assets" => [asset, asset] }, { "assets" => [asset.merge("state" => "new")] },
      { "assets" => [asset.merge("digest" => "sha256:#{'0' * 64}")] }
    ].each do |changes|
      begin
        check.call(release.merge(changes))
      rescue ArgumentError
        next
      end
      abort "Invalid draft accepted"
    end
  end
end
puts "Draft verification passed."

version = File.read(File.expand_path("../../Sources/Shared/Protocol.swift", __dir__))[/^let spookVersion = "([^"]+)"/, 1]
source = File.read(ReleaseNotes::SOURCE)
ci = ReleaseNotes.render(version)
local = ReleaseNotes.render(version, local: true)
abort "Local draft lost testing guidance" unless local.include?("### Testing focus areas") && local.include?("### Install on a clean Mac")
abort "Local draft includes CI verification" if local.include?("### Verify a CI-built download")
ReleaseNotes.verify!(ci.gsub("\n", "\r\n") + "\r\n\r\n## What's Changed", version)
ReleaseNotes.verify!(local, version, local: true)
[
  -> { ReleaseNotes.render("invalid") },
  -> { ReleaseNotes.render(version, source: source.sub("### Known issues", "### Missing")) },
  -> { ReleaseNotes.render(version, source: source.sub("Expected result", "Unknown")) },
  -> { ReleaseNotes.render(version, source: source.sub("issues/new?template=bug.yml", "issues")) },
  -> { ReleaseNotes.verify!(ci.sub("### Testing focus areas", ""), version) },
  -> { ReleaseNotes.verify!(ci, version, local: true) }
].each do |invalid|
  begin
    invalid.call
  rescue ArgumentError
    next
  end
  abort "Accepted invalid release guidance"
end
puts "Release guidance checks passed."
