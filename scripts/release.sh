#!/usr/bin/env bash
# Tag a release. Pushing the tag makes GitHub Actions publish it as a GitHub Release with the plugin zip.
#
#   1. bump `version` in plugin/kindledash.koplugin/_meta.lua and commit
#   2. scripts/release.sh            # creates tag v<version> after checks
#   3. push the commit and the tag
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION=$(sed -n 's/.*version *= *"\([^"]*\)".*/\1/p' plugin/kindledash.koplugin/_meta.lua | head -1)
[ -n "$VERSION" ] || { echo "No version in _meta.lua" >&2; exit 1; }
TAG="v$VERSION"
if [ -n "$(git status --porcelain)" ]; then echo "Commit your changes first." >&2; exit 1; fi
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then echo "$TAG already exists; bump the version in _meta.lua." >&2; exit 1; fi
git tag -a "$TAG" -m "Kindle Dashboard $VERSION"
echo "Tagged $TAG on $(git rev-parse --short HEAD). Push this commit and the tag, e.g.: git push origin HEAD:main $TAG"
