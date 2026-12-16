// Tests for backup/scripts/select.js, the rules of backup.rotate: node --test test/
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { select, isoWeek } = require('../backup/scripts/select.js');

const policy = (more) => ({ prefix: 'data', keepLast: 0, daily: 0, weekly: 0, monthly: 0, yearly: 0, ...more });

// days returns one backup name per day, from the newest day backwards.
function days(start, n, time = '020000') {
  const names = [];
  const d = new Date(Date.UTC(...start));
  for (let i = 0; i < n; i++) {
    const s = d.toISOString().slice(0, 10).replaceAll('-', '');
    names.push('data-' + s + '-' + time + '.zip');
    d.setUTCDate(d.getUTCDate() - 1);
  }
  return names;
}

test('always keeps the newest backup, even with all counts 0', () => {
  const r = select(['data-20261201-020000.zip', 'data-20261202-020000.zip'], policy());
  assert.deepEqual(r.keep, ['data-20261202-020000.zip']);
  assert.deepEqual(r.remove, ['data-20261201-020000.zip']);
  assert.deepEqual(r.reasons['data-20261202-020000.zip'], ['newest']);
});

test('keepLast keeps the newest n', () => {
  const r = select(days([2026, 11, 15], 5), policy({ keepLast: 3 }));
  assert.deepEqual(r.keep, ['data-20261215-020000.zip', 'data-20261214-020000.zip', 'data-20261213-020000.zip']);
  assert.equal(r.remove.length, 2);
});

test('daily keeps the newest backup of each day', () => {
  const names = ['data-20261215-020000.zip', 'data-20261215-140000.zip', 'data-20261214-020000.zip', 'data-20261213-020000.zip'];
  const r = select(names, policy({ daily: 2 }));
  assert.deepEqual(r.keep, ['data-20261215-140000.zip', 'data-20261214-020000.zip']);
  assert.deepEqual(r.remove, ['data-20261215-020000.zip', 'data-20261213-020000.zip']);
});

test('days without backup do not count', () => {
  const names = ['data-20261215-020000.zip', 'data-20261210-020000.zip', 'data-20261201-020000.zip'];
  const r = select(names, policy({ daily: 2 }));
  assert.deepEqual(r.keep, ['data-20261215-020000.zip', 'data-20261210-020000.zip']);
});

test('7 daily, 4 weekly, 12 monthly over 400 days', () => {
  const r = select(days([2026, 11, 15], 400), policy({ daily: 7, weekly: 4, monthly: 12 }));
  // 7 days (15.–9.12.); weeks 51 to 48: the newest of 51 and 50 (15.12., 13.12.) are kept
  // already, so 2 more (6.12., 29.11.); months 12/2026 to 1/2026: 11 more (the last day of
  // each month 11/2026 … 1/2026).
  assert.equal(r.keep.length, 7 + 2 + 11);
  assert.ok(r.keep.includes('data-20261206-020000.zip'));
  assert.ok(r.keep.includes('data-20261129-020000.zip'));
  assert.ok(!r.keep.includes('data-20261122-020000.zip'));
  assert.deepEqual(r.reasons['data-20261130-020000.zip'], ['monthly']);
  assert.ok(r.keep.includes('data-20260131-020000.zip'));
  assert.ok(!r.keep.includes('data-20251231-020000.zip'));
  assert.equal(r.keep.length + r.remove.length, 400);
});

test('yearly keeps the newest backup of each year', () => {
  const names = ['data-20261215-020000.zip', 'data-20251231-020000.zip', 'data-20250101-020000.zip', 'data-20241231-020000.zip'];
  const r = select(names, policy({ yearly: 2 }));
  assert.deepEqual(r.keep, ['data-20261215-020000.zip', 'data-20251231-020000.zip']);
});

test('ISO weeks across the turn of the year', () => {
  assert.equal(isoWeek(2026, 12, 31), '2026-W53');
  assert.equal(isoWeek(2027, 1, 3), '2026-W53');
  assert.equal(isoWeek(2027, 1, 4), '2027-W01');
  assert.equal(isoWeek(2024, 12, 30), '2025-W01');
  const r = select(['data-20270103-020000.zip', 'data-20261228-020000.zip', 'data-20261227-020000.zip'], policy({ weekly: 2 }));
  assert.deepEqual(r.keep, ['data-20270103-020000.zip', 'data-20261227-020000.zip']);
});

test('leaves other files alone', () => {
  const names = [
    'data-20261215-020000.zip',
    'data-20261214-020000.zip',
    'data-notes.txt',
    'data-20261399-020000.zip', // no valid date
    'data-20261214-250000.zip', // no valid time
    'database-20261201-020000.zip', // another prefix
    'data-20261201-020000', // no ending
    'readme.txt',
  ];
  const r = select(names, policy());
  assert.deepEqual(r.keep, ['data-20261215-020000.zip']);
  assert.deepEqual(r.remove, ['data-20261214-020000.zip']);
  assert.equal(r.ignored.length, 6);
});

test('removes the .sha256 of a removed backup, keeps orphans', () => {
  const names = [
    'data-20261215-020000.zip',
    'data-20261215-020000.zip.sha256',
    'data-20261214-020000.tar.gz',
    'data-20261214-020000.tar.gz.sha256',
    'data-20261201-020000.zip.sha256',
  ];
  const r = select(names, policy());
  assert.deepEqual(r.keep, ['data-20261215-020000.zip']);
  assert.deepEqual(r.remove, ['data-20261214-020000.tar.gz', 'data-20261214-020000.tar.gz.sha256']);
  assert.deepEqual(r.ignored, ['data-20261201-020000.zip.sha256']);
});

test('a prefix with regular expression characters is taken literally', () => {
  const r = select(['a.b-20261215-020000.zip', 'axb-20261214-020000.zip'], { prefix: 'a.b' });
  assert.deepEqual(r.keep, ['a.b-20261215-020000.zip']);
  assert.deepEqual(r.ignored, ['axb-20261214-020000.zip']);
});

test('rejects bad prefixes and counts', () => {
  for (const prefix of ['', '-x', 'a/b', 'a*', '..\\x', 'a b']) {
    assert.throws(() => select([], { prefix }), /prefix/);
  }
  assert.throws(() => select([], policy({ daily: -1 })), /daily must be/);
  assert.throws(() => select([], policy({ weekly: 1.5 })), /weekly must be/);
});

test('an empty folder gives empty lists', () => {
  assert.deepEqual(select([], policy({ daily: 7 })), { keep: [], remove: [], ignored: [], reasons: {} });
});
