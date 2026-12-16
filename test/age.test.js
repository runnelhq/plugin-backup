// Tests for backup/scripts/age.js: node --test test/
'use strict';

// A time zone with summer time, before the first Date is made.
process.env.TZ = 'Europe/Berlin';

const test = require('node:test');
const assert = require('node:assert/strict');
const { checkAge, parseDuration, formatDuration } = require('../backup/scripts/age.js');
const { newest } = require('../backup/scripts/select.js');

const where = 'with prefix "data" in backups';

test('durations', () => {
  assert.equal(parseDuration('26h'), 26 * 3600);
  assert.equal(parseDuration('2d'), 2 * 86400);
  assert.equal(parseDuration('1h30m'), 5400);
  assert.equal(parseDuration(' 90m '), 5400);
  for (const bad of ['', '0h', 'h', '26', '1.5h', '-1h', '1h 30m', '30m1h', undefined]) {
    assert.throws(() => parseDuration(bad), /maxAge/, String(bad));
  }
  assert.equal(formatDuration(45), '45s');
  assert.equal(formatDuration(5 * 3600 + 12 * 60 + 7), '5h12m');
  assert.equal(formatDuration(86400 + 7200 + 300), '1d2h5m');
  assert.equal(formatDuration(86400), '1d');
});

test('newest picks the newest backup of the prefix', () => {
  const names = ['data-20261214-020000.zip', 'data-20261216-020000.zip', 'data-20261216-020000.zip.sha256', 'database-20261217-020000.zip', 'readme.txt'];
  assert.deepEqual(newest(names, 'data'), { name: 'data-20261216-020000.zip', stamp: '20261216-020000' });
  assert.equal(newest(['readme.txt'], 'data'), null);
  assert.throws(() => newest([], '../x'), /prefix/);
});

test('a fresh backup is ok', () => {
  const r = checkAge({ name: 'data-20261216-020000.zip', stamp: '20261216-020000' }, new Date(2026, 11, 16, 7, 12, 30), '26h', where);
  assert.equal(r.ok, true);
  assert.equal(r.age, '5h12m');
  assert.equal(r.ageSeconds, 5 * 3600 + 12 * 60 + 30);
  assert.equal(r.message, '');
  assert.equal(r.time.getTime(), new Date(2026, 11, 16, 2, 0, 0).getTime());
});

test('an old backup fails with a message', () => {
  const r = checkAge({ name: 'data-20261214-020000.zip', stamp: '20261214-020000' }, new Date(2026, 11, 16, 7, 0, 0), '26h', where);
  assert.equal(r.ok, false);
  assert.equal(r.age, '2d5h');
  assert.equal(r.message, 'the newest backup with prefix "data" in backups, data-20261214-020000.zip, is 2d5h old; at most 1d2h is allowed');
});

test('exactly maxAge is still ok', () => {
  const r = checkAge({ name: 'x', stamp: '20261215-020000' }, new Date(2026, 11, 16, 4, 0, 0), '26h', where);
  assert.equal(r.ok, true);
});

test('no backup fails', () => {
  const r = checkAge(null, new Date(), '26h', where);
  assert.equal(r.ok, false);
  assert.match(r.message, /^no backup with prefix "data" in backups/);
});

test('summer and winter time count in real hours', () => {
  // 25.10.2026: at 3:00 summer time the clock goes back to 2:00.
  const autumn = checkAge({ name: 'x', stamp: '20261025-013000' }, new Date(2026, 9, 25, 3, 30, 0), '26h', where);
  assert.equal(autumn.age, '3h');
  // 29.03.2026: at 2:00 the clock goes forward to 3:00.
  const spring = checkAge({ name: 'x', stamp: '20260329-013000' }, new Date(2026, 2, 29, 3, 30, 0), '26h', where);
  assert.equal(spring.age, '1h');
});

test('a backup from the future counts as age 0', () => {
  const r = checkAge({ name: 'x', stamp: '20261216-030000' }, new Date(2026, 11, 16, 2, 59, 0), '1h', where);
  assert.equal(r.ok, true);
  assert.equal(r.age, '0s');
});
