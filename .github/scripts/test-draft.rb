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
