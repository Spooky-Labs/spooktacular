# Offline checks for the Markdown and static site. Run from the repository root.
require "yaml"
require "json"
require "date"
require "open3"
require "rexml/document"

DOWNLOADS = JSON.parse(File.read("website/scripts/downloads.json"))
SITE = "https://#{File.read("website/static/CNAME").strip}/"
Dir["Documentation/Assets/**/*.svg", ".github/art/*.svg"].each do |file|
  document = REXML::Document.new(File.read(file))
  abort "Invalid SVG #{file}" unless document.root&.name == "svg"
end

def check_link(source, link)
  target, anchor = link.split("#", 2)
  if target.start_with?(SITE)
    # Website CI checks prerendered page routes and fragments in the built site.
    return if target.end_with?("/")
    resource = target.delete_prefix(SITE)
    target = DOWNLOADS.fetch(resource) { "website/static/#{resource}" }
  elsif target.match?(%r{\A[a-z]+:}i)
    return
  elsif target.empty?
    target = source
  else
    target = File.join(File.dirname(source), target)
  end
  return if File.directory?(target) && anchor.to_s.empty?
  abort "#{source} links to missing #{link}" unless File.file?(target)
  return if anchor.to_s.empty?

  document = File.read(target)
  return if document.include?(%Q(id="#{anchor}"))
  return if document.lines.grep(/^#+ /).any? { |line| line.sub(/^#+ /, "").strip.downcase.delete(",").tr(" ", "-") == anchor }
  abort "#{source} links to missing fragment #{link}"
end

# Form introductions render outside GitHub's repository file viewer.
art = "https://raw.githubusercontent.com/Spooky-Labs/spooktacular/main/.github/art/"
forms = Dir[".github/{ISSUE,DISCUSSION}_TEMPLATE/*.yml"]
guides = Dir["*.md", "*/README.md", "Documentation/**/*.md", ".github/*.md"].uniq
(guides + forms).each do |file|
  File.read(file).scan(/\]\(([^)\s]+)\)/).flatten.each do |url|
    if url.start_with?(art)
      check_link("README.md", ".github/art/" + url.delete_prefix(art))
    elsif url.start_with?("https://github.com/Spooky-Labs/spooktacular/issues/new?template=")
      check_link("README.md", ".github/ISSUE_TEMPLATE/" + url.split("=").last)
    else
      check_link(file, url)
    end
  end
end

# Parse the published shell examples without running them or contacting a guest.
Dir["Documentation/**/*.md", "examples/README.md"].each do |file|
  File.read(file).scan(/^```(?:sh|shell|bash)\n(.*?)^```$/m).each_with_index do |(script), index|
    error, result = Open3.capture2e("/bin/bash", "-n", stdin_data: script)
    abort "#{file} shell example #{index + 1}: #{error}" unless result.success?
  end
end

# Keep the task index in sync with the CLI-generated reference.
readme = File.read("README.md")
commands = File.readlines(DOWNLOADS.fetch("commands.md"), chomp: true).grep(/^## spook /)
commands.each do |heading|
  anchor = heading.delete_prefix("## ").tr(" ", "-")
  abort "README command index missing #{heading}" unless readme.include?("](#{DOWNLOADS.fetch("commands.md")}##{anchor})")
end
readme.scan(/<img src="(Documentation\/Assets\/[^"]+)"/).flatten.each { |path| check_link("README.md", path) }

Dir[".github/**/*.yml", "CITATION.cff"].each do |file|
  YAML.safe_load(File.read(file), permitted_classes: [Date], filename: file)
end
puts "Local links, shell examples, page resources and repository YAML passed."
