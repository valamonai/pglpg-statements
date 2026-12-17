# frozen_string_literal: true

require "digest"
require "rubygems/package"
require_relative "../lib/pglpg/statements/version"

artifact = ARGV.fetch(0)
package = Gem::Package.new(artifact)
package.verify
spec = package.spec
abort "unexpected package identity" unless spec.name == "pglpg-statements" && spec.version.to_s == Pglpg::Statements::VERSION
abort "wrong Ruby requirement" unless spec.required_ruby_version == Gem::Requirement.new(">= 4.0")
abort "release must require MFA" unless spec.metadata["rubygems_mfa_required"] == "true"
expected = { "bigdecimal" => ">= 3.1", "json" => ">= 3.1", "pglpg" => "~> 0.5.0" }
runtime = spec.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement.to_s] }
abort "unexpected dependencies #{runtime.inspect}" unless runtime == expected

# Check the actual tar contents independently of the gemspec's glob.
tracked = IO.popen(%w[git ls-files -z], &:read).split("\0")
abort "cannot read release manifest" unless $?.success? && !tracked.empty?
files = tracked.grep(%r{\A(?:lib/.+\.rb|examples/[^/]+\.rb|docs/[^/]+\.md|LICENSE|README\.md|CHANGELOG\.md)\z})
actual = package.contents.sort
unless actual == files.sort
  abort "archive mismatch. Missing #{files - actual}, unexpected #{actual - files}"
end

sha = Digest::SHA256.file(artifact).hexdigest
File.write("#{artifact}.sha256", "#{sha}  #{File.basename(artifact)}\n")
puts "Verified #{actual.size} files in #{spec.full_name}. SHA-256 #{sha}"
