set -euo pipefail
version=1.3.0
if gh release view "v$version" > /dev/null 2>&1; then echo "Version already published"; exit 0; fi
gh release create "v$version" --target "$GITHUB_SHA" --title "KongDo $version · Mac" --notes-file README.md "KongDo-$version.dmg" SHA256SUMS
gh release download "v$version" -D verify
(cd verify && shasum -a 256 -c SHA256SUMS)
gh api "repos/$GITHUB_REPOSITORY/releases/latest" > latest.json
stage/KongDo.app/Contents/MacOS/KongDo --feed-test
