# frozen_string_literal: true

require "json"
require "fileutils"
require "open3"
require "tmpdir"

cli = File.expand_path(ARGV.fetch(0))
root = File.expand_path("..", __dir__)
Dir.mktmpdir("spook-recipes") do |dir|
  %w[github-runner gitlab-runner openclaw].each do |name|
    source = File.join(root, "Environments", "#{name}.json")
    output = File.join(dir, "#{name}.json")
    system(cli, "environment", "build", source, "--output", output, exception: true)
    resolved = JSON.parse(File.read(output))
    abort "Invalid flattened recipe" unless resolved["name"] == name && !resolved.key?("from")
    (resolved.fetch("install") + resolved.fetch("check")).each do |script|
      _, errors, status = Open3.capture3("/bin/sh", "-n", stdin_data: script)
      abort errors unless status.success?
    end
    if ARGV[1] == "--export"
      FileUtils.copy_file(output, File.join(ARGV.fetch(2), "#{name}.json"))
    end
  end
end
