// Free space for backup.check-space. Plain JavaScript without Node APIs (test/space.test.js
// runs it with node --test). Sizes are to the base 1024: 1 GB = 1024 MB.
'use strict';

const UNITS = { B: 0, KB: 1, MB: 2, GB: 3, TB: 4 };

// parseSize reads a size like 20GB, 500 MB, 1.5TB or 0 and returns bytes; empty is 0.
function parseSize(text) {
  const t = String(text === undefined || text === null ? '' : text).trim();
  if (t === '') {
    return 0;
  }
  const m = /^(\d+(?:\.\d+)?)\s*(B|KB|MB|GB|TB)?$/i.exec(t);
  if (!m || (m[2] === undefined && Number(m[1]) !== 0)) {
    throw new Error('minFree "' + t + '" is no size like 20GB, 500MB or 1.5TB');
  }
  return Math.round(Number(m[1]) * Math.pow(1024, UNITS[(m[2] || 'B').toUpperCase()]));
}

// formatSize writes bytes like 3.2 GB, 500 MB or 12 KB (one decimal place below 10).
function formatSize(bytes) {
  let n = Math.max(0, Number(bytes) || 0);
  let unit = 'B';
  for (const u of ['KB', 'MB', 'GB', 'TB']) {
    if (n < 1024) {
      break;
    }
    n /= 1024;
    unit = u;
  }
  const text = unit === 'B' || n >= 10 ? String(Math.round(n)) : String(Math.round(n * 10) / 10);
  return text + ' ' + unit;
}

// checkSpace compares the free space of system.disk ({ free, total, percentFree }) with
// minFree (a size) and minPercentFree (a number, 0: not checked). folder names the place in
// messages. Returns ok and message (empty if ok).
function checkSpace(disk, minFree, minPercentFree, folder) {
  const bytes = parseSize(minFree);
  const percent = Number(minPercentFree || 0);
  if (!(percent >= 0 && percent <= 100)) {
    throw new Error('minPercentFree "' + minPercentFree + '" is no percentage from 0 to 100');
  }
  if (bytes === 0 && percent === 0) {
    throw new Error('give minFree, minPercentFree or both');
  }
  const free = Number(disk.free);
  const have = 'only ' + formatSize(free) + ' (' + disk.percentFree + ' %) free in ' + folder;
  if (bytes > 0 && free < bytes) {
    return { ok: false, message: have + '; at least ' + formatSize(bytes) + ' are needed' };
  }
  if (percent > 0 && Number(disk.percentFree) < percent) {
    return { ok: false, message: have + '; at least ' + percent + ' % are needed' };
  }
  return { ok: true, message: '' };
}

module.exports = { checkSpace, parseSize, formatSize };
