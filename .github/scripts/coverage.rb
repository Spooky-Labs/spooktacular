# Summarize SwiftPM's LLVM export without counting tests or dependency checkouts.
require "json"

root = File.realpath(File.expand_path("../../Sources", __dir__)) + "/"
files = JSON.parse(File.read(ARGV.fetch(0))).fetch("data").flat_map { |data| data.fetch("files") }
lines = files.filter_map do |file|
  path = File.expand_path(file.fetch("filename"))
  next unless path.start_with?(root) && path.end_with?(".swift")
  file.fetch("summary").fetch("lines")
end
total = lines.sum { |line| line.fetch("count") }
abort "No measured Swift sources in coverage export" if total.zero?
covered = lines.sum { |line| line.fetch("covered") }
puts format("SwiftPM line coverage in Sources (%d measured files) — %d/%d lines (%.1f%%)",
            lines.size, covered, total, 100.0 * covered / total)
