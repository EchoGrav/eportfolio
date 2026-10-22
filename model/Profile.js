// model/Profile.js — student profile model.
// Pure functions: no imports, no side effects.

var DEFAULTS = {
  schemaVersion: 1,
  student: "",
  school: "",
  className: ""
};

function defaults() {
  return {
    schemaVersion: 1,
    student: DEFAULTS.student,
    school: DEFAULTS.school,
    className: DEFAULTS.className
  };
}

function migrate(parsed) {
  if (!parsed || typeof parsed !== "object") return defaults();
  return {
    schemaVersion: parsed.schemaVersion || 1,
    student: String(parsed.student || ""),
    school: String(parsed.school || ""),
    className: String(parsed.className || "")
  };
}

function normalize(data) {
  var d = migrate(data);
  d.student = String(d.student || "").trim();
  d.school = String(d.school || "").trim();
  d.className = String(d.className || "").trim();
  return d;
}

function isComplete(data) {
  var d = normalize(data);
  return d.student !== "" && d.school !== "" && d.className !== "";
}
