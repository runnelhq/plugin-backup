// Names and paths of backups: <prefix>-yyyyMMdd-HHmmss.<ending>, the pattern that
// backup.rotate keeps generations of (scripts/select.js). Used through core.script by
// backup.folder and backup.sqlserver; plain JavaScript, tested with node --test
// (test/naming.test.js).
'use strict';

const PREFIX = /^[A-Za-z0-9][A-Za-z0-9_.-]*$/;
const STAMP = /^\d{8}-\d{6}$/;
const ENDING = /^[a-z0-9]+(\.[a-z0-9]+)*$/;

// backupName returns the name of a backup; stamp is yyyyMMdd-HHmmss (formatDate in the
// action, so that the time is that of the run, in local time).
function backupName(prefix, stamp, ending) {
  const p = String(prefix === undefined || prefix === null ? '' : prefix);
  if (!PREFIX.test(p)) {
    throw new Error('prefix "' + p + '" is not allowed: use letters, digits, _, . and -, starting with a letter or digit');
  }
  if (!STAMP.test(String(stamp))) {
    throw new Error('time stamp "' + stamp + '" is not yyyyMMdd-HHmmss');
  }
  if (!ENDING.test(String(ending))) {
    throw new Error('ending "' + ending + '" is not allowed');
  }
  return p + '-' + stamp + '.' + ending;
}

// serverPath joins a folder on another computer (e.g. the SQL Server) and a name with
// the separator the folder uses: \ for D:\backup or \\server\share, / for /var/backup;
// \ if the folder has none.
function serverPath(folder, name) {
  let f = String(folder === undefined || folder === null ? '' : folder).trim();
  if (f === '') {
    throw new Error('folder must not be empty');
  }
  const sep = f.includes('\\') ? '\\' : f.includes('/') ? '/' : '\\';
  while (f.length > 1 && (f.endsWith('\\') || f.endsWith('/')) && !/^\\\\$/.test(f)) {
    f = f.slice(0, -1);
  }
  if (f === '/' || f === '\\') {
    return f + name;
  }
  return f + sep + name;
}

// ARCHIVE is a backup archive that backup.verify can unpack, with a name that is safe as
// the name of a folder (no wildcards, no separators).
const ARCHIVE = /^[A-Za-z0-9][A-Za-z0-9_.-]*\.(zip|tar\.gz|tgz|tar)$/;

// verifyFolder returns the folder backup.verify unpacks a backup into: a subfolder of
// workFolder named after the backup, so that removing it afterwards cannot touch
// anything else in workFolder.
function verifyFolder(path, workFolder) {
  const p = String(path === undefined || path === null ? '' : path);
  const name = p.split(/[\\/]/).pop();
  if (!ARCHIVE.test(name)) {
    throw new Error('"' + name + '" is no archive backup.verify can check: a .zip, .tar.gz, .tgz or .tar with letters, digits, _, . and - in its name (for .bak files of SQL Server, use verify of backup.sqlserver)');
  }
  const w = String(workFolder === undefined || workFolder === null ? '' : workFolder).trim();
  if (w === '') {
    throw new Error('workFolder must not be empty');
  }
  return { name, folder: w.replace(/[\\/]+$/, '') + '/' + name + '.verify' };
}

// BACKUP is the name of a backup of this plugin; the first group is its prefix.
const BACKUP = /^([A-Za-z0-9][A-Za-z0-9_.-]*)-\d{8}-\d{6}\.[A-Za-z0-9]+(\.[A-Za-z0-9]+)*$/;

// offsite returns the names and folders backup.offsite works with: the name and prefix
// of the backup at path, the local folder it is in, the folder on the server without a
// trailing / and the path of the backup there.
function offsite(path, folder) {
  const p = String(path === undefined || path === null ? '' : path).trim();
  const parts = p.split(/[\\/]/);
  const name = parts.pop();
  const m = BACKUP.exec(name);
  if (!m) {
    throw new Error('"' + name + '" is no backup of this plugin: names like <prefix>-yyyyMMdd-HHmmss.<ending>, as backup.folder and backup.sqlserver make them');
  }
  let local = p.slice(0, p.length - name.length);
  if (local === '') {
    local = '.';
  } else if (local.length > 1 && !/^[A-Za-z]:[\\/]$/.test(local) && !/^[\\/]+$/.test(local)) {
    local = local.slice(0, -1);
  }
  let f = String(folder === undefined || folder === null ? '' : folder).trim();
  if (f === '') {
    throw new Error('folder must not be empty');
  }
  if (f.includes('\\')) {
    throw new Error('folder "' + f + '" on the server must use / as separator');
  }
  f = f.replace(/\/+$/, '');
  const remote = (f === '' ? '' : f) + '/' + name;
  return { name, prefix: m[1], localFolder: local, folder: f === '' ? '/' : f, path: remote };
}

module.exports = { backupName, serverPath, verifyFolder, offsite };
