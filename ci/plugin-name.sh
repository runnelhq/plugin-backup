#!/usr/bin/env bash
# Prints the name of the plugin of this repository: the folder <name>/ with the file
# <name>.plugin.yaml (Runnel requires the folder to have the name of the plugin).
# Makefile and ci/check.sh use it, so that they hold no plugin name of their own.
set -euo pipefail

cd "$(dirname "$0")/.."
shopt -s nullglob
files=(*/*.plugin.yaml)
if [[ ${#files[@]} -ne 1 ]]; then
  echo "expected exactly one <name>/<name>.plugin.yaml, found ${#files[@]}: ${files[*]:-none}" >&2
  exit 1
fi
folder=${files[0]%%/*}
name=$(basename "${files[0]}" .plugin.yaml)
if [[ $folder != "$name" ]]; then
  echo "the folder of plugin \"$name\" must have the same name, not \"$folder\"" >&2
  exit 1
fi
echo "$name"
