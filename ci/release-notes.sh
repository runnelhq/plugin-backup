#!/usr/bin/env bash
# Prints the section of CHANGELOG.md for a version, as notes of the GitHub release.
# Fails if the section is missing or still says "unveröffentlicht" (set the date first).
# Usage: ci/release-notes.sh v0.1.0
set -euo pipefail

version=${1:?usage: ci/release-notes.sh <version, e.g. v0.1.0>}
cd "$(dirname "$0")/.."
heading=$(grep -m1 -E "^## ${version//./\\.}( |$)" CHANGELOG.md || true)
if [[ -z $heading ]]; then
  echo "CHANGELOG.md has no section \"## $version (<date>)\"" >&2
  exit 1
fi
if [[ $heading == *unveröffentlicht* ]]; then
  echo "CHANGELOG.md: set the date of $version (\"$heading\")" >&2
  exit 1
fi
awk -v h="$heading" '$0 == h { on = 1; next } on && /^## / { exit } on { print }' CHANGELOG.md
