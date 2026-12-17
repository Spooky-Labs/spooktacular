# frozen_string_literal: true

require "cgi"
require "fileutils"
require "json"
require "open3"
require "tmpdir"

ROOT = File.expand_path("..", __dir__)
WEBSITE = ARGV.include?("--website")
OUTPUT = File.join(ROOT, "build", WEBSITE ? "WebsiteDocumentation" : "Documentation")
CATALOG = File.join(ROOT, "Documentation", "SpookCore.docc")

# Swift can emit memberwise, default and Codable initializers even when
# --skip-synthesized-members is set. They either lack a source location
# or share their type's location. Keep all explicitly authored initializers.
def extract_graphs(destination)
  output, result = Open3.capture2e("swift", "package", "dump-symbol-graph",
                                  "--minimum-access-level", "internal",
                                  "--skip-inherited-docs", "--skip-synthesized-members")
  puts output.lines.last(5)
  abort output unless result.success?
  location = output[/Files written to (.+)$/, 1]
  abort "SwiftPM did not report the symbol graph directory" unless location
  counts = Hash.new(0)
  missing = []
  files = Dir.glob(File.join(location.strip, "SpookCore{,@*}.symbols.json"))
  abort "Missing SpookCore symbol graph" unless files.any? { |p| File.basename(p) == "SpookCore.symbols.json" }
  files.each do |path|
    graph = JSON.parse(File.read(path))
    symbols = graph.fetch("symbols")
    types = symbols.select { |s| %w[swift.class swift.struct swift.enum swift.actor].include?(s.dig("kind", "identifier")) }
    implicit = symbols.select do |s|
      s.dig("kind", "identifier") == "swift.init" &&
        (!s["location"] || types.any? { |type| type["location"] == s["location"] })
    end
    ids = implicit.to_h { |s| [s.dig("identifier", "precise"), true] }
    graph["symbols"] = symbols - implicit
    graph["relationships"].reject! { |r| ids[r["source"]] || ids[r["target"]] }
    graph["symbols"].each do |s|
      kind = s.dig("kind", "identifier")
      counts[kind] += 1
      lines = s.dig("docComment", "lines") || []
      next if lines.any? { |line| !line["text"].strip.empty? }

      missing << "#{s['pathComponents'].join('.')} (#{kind})"
    end
    File.write(File.join(destination, File.basename(path)), JSON.generate(graph))
  end
  abort "Missing Swift documentation:\n#{missing.sort.join("\n")}" unless missing.empty?
  abort "Missing method data in SpookCore" if counts["swift.method"].zero?
  puts "Documented #{counts.values.sum} declarations, including #{counts['swift.method'] + counts['swift.type.method']} methods, #{counts['swift.func']} functions and #{counts['swift.init']} initializers."
  counts.sort.to_h
end

# Reuse the CLI reference verified against executable help by cli_reference.rb.
# Only the staging copy receives the generated content.
def prepare_catalog(work)
  catalog = File.join(work, "SpookCore.docc")
  FileUtils.cp_r(CATALOG, catalog)
  reference = File.read("docs/commands.md")
  options = reference.index("## Global options") or abort "Missing CLI options"
  commands = reference.scan(/^## spook .+$/)
  abort "Missing command reference" if commands.empty?
  File.open(File.join(catalog, "Commands.md"), "a") { |f| f.write("\n" + reference[options..].gsub(/^## /, "### ")) }
  %w[banner.png terminal.svg].each { |f| FileUtils.cp("docs/assets/#{f}", File.join(catalog, "Resources")) }
  puts "Included #{commands.size} CLI commands."
  catalog
end

def landing_page(directory, relative_url)
  FileUtils.mkdir_p(directory)
  File.write(File.join(directory, "index.html"), <<~HTML)
    <!doctype html>
    <html lang="en"><head><meta charset="utf-8"><title>Spooktacular documentation</title>
    <meta http-equiv="refresh" content="0;url=#{relative_url}"></head>
    <body><a href="#{relative_url}">Open Spooktacular documentation</a></body></html>
  HTML
end

def check_site(site)
  pages = Dir.glob(File.join(site, "data", "**", "*.json"))
  pages.each do |file|
    page = JSON.parse(File.read(file))
    route = file.delete_prefix(File.join(site, "data", "")).delete_suffix(".json")
    abort "Missing static route #{route}" unless File.file?(File.join(site, route, "index.html"))
    next unless page["kind"] == "symbol"

    abort "Empty symbol summary at #{route}" if Array(page["abstract"]).empty?
  end
  puts "Verified #{pages.length} DocC pages."
end

Dir.chdir(ROOT) do
  FileUtils.mkdir_p(OUTPUT)
  Dir.mktmpdir("spook-docs-", OUTPUT) do |work|
    graphs = FileUtils.mkdir_p(File.join(work, "symbols")).first
    counts = extract_graphs(graphs)
    catalog = prepare_catalog(work)
    archive = File.join(work, "Spooktacular.doccarchive")
    site = File.join(work, "site")
    base = ENV.fetch("DOCC_BASE_PATH", "").strip
    options = ["--no-transform-for-static-hosting", "--output-dir", archive]
    if WEBSITE
      abort "Expected a website mount point ending in /docs" unless base.end_with?("/docs")
      copyright = File.read("LICENSE").lines.find { |line| line.start_with?("Copyright") }
      abort "Missing LICENSE copyright" unless copyright
      %w[header footer].each do |part|
        template = File.read("website/scripts/docc-#{part}.html").gsub("%BASE%", base.delete_suffix("/docs"))
        template.gsub!("%COPYRIGHT%") { CGI.escapeHTML(copyright.strip.sub("Copyright (c)", "©")) }
        File.write(File.join(catalog, "#{part}.html"), template)
      end
      # A later process-archive transform replaces the header with DocC's default.
      options = ["--experimental-enable-custom-templates", "--transform-for-static-hosting",
                 "--hosting-base-path", base, "--output-dir", site]
    end
    system("xcrun", "docc", "convert", catalog, "--additional-symbol-graph-dir", graphs,
           "--fallback-display-name", "Spooktacular", "--fallback-bundle-identifier", "com.spooktacular.docs",
           "--warnings-as-errors", "--analyze", "--emit-lmdb-index", *options, exception: true)
    unless WEBSITE
      args = ["xcrun", "docc", "process-archive", "transform-for-static-hosting", archive, "--output-path", site]
      args += ["--hosting-base-path", base] unless base.empty?
      system(*args, exception: true)
    end
    FileUtils.touch(File.join(site, ".nojekyll"))
    %w[documentation/spookcore documentation/spooktacular/commands tutorials/spooktacular
       tutorials/spooktacular/firstsession].each do |page|
      abort "Missing static page #{page}" unless File.file?(File.join(site, page, "index.html"))
    end
    landing_page(site, "documentation/spookcore/")
    # The tutorial hierarchy includes a chapter breadcrumb, but the chapter
    # itself lives on the tutorial overview rather than a separate DocC page.
    chapter = File.join(site, "tutorials/spooktacular/from-the-host-to-the-guest")
    landing_page(chapter, "../") unless File.exist?(File.join(chapter, "index.html"))
    check_site(site)
    products = WEBSITE ? [site] : [archive, site]
    products.each do |product|
      target = File.join(OUTPUT, File.basename(product))
      FileUtils.rm_rf(target)
      FileUtils.mv(product, target)
    end
    File.write(File.join(OUTPUT, "coverage.json"), JSON.pretty_generate(counts) + "\n")
    puts "Documentation ready in #{OUTPUT}"
  end
end
