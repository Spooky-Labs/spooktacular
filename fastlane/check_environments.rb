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
    probes = steps.select { |step| step.include?("curl -q --head ") }
    abort "Missing guest HTTPS check" unless probes.length == (name == "openclaw" ? 2 : 1)
    probes.each do |probe|
      abort "Late guest HTTPS check" unless steps.index(probe) < steps.index { |s| s.include?("mktemp") }
      abort "Unbounded or insecure probe" unless probe.include?("--max-time 25") && probe.include?("--proto-redir '=https'")
      # Simulate the guest under sh -e. No network, downloads or real sleeps.
      endpoint = probe[%r{https://([^/]+)/}, 1] or abort "Missing HTTPS endpoint"
      {
        "dns" => ["000:6", "200:0"], "timeout" => ["000:28"] * 4,
        "refused" => ["000:7", "200:0"], "busy" => ["503:22", "429:22", "200:0"],
        "tls" => ["000:60"], "forbidden" => ["403:22"], "redirect" => ["302:0"]
      }.each do |scenario, attempts|
        script = <<~SH
          curl() { echo try >&2; read -r reply; echo "\${reply%:*}"; return "\${reply#*:}"; }
          sleep() { echo "delay $1" >&2; }
          #{probe}
          exit 0
        SH
        _, error, result = Open3.capture3("/bin/sh", "-ec", script, stdin_data: attempts.join("\n") + "\n")
        success = attempts.last == "200:0"
        abort "Unexpected #{scenario} preflight for #{endpoint}" unless result.success? == success &&
          error.lines.count("try\n") == attempts.size &&
          error.scan(/^delay (\d+)$/).flatten == %w[1 2 4].take(attempts.size - 1) &&
          (success || error.include?("Guest HTTPS check failed for #{endpoint}."))
      end
    end
    if ARGV[1] == "--export"
      FileUtils.copy_file(output, File.join(ARGV.fetch(2), "#{name}.json"))
    end
  end
end
