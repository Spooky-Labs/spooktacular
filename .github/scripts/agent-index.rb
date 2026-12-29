# Generate the Pages index from the supported release and maintained Markdown.
require "json"
downloads = JSON.parse(File.read("website/scripts/downloads.json"))
version = File.read("Sources/Shared/Protocol.swift")[/let spookVersion = "(\d+\.\d+\.\d+)"/, 1] or abort "Missing release version"
base = "https://raw.githubusercontent.com/Spooky-Labs/spooktacular/v#{version}"
site = "https://#{File.read("website/static/CNAME").strip}"
entries = {
  "Install and upgrade" => downloads.fetch("homebrew.md"),
  "Command reference" => downloads.fetch("commands.md"),
  "Runner setup scripts" => "examples/README.md",
  "Troubleshooting" => "SUPPORT.md",
  "Independent APFS and EBS storage" => downloads.fetch("ec2-storage.md"),
  "EC2 Mac checks" => downloads.fetch("ec2-retest.md"),
  "Reporting vulnerabilities privately" => "SECURITY.md"
}
text = <<~TEXT
  # Spooktacular

  > Run macOS and ARM64 Linux VMs on Apple Silicon. The tagged references below describe spook v#{version} on macOS 27 or later. Check the installed version before choosing a workflow.

  Use at most two active macOS guests. Use --user-data for a trusted first-boot script or --offline-keys with --ssh-key for a public key on a fresh macOS disk. Use your own client and verify the guest fingerprint for remote access.
  User data runs as root in the guest. Review scripts and keep credentials separate.
  Request a graceful shutdown before removal. Forced stops can lose data.
  Get permission before deleting machines, volumes, snapshots or templates.

  ## Tagged documentation

TEXT
entries.each do |title, path|
  abort "Missing #{path}" unless File.file?(path)
  text << "- [#{title}](#{base}/#{path})\n"
end
text << "\n## Current guides\n\n"
text << "The development branch may include unreleased behavior. Check the release tag for compatibility.\n\n"
text << "- [CLI, Desktop and Server downloads](#{site}/downloads/)\n"
text << "- [Latest stable CLI package](https://github.com/Spooky-Labs/spooktacular/releases/latest)\n"
text << "- [Guest accounts and access](#{site}/docs/documentation/spooktacular/guestaccess/)\n"
text << "- [Guest access migration](#{site}/docs/documentation/spooktacular/migration/)\n"
text << "- [Host control and guest provisioning](#{site}/docs/documentation/spooktacular/architecture/)\n"
text << "- [Deploy on AWS EC2 Mac](#{site}/docs/documentation/spooktacular/aws/)\n"
text << "- [EC2 Mac test checklist](#{site}/docs/documentation/spooktacular/ec2-retest/)\n"
text << "- [Test EBS recovery](#{site}/docs/documentation/spooktacular/ec2-storage/)\n"
text << "- [Benchmark on AWS](#{site}/docs/documentation/spooktacular/benchmarking/)\n"
text << "- [Share VM templates through OCI](#{site}/docs/documentation/spooktacular/registry/)\n"
text << "- [Set up Server](#{site}/docs/documentation/spooktacular/server/)\n"
text << "- [Use Desktop](#{site}/docs/documentation/spooktacular/desktop/)\n"
text << "- [Launch templates](#{site}/docs/documentation/spooktacular/launchtemplates/)\n"
path = "website/static/llms.txt"
if ARGV.include?("--check")
  abort "Run ruby #{$PROGRAM_NAME} and commit #{path}" unless File.read(path) == text
else
  File.write(path, text)
end
