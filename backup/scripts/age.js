// Age of the newest backup, for backup.check-age. Plain JavaScript without Node APIs; the
// current time comes in as a parameter, so the result depends only on the inputs
// (test/age.test.js runs it with node --test). The time of a backup is the local time in
// its name (yyyyMMdd-HHmmss); Date turns it into a point in time with the time zone of
// the computer, so a change between summer and winter time counts correctly.
'use strict';

const UNITS = { d: 86400, h: 3600, m: 60, s: 1 };

// parseDuration reads a duration like 26h, 2d, 1h30m or 90m and returns seconds.
function parseDuration(text) {
  const t = String(text === undefined || text === null ? '' : text).trim();
  const m = /^(?:(\d+)d)?(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$/.exec(t);
  const seconds = m ? (Number(m[1] || 0) * UNITS.d + Number(m[2] || 0) * UNITS.h + Number(m[3] || 0) * UNITS.m + Number(m[4] || 0)) : 0;
  if (!m || t === '' || seconds <= 0) {
    throw new Error('maxAge "' + t + '" is no duration like 26h, 2d or 1h30m');
  }
  return seconds;
}

// formatDuration writes seconds like 1d2h5m, 5h12m or 45s (seconds only under a minute).
function formatDuration(seconds) {
  let rest = Math.max(0, Math.floor(seconds));
  if (rest < 60) {
    return rest + 's';
  }
  let out = '';
  for (const unit of ['d', 'h', 'm']) {
    const n = Math.floor(rest / UNITS[unit]);
    rest -= n * UNITS[unit];
    if (n > 0) {
      out += n + unit;
    }
  }
  return out;
}

// localTime turns a stamp yyyyMMdd-HHmmss into a Date in the local time zone.
function localTime(stamp) {
  const m = /^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$/.exec(String(stamp));
  if (!m) {
    throw new Error('time stamp "' + stamp + '" is not yyyyMMdd-HHmmss');
  }
  const [y, mo, d, h, mi, s] = m.slice(1).map(Number);
  return new Date(y, mo - 1, d, h, mi, s);
}

// checkAge compares the newest backup ({ name, stamp } or null, from newest in
// scripts/select.js) with now and maxAge. where names the folder and prefix in messages.
// Returns ok, newest (name or ''), time (Date or null), age (text), ageSeconds and
// message (empty if ok). A backup from the future (clocks out of step) counts as age 0.
function checkAge(newest, now, maxAge, where) {
  const limit = parseDuration(maxAge);
  if (!(now instanceof Date) || isNaN(now.getTime())) {
    throw new Error('now must be a date');
  }
  if (!newest) {
    return {
      ok: false,
      newest: '',
      time: null,
      age: '',
      ageSeconds: -1,
      message: 'no backup ' + where + ' (names like <prefix>-yyyyMMdd-HHmmss.<ending>)',
    };
  }
  const time = localTime(newest.stamp);
  const seconds = Math.max(0, Math.floor((now.getTime() - time.getTime()) / 1000));
  const ok = seconds <= limit;
  return {
    ok,
    newest: newest.name,
    time,
    age: formatDuration(seconds),
    ageSeconds: seconds,
    message: ok ? '' : 'the newest backup ' + where + ', ' + newest.name + ', is ' + formatDuration(seconds) + ' old; at most ' + formatDuration(limit) + ' is allowed',
  };
}

module.exports = { checkAge, parseDuration, formatDuration, localTime };
