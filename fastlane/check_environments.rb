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
    steps = resolved.fetch("install")
    probes = steps.select { |step| step.start_with?("curl -q --head ") }
    abort "Missing guest HTTPS check" unless probes.length == (name == "openclaw" ? 2 : 1)
    probes.each do |probe|
      abort "Late guest HTTPS check" unless steps.index(probe) < steps.index { |s| s.include?("mktemp") }
      abort "Unbounded or insecure probe" unless probe.include?("--max-time 25") && probe.include?("--proto-redir '=https'")
      # Simulate a timeout inside the guest. Do not contact the network in CI.
      _, error, result = Open3.capture3("/bin/sh", "-se", stdin_data: "curl() { return 28; }\n#{probe}\nexit 0\n")
      endpoint = probe[%r{https://([^/]+)/}, 1]
      abort "Guest timeout went unnoticed" if result.success? || !endpoint ||
                                               !error.include?("Guest HTTPS check failed for #{endpoint}.") ||
                                               error.include?("MTU")
    end
    if ARGV[1] == "--export"
      FileUtils.copy_file(output, File.join(ARGV.fetch(2), "#{name}.json"))
    end
  end
end
