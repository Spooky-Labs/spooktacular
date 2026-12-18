# Offline checks for the Markdown and static site. Run from the repository root.
require "yaml"
require "date"
require "rexml/document"

Dir["docs/**/*.svg"].each do |file|
  document = REXML::Document.new(File.read(file))
  abort "Invalid SVG #{file}" unless document.root&.name == "svg"
end

def check_link(source, link)
  site = "https://#{File.read("docs/CNAME").strip}/"
  target, anchor = link.split("#", 2)
  if target.start_with?(site)
    # Website CI checks prerendered page routes and fragments in the built site.
    return if target.end_with?("/")
    target = "docs/" + target.delete_prefix(site)
  elsif target.match?(%r{\A[a-z]+:}i)
    return
  elsif target.empty?
    target = source
  else
    target = File.join(File.dirname(source), target)
  end
  target = File.join(target, "index.html") if File.directory?(target)
  abort "#{source} links to missing #{link}" unless File.file?(target)
  return if anchor.to_s.empty?

  document = File.read(target)
  return if document.include?(%Q(id="#{anchor}"))
  return if document.lines.grep(/^#+ /).any? { |line| line.sub(/^#+ /, "").strip.downcase.tr(" ", "-") == anchor }
  abort "#{source} links to missing fragment #{link}"
end

Dir["*.md", "docs/openssf.md", "docs/silver.md", "docs/swift-concurrency.md"].each do |file|
  File.read(file).scan(/\]\(([^)\s]+)\)/).flatten.each { |url| check_link(file, url) }
end

# Keep the task index in sync with the CLI-generated reference.
readme = File.read("README.md")
commands = File.readlines("docs/commands.md", chomp: true).grep(/^## spook /)
commands.each do |heading|
  anchor = heading.delete_prefix("## ").tr(" ", "-")
  abort "README command index missing #{heading}" unless readme.include?("](docs/commands.md##{anchor})")
end
readme.scan(/<img src="(docs\/assets\/[^"]+)"/).flatten.each { |path| check_link("README.md", path) }

Dir["docs/**/*.css"].each do |file|
  File.read(file).scan(/url\(["']?([^"')]+)["']?\)/).flatten.each { |url| check_link(file, url) }
end

Dir[".github/**/*.yml", "CITATION.cff"].each do |file|
  YAML.safe_load(File.read(file), permitted_classes: [Date], filename: file)
end
puts "Local links, page resources and repository YAML passed."
