# Shared by the Fastlane lanes and the GitHub draft verifier. Standard library only.
module ReleaseNotes
  ROOT = File.expand_path("..", __dir__)
  SOURCE = File.join(ROOT, "fastlane/notes.md")
  HEADINGS = ["What’s new", "Setup and prerequisites", "Testing focus areas", "Known issues",
              "How to report feedback", "Verify a CI-built download", "Install on a clean Mac"].freeze

  def self.render(version, local: false, source: File.read(SOURCE))
    text = source.gsub("\r\n", "\n").strip
    title, *sections = text.split(/^### /)
    raise ArgumentError, "Release heading must match #{version}" unless title.start_with?("## Spooktacular #{version} for Apple Silicon\n")
    names = sections.map { |section| section.lines.first&.strip }
    raise ArgumentError, "Expected these release sections in order: #{HEADINGS.join(', ')}" unless names == HEADINGS
    content = sections.to_h { |section| [section.lines.first.strip, section.lines.drop(1).join.strip] }
    content.each do |name, body|
      raise ArgumentError, "Complete #{name}" if body.empty? || body.match?(/\b(?:TODO|TBD|FIXME)\b/)
    end
    focus = content.fetch("Testing focus areas")
    rows = focus.lines.take_while { |line| line.start_with?("|") }
    unless rows[0]&.strip == "| Scenario | Try this | Expected result |" &&
           rows[1]&.match?(/\A\|(?: *-{3,} *\|){3}\s*\z/) && rows.size >= 3 &&
           rows.drop(2).all? { |row| row.match?(/\A\|(?:[^|\n]*[^\s|][^|\n]*\|){3}\s*\z/) }
      raise ArgumentError, "Add a three-column test table with a scenario, action and expected result"
    end
    %w[issues/new?template=bug.yml security/advisories/new].each do |url|
      raise ArgumentError, "Missing feedback link #{url}" unless content.fetch("How to report feedback").include?("(https://github.com/Spooky-Labs/spooktacular/#{url})")
    end
    return text unless local

    # Staged local builds share the test guide but have no CI provenance bundle.
    guide, _, _ = text.partition("### Verify a CI-built download")
    "**Locally built release. No CI build provenance is available.**\n\n" +
      guide + "### Install on a clean Mac\n\n" + content.fetch("Install on a clean Mac")
  end

  def self.verify!(body, version, local: false)
    actual = body.to_s.gsub("\r\n", "\n").strip
    expected = render(version, local: local)
    # GitHub can append automatically generated contributor notes.
    return if actual == expected || (!local && actual.start_with?(expected + "\n"))
    raise ArgumentError, "Draft does not contain the reviewed release notes for #{version}"
  end
end
