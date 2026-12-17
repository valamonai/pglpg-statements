# Releasing pglpg-statements

The version lives in `lib/pglpg/statements/version.rb`. The [public API](API.md) evolves independently of pglpg and its consumers. Before 1.0, minor versions may change the API, storage and minimum dependencies. Reserve patches for compatible fixes and documentation. Record public changes in a task or decision and update the [changelog](../CHANGELOG.md), with breaking changes and migration steps first.

## Prepare a candidate

1. Branch from `origin/master`. Set the version, date the changelog and review all changes since the previous release. Check dependency ranges, generated schema, identity versions and visibility. Include migration notes, measured results and executable examples. See [the 0.1.0 review](RELEASE-0.1.0.md).
2. Run the [verification commands](../README.md#verify) using separate PostgreSQL 18 databases. Confirm that no graph tests or installed examples were skipped. The benchmark checks answers and the maximum number of graph calls. Record both median and p95 with the environment and fixture.
3. Run `script/check-package --local` after caching dependencies. It builds `pkg/pglpg-statements-X.Y.Z.gem`, verifies the contents against tracked release paths, writes a SHA-256 file and runs an isolated consumer. Only Ruby sources, examples, Markdown guides, the README, changelog and license ship. The package check uses the dated changelog heading for the build timestamp unless `SOURCE_DATE_EPOCH` is set. Use the same Ruby and RubyGems versions to compare builds.
4. Inspect `gem specification pkg/pglpg-statements-X.Y.Z.gem`. Compare the runtime dependencies and public examples with the documentation. Submit one release commit in a draft PR with the task link, release notes, checksum and test results. CI retains the reviewed package, checksum and benchmark JSON. It creates no release tags and does not publish.

## Maintainer publication

After review and green CI, a maintainer merges the release PR, tags the merge with an annotated `vX.Y.Z` and pushes the tag. From a clean checkout of the tag, rerun the release checks using the reviewed toolchain. Compare the SHA-256 digest with the reviewed candidate and investigate any difference before publishing. Publish the verified archive to RubyGems using MFA, install the published version in a fresh consumer and verify the public checksum. Create the GitHub release for that tag using the changelog entry. Never move or reuse a published tag.
