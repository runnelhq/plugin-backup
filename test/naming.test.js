// Tests for backup/scripts/naming.js: node --test test/
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { backupName, serverPath } = require('../backup/scripts/naming.js');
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
