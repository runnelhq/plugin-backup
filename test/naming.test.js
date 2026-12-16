// Tests for backup/scripts/naming.js: node --test test/
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { backupName, serverPath, verifyFolder, offsite } = require('../backup/scripts/naming.js');
const { select } = require('../backup/scripts/select.js');

test('backupName builds names that backup.rotate recognizes', () => {
  for (const ending of ['zip', 'tar.gz', 'bak']) {
    const name = backupName('erp_db.1', '20261216-020000', ending);
    assert.equal(name, 'erp_db.1-20261216-020000.' + ending);
    assert.deepEqual(select([name], { prefix: 'erp_db.1' }).keep, [name]);
  }
});

test('backupName rejects bad parts', () => {
  for (const prefix of ['', undefined, '-x', 'a/b', 'a\\b', '..', 'a b', 'a*']) {
    assert.throws(() => backupName(prefix, '20261216-020000', 'bak'), /prefix/);
  }
  assert.throws(() => backupName('a', '2026-12-16', 'bak'), /time stamp/);
  assert.throws(() => backupName('a', '20261216-020000', '../x'), /ending/);
});

test('serverPath uses the separator of the folder', () => {
  assert.equal(serverPath('D:\\Backup\\SQL', 'x.bak'), 'D:\\Backup\\SQL\\x.bak');
  assert.equal(serverPath('D:\\Backup\\SQL\\', 'x.bak'), 'D:\\Backup\\SQL\\x.bak');
  assert.equal(serverPath('D:\\', 'x.bak'), 'D:\\x.bak');
  assert.equal(serverPath('\\\\nas\\backup', 'x.bak'), '\\\\nas\\backup\\x.bak');
  assert.equal(serverPath('/var/opt/mssql/backup/', 'x.bak'), '/var/opt/mssql/backup/x.bak');
  assert.equal(serverPath('/', 'x.bak'), '/x.bak');
  assert.equal(serverPath('Backup', 'x.bak'), 'Backup\\x.bak');
  assert.throws(() => serverPath('  ', 'x.bak'), /folder/);
});

test('verifyFolder is a subfolder named after the backup', () => {
  assert.deepEqual(verifyFolder('backups/data-20261216-020000.zip', 'work'), { name: 'data-20261216-020000.zip', folder: 'work/data-20261216-020000.zip.verify' });
  assert.equal(verifyFolder('D:\\backup\\data-20261216-020000.tar.gz', 'D:\\work\\').folder, 'D:\\work/data-20261216-020000.tar.gz.verify');
  assert.equal(verifyFolder('x.tgz', 'w').name, 'x.tgz');
  for (const bad of ['erp-20261216-020000.bak', 'a b.zip', 'x*.zip', '.zip', 'backups/', '']) {
    assert.throws(() => verifyFolder(bad, 'work'), /no archive/, bad);
  }
  assert.throws(() => verifyFolder('x.zip', ' '), /workFolder/);
});

test('offsite splits the backup and joins the folder on the server', () => {
  assert.deepEqual(offsite('backups/data-20261216-020000.zip', '/backup/data/'), {
    name: 'data-20261216-020000.zip',
    prefix: 'data',
    localFolder: 'backups',
    folder: '/backup/data',
    path: '/backup/data/data-20261216-020000.zip',
  });
  const w = offsite('D:\\backup\\my-db-20261216-020000.bak', 'sql');
  assert.equal(w.prefix, 'my-db');
  assert.equal(w.localFolder, 'D:\\backup');
  assert.equal(w.path, 'sql/my-db-20261216-020000.bak');
  assert.equal(offsite('D:\\x-20261216-020000.tar.gz', '/').path, '/x-20261216-020000.tar.gz');
  assert.equal(offsite('D:\\x-20261216-020000.tar.gz', '/').localFolder, 'D:\\');
  assert.equal(offsite('x-20261216-020000.zip', '.').localFolder, '.');
  assert.equal(offsite('/x-20261216-020000.zip', '.').localFolder, '/');
  assert.throws(() => offsite('backups/data.zip', '/b'), /is no backup of this plugin/);
  assert.throws(() => offsite('backups/data-20261216-020000.zip', ' '), /folder must not be empty/);
  assert.throws(() => offsite('backups/data-20261216-020000.zip', 'a\\b'), /must use \//);
});
