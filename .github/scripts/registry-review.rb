# frozen_string_literal: true

require "json"
require "open3"
require "set"

# Emit counts only. A package awaiting review may contain unpublished metadata.
known = File.readlines("published").filter_map { |line| line.split.first }.to_set
signatures = Set.new
indexes = []
recipes = other = 0
File.foreach("versions", chomp: true) do |digest|
  abort "Invalid digest" unless digest.match?(/\Asha256:[a-f0-9]{64}\z/)
  raw, status = Open3.capture2("docker", "buildx", "imagetools", "inspect", "--raw",
                              "ghcr.io/spooky-labs/spooktacular@#{digest}", err: File::NULL)
  abort "Could not inspect registry manifest" unless status.success?
  manifest = JSON.parse(raw)
  layers = manifest.fetch("layers", [])
  if layers.size == 1 && layers.first.fetch("mediaType") == "application/vnd.spooktacular.environment.v1+json" &&
     known.include?(layers.first.fetch("digest").delete_prefix("sha256:"))
    recipes += 1
  elsif !layers.empty? && layers.all? { |layer| layer.fetch("mediaType").match?(/sigstore|simplesigning/) }
    signatures << digest
  elsif manifest["mediaType"] == "application/vnd.oci.image.index.v1+json" && !manifest.fetch("manifests", []).empty?
    indexes << manifest.fetch("manifests").map { |item| item.fetch("digest") }.to_set
  else
    other += 1
  end
end
other += indexes.count { |refs| !refs.subset?(signatures) }
puts "#{indexes.size} signature indexes"
puts "#{recipes} published recipe layers, #{signatures.size} signature manifests, #{other} unclassified"
abort "Review registry contents" unless recipes.positive? && other.zero?
