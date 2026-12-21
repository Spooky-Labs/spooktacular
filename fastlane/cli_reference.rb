# frozen_string_literal: true

# Run against the actual product so parsing, packaging and installed help agree.
require "json"
require "open3"

root = File.expand_path("..", __dir__)
bin = ARGV.fetch(0)
run_cli = lambda do |*args|
  text, errors, result = Open3.capture3(bin, *args)
  abort "#{args.join(' ')} failed\n#{errors}" unless result.success? && !text.empty?
  text.strip
end
tree = JSON.parse(run_cli.call("--experimental-dump-help")).fetch("command")
reference = +"# Spook command reference\n\n"
reference << "Generated from the CLI. See [the manual](../../Installer/Resources/spook.1) for examples and safety notes.\n\n"
reference << "## Global options\n\n```text\n"
reference << run_cli.call("--help").split("OPTIONS:\n", 2).last.split("\n\n").first
reference << "\n```\n"
manual = File.readlines("#{root}/Installer/Resources/spook.1").grep(/^\.It Cm /).map(&:split)
visit = lambda do |node, path|
  path = path + [node.fetch("commandName")]
  children = node.fetch("subcommands", [])
  if children.empty?
    unless manual.any? { |entry| entry.drop(2).first(path.size) == path }
      abort "Missing man page entry for spook #{path.join(' ')}"
    end
    text = run_cli.call(*path, "--help").split("\nGLOBAL OPTIONS:").first.strip
    abort "Missing usage for #{path.join(' ')}" unless text.include?("USAGE: spook #{path.join(' ')}")
    reference << "\n## spook #{path.join(' ')}\n\n```text\n#{text}\n```\n"
  end
  children.each { |child| visit.call(child, path) if child.fetch("shouldDisplay", true) }
end
tree.fetch("subcommands").each { |cmd| visit.call(cmd, []) unless cmd["commandName"] == "help" }
%w[bash zsh fish].each do |shell|
  script = run_cli.call("--generate-completion-script", shell)
  abort "Missing #{shell} completions" unless script.include?("spook") && script.include?("create")
  next if shell == "fish" && ENV.fetch("PATH").split(":").none? { |dir| File.executable?("#{dir}/fish") }

  _, errors, result = Open3.capture3(shell, "-n", stdin_data: script)
  abort errors unless result.success?
end

pins = lambda do |path|
  values = JSON.parse(File.read(path)).fetch("pins")
  values.each { |pkg| pkg["location"] = pkg.fetch("location").delete_suffix(".git") }
  values.sort_by { |pkg| pkg["identity"] }
end
packages = pins.call("#{root}/Package.resolved")
workspace = "#{root}/spooktacular.xcodeproj/project.xcworkspace/xcshareddata/swiftpm"
abort "Xcode and SwiftPM dependencies differ" unless pins.call("#{workspace}/Package.resolved") == packages
target = "#{root}/Documentation/Reference/GeneratedCommands.md"
licenses = "#{root}/Installer/Resources/ThirdPartyNotices.txt"
if ARGV[1] == "--write"
  groups = Hash.new { |hash, text| hash[text] = [] }
  packages.each do |pkg|
    dir = Dir["#{root}/.build/checkouts/*"].find { |d| File.basename(d).downcase == pkg["identity"] }
    abort "Run swift package resolve before generating notices" unless dir
    notices = Dir["#{dir}/{LICENSE*,NOTICE*,LICENSES/*}"].select { |p| File.file?(p) }.sort
    abort "No license for #{dir}" if notices.empty?
    notices.each do |file|
      groups[File.read(file).lines.map(&:rstrip).join("\n").strip] << pkg.fetch("location")
    end
  end
  File.write(licenses, groups.map { |text, sources| "#{sources.join("\n")}\n\n#{text}\n" }.join("\n---\n\n"))
  File.write(target, reference)
end
abort "Regenerate Documentation/Reference/GeneratedCommands.md with ruby fastlane/cli_reference.rb PATH_TO_SPOOK --write" unless File.read(target) == reference
packages.each { |pkg| abort "Missing notices for #{pkg['identity']}" unless File.read(licenses).include?(pkg["location"]) }
puts "Verified command reference, dependencies and shell completions."
