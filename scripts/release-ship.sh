#!/usr/bin/env bash
# Ship the version stamped on main. Run it on a Mac, after the release commit
# is pushed.
#
# The menubar app can only be built on macOS, and GitHub often has no macOS
# runner free. So this builds and checks the app here, attaches it to a draft
# GitHub release, and pushes the tag. .github/workflows/release.yml then
# publishes to npm from Linux and takes the release out of draft.
#
# Safe to run again until the tag is pushed.
#
# Usage: pnpm release:ship
set -euo pipefail

cd "$(dirname "$0")/.."

fail() {
  echo "release-ship: $1" >&2
  exit 1
}

[ "$(uname -s)" = "Darwin" ] || fail "macOS only (builds the menubar app)"
[ -z "$(git status --porcelain)" ] || fail "commit or remove your local changes first"

git fetch --quiet origin main
commit=$(git rev-parse HEAD)
[ "$commit" = "$(git rev-parse FETCH_HEAD)" ] || fail "HEAD is not the latest origin/main"

version=$(node -p "require('./apps/cli/package.json').version")
tag="v$version"
[ -z "$(git ls-remote --tags origin "refs/tags/$tag")" ] ||
  fail "$tag is already pushed. Stamp the next version with 'pnpm release:version X.Y.Z'."

./scripts/build-menubar-zip.sh
./scripts/verify-menubar-zip.sh
built=$(node -p "require('./apps/cli/bundled-app/pmdr-app.json').version")
[ "$built" = "$version" ] || fail "the app is $built but the release is $version"

# The tests that need macOS. The rest run on Linux.
pnpm --filter @pmdr/cli test app-install-integration login-item

if ! gh release view "$tag" >/dev/null 2>&1; then
  gh release create "$tag" --draft --target "$commit" --title "$tag" --generate-notes
fi
gh release upload "$tag" --clobber \
  apps/cli/bundled-app/pmdr-app.zip apps/cli/bundled-app/pmdr-app.json

git tag --force "$tag" "$commit"
git push origin "refs/tags/$tag"

echo "release-ship: pushed $tag. Follow it with: gh run watch"
