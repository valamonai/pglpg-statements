# frozen_string_literal: true

require_relative "lib/pglpg/statements/version"

Gem::Specification.new do |spec|
  spec.name = "pglpg-statements"
  spec.version = Pglpg::Statements::VERSION
  spec.authors = ["Anton Fefilov"]
  spec.summary = "Typed statements, canonical identity and graph queries for pglpg"
  spec.description = "Define versioned properties, reify typed propositions in PostgreSQL and query them under graph visibility policies."
  spec.required_ruby_version = ">= 4.0"
  spec.homepage = "https://github.com/valamonai/pglpg-statements"
  spec.license = "MIT"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/master/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.files = Dir["lib/**/*.rb", "examples/**/*.rb", "README.md", "CHANGELOG.md", "LICENSE", "docs/*.md"]
  spec.require_paths = ["lib"]
  spec.add_dependency "bigdecimal", ">= 3.1"
  spec.add_dependency "json", ">= 3.1"
  spec.add_dependency "pglpg", "~> 0.6.0"
end
