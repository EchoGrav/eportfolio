// model/Subjects.js — subject management.
// Pure functions: no imports, no side effects.

function defaults() {
  return {
    schemaVersion: 1,
    subjects: []
  };
}

function migrate(parsed) {
  if (!parsed || typeof parsed !== "object") return defaults();
  var subs = Array.isArray(parsed.subjects) ? parsed.subjects : [];
  return {
    schemaVersion: parsed.schemaVersion || 1,
    subjects: subs.map(function(s) {
      return {
        id: String(s.id || ""),
        name: String(s.name || ""),
        color: String(s.color || "")
      };
    })
  };
}

function normalize(data) {
  var d = migrate(data);
  d.subjects = d.subjects.filter(function(s) {
    return s.id !== "" && s.name !== "";
  });
  return d;
}

function add(subjects, subject) {
  if (!subject || !subject.name) return subjects;
  var newSubject = {
    id: subject.id || ("s" + Date.now()),
    name: String(subject.name),
    color: String(subject.color || "")
  };
  return subjects.concat([newSubject]);
}

function remove(subjects, id) {
  return subjects.filter(function(s) { return s.id !== id; });
}

function findById(subjects, id) {
  for (var i = 0; i < subjects.length; i++) {
    if (subjects[i].id === id) return subjects[i];
  }
  return null;
}
