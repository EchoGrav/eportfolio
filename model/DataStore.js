// model/DataStore.js — storage abstraction and helpers.
// Pure functions: no imports, no side effects.

var SCHEMA_VERSIONS = { profile: 1, subjects: 1, day: 1, schedule: 2 };

function parseJSON(raw) {
  try {
    return JSON.parse(raw);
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
  var d = new Date();
  var y = d.getFullYear();
  var m = String(d.getMonth() + 1).padStart(2, "0");
  var dd = String(d.getDate()).padStart(2, "0");
  return y + "-" + m + "-" + dd;
}

function todayKeyFor(date) {
  var d = date || new Date();
  var y = d.getFullYear();
  var m = String(d.getMonth() + 1).padStart(2, "0");
  var dd = String(d.getDate()).padStart(2, "0");
  return y + "-" + m + "-" + dd;
}

function isFutureVersion(parsed, kind) {
  if (!parsed || typeof parsed !== "object") return false;
  var fileVer = parsed.schemaVersion || 1;
  var currentVer = SCHEMA_VERSIONS[kind] || 1;
  return fileVer > currentVer;
}
