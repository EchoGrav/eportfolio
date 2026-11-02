// model/Export.js — pure helpers for selecting export entries.
// The Service owns file loading, HTML generation, and Chromium. Keeping the
// filtering/date math here makes it testable without Quickshell.
// No `.pragma library` on purpose (Node tests use vm.runInContext).

var SCOPES = ["day", "range", "all"];

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isValidDateKey(key) {
  var s = String(key == null ? "" : key);
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
  if (!m) return false;
  var year = parseInt(m[1], 10);
  var month = parseInt(m[2], 10);
  var day = parseInt(m[3], 10);
  if (month < 1 || month > 12 || day < 1 || day > 31) return false;
  var d = new Date(year, month - 1, day);
  return d.getFullYear() === year && d.getMonth() === month - 1 && d.getDate() === day;
}

function dateKeyFor(date) {
  var d = date || new Date();
  var y = d.getFullYear();
  var m = String(d.getMonth() + 1).padStart(2, "0");
  var day = String(d.getDate()).padStart(2, "0");
  return y + "-" + m + "-" + day;
}

function normalizeScope(value) {
  var s = String(value == null ? "" : value);
  return SCOPES.indexOf(s) !== -1 ? s : "all";
}

function dateKeysForRange(fromKey, toKey) {
  if (!isValidDateKey(fromKey) || !isValidDateKey(toKey)) return [];
  var from = String(fromKey).split("-");
  var to = String(toKey).split("-");
  var cursor = new Date(parseInt(from[0], 10), parseInt(from[1], 10) - 1, parseInt(from[2], 10));
  var end = new Date(parseInt(to[0], 10), parseInt(to[1], 10) - 1, parseInt(to[2], 10));
  if (cursor > end) return [];

  var keys = [];
  // Defensive cap: never build an unbounded array from malformed input.
  while (cursor <= end && keys.length < 10000) {
    keys.push(dateKeyFor(cursor));
    cursor.setDate(cursor.getDate() + 1);
  }
  return keys;
}

function normalizeKeys(keys) {
  var out = [];
  var seen = {};
  if (!Array.isArray(keys)) return out;
  for (var i = 0; i < keys.length; i++) {
    var key = String(keys[i] == null ? "" : keys[i]);
    if (!isValidDateKey(key) || seen[key]) continue;
    seen[key] = true;
    out.push(key);
  }
  return out;
}

// Select the date keys for an export request. `availableKeys` is only used for
// scope "all"; the Service fills it from the days directory.
function selectDateKeys(availableKeys, options) {
  var opts = isPlainObject(options) ? options : {};
  var scope = normalizeScope(opts.scope);

  if (Array.isArray(opts.dateKeys)) {
    return normalizeKeys(opts.dateKeys).sort();
  }
  if (scope === "day") {
    var key = String(opts.dateKey || opts.dateFrom || "");
    return isValidDateKey(key) ? [key] : [];
  }
  if (scope === "range") {
    return dateKeysForRange(opts.dateFrom, opts.dateTo);
  }
  return normalizeKeys(availableKeys).sort();
}

function matchesSubject(entry, subjectFilter) {
  var wanted = String(subjectFilter == null ? "" : subjectFilter).trim();
  if (wanted === "") return true;
  return String(entry && entry.subject != null ? entry.subject : "").trim() === wanted;
}

function matchesScope(entry, options) {
  var opts = isPlainObject(options) ? options : {};
  var scope = normalizeScope(opts.scope);
  var date = String(entry && entry.date != null ? entry.date : "");

  if (scope === "day") {
    var key = String(opts.dateKey || opts.dateFrom || "");
    return date !== "" && date === key;
  }
  if (scope === "range") {
    var from = String(opts.dateFrom || "");
    var to = String(opts.dateTo || "");
    return date !== "" && date >= from && date <= to;
  }
  return true;
}

function filterEntries(entries, options) {
  var opts = isPlainObject(options) ? options : {};
  var list = Array.isArray(entries) ? entries : [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    var entry = list[i];
    if (!isPlainObject(entry)) continue;
    if (!matchesScope(entry, opts)) continue;
    if (!matchesSubject(entry, opts.subjectFilter)) continue;
    out.push(entry);
  }
  return out;
}

function sortEntries(entries) {
  var list = Array.isArray(entries) ? entries.slice() : [];
  list.sort(function(a, b) {
    var byDate = String(a.date || "").localeCompare(String(b.date || ""));
    if (byDate !== 0) return byDate;
    var byTime = String(a.startTime || "").localeCompare(String(b.startTime || ""));
    if (byTime !== 0) return byTime;
    return String(a.subject || "").localeCompare(String(b.subject || ""));
  });
  return list;
}
