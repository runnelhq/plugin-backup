#!/usr/bin/env bash
# Downloads a release of Runnel for this system into bin/runnel-<version>/, checks it
# against SHA256SUMS and prints the path of the program.
# Usage: ci/get-runnel.sh 1.1.0-alpha.2
set -euo pipefail

version=${1:?usage: ci/get-runnel.sh <version>}
case "$(uname -s)" in
  Linux*) os=linux ext=tar.gz exe=runnel ;;
  MINGW* | MSYS* | CYGWIN*) os=windows ext=zip exe=runnel.exe ;;
  *) echo "no Runnel release for $(uname -s)" >&2; exit 2 ;;
esac
name=runnel_${version}_${os}_amd64
dir=bin/runnel-$version
url=https://github.com/runnelhq/runnel/releases/download/v$version

mkdir -p "$dir"
(
  cd "$dir"
  curl -sSfL -o "$name.$ext" "$url/$name.$ext"
  curl -sSfL -o SHA256SUMS "$url/SHA256SUMS"
  grep " $name.$ext\$" SHA256SUMS | sha256sum -c - >&2
  if [[ $ext == zip ]]; then
    # Git Bash on Windows has no unzip; PowerShell has Expand-Archive.
    powershell.exe -NoProfile -NonInteractive -Command "Expand-Archive -Force -Path '$name.zip' -DestinationPath '.'"
  else
    tar xzf "$name.tar.gz"
  fi
)
program=$(find "$dir" -name "$exe" -type f | head -1)
[[ -n $program ]] || { echo "no $exe in $name.$ext" >&2; exit 1; }
echo "$program"
