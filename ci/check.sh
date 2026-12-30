#!/usr/bin/env bash
# Checks the plugin with a real Runnel: copies example/ and the plugin folder into a
# temporary project, trusts the plugin, validates the project and runs the workflows.
# The first part works for any plugin of this layout; the checks after "Checks of the
# plugin" are its own.
# Usage: RUNNEL=/path/to/runnel ci/check.sh   (default: runnel from PATH)
# Needs bash and node (Linux, macOS, Git Bash on Windows).
set -euo pipefail

runnel=${RUNNEL:-runnel}
command -v "$runnel" >/dev/null || { echo "check failed: Runnel not found: $runnel (set RUNNEL)" >&2; exit 1; }
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
project=$work/project

# Trusted plugins go to a temporary place, not to the settings of the user.
export XDG_CONFIG_HOME=$work/config APPDATA=$work/config

fail() { echo "check failed: $*" >&2; exit 1; }
step() { echo; echo "== $*"; }
# value prints a part of the JSON of "runnel run --json", e.g. value outputs.KEPT
value() { node -e 'let v=JSON.parse(require("fs").readFileSync(0,"utf8"));for(const k of process.argv[1].split("."))v=v?.[k];console.log(typeof v==="object"?JSON.stringify(v):v)' "$1"; }
run() { "$runnel" run --history none --json "$@" 2>"$work/log.txt" || { cat "$work/log.txt" >&2; fail "runnel run $*"; }; }

name=$(bash "$repo/ci/plugin-name.sh")
"$runnel" version
cp -R "$repo/example" "$project"
mkdir -p "$project/plugins"
cp -R "$repo/$name" "$project/plugins/$name"
cp "$repo"/ci/*.workflow.yaml "$project/workflows/"

step "Trust the plugin $name and show what it uses"
"$runnel" plugins trust --yes "$project"
"$runnel" plugins "$project" | tee "$work/plugins.txt"

step "Validate the project"
"$runnel" validate "$project"

# Checks of the plugin.
for used in 'core.script (!)' 'file.delete (!)' 'archive.create (!)'; do
  grep -qF "$used" "$work/plugins.txt" || fail "runnel plugins does not show $used"
done

step "Back up data/, verify and rotate (nightly.workflow.yaml)"
result=$(run "$project/workflows/nightly.workflow.yaml")
archive=$(value outputs.ARCHIVE <<<"$result")
[[ $archive =~ ^data-[0-9]{8}-[0-9]{6}\.zip$ ]] || fail "unexpected archive name: $archive"
[[ -f $project/backups/$archive ]] || fail "archive $archive is missing in backups/"
[[ $(value outputs.KEPT <<<"$result") == 1 ]] || fail "rotate should keep the one backup"
[[ -z $(ls -A "$project/temp" 2>/dev/null) ]] || fail "verify left files in temp/"
cmp -s "$project/backups/$archive" "$project/offsite/data/$archive" || fail "offsite: $archive is missing in offsite/data/"

step "Rotate made-up backups (rotate.workflow.yaml)"
# 60 daily backups from 30.11.2026 backwards, a .sha256 for one that goes and for one
# that stays, a .sha256 without its backup and a file of someone else.
node -e '
  const fs = require("fs"), dir = process.argv[1];
  fs.mkdirSync(dir);
  const d = new Date(Date.UTC(2026, 10, 30));
  for (let i = 0; i < 60; i++, d.setUTCDate(d.getUTCDate() - 1)) {
    fs.writeFileSync(dir + "/data-" + d.toISOString().slice(0, 10).replaceAll("-", "") + "-020000.zip", "x");
  }
  for (const f of ["data-20261130-020000.zip.sha256", "data-20261127-020000.zip.sha256",
                   "data-20250101-020000.zip.sha256", "readme.txt"]) fs.writeFileSync(dir + "/" + f, "x");
' "$project/rotate-test"
count() { find "$project/rotate-test" -type f | wc -l | tr -d ' '; }
[[ $(count) == 64 ]] || fail "setup: expected 64 files"

result=$(run "$project/workflows/rotate.workflow.yaml")
[[ $(value outputs.REMOVED <<<"$result") == 57 ]] || fail "dry run: expected 57 files to remove, got $(value outputs.REMOVED <<<"$result")"
[[ $(count) == 64 ]] || fail "dry run removed files"

result=$(run "$project/workflows/rotate.workflow.yaml" --param DRY_RUN=false)
expected=data-20261130-020000.zip,data-20261129-020000.zip,data-20261128-020000.zip,data-20261031-020000.zip
[[ $(value outputs.KEPT <<<"$result") == "$expected" ]] || fail "kept $(value outputs.KEPT <<<"$result"), expected $expected"
left=$(cd "$project/rotate-test" && ls | sort | tr '\n' ' ')
want="data-20250101-020000.zip.sha256 data-20261031-020000.zip data-20261128-020000.zip data-20261129-020000.zip data-20261130-020000.zip data-20261130-020000.zip.sha256 readme.txt "
[[ $left == "$want" ]] || fail "files left: $left"

step "Check the age of the newest backup (age.workflow.yaml)"
result=$(run "$project/workflows/age.workflow.yaml" --param FOLDER=backups)
[[ $(value outputs.NEWEST <<<"$result") == "$archive" ]] || fail "check-age: newest is $(value outputs.NEWEST <<<"$result"), expected $archive"
[[ $(value outputs.AGE <<<"$result") =~ ^[0-9]+s$ ]] || fail "check-age: unexpected age $(value outputs.AGE <<<"$result")"
# The made-up backups of rotate-test are from 30.11.2026 and older.
if "$runnel" run --history none "$project/workflows/age.workflow.yaml" --param FOLDER=rotate-test --param MAX_AGE=26h >"$work/log.txt" 2>&1; then
  fail "check-age accepted a backup from 30.11.2026 with maxAge 26h"
fi
grep -q 'the newest backup with prefix "data" in rotate-test, data-20261130-020000.zip, is .* old; at most 1d2h is allowed' "$work/log.txt" \
  || { cat "$work/log.txt"; fail "check-age: no message about the old backup"; }
mkdir "$project/empty"
if "$runnel" run --history none "$project/workflows/age.workflow.yaml" --param FOLDER=empty >"$work/log.txt" 2>&1; then
  fail "check-age accepted an empty folder"
fi
grep -q 'no backup with prefix "data" in empty' "$work/log.txt" || { cat "$work/log.txt"; fail "check-age: no message about the empty folder"; }

step "Verify backups (verify.workflow.yaml)"
mkdir "$project/work"
echo keep > "$project/work/other.txt"
result=$(run "$project/workflows/verify.workflow.yaml" --param "BACKUP=backups/$archive")
[[ $(value outputs.FILES <<<"$result") == 2 ]] || fail "verify: expected 2 files, got $(value outputs.FILES <<<"$result")"
# A damaged copy: the first half of the archive.
damaged=data-20261201-020000.zip
head -c $(( $(wc -c <"$project/backups/$archive") / 2 )) "$project/backups/$archive" >"$project/backups/$damaged"
if "$runnel" run --history none "$project/workflows/verify.workflow.yaml" --param "BACKUP=backups/$damaged" >"$work/log.txt" 2>&1; then
  fail "verify accepted a damaged archive"
fi
grep -q "$damaged cannot be unpacked" "$work/log.txt" || { cat "$work/log.txt"; fail "verify: no message about the damaged archive"; }
rm "$project/backups/$damaged"
if "$runnel" run --history none "$project/workflows/verify.workflow.yaml" --param "BACKUP=backups/x.bak" >"$work/log.txt" 2>&1; then
  fail "verify accepted a .bak file"
fi
grep -q 'no archive backup.verify can check' "$work/log.txt" || { cat "$work/log.txt"; fail "verify: no message about the .bak file"; }
left=$(cd "$project/work" && ls -A | tr '\n' ' ')
[[ $left == "other.txt " ]] || fail "verify left files in work/: $left"

step "Check the free space (space.workflow.yaml)"
result=$(run "$project/workflows/space.workflow.yaml")
[[ $(value outputs.FREE <<<"$result") -gt 1024 ]] || fail "check-space: free $(value outputs.FREE <<<"$result")"
# No disk has 1024 TB free.
if "$runnel" run --history none "$project/workflows/space.workflow.yaml" --param MIN_FREE=1024TB >"$work/log.txt" 2>&1; then
  fail "check-space accepted 1024 TB"
fi
grep -q 'only .* free in backups; at least 1024 TB are needed' "$work/log.txt" || { cat "$work/log.txt"; fail "check-space: no message about the space"; }
if "$runnel" run --history none "$project/workflows/space.workflow.yaml" --param MIN_FREE= --param MIN_PERCENT=100.1 >"$work/log.txt" 2>&1; then
  fail "check-space accepted 100.1 %"
fi
grep -q 'minPercentFree "100.1" is no percentage' "$work/log.txt" || { cat "$work/log.txt"; fail "check-space: no message about minPercentFree"; }

step "Copy to a local folder as server and rotate there (ci/check-transfer.sh local)"
# Without a container, so on Windows too; the servers in containers: make check-transfer.
RUNNEL=$runnel bash "$repo/ci/check-transfer.sh" local

echo
echo "All checks passed."
