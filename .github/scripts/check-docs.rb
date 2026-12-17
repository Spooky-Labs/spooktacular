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

page = File.read("docs/index.html")
page.scan(/(?:href|src)="([^"]+)"/).flatten.each { |url| check_link("docs/index.html", url) }
Dir["docs/**/*.css"].each do |file|
  File.read(file).scan(/url\(["']?([^"')]+)["']?\)/).flatten.each { |url| check_link(file, url) }
end

Dir[".github/**/*.yml", "CITATION.cff"].each do |file|
  YAML.safe_load(File.read(file), permitted_classes: [Date], filename: file)
end
puts "Local links, page resources and repository YAML passed."
