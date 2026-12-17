# frozen_string_literal: true

require "json"
require "json_schemer"

root = File.expand_path("../..", __dir__)
schema = JSON.parse(File.read("#{root}/docs/schemas/environment-v1.schema.json"))
abort "Invalid recipe schema" unless JSONSchemer.valid_schema?(schema)
local = JSONSchemer.schema(schema)
portable = local.ref("#/$defs/portable")

JSON.parse(File.read("#{root}/Environments/tests/validation.json")).each do |fixture|
  { "local" => local, "portable" => portable }.each do |mode, validator|
    next if validator.valid?(fixture.fetch("input")) == fixture.fetch(mode)
    abort "#{fixture.fetch('label')} failed in #{mode} mode"
  end
end

def check_file(validator, path)
  errors = validator.validate(JSON.parse(File.read(path))).map { |e| e.fetch("error") }
  abort "#{path} failed validation\n#{errors.join("\n")}" unless errors.empty?
end

Dir["#{root}/Environments/*.json"].each { |path| check_file(local, path) }
ARGV.each { |path| check_file(portable, path) }
puts "Recipe schema, fixtures and supplied recipes passed."
