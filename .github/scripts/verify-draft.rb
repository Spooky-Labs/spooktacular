# Compare the complete GitHub draft with the exact files verified by the publisher.
require "digest"
require "json"

def verify_draft(release, tag, paths)
  raise ArgumentError, "Expected a draft for #{tag}" unless release.fetch("draft") == true && release.fetch("tag_name") == tag
  assets = release.fetch("assets")
  raise ArgumentError, "Unexpected draft contents" unless !paths.empty? && assets.map { |asset| asset.fetch("name") }.sort == paths.sort
  assets.each do |asset|
    path = asset.fetch("name")
    expected = "sha256:#{Digest::SHA256.file(path).hexdigest}"
    raise ArgumentError, "Upload incomplete or digest mismatch for #{path}" unless asset.fetch("state") == "uploaded" && asset.fetch("digest") == expected
  end
  Integer(release.fetch("id"))
end

if $PROGRAM_NAME == __FILE__
  begin
    puts verify_draft(JSON.parse($stdin.read), ENV.fetch("GITHUB_REF_NAME"), ARGV)
  rescue ArgumentError, KeyError => error
    abort error.message
  end
end
