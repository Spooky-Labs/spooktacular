# Apply project rules to the entire tree without reformatting unrelated source.
require "open3"
require "json"

rules = %w[IdentifiersMustBeASCII TypeNamesShouldBeCapitalized AlwaysUseLowerCamelCase
           NeverUseForceTry NoAssignmentInExpressions]
config = { rules: rules.to_h { |name| [name, true] } }.to_json
output, status = Open3.capture2e("swift", "format", "lint", "--configuration", config,
                                "--recursive", "Sources", "Tests")
abort output unless status.success?
violations = output.lines.select { |line| line.include?("error:") || rules.any? { |rule| line.include?("[#{rule}]") } }
abort violations.join unless violations.empty?
puts "Swift naming, identifier, assignment and error handling checks passed."
