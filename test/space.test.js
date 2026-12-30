// Tests for backup/scripts/space.js: node --test test/
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { checkSpace, parseSize, formatSize } = require('../backup/scripts/space.js');

const GB = 1024 ** 3;

test('sizes', () => {
  assert.equal(parseSize('20GB'), 20 * GB);
  assert.equal(parseSize('500 mb'), 500 * 1024 ** 2);
  assert.equal(parseSize('1.5TB'), 1.5 * 1024 ** 4);
  assert.equal(parseSize('12KB'), 12 * 1024);
  assert.equal(parseSize('100B'), 100);
  assert.equal(parseSize('0'), 0);
  assert.equal(parseSize(''), 0);
  assert.equal(parseSize(undefined), 0);
  for (const bad of ['20', 'GB', '-1GB', '20 GiB', '1,5GB', '20GB free']) {
    assert.throws(() => parseSize(bad), /minFree/, bad);
  }
  assert.equal(formatSize(3.2 * GB), '3.2 GB');
  assert.equal(formatSize(20 * GB), '20 GB');
  assert.equal(formatSize(500 * 1024 ** 2), '500 MB');
  assert.equal(formatSize(1023), '1023 B');
  assert.equal(formatSize(1.5 * 1024 ** 4), '1.5 TB');
});

test('enough space', () => {
  const disk = { free: 50 * GB, total: 100 * GB, percentFree: 50 };
  assert.deepEqual(checkSpace(disk, '20GB', 0, 'D:\\backup'), { ok: true, message: '' });
  assert.deepEqual(checkSpace(disk, '', 10, 'D:\\backup'), { ok: true, message: '' });
  assert.deepEqual(checkSpace(disk, '50GB', 50, 'D:\\backup'), { ok: true, message: '' });
});

test('too little space names what is free and what is needed', () => {
  const disk = { free: 3.2 * GB, total: 78 * GB, percentFree: 4.1 };
  assert.deepEqual(checkSpace(disk, '20GB', 0, 'D:\\backup'), {
    ok: false,
    message: 'only 3.2 GB (4.1 %) free in D:\\backup; at least 20 GB are needed',
  });
  assert.deepEqual(checkSpace(disk, '1GB', 10, 'D:\\backup'), {
    ok: false,
    message: 'only 3.2 GB (4.1 %) free in D:\\backup; at least 10 % are needed',
  });
});

test('limits must be given and valid', () => {
  const disk = { free: GB, total: 2 * GB, percentFree: 50 };
  assert.throws(() => checkSpace(disk, '', 0, 'x'), /minFree, minPercentFree or both/);
  assert.throws(() => checkSpace(disk, '0', 0, 'x'), /minFree, minPercentFree or both/);
  assert.throws(() => checkSpace(disk, '', 101, 'x'), /minPercentFree/);
  assert.throws(() => checkSpace(disk, '', -1, 'x'), /minPercentFree/);
});
