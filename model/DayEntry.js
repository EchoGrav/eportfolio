// DayEntry.js — Create, validate, and normalize day/lesson entries.
//
// Day entries live in ~/.local/state/eportfolio/days/YYYY-MM-DD.json.
// This module provides pure functions; the Service owns the FileView.

.pragma library

var CURRENT_VERSION = 1

var STATUS_MISSING = "missing"
var STATUS_DRAFT = "draft"
var STATUS_COMPLETED = "completed"

function defaults() {
  return {
    schemaVersion: CURRENT_VERSION,
    date: "",
    lessons: []
  }
}

function defaultsForDate(dateKey) {
  return {
    schemaVersion: CURRENT_VERSION,
    date: String(dateKey || ""),
    lessons: []
  }
}

function migrate(data) {
  if (!data || typeof data !== "object") return defaults()
  var v = Number(data.schemaVersion) || 0
  if (v > CURRENT_VERSION) return null
  if (v < CURRENT_VERSION) {
    // future migrations go here
  }
  return normalize(data)
}

function normalize(raw) {
  var d = raw && typeof raw === "object" ? raw : {}
  var list = Array.isArray(d.lessons) ? d.lessons : []
  var lessons = []
  for (var i = 0; i < list.length; i++) {
    var l = normalizeLesson(list[i])
    if (l) lessons.push(l)
  }
  return {
    schemaVersion: CURRENT_VERSION,
    date: String(d.date || ""),
    lessons: lessons
  }
}

function generateId() {
  var t = Date.now()
  var r = Math.floor(Math.random() * 10000)
  return t.toString(36) + "-" + r.toString(36)
}

function createLesson(subject, startTime, durationMinutes) {
  var now = Date.now()
  return {
    id: generateId(),
    subject: String(subject || ""),
    startTime: String(startTime || ""),
    durationMinutes: Number(durationMinutes) || 45,
    status: STATUS_DRAFT,
    title: "",
    note: "",
    createdAt: now,
    modifiedAt: now
  }
}

function normalizeLesson(raw) {
  if (!raw || typeof raw !== "object") return null
  var id = String(raw.id || "")
  if (!id) return null
  var status = String(raw.status || STATUS_DRAFT)
  if (status !== STATUS_MISSING && status !== STATUS_DRAFT && status !== STATUS_COMPLETED) {
    status = STATUS_DRAFT
  }
  return {
    id: id,
    subject: String(raw.subject || ""),
    startTime: String(raw.startTime || ""),
    durationMinutes: Number(raw.durationMinutes) || 45,
    status: status,
    title: String(raw.title || ""),
    note: String(raw.note || ""),
    createdAt: Number(raw.createdAt) || 0,
    modifiedAt: Number(raw.modifiedAt) || 0
  }
}

function isComplete(lesson) {
  return String(lesson.title || "").trim() !== ""
    && String(lesson.note || "").trim() !== ""
    && String(lesson.subject || "").trim() !== ""
}

function resolveStatus(lesson) {
  if (isComplete(lesson)) return STATUS_COMPLETED
  if (String(lesson.title || "").trim() !== "" || String(lesson.note || "").trim() !== "") return STATUS_DRAFT
  return STATUS_DRAFT
}

function addLesson(day, subject, startTime, durationMinutes) {
  var next = normalize(day)
  next.lessons.push(createLesson(subject, startTime, durationMinutes))
  return next
}

function updateLesson(day, lessonId, changes) {
  var next = normalize(day)
  for (var i = 0; i < next.lessons.length; i++) {
    if (next.lessons[i].id === lessonId) {
      var updated = {}
      for (var k in next.lessons[i]) updated[k] = next.lessons[i][k]
      for (var c in changes) updated[c] = changes[c]
      updated.modifiedAt = Date.now()
      updated.status = resolveStatus(updated)
      next.lessons[i] = updated
      break
    }
  }
  return next
}

function removeLesson(day, lessonId) {
  var next = normalize(day)
  next.lessons = next.lessons.filter(function(l) { return l.id !== lessonId })
  return next
}

function countPending(day) {
  var d = normalize(day)
  var count = 0
  for (var i = 0; i < d.lessons.length; i++) {
    if (d.lessons[i].status !== STATUS_COMPLETED) count++
  }
  return count
}

function countComplete(day) {
  var d = normalize(day)
  var count = 0
  for (var i = 0; i < d.lessons.length; i++) {
    if (d.lessons[i].status === STATUS_COMPLETED) count++
  }
  return count
}

function allComplete(day) {
  var d = normalize(day)
  return d.lessons.length > 0 && countPending(day) === 0
}
