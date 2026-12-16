// Chooses which backups of a folder to keep, by generations (keep the last n, the
// newest of each of the last n days, ISO weeks, months and years). Used by
// backup.select (actions/select.action.yaml) through core.script.
//
// Plain JavaScript without Node APIs and without the clock: the time of a backup comes
// from its name (<prefix>-yyyyMMdd-HHmmss.<ending>), so the result does not depend on
// time zones or on when the files were last changed. test/select.test.js runs it with
// node --test.
'use strict';

const SIDECAR = '.sha256';
const PREFIX = /^[A-Za-z0-9][A-Za-z0-9_.-]*$/;
const RULES = ['keepLast', 'daily', 'weekly', 'monthly', 'yearly'];

function escapeRegExp(text) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

// stamp checks a time stamp yyyyMMdd-HHmmss and returns its parts, or null.
function stamp(text) {
  const m = /^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$/.exec(text);
  if (!m) {
    return null;
  }
  const [y, mo, d, h, mi, s] = m.slice(1).map(Number);
  const date = new Date(Date.UTC(y, mo - 1, d));
  if (date.getUTCFullYear() !== y || date.getUTCMonth() !== mo - 1 || date.getUTCDate() !== d) {
    return null;
  }
  if (h > 23 || mi > 59 || s > 59) {
    return null;
  }
  return { y, mo, d };
}

// isoWeek returns the ISO 8601 week of a day as "2026-W51" (weeks start on Monday;
// the first week of a year is the one with its first Thursday).
function isoWeek(y, mo, d) {
  const date = new Date(Date.UTC(y, mo - 1, d));
  const weekday = date.getUTCDay() || 7;
  date.setUTCDate(date.getUTCDate() + 4 - weekday);
  const year = date.getUTCFullYear();
  const week = Math.ceil(((date - Date.UTC(year, 0, 1)) / 86400000 + 1) / 7);
  return year + '-W' + String(week).padStart(2, '0');
}

const pad = (n) => String(n).padStart(2, '0');
const KEYS = {
  daily: (p) => p.y + '-' + pad(p.mo) + '-' + pad(p.d),
  weekly: (p) => isoWeek(p.y, p.mo, p.d),
  monthly: (p) => p.y + '-' + pad(p.mo),
  yearly: (p) => String(p.y),
};

function count(policy, rule) {
  const value = policy[rule] === undefined || policy[rule] === null ? 0 : Number(policy[rule]);
  if (!Number.isInteger(value) || value < 0) {
    throw new Error(rule + ' must be a whole number of 0 or more, not ' + policy[rule]);
  }
  return value;
}

// checkPrefix throws if a prefix is not allowed.
function checkPrefix(prefix) {
  if (!PREFIX.test(prefix)) {
    throw new Error('prefix "' + prefix + '" is not allowed: use letters, digits, _, . and -, starting with a letter or digit');
  }
}

// parseBackups splits names into the backups of a prefix (newest first, with their time
// stamp and its parts), their .sha256 files by backup name, and all other names.
function parseBackups(names, prefix) {
  checkPrefix(prefix);
  const pattern = new RegExp('^' + escapeRegExp(prefix) + '-(\\d{8}-\\d{6})\\.[A-Za-z0-9.]+$');

  const backups = [];
  const sidecars = new Map();
  const ignored = [];
  for (const name of names || []) {
    const text = String(name);
    if (text.endsWith(SIDECAR) && pattern.test(text.slice(0, -SIDECAR.length))) {
      sidecars.set(text.slice(0, -SIDECAR.length), text);
      continue;
    }
    const m = pattern.exec(text);
    const parts = m && !text.endsWith(SIDECAR) ? stamp(m[1]) : null;
    if (!parts) {
      ignored.push(text);
      continue;
    }
    backups.push({ name: text, stamp: m[1], parts });
  }
  backups.sort((a, b) => (a.stamp === b.stamp ? (a.name < b.name ? 1 : -1) : a.stamp < b.stamp ? 1 : -1));

  return { backups, sidecars, ignored };
}

// newest returns the newest backup of a prefix as { name, stamp } (stamp yyyyMMdd-HHmmss,
// local time of the run that made it), or null if there is none.
function newest(names, prefix) {
  const { backups } = parseBackups(names, String(prefix || ''));
  return backups.length > 0 ? { name: backups[0].name, stamp: backups[0].stamp } : null;
}

// select splits the names of a folder into backups to keep and to remove.
// policy: prefix and the counts keepLast, daily, weekly, monthly and yearly.
// Returns keep and remove (names, newest first; remove includes the .sha256 files of the
// removed backups), ignored (names that are no backups of this prefix; they are never
// removed) and reasons (per kept backup the rules that keep it).
function select(names, policy) {
  const prefix = String(policy.prefix || '');
  checkPrefix(prefix);
  const counts = {};
  for (const rule of RULES) {
    counts[rule] = count(policy, rule);
  }
  const { backups, sidecars, ignored } = parseBackups(names, prefix);

  const reasons = {};
  const keepFor = (b, rule) => {
    (reasons[b.name] = reasons[b.name] || []).push(rule);
  };
  if (backups.length > 0) {
    keepFor(backups[0], 'newest');
  }
  backups.slice(0, counts.keepLast).forEach((b) => keepFor(b, 'keepLast'));
  for (const rule of ['daily', 'weekly', 'monthly', 'yearly']) {
    const seen = new Set();
    for (const b of backups) {
      if (seen.size >= counts[rule]) {
        break;
      }
      const key = KEYS[rule](b.parts);
      if (!seen.has(key)) {
        seen.add(key);
        keepFor(b, rule);
      }
    }
  }

  const keep = [];
  const remove = [];
  for (const b of backups) {
    if (reasons[b.name]) {
      keep.push(b.name);
    } else {
      remove.push(b.name);
      if (sidecars.has(b.name)) {
        remove.push(sidecars.get(b.name));
      }
    }
    sidecars.delete(b.name);
  }
  ignored.push(...sidecars.values()); // .sha256 without its backup: not ours to remove
  ignored.sort();
  return { keep, remove, ignored, reasons };
}

module.exports = { select, newest, isoWeek };
