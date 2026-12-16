# Releasing pglpg-statements

Version this gem independently of pglpg and any knowledge application. The source of truth is `Pglpg::Statements::VERSION` in `lib/pglpg/statements/version.rb`. The public surface is documented in [API.md](API.md).

Before 1.0, minor versions may change the API and storage. Reserve patch releases for compatible fixes and documentation. Every public API change needs a recorded decision or task and a changelog entry. Document breaking changes and migration steps first. A raised minimum dependency version counts as a breaking change.

1. Prepare a release branch from master. Update the version, date the changelog, review package contents and check the compatibility table and examples.
2. Run the checks in the README, including the isolated package install against the released pglpg minimum. Include the PostgreSQL 18 storage and visibility tests. Run concurrency and performance suites as they become available. Finish S08 before publishing 0.1.0.
3. Build with `gem build pglpg-statements.gemspec`. Confirm the version and runtime dependencies with `gem specification FILE.gem`. Open a release PR and wait for review and CI.
4. A maintainer merges the release PR, tags the reviewed commit as `vX.Y.Z`, rebuilds from that tag and publishes the reviewed artifact to RubyGems using MFA.
5. Verify a fresh consumer can install the published version, then publish release notes and update compatibility guidance.

The prerelease version supports local packaging checks only. CI does not publish gems or create release tags.
