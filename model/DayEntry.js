// DayEntry.js — Create, validate, and normalize day/lesson entries.
//
// Day entries live in ~/.local/state/eportfolio/days/YYYY-MM-DD.json.
// This module provides pure functions; the Service owns the FileView.
//
// Schema v2 (Phase 1):
//   - status model: planned | completed | skipped | cancelled | event
//   - legacy "missing" and "draft" migrate to "planned"
//   - status is explicit; it is never derived from title/note
//   - scheduled lessons get a deterministic id: sch-<scheduleId>-<dateKey>

var CURRENT_VERSION = 2

var STATUS_PLANNED = "planned"
var STATUS_COMPLETED = "completed"
var STATUS_SKIPPED = "skipped"
var STATUS_CANCELLED = "cancelled"
var STATUS_EVENT = "event"

var STATUSES = [STATUS_PLANNED, STATUS_COMPLETED, STATUS_SKIPPED, STATUS_CANCELLED, STATUS_EVENT]
var TERMINAL_STATUSES = [STATUS_COMPLETED, STATUS_SKIPPED, STATUS_CANCELLED, STATUS_EVENT]

// Legacy aliases kept for callers that still reference the old constants.
var STATUS_MISSING = "missing"
var STATUS_DRAFT = "draft"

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
    date: isValidDateKey(dateKey) ? String(dateKey) : "",
    lessons: []
  }
}

function migrate(data) {
  var report = migrateReport(data)
  return report === null ? null : report.value
}

// Same as migrate() but reports records that normalize() had to drop. The
// Service uses this to make a lossy file read-only instead of silently saving
// the shortened version over the original file.
function migrateReport(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    return { value: defaults(), droppedLessons: 0 }
  }
  var v = Number(data.schemaVersion) || 0
  if (v > CURRENT_VERSION) return null
  // v1 -> v2 is handled by normalize(): legacy statuses + new optional fields.
  return normalizeReport(data)
}

function normalize(raw) {
  return normalizeReport(raw).value
}

function normalizeReport(raw) {
  var d = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {}
  var list = Array.isArray(d.lessons) ? d.lessons : []
  var lessons = []
  var droppedLessons = 0
  for (var i = 0; i < list.length; i++) {
    var l = normalizeLesson(list[i])
    if (l) lessons.push(l)
    else droppedLessons++
  }
  // Older documentation/files occasionally used dateKey instead of date.
  var dayKey = d.date !== undefined && d.date !== null ? d.date : d.dateKey
  return {
    value: {
      schemaVersion: CURRENT_VERSION,
      date: isValidDateKey(dayKey) ? String(dayKey) : "",
      lessons: lessons
    },
    droppedLessons: droppedLessons
  }
}

// ---- validation helpers ---------------------------------------------------

function isValidDateKey(key) {
  var s = String(key == null ? "" : key)
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s)
  if (!m) return false
  var year = parseInt(m[1], 10)
  var month = parseInt(m[2], 10)
  var day = parseInt(m[3], 10)
  if (month < 1 || month > 12 || day < 1 || day > 31) return false
  var d = new Date(year, month - 1, day)
  return d.getFullYear() === year && d.getMonth() === month - 1 && d.getDate() === day
}

// Accepts H:MM and HH:MM; returns canonical HH:MM or null.
function normalizeTime(value) {
  var s = String(value == null ? "" : value).trim()
  var m = /^(\d{1,2}):(\d{2})$/.exec(s)
  if (!m) return null
  var h = parseInt(m[1], 10)
  var min = parseInt(m[2], 10)
  if (h < 0 || h > 23 || min < 0 || min > 59) return null
  return (h < 10 ? "0" : "") + h + ":" + (min < 10 ? "0" : "") + min
}

function isValidTime(value) {
  return normalizeTime(value) !== null
}

// Returns a positive integer duration or null. `fallback` is used only when
// the value is missing entirely, never for explicitly invalid values.
function normalizeDuration(value, fallback) {
  if (value === undefined || value === null || value === "") {
    return fallback === undefined ? null : fallback
  }
  var n = Number(value)
  if (!isFinite(n) || n <= 0) return null
  return Math.max(1, Math.round(n))
}

function isValidDuration(value) {
  return normalizeDuration(value, null) !== null
}

function isValidStatus(value) {
  return STATUSES.indexOf(String(value || "")) !== -1
}

function normalizeStatus(value) {
  var s = String(value || "")
  if (s === STATUS_MISSING || s === STATUS_DRAFT) return STATUS_PLANNED
  if (isValidStatus(s)) return s
  return STATUS_PLANNED
}

function isTerminalStatus(value) {
  return TERMINAL_STATUSES.indexOf(String(value || "")) !== -1
}

// ---- lesson construction --------------------------------------------------

function generateId() {
  var t = Date.now()
  var r = Math.floor(Math.random() * 10000)
  return t.toString(36) + "-" + r.toString(36)
}

function scheduleLessonId(scheduleId, dateKey) {
  var sid = String(scheduleId || "")
  var key = String(dateKey || "")
  if (sid === "" || !isValidDateKey(key)) return ""
  return "sch-" + sid + "-" + key
}

function buildLesson(id, scheduleId, subject, startTime, durationMinutes) {
  var time = normalizeTime(startTime)
  var duration = normalizeDuration(durationMinutes, 45)
  if (id === "" || time === null || duration === null) return null
  var now = Date.now()
  return {
    id: id,
    scheduleId: String(scheduleId || ""),
    subject: String(subject == null ? "" : subject),
    startTime: time,
    durationMinutes: duration,
    status: STATUS_PLANNED,
    title: "",
    note: "",
    cancellationReason: "",
    eventDetails: "",
    createdAt: now,
    modifiedAt: now
  }
}

function createLesson(subject, startTime, durationMinutes) {
  return buildLesson(generateId(), "", subject, startTime, durationMinutes)
}

function createScheduledLesson(scheduleId, dateKey, subject, startTime, durationMinutes) {
  var id = scheduleLessonId(scheduleId, dateKey)
  if (id === "") return null
  return buildLesson(id, scheduleId, subject, startTime, durationMinutes)
}

function normalizeLesson(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
  var id = String(raw.id || "")
  if (!id) return null
  var time = normalizeTime(raw.startTime)
  if (time === null) return null
  var duration = normalizeDuration(raw.durationMinutes, 45)
  if (duration === null) return null
  return {
    id: id,
    scheduleId: String(raw.scheduleId || ""),
    subject: String(raw.subject == null ? "" : raw.subject),
    startTime: time,
    durationMinutes: duration,
    status: normalizeStatus(raw.status),
    title: String(raw.title == null ? "" : raw.title),
    note: String(raw.note == null ? "" : raw.note),
    cancellationReason: String(raw.cancellationReason == null ? "" : raw.cancellationReason),
    eventDetails: String(raw.eventDetails == null ? "" : raw.eventDetails),
    createdAt: Number(raw.createdAt) || 0,
    modifiedAt: Number(raw.modifiedAt) || 0
  }
}

function isComplete(lesson) {
  return String(lesson.title || "").trim() !== ""
    && String(lesson.note || "").trim() !== ""
    && String(lesson.subject || "").trim() !== ""
}

// Kept for compatibility. Returns the explicit status; never derives it from
// title/note.
function resolveStatus(lesson) {
  return normalizeStatus(lesson && lesson.status)
}

// ---- mutations ------------------------------------------------------------

function addLesson(day, subject, startTime, durationMinutes) {
  var next = normalize(day)
  var lesson = createLesson(subject, startTime, durationMinutes)
  if (lesson) next.lessons.push(lesson)
  return next
}

function updateLesson(day, lessonId, changes) {
  var next = normalize(day)
  var patch = changes && typeof changes === "object" ? changes : {}
  for (var i = 0; i < next.lessons.length; i++) {
    if (next.lessons[i].id !== lessonId) continue

    var updated = {}
    for (var k in next.lessons[i]) updated[k] = next.lessons[i][k]

    var time = patch.startTime !== undefined ? normalizeTime(patch.startTime) : null
    if (time !== null) updated.startTime = time

    var duration = patch.durationMinutes !== undefined
      ? normalizeDuration(patch.durationMinutes, null) : null
    if (duration !== null) updated.durationMinutes = duration

    var status = patch.status !== undefined ? String(patch.status || "") : ""
    if (status !== "" && isValidStatus(status)) updated.status = status

    if (patch.subject !== undefined) updated.subject = String(patch.subject == null ? "" : patch.subject)
    if (patch.scheduleId !== undefined) updated.scheduleId = String(patch.scheduleId || "")
    if (patch.title !== undefined) updated.title = String(patch.title == null ? "" : patch.title)
    if (patch.note !== undefined) updated.note = String(patch.note == null ? "" : patch.note)
    if (patch.cancellationReason !== undefined) {
      updated.cancellationReason = String(patch.cancellationReason == null ? "" : patch.cancellationReason)
    }
    if (patch.eventDetails !== undefined) {
      updated.eventDetails = String(patch.eventDetails == null ? "" : patch.eventDetails)
    }

    updated.modifiedAt = Date.now()
    next.lessons[i] = normalizeLesson(updated) || next.lessons[i]
    break
  }
  return next
}

function removeLesson(day, lessonId) {
  var next = normalize(day)
  next.lessons = next.lessons.filter(function(l) { return l.id !== lessonId })
  return next
}

// ---- schedule materialization --------------------------------------------

function lessonHasContent(lesson, options) {
  if (!lesson) return false
  if (String(lesson.title || "").trim() !== "") return true
  if (String(lesson.note || "").trim() !== "") return true
  if (String(lesson.cancellationReason || "").trim() !== "") return true
  if (String(lesson.eventDetails || "").trim() !== "") return true
  if (options && typeof options.hasJournalContent === "function") {
    return options.hasJournalContent(lesson.id) === true
  }
  return false
}

// Merge Schedule.lessonsForDate() entries into a day by stable scheduleId.
// Pure and idempotent: calling it twice produces the same result.
//
// Rules:
//   - matching scheduleId: update subject/startTime/duration only for planned
//   - terminal lessons keep their subject/time/status/title/note/etc.
//   - legacy schedule lessons without scheduleId are matched once by
//     subject+startTime and get the scheduleId attached
//   - pruning is opt-in (options.prune !== false) and only removes
//     auto-created planned lessons with no content that are no longer scheduled
function materializeFromSchedule(day, scheduledEntries, dateKey, options) {
  var opts = options || {}
  var next = normalize(day)
  if (isValidDateKey(dateKey)) next.date = String(dateKey)

  var scheduled = Array.isArray(scheduledEntries) ? scheduledEntries : []
  var activeIds = {}
  var usedLessons = {}

  for (var s = 0; s < scheduled.length; s++) {
    var entry = scheduled[s]
    if (!entry || typeof entry !== "object") continue
    var entryId = String(entry.id || "")
    var entrySubject = String(entry.subject == null ? "" : entry.subject).trim()
    var entryTime = normalizeTime(entry.startTime)
    var entryDuration = normalizeDuration(entry.durationMinutes, 45)
    if (entryId === "" || entrySubject === "" || entryTime === null || entryDuration === null) continue
    activeIds[entryId] = true

    var index = -1
    for (var i = 0; i < next.lessons.length; i++) {
      if (String(next.lessons[i].scheduleId || "") === entryId) {
        index = i
        break
      }
    }

    if (index === -1) {
      // One-time legacy match for lessons created before scheduleId existed.
      for (var l = 0; l < next.lessons.length; l++) {
        var candidate = next.lessons[l]
        if (usedLessons[l]) continue
        if (String(candidate.scheduleId || "") !== "") continue
        if (candidate.subject !== entrySubject || candidate.startTime !== entryTime) continue
        index = l
        usedLessons[l] = true
        candidate.scheduleId = entryId
        break
      }
    }

    if (index === -1) {
      var created = createScheduledLesson(entryId, dateKey, entrySubject, entryTime, entryDuration)
      if (created) next.lessons.push(created)
      continue
    }

    var lesson = next.lessons[index]
    if (String(lesson.scheduleId || "") !== entryId) lesson.scheduleId = entryId
    if (lesson.status === STATUS_PLANNED) {
      lesson.subject = entrySubject
      lesson.startTime = entryTime
      lesson.durationMinutes = entryDuration
    }
  }

  if (opts.prune !== false) {
    var kept = []
    for (var p = 0; p < next.lessons.length; p++) {
      var item = next.lessons[p]
      var scheduleId = String(item.scheduleId || "")
      // Only lessons carrying the deterministic auto ID are provably created by
      // schedule materialization. Legacy-matched or manually created lessons
      // must never be deleted when their schedule entry disappears.
      var staleAuto = scheduleId !== ""
        && !activeIds[scheduleId]
        && item.status === STATUS_PLANNED
        && !lessonHasContent(item, opts)
        && String(item.id) === scheduleLessonId(scheduleId, next.date)
      if (!staleAuto) kept.push(item)
    }
    next.lessons = kept
  }

  next.lessons.sort(function(a, b) {
    var byTime = String(a.startTime).localeCompare(String(b.startTime))
    if (byTime !== 0) return byTime
    return String(a.id).localeCompare(String(b.id))
  })
  return next
}

// ---- counts ---------------------------------------------------------------

function countByStatus(day, status) {
  var d = normalize(day)
  var count = 0
  for (var i = 0; i < d.lessons.length; i++) {
    if (d.lessons[i].status === status) count++
  }
  return count
}

// "Pending" means open/planned. Completed, skipped, cancelled and event
// lessons are not pending.
function countPending(day) {
  return countByStatus(day, STATUS_PLANNED)
}

function countPlanned(day) { return countByStatus(day, STATUS_PLANNED) }
function countOpen(day) { return countByStatus(day, STATUS_PLANNED) }
function countCompleted(day) { return countByStatus(day, STATUS_COMPLETED) }
function countSkipped(day) { return countByStatus(day, STATUS_SKIPPED) }
function countCancelled(day) { return countByStatus(day, STATUS_CANCELLED) }
function countEvent(day) { return countByStatus(day, STATUS_EVENT) }
function countComplete(day) { return countCompleted(day) }

function countTotal(day) {
  return normalize(day).lessons.length
}

function allComplete(day) {
  var d = normalize(day)
  return d.lessons.length > 0 && countPending(d) === 0
}
