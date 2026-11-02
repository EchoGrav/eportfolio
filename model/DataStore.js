// model/DataStore.js — storage abstraction and helpers.
// Pure functions: no imports, no side effects.

var SCHEMA_VERSIONS = { profile: 1, subjects: 1, day: 2, journal: 1, schedule: 2, config: 1 };

function stripComments(raw) {
  var source = String(raw == null ? "" : raw);
  var out = "";
  var inString = false;
  var escaped = false;
  var i = 0;
  while (i < source.length) {
    var c = source.charAt(i);
    var n = source.charAt(i + 1);
    if (inString) {
      out += c;
      if (escaped) escaped = false;
      else if (c === "\\") escaped = true;
      else if (c === '"') inString = false;
      i++;
      continue;
    }
    if (c === '"') {
      inString = true;
      out += c;
      i++;
      continue;
    }
    if (c === "/" && n === "/") {
      i += 2;
      while (i < source.length && source.charAt(i) !== "\n") i++;
      continue;
    }
    if (c === "/" && n === "*") {
      i += 2;
      while (i < source.length && !(source.charAt(i) === "*" && source.charAt(i + 1) === "/")) i++;
      i += 2;
      continue;
    }
    out += c;
    i++;
  }
  return out;
}

function parseJSON(raw) {
  try {
    return JSON.parse(stripComments(raw));
  } catch (e) {
    return null;
  }
}

function stringifyJSON(data) {
  try {
    return JSON.stringify(data, null, 2);
  } catch (e) {
    return "{}";
  }
}

function todayKey() {
  return todayKeyFor(new Date());
}

function todayKeyFor(date) {
  var d = date || new Date();
  var y = d.getFullYear();
  var m = String(d.getMonth() + 1).padStart(2, "0");
  var dd = String(d.getDate()).padStart(2, "0");
  return y + "-" + m + "-" + dd;
}

// Strict YYYY-MM-DD validation (including real calendar days).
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

function dateKeyToDate(key) {
  if (!isValidDateKey(key)) return null;
  var parts = String(key).split("-");
  return new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10));
}

function isFutureVersion(parsed, kind) {
  if (!parsed || typeof parsed !== "object") return false;
  var fileVer = parsed.schemaVersion || 1;
  var currentVer = SCHEMA_VERSIONS[kind] || 1;
  return fileVer > currentVer;
}
