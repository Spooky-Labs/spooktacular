# Generate the Pages index from the supported release and maintained Markdown.
version = File.read("Sources/Shared/Protocol.swift")[/let spookVersion = "(\d+\.\d+\.\d+)"/, 1] or abort "Missing release version"
base = "https://raw.githubusercontent.com/Spooky-Labs/spooktacular/v#{version}"
site = "https://#{File.read("docs/CNAME").strip}"
entries = {
  "Install and upgrade" => "docs/homebrew.md",
  "Command reference" => "docs/commands.md",
  "Guest accounts, SSH and authentication" => "Documentation/SpookCore.docc/GuestAccess.md",
  "Provisioning and recipe examples" => "Environments/README.md",
  "Troubleshooting" => "SUPPORT.md",
  "Independent APFS and EBS storage" => "docs/ec2-storage.md",
  "EC2 Mac checks" => "docs/ec2-retest.md",
  "Reporting vulnerabilities privately" => "SECURITY.md"
}
text = <<~TEXT
  # Spooktacular

  > Run macOS VMs on Apple Silicon. These references describe spook v#{version} on macOS 27 or later.

  Use at most two active macOS guests. Use --user-data for a trusted first-boot script or --offline-keys with --ssh-key for a public key on a fresh macOS disk. Verify SSH access before remote commands.
  Recipes execute shell code in the guest. Review inherited steps and protect credentials.
  Request a graceful shutdown before removal. Forced stops can lose data.
  Get permission before deleting machines, volumes, snapshots or templates.

  ## Documentation

  - [Host control and guest provisioning](#{site}/docs/documentation/spooktacular/architecture/)
TEXT
entries.each do |title, path|
  abort "Missing #{path}" unless File.file?(path)
  text << "- [#{title}](#{base}/#{path})\n"
end
text << "- [Deploy on AWS EC2 Mac](#{site}/docs/documentation/spooktacular/aws/)\n"
text << "- [Benchmark on AWS](#{site}/docs/documentation/spooktacular/benchmarking/)\n"
schema = "schemas/environment-v1.schema.json"
abort "Missing recipe schema" unless File.file?("docs/#{schema}")
text << "- [Environment schema v1](#{site}/#{schema})\n"
path = "docs/llms.txt"
if ARGV.include?("--check")
  abort "Run ruby #{$PROGRAM_NAME} and commit #{path}" unless File.read(path) == text
else
  File.write(path, text)
end
