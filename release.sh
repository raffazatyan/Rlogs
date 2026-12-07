#!/bin/bash
# Publishes a new GitHub release. Installed apps pick it up automatically.
# Usage: ./release.sh 1.1.0 ["notes"]
set -euo pipefail
cd "$(dirname "$0")"
V="${1:?usage: ./release.sh <version> [notes]}"
NOTES="${2:-}"
[ -n "$(git status --porcelain -- Sources)" ] && echo "Note: uncommitted Sources changes will be included."
echo "$V" > VERSION
NO_INSTALL=1 ./build-app.sh
rm -f build/Rlogs.zip
ditto -c -k --keepParent build/Rlogs.app build/Rlogs.zip
git add -A
git commit -m "Release v$V" || true
git tag "v$V"
git push origin HEAD --tags
if [ -n "$NOTES" ]; then
  gh release create "v$V" build/Rlogs.zip --title "Rlogs $V" --notes "$NOTES"
else
  gh release create "v$V" build/Rlogs.zip --title "Rlogs $V" --generate-notes
fi
echo "Released v$V"
