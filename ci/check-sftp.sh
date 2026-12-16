#!/usr/bin/env bash
# Checks backup.offsite and backup.check-age with a connection against a real SFTP server
# in a container (Docker, Linux): uploads a backup, checks its size, rotates on the server
# and checks the age there. Usage: RUNNEL=/path/to/runnel ci/check-sftp.sh
# Set SFTP_IMAGE for another image; DOCKER for e.g. "sudo docker".
set -euo pipefail

runnel=${RUNNEL:-runnel}
docker=${DOCKER:-docker}
image=${SFTP_IMAGE:-atmoz/sftp:alpine}
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
container=runnel-backup-sftp-$$
export SFTP_PASSWORD="ci-$(date +%s)"
export XDG_CONFIG_HOME=$work/config APPDATA=$work/config
# The files on the server belong to the user in the container; what cannot be removed
# stays in the temporary folder (the CI machine is thrown away).
cleanup() { $docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$work" 2>/dev/null || true; }
trap cleanup EXIT
fail() { echo "check failed: $*" >&2; exit 1; }
value() { node -e 'let v=JSON.parse(require("fs").readFileSync(0,"utf8"));for(const k of process.argv[1].split("."))v=v?.[k];console.log(v)' "$1"; }

command -v "$runnel" >/dev/null || fail "Runnel not found: $runnel (set RUNNEL)"
name=$(bash "$repo/ci/plugin-name.sh")
project=$work/project
mkdir -p "$project/plugins" "$project/workflows" "$project/connections" "$project/data" "$work/keys"
printf 'kind: Project\napiVersion: runnel/v1\nname: sftp-check\n' > "$project/project.yaml"
echo "id;amount" > "$project/data/orders.csv"
cp -R "$repo/$name" "$project/plugins/$name"
cp "$repo"/ci/sftp/*.connection.yaml "$project/connections/"
cp "$repo"/ci/sftp/*.workflow.yaml "$project/workflows/"

# Made-up older backups on the server, a .sha256 of one and a file of someone else.
server=$work/upload/backup
mkdir -p "$server"
for stamp in 20260101-020000 20260102-020000 20260103-020000; do
  echo "$stamp" > "$server/data-$stamp.zip"
done
echo "sum" > "$server/data-20260101-020000.zip.sha256"
echo "old" > "$server/old-20260101-020000.zip"
echo "keep" > "$server/notes.txt"
chmod -R 777 "$work/upload" # the user in the container writes and removes

# Own host keys, so that the connection can name the fingerprint.
ssh-keygen -q -t ed25519 -N '' -f "$work/keys/ed25519"
ssh-keygen -q -t rsa -b 3072 -N '' -f "$work/keys/rsa"
SFTP_HOSTKEY="$(ssh-keygen -lf "$work/keys/ed25519.pub" | awk '{print $2}') $(ssh-keygen -lf "$work/keys/rsa.pub" | awk '{print $2}')"
export SFTP_HOSTKEY

echo "== Start the SFTP server ($image)"
$docker run -d --name "$container" -p 127.0.0.1:2222:22 \
  -v "$work/keys/ed25519:/etc/ssh/ssh_host_ed25519_key:ro" \
  -v "$work/keys/rsa:/etc/ssh/ssh_host_rsa_key:ro" \
  -v "$work/upload:/home/ci/upload" \
  "$image" "ci:$SFTP_PASSWORD:1001" >/dev/null
ready() { $docker logs "$container" 2>&1 | grep "Server listening" >/dev/null; }
for _ in $(seq 1 30); do
  ready && break
  sleep 1
done
ready || { $docker logs "$container" 2>&1 | tail -20; fail "the SFTP server did not start"; }

echo "== Trust and validate"
"$runnel" plugins trust --yes "$project" >/dev/null
"$runnel" plugins "$project" | tee "$work/plugins.txt"
"$runnel" validate "$project"
for used in 'transfer.delete' 'transfer.upload' 'hosts:   host from the caller'; do
  grep -qF "$used" "$work/plugins.txt" || fail "runnel plugins does not show $used"
done

echo "== Back up, copy to the server, rotate there and check the age"
result=$("$runnel" run --history none --json "$project/workflows/offsite.workflow.yaml" 2>"$work/log.txt") \
  || { cat "$work/log.txt" >&2; fail "workflow offsite failed"; }
backup=$(value outputs.NAME <<<"$result")
[[ $(value outputs.PATH <<<"$result") == "/upload/backup/$backup" ]] || fail "unexpected path $(value outputs.PATH <<<"$result")"
[[ $(value outputs.SIZE <<<"$result") == $(wc -c <"$project/backups/$backup" | tr -d ' ') ]] || fail "size $(value outputs.SIZE <<<"$result")"
cmp -s "$project/backups/$backup" "$server/$backup" || fail "the backup on the server differs"
[[ $(value outputs.KEPT <<<"$result") == "$backup,data-20260103-020000.zip" ]] || fail "kept $(value outputs.KEPT <<<"$result")"
[[ $(value outputs.REMOVED <<<"$result") == "data-20260102-020000.zip,data-20260101-020000.zip,data-20260101-020000.zip.sha256" ]] \
  || fail "removed $(value outputs.REMOVED <<<"$result")"
[[ $(value outputs.NEWEST <<<"$result") == "$backup" ]] || fail "newest on the server $(value outputs.NEWEST <<<"$result")"
left=$(cd "$server" && LC_ALL=C ls | tr '\n' ' ')
[[ $left == "data-20260103-020000.zip $backup notes.txt old-20260101-020000.zip " ]] || fail "files on the server: $left"

echo "== Only upload (rotate: false), then the same again"
mkdir -p "$project/again"
cp "$project/backups/$backup" "$project/again/data-20260104-020000.zip"
cat > "$project/workflows/again.workflow.yaml" <<'YAML'
kind: Workflow
apiVersion: runnel/v1
outputs:
  - name: KEPT
    type: int
    value: "{{ len(results.offsite.output.kept) }}"
actions:
  - id: start
    type: core.start
  - id: offsite
    type: backup.offsite
    with:
      path: again/data-20260104-020000.zip
      connection: offsite
      folder: /upload/backup
      rotate: false
links:
  - { from: start, to: offsite }
YAML
result=$("$runnel" run --history none --json "$project/workflows/again.workflow.yaml" 2>"$work/log.txt") \
  || { cat "$work/log.txt" >&2; fail "workflow again failed"; }
[[ $(value outputs.KEPT <<<"$result") == 0 ]] || fail "rotate: false kept $(value outputs.KEPT <<<"$result")"
[[ -f $server/data-20260103-020000.zip && -f $server/data-20260104-020000.zip ]] || fail "rotate: false removed or did not upload"
if "$runnel" run --history none "$project/workflows/again.workflow.yaml" >"$work/log.txt" 2>&1; then
  fail "the backup was uploaded twice"
fi
grep -q 'already exists on the server' "$work/log.txt" || { cat "$work/log.txt"; fail "no message about the backup on the server"; }

echo "== An old backup on the server fails the age check"
if "$runnel" run --history none "$project/workflows/stale.workflow.yaml" >"$work/log.txt" 2>&1; then
  fail "the old backup passed the age check"
fi
grep -q 'with prefix "old" in offsite:/upload/backup, old-20260101-020000.zip, is' "$work/log.txt" \
  || { cat "$work/log.txt"; fail "no message about the old backup"; }

echo
echo "All SFTP checks passed."
