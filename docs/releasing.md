# How to Release

## Version locations

The version is maintained in three files:

1. `lib/foreman_openbolt/version.rb` -- the gem version (authoritative source)
2. `package.json` -- the npm package version (must match)
3. `package-lock.json` -- also the npm package version

If the minimum Foreman version changes, also update:

1. `lib/foreman_openbolt/engine.rb` -- `requires_foreman '>= X.Y.Z'`
2. `test/foreman_versions.yml` -- the tested Foreman versions and the foreman-tasks requirement for each. `bundle exec rake versions:update` and the daily `update_versions.yml` workflow maintain this file.
3. `README.md` -- the supported Foreman version in the Installation section

## Release steps

1. Go to [Actions > Prepare Release](../../actions/workflows/prepare_release.yml) and run the workflow with the version to release (e.g. `1.2.0`)
2. The workflow bumps the version in `version.rb`, `package.json`, and `package-lock.json`, generates the changelog, and opens a PR with the `skip-changelog` label
3. Review and merge the PR
4. Go to [Actions > Release](../../actions/workflows/release.yml) and run the workflow with the same version
5. The release workflow:
   - Verifies the version in `version.rb` and `package.json` matches the input
   - Verifies the tag does not exist yet
   - Creates and pushes a git tag
   - Builds the gem
   - Creates a GitHub Release with auto-generated notes and the gem attached
   - Publishes the gem to GitHub Packages
   - Publishes the gem to RubyGems.org (requires the `release` environment)
   - Verifies the gem is available on RubyGems.org

## RPM/DEB packaging

After the gem is published to RubyGems, both RPM and DEB packages need to be updated in [theforeman/foreman-packaging](https://github.com/theforeman/foreman-packaging).

A bot automatically creates PRs against the `rpm/develop` and `deb/develop` branches to pick up the new gem version. These PRs build packages for Foreman nightly.
We can also start this manually by using the [Update packages](https://github.com/theforeman/foreman-packaging/actions/workflows/bump_packages.yml) workflow and `foreman_openbolt` as input.

For stable Foreman releases, cherry-pick the packaging commits from the develop branches into the corresponding stable branches. The `backport` rake task automates this for all supported versions:

```bash
rake backport
```

This will:
1. Determine the supported Foreman version range (from `engine.rb` and the latest Foreman release tag)
2. Clone `foreman-packaging` with your fork as `origin` (the GitHub username comes from `GITHUB_USER`, or from `gh api user` when that is not set)
3. Find the latest `smart_proxy_openbolt` and `foreman_openbolt` bump commits on `rpm/develop` and `deb/develop`
4. For each supported version, create a cherry-pick branch, apply the commits, and push to your fork
5. If `gh` is installed, create PRs against `theforeman/foreman-packaging` (shows the changes and asks for confirmation before each PR when running in a terminal)

When `gh` is installed, it must be authenticated with a classic token that has the `public_repo` scope, or a fine-grained token with `read:org` access to `theforeman` and push access to your fork. In that case, before the task clones anything, it checks that your fork exists, that the token can push to the fork, that you are an active member of the `theforeman` organization, and that the token has push access to `theforeman/foreman-packaging`. The task stops if one of these checks fails.

Without `gh`, set `GITHUB_USER=<username>`. The task then pushes the branches to your fork and creates no PRs. With `gh` installed, `GITHUB_USER` overrides the username that `gh` reports.

By default the task backports both gems. If only one gem has a new release, set `ONLY` to its name:

```bash
ONLY=foreman_openbolt rake backport
```

The task finds the latest bump commit for each gem automatically. To cherry-pick a specific commit instead, set `RPM_COMMIT` and/or `DEB_COMMIT` to a commit sha on `rpm/develop` or `deb/develop`. A sha names one commit, so these require `ONLY`:

```bash
ONLY=foreman_openbolt RPM_COMMIT=abc1234 DEB_COMMIT=def5678 rake backport
```

If only one of the two is set, the task backports just that package type. `RPM_COMMIT` alone touches only the `rpm/*` branches.

The PR title normally shows the version parsed from the bump commit message. To show a different version (for example a package revision such as `1.2.1-2`), set `VERSION`. It also requires `ONLY`:

```bash
ONLY=foreman_openbolt VERSION=1.2.1-2 rake backport
```

When a cherry-pick hits a conflict, the task pauses and prints the path of its clone. Resolve the conflict there in another terminal, finish with `git cherry-pick --continue`, then press Enter to resume. A commit you resolve with `git cherry-pick --abort` or `--skip` is left out of that PR. Ctrl-C stops the whole backport.

NOTE: The PR automation that tests building the packages sometimes gets a bit cranky for debs when you open multiple PRs at once for the same package. If PR checks fail, try closing the PRs and reopening them one at a time.

Additionally, RPM PRs must contain exactly ONE package version bump. If the package was bumped on the `develop` branch previously and it never got backported, those bumps must be backported first in their own PRs in the correct historical order.

PRs against stable branches should be labeled "Stable branch". The `backport` task does not add the label.

**Alternative: manual version bump**

If the cherry-pick doesn't apply cleanly, you can bump the version manually on the stable branch instead.

*RPM:* Checkout the target branch and run `bump_rpm.sh`:
```bash
cd foreman-packaging
git checkout rpm/3.18
git checkout -b bump_rpm/rubygem-foreman_openbolt
./bump_rpm.sh packages/plugins/rubygem-foreman_openbolt
# Review changes, push to your fork, and open a PR targeting rpm/3.18
```

*DEB:* Checkout the target branch and update these files:
- `debian/gem.list` -- new gem filename
- `foreman_openbolt.rb` -- new version
- `debian/control` -- dependency versions (if changed)
- `debian/changelog` -- add a new entry

```bash
git checkout deb/3.18
git checkout -b bump_deb/ruby-foreman-openbolt
# Make the changes above, push to your fork, and open a PR targeting deb/3.18
```
