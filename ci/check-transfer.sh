#!/usr/bin/env bash
# Checks backup.offsite and backup.check-age with a connection against real servers in
# containers (Docker, Linux): SFTP, S3, WebDAV and SMB, and with a local folder as server
# (connection type local, no container; also on Windows with Git Bash). For each it uploads
# a backup, checks its size, rotates on the server and checks the age there.
# Usage: RUNNEL=/path/to/runnel ci/check-transfer.sh [sftp s3 webdav smb local]
# Set DOCKER for e.g. "sudo docker"; the images below are pinned.
set -euo pipefail

runnel=${RUNNEL:-runnel}
docker=${DOCKER:-docker}
targets=("$@")
[[ ${#targets[@]} -gt 0 ]] || targets=(sftp s3 webdav smb)
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
id=$$
export CI_PASSWORD="Ci-$(date +%s)-backup"
export XDG_CONFIG_HOME=$work/config APPDATA=$work/config
# The files on the servers belong to the users in the containers; what cannot be removed
# stays in the temporary folder (the CI machine is thrown away).
cleanup() {
  for t in "${targets[@]}"; do $docker rm -f "runnel-backup-$t-$id" >/dev/null 2>&1 || true; done
  rm -rf "$work" 2>/dev/null || true
}
trap cleanup EXIT
fail() { echo "check failed: $*" >&2; exit 1; }
value() { node -e 'let v=JSON.parse(require("fs").readFileSync(0,"utf8"));for(const k of process.argv[1].split("."))v=v?.[k];console.log(v)' "$1"; }
# wait_port waits until a TCP port on this computer accepts connections.
wait_port() {
  for _ in $(seq 1 60); do
    (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && return 0
    sleep 1
  done
  $docker logs "runnel-backup-$2-$id" 2>&1 | tail -20
  fail "the $2 server did not start"
}

command -v "$runnel" >/dev/null || fail "Runnel not found: $runnel (set RUNNEL)"
name=$(bash "$repo/ci/plugin-name.sh")
project=$work/project
mkdir -p "$project/plugins" "$project/workflows" "$project/connections" "$project/data" "$work/keys"
printf 'kind: Project\napiVersion: runnel/v1\nname: transfer-check\n' > "$project/project.yaml"
echo "id;amount" > "$project/data/orders.csv"
cp -R "$repo/$name" "$project/plugins/$name"

# start_<target> starts the server and sets folder (on the server) and dir (the same
# folder on this computer).
start_sftp() {
  # Own host keys, so that the connection can name the fingerprint.
  ssh-keygen -q -t ed25519 -N '' -f "$work/keys/ed25519"
  ssh-keygen -q -t rsa -b 3072 -N '' -f "$work/keys/rsa"
  SFTP_HOSTKEY="$(ssh-keygen -lf "$work/keys/ed25519.pub" | awk '{print $2}') $(ssh-keygen -lf "$work/keys/rsa.pub" | awk '{print $2}')"
  export SFTP_HOSTKEY
  mkdir -p "$work/sftp/backup"
  chmod -R 777 "$work/sftp"
  $docker run -d --name "runnel-backup-sftp-$id" -p 127.0.0.1:2222:22 \
    -v "$work/keys/ed25519:/etc/ssh/ssh_host_ed25519_key:ro" -v "$work/keys/rsa:/etc/ssh/ssh_host_rsa_key:ro" \
    -v "$work/sftp:/home/ci/upload" \
    atmoz/sftp@sha256:c97e5ca113c5f795bf8050843d9876f75762ccc00f705c4abe293acea8bb244e "ci:$CI_PASSWORD:1001" >/dev/null
  wait_port 2222 sftp
  folder=/upload/backup dir=$work/sftp/backup
}
start_s3() {
  mkdir -p "$work/s3/runnel/backup"
  chmod -R 777 "$work/s3"
  $docker run -d --name "runnel-backup-s3-$id" -p 127.0.0.1:7070:7070 -v "$work/s3:/data" \
    -e ROOT_ACCESS_KEY=ci -e ROOT_SECRET_KEY="$CI_PASSWORD" \
    versity/versitygw@sha256:6c597c8e9f7aa4ea25ebc1c414349949d1b385a08eac84705e1ec2a876bb8158 \
    --port :7070 posix /data >/dev/null
  wait_port 7070 s3
  folder=backup dir=$work/s3/runnel/backup
}
start_webdav() {
  mkdir -p "$work/dav/backup"
  chmod -R 777 "$work/dav"
  $docker run -d --name "runnel-backup-webdav-$id" -p 127.0.0.1:8088:8080 -v "$work/dav:/data" \
    rclone/rclone@sha256:1f497a86a6466395e62a5886613a14b7b18809543566ef9fa35fa1371a7ecc0f \
    serve webdav /data --addr :8080 --user ci --pass "$CI_PASSWORD" >/dev/null
  wait_port 8088 webdav
  folder=backup dir=$work/dav/backup
}
start_smb() {
  mkdir -p "$work/smb/backup"
  chmod -R 777 "$work/smb"
  $docker run -d --name "runnel-backup-smb-$id" -p 127.0.0.1:4455:445 -v "$work/smb:/share" \
    dperson/samba@sha256:66088b78a19810dd1457a8f39340e95e663c728083efa5fe7dc0d40b2478e869 \
    -u "ci;$CI_PASSWORD" -s "backup;/share;yes;no;no;ci" >/dev/null
  wait_port 4455 smb
  folder=backup dir=$work/smb/backup
}

start_local() {
  # The connection names the folder offsite/ of the project; the run creates it.
  mkdir -p "$project/offsite/backup"
  folder=backup dir=$project/offsite/backup
}

# workflow writes a template of ci/transfer for one server into the project.
workflow() {
  sed -e "s|@CONN@|offsite-$2|g" -e "s|@FOLDER@|$3|g" "$repo/ci/transfer/$1.workflow.yaml" \
    > "$project/workflows/$1-$2.workflow.yaml"
}

for t in "${targets[@]}"; do
  echo "== Start the $t server"
  "start_$t"
  eval "folder_$t=\$folder dir_$t=\$dir"
  cp "$repo/ci/transfer/offsite-$t.connection.yaml" "$project/connections/"
  for w in offsite again stale; do workflow "$w" "$t" "$folder"; done
done

echo "== Trust and validate"
"$runnel" plugins trust --yes "$project" >/dev/null
"$runnel" plugins "$project" | tee "$work/plugins.txt"
"$runnel" validate "$project"
for used in 'transfer.delete' 'transfer.upload' 'hosts:   host from the caller'; do
  grep -qF "$used" "$work/plugins.txt" || fail "runnel plugins does not show $used"
done

for t in "${targets[@]}"; do
  eval "folder=\$folder_$t dir=\$dir_$t"
  conn=offsite-$t
  # Each server gets a backup of its own (names have a resolution of one second).
  rm -rf "$project/backups" "$project/again"
  # Made-up older backups on the server, a .sha256 of one and files of someone else.
  for stamp in 20260101-020000 20260102-020000 20260103-020000; do
    echo "$stamp" > "$dir/data-$stamp.zip"
  done
  echo "sum" > "$dir/data-20260101-020000.zip.sha256"
  echo "old" > "$dir/old-20260101-020000.zip"
  echo "keep" > "$dir/notes.txt"
  chmod 666 "$dir"/*

  echo "== $t: back up, copy to the server, rotate there and check the age"
  result=$("$runnel" run --history none --json "$project/workflows/offsite-$t.workflow.yaml" 2>"$work/log.txt") \
    || { cat "$work/log.txt" >&2; fail "$t: workflow offsite failed"; }
  backup=$(value outputs.NAME <<<"$result")
  [[ $(value outputs.PATH <<<"$result") == "$folder/$backup" ]] || fail "$t: unexpected path $(value outputs.PATH <<<"$result")"
  [[ $(value outputs.SIZE <<<"$result") == $(wc -c <"$project/backups/$backup" | tr -d ' ') ]] || fail "$t: size $(value outputs.SIZE <<<"$result")"
  cmp -s "$project/backups/$backup" "$dir/$backup" || fail "$t: the backup on the server differs"
  [[ $(value outputs.KEPT <<<"$result") == "$backup,data-20260103-020000.zip" ]] || fail "$t: kept $(value outputs.KEPT <<<"$result")"
  [[ $(value outputs.REMOVED <<<"$result") == "data-20260102-020000.zip,data-20260101-020000.zip,data-20260101-020000.zip.sha256" ]] \
    || fail "$t: removed $(value outputs.REMOVED <<<"$result")"
  [[ $(value outputs.NEWEST <<<"$result") == "$backup" ]] || fail "$t: newest on the server $(value outputs.NEWEST <<<"$result")"
  left=$(cd "$dir" && LC_ALL=C ls | tr '\n' ' ')
  [[ $left == "data-20260103-020000.zip $backup notes.txt old-20260101-020000.zip " ]] || fail "$t: files on the server: $left"

  echo "== $t: only upload (rotate: false), then the same again"
  mkdir -p "$project/again"
  cp "$project/backups/$backup" "$project/again/data-20260104-020000.zip"
  result=$("$runnel" run --history none --json "$project/workflows/again-$t.workflow.yaml" 2>"$work/log.txt") \
    || { cat "$work/log.txt" >&2; fail "$t: workflow again failed"; }
  [[ $(value outputs.KEPT <<<"$result") == 0 ]] || fail "$t: rotate: false kept $(value outputs.KEPT <<<"$result")"
  [[ -f $dir/data-20260103-020000.zip && -f $dir/data-20260104-020000.zip ]] || fail "$t: rotate: false removed or did not upload"
  if "$runnel" run --history none "$project/workflows/again-$t.workflow.yaml" >"$work/log.txt" 2>&1; then
    fail "$t: the backup was uploaded twice"
  fi
  grep -q 'already exists' "$work/log.txt" || { cat "$work/log.txt"; fail "$t: no message about the backup on the server"; }

  echo "== $t: an old backup on the server fails the age check"
  if "$runnel" run --history none "$project/workflows/stale-$t.workflow.yaml" >"$work/log.txt" 2>&1; then
    fail "$t: the old backup passed the age check"
  fi
  grep -q "with prefix \"old\" in $conn:$folder, old-20260101-020000.zip, is" "$work/log.txt" \
    || { cat "$work/log.txt"; fail "$t: no message about the old backup"; }
done

echo
echo "All transfer checks passed (${targets[*]})."
