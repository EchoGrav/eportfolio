// model/Subjects.js — subject management.
// Pure functions: no imports, no side effects.

var CURRENT_VERSION = 1;

function defaults() {
  return {
    schemaVersion: CURRENT_VERSION,
    subjects: []
  };
}

function migrate(data) {
  var report = migrateReport(data);
  return report === null ? null : report.value;
}

function migrateReport(parsed) {
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { value: defaults(), droppedSubjects: 0 };
  }
  var version = Number(parsed.schemaVersion) || 0;
  if (version > CURRENT_VERSION) return null;
  var subs = Array.isArray(parsed.subjects) ? parsed.subjects : [];
  var subjects = [];
  var droppedSubjects = 0;
  for (var i = 0; i < subs.length; i++) {
    var s = subs[i];
    if (!s || typeof s !== "object" || Array.isArray(s)) {
      droppedSubjects++;
      continue;
    }
    var subject = {
      id: String(s.id || ""),
      name: String(s.name || ""),
      color: String(s.color || "")
    };
    if (subject.id === "" || subject.name === "") {
      droppedSubjects++;
      continue;
    }
    subjects.push(subject);
  }
  return {
    value: { schemaVersion: CURRENT_VERSION, subjects: subjects },
    droppedSubjects: droppedSubjects
  };
}

function normalize(data) {
  var migrated = migrate(data);
  return migrated || defaults();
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
