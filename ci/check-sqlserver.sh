#!/usr/bin/env bash
# Checks backup.sqlserver against a real SQL Server: starts one in a container (Docker,
# Linux) with a folder of this computer as its backup folder, backs up a database twice
# and rotates the files. Usage: RUNNEL=/path/to/runnel ci/check-sqlserver.sh
# Set SQL_IMAGE for another image; DOCKER for e.g. "sudo docker".
set -euo pipefail

runnel=${RUNNEL:-runnel}
docker=${DOCKER:-docker}
image=${SQL_IMAGE:-mcr.microsoft.com/mssql/server:2022-latest}
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
container=runnel-backup-sql-$$
export SQL_HOST=127.0.0.1 SQL_PASSWORD="Ci-$(date +%s)-Backup!"
export XDG_CONFIG_HOME=$work/config APPDATA=$work/config
# The .bak files belong to the user of SQL Server; what cannot be removed stays in the
# temporary folder (the CI machine is thrown away).
cleanup() { $docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work" 2>/dev/null || true; }
trap cleanup EXIT
fail() { echo "check failed: $*" >&2; exit 1; }
value() { node -e 'let v=JSON.parse(require("fs").readFileSync(0,"utf8"));for(const k of process.argv[1].split("."))v=v?.[k];console.log(v)' "$1"; }

command -v "$runnel" >/dev/null || fail "Runnel not found: $runnel (set RUNNEL)"
name=$(bash "$repo/ci/plugin-name.sh")
project=$work/project
mkdir -p "$project/plugins" "$project/workflows" "$project/connections" "$work/backups"
chmod 777 "$work/backups" # SQL Server writes as its own user
printf 'kind: Project\napiVersion: runnel/v1\nname: sqlserver-check\n' > "$project/project.yaml"
cp -R "$repo/$name" "$project/plugins/$name"
cp "$repo/ci/sqlserver/sql.connection.yaml" "$project/connections/"
cp "$repo/ci/sqlserver/sqlserver.workflow.yaml" "$project/workflows/"

echo "== Start SQL Server ($image)"
$docker run -d --name "$container" -e ACCEPT_EULA=Y -e "MSSQL_SA_PASSWORD=$SQL_PASSWORD" \
  -p 127.0.0.1:1433:1433 -v "$work/backups:/var/opt/mssql/backup" "$image" >/dev/null
# Not grep -q: with pipefail, docker logs fails when grep stops reading early.
ready() { $docker logs "$container" 2>&1 | grep "SQL Server is now ready" >/dev/null; }
for _ in $(seq 1 90); do
  ready && break
  sleep 2
done
ready || { $docker logs "$container" 2>&1 | tail -20; fail "SQL Server did not start"; }
sleep 5 # the server accepts logins a moment after the message

echo "== Trust and validate"
"$runnel" plugins trust --yes "$project" >/dev/null
"$runnel" validate "$project"

echo "== Back up twice and rotate"
result=$("$runnel" run --history none --json "$project/workflows/sqlserver.workflow.yaml" \
  --param SERVER_FOLDER=/var/opt/mssql/backup --param "LOCAL_FOLDER=$work/backups" 2>"$work/log.txt") \
  || { cat "$work/log.txt" >&2; fail "workflow sqlserver failed"; }
first=$(value outputs.FIRST <<<"$result")
second=$(value outputs.SECOND <<<"$result")
[[ $first =~ ^/var/opt/mssql/backup/backuptest-[0-9]{8}-[0-9]{6}\.bak$ ]] || fail "unexpected path $first"
[[ $(value outputs.KEPT <<<"$result") == "$second" ]] || fail "rotate kept $(value outputs.KEPT <<<"$result"), expected $second"
left=$(ls "$work/backups")
[[ $left == "$second" ]] || fail "files left: $left"
# The first backup is neither copy-only nor compressed, the second both.
[[ $(value outputs.OPTIONS <<<"$result") == "0/0,1/1" ]] || fail "options in msdb: $(value outputs.OPTIONS <<<"$result")"

echo "== A bad prefix is refused before SQL Server is asked"
sed -i.bak 's/      copyOnly: true/      copyOnly: true\n      prefix: "..\/x"/' "$project/workflows/sqlserver.workflow.yaml"
if "$runnel" run --history none "$project/workflows/sqlserver.workflow.yaml" \
  --param SERVER_FOLDER=/var/opt/mssql/backup --param "LOCAL_FOLDER=$work/backups" >"$work/log.txt" 2>&1; then
  fail "a prefix ../x was accepted"
fi
grep -q 'prefix "../x" is not allowed' "$work/log.txt" || { cat "$work/log.txt"; fail "no message about the prefix"; }

echo
echo "All SQL Server checks passed."
