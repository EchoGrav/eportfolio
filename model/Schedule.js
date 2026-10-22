// model/Schedule.js — Recurring lesson schedule with pattern recognition.
// Pure functions: no imports, no side effects.
// Supports weekly, biweekly, and multi-week cycle patterns.

var CURRENT_VERSION = 2

var DAYS = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
var DAY_INDEX = { monday: 0, tuesday: 1, wednesday: 2, thursday: 3, friday: 4, saturday: 5, sunday: 6 }

function defaults() {
  return {
    schemaVersion: CURRENT_VERSION,
    entries: []
  }
}

function migrate(data) {
  if (!data || typeof data !== "object") return defaults()
  var v = Number(data.schemaVersion) || 0
  if (v > CURRENT_VERSION) return null
  if (v < 2 && v >= 1) {
    data = migrateV1toV2(data)
  }
  return normalize(data)
}

function migrateV1toV2(data) {
  var list = Array.isArray(data.entries) ? data.entries : []
  var entries = []
  for (var i = 0; i < list.length; i++) {
    var e = list[i]
    if (!e || typeof e !== "object") continue
    entries.push({
      id: e.id || generateId(),
      subject: String(e.subject || ""),
      day: String(e.day || ""),
      startTime: String(e.startTime || ""),
      durationMinutes: Number(e.durationMinutes) || 45,
      enabled: e.enabled !== false,
      pattern: { type: "weekly" }
    })
  }
  return { schemaVersion: CURRENT_VERSION, entries: entries }
}

function normalize(raw) {
  var d = raw && typeof raw === "object" ? raw : {}
  var list = Array.isArray(d.entries) ? d.entries : []
  var entries = []
  for (var i = 0; i < list.length; i++) {
    var e = normalizeEntry(list[i])
    if (e) entries.push(e)
  }
  return {
    schemaVersion: CURRENT_VERSION,
    entries: entries
  }
}

function generateId() {
  var t = Date.now()
  var r = Math.floor(Math.random() * 10000)
  return "sch-" + t.toString(36) + "-" + r.toString(36)
}

function normalizePattern(raw) {
  if (!raw || typeof raw !== "object") return { type: "weekly" }
  var t = String(raw.type || "weekly")
  if (t !== "weekly" && t !== "biweekly" && t !== "cycle") t = "weekly"
  var p = { type: t }
  if (raw.startDate) p.startDate = String(raw.startDate)
  if (raw.endDate) p.endDate = String(raw.endDate)
  if (t === "cycle") {
    p.cycleWeeks = Math.max(2, Number(raw.cycleWeeks) || 2)
    if (Array.isArray(raw.cyclePattern)) {
      var pat = []
      for (var i = 0; i < p.cycleWeeks; i++) {
        pat.push(raw.cyclePattern[i] === true)
      }
      while (pat.length < p.cycleWeeks) pat.push(false)
      p.cyclePattern = pat
    } else {
      p.cyclePattern = []
      for (var j = 0; j < p.cycleWeeks; j++) pat.push(j === 0)
      p.cyclePattern = pat
    }
  }
  return p
}

function createEntry(subject, day, startTime, durationMinutes, pattern) {
  return {
    id: generateId(),
    subject: String(subject || ""),
    day: String(day || ""),
    startTime: String(startTime || ""),
    durationMinutes: Number(durationMinutes) || 45,
    enabled: true,
    pattern: normalizePattern(pattern)
  }
}

function normalizeEntry(raw) {
  if (!raw || typeof raw !== "object") return null
  var id = String(raw.id || "")
  if (!id) return null
  var day = String(raw.day || "").toLowerCase()
  if (DAY_INDEX[day] === undefined) return null
  var time = String(raw.startTime || "")
  if (!/^\d{1,2}:\d{2}$/.test(time)) return null
  return {
    id: id,
    subject: String(raw.subject || ""),
    day: day,
    startTime: time,
    durationMinutes: Number(raw.durationMinutes) || 45,
    enabled: raw.enabled !== false,
    pattern: normalizePattern(raw.pattern)
  }
}

function addEntry(schedule, subject, day, startTime, durationMinutes, pattern) {
  var next = normalize(schedule)
  next.entries.push(createEntry(subject, day, startTime, durationMinutes, pattern))
  return next
}

function removeEntry(schedule, entryId) {
  var next = normalize(schedule)
  next.entries = next.entries.filter(function(e) { return e.id !== entryId })
  return next
}

function updateEntry(schedule, entryId, changes) {
  var next = normalize(schedule)
  for (var i = 0; i < next.entries.length; i++) {
    if (next.entries[i].id === entryId) {
      var updated = {}
      for (var k in next.entries[i]) updated[k] = next.entries[i][k]
      for (var c in changes) updated[c] = changes[c]
      var normalized = normalizeEntry(updated)
      if (normalized) next.entries[i] = normalized
      break
    }
  }
  return next
}

function dateKeyToDate(dateKey) {
  var parts = String(dateKey).split("-")
  if (parts.length !== 3) return null
  return new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10))
}

function dateToDateKey(d) {
  var y = d.getFullYear()
  var m = String(d.getMonth() + 1).padStart(2, "0")
  var dd = String(d.getDate()).padStart(2, "0")
  return y + "-" + m + "-" + dd
}

function dayNameFromDate(d) {
  var dayNum = d.getDay()
  var map = [6, 0, 1, 2, 3, 4, 5]
  return DAYS[map[dayNum]]
}

function isoWeekNumber(d) {
  var date = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
  var dayNum = date.getUTCDay() || 7
  date.setUTCDate(date.getUTCDate() + 4 - dayNum)
  var yearStart = new Date(Date.UTC(date.getUTCFullYear(), 0, 1))
  return Math.ceil((((date - yearStart) / 86400000) + 1) / 7)
}

function weeksBetween(d1, d2) {
  var oneWeek = 7 * 24 * 60 * 60 * 1000
  var utc1 = Date.UTC(d1.getFullYear(), d1.getMonth(), d1.getDate())
  var utc2 = Date.UTC(d2.getFullYear(), d2.getMonth(), d2.getDate())
  return Math.floor((utc2 - utc1) / oneWeek)
}

function isEntryActiveOnDate(entry, date) {
  if (!entry || !entry.enabled) return false
  var entryDay = String(entry.day || "").toLowerCase()
  var dateDay = dayNameFromDate(date)
  if (entryDay !== dateDay) return false

  var p = entry.pattern || { type: "weekly" }

  if (p.startDate) {
    var start = dateKeyToDate(p.startDate)
    if (start && date < start) return false
  }
  if (p.endDate) {
    var end = dateKeyToDate(p.endDate)
    if (end && date > end) return false
  }

  if (p.type === "weekly") return true

  if (p.type === "biweekly") {
    if (!p.startDate) return true
    var refDate = dateKeyToDate(p.startDate)
    if (!refDate) return true
    var weeks = weeksBetween(refDate, date)
    return weeks % 2 === 0
  }

  if (p.type === "cycle") {
    if (!p.startDate) return true
    var cycleRef = dateKeyToDate(p.startDate)
    if (!cycleRef) return true
    var wk = weeksBetween(cycleRef, date)
    var cycleWeeks = p.cycleWeeks || 2
    var idx = wk % cycleWeeks
    return p.cyclePattern ? p.cyclePattern[idx] === true : idx === 0
  }

  return true
}

function entriesForDay(schedule, dayOfWeek) {
  var day = String(dayOfWeek || "").toLowerCase()
  var result = []
  var s = normalize(schedule)
  for (var i = 0; i < s.entries.length; i++) {
    if (s.entries[i].day === day && s.entries[i].enabled) {
      result.push(s.entries[i])
    }
  }
  result.sort(function(a, b) { return a.startTime.localeCompare(b.startTime) })
  return result
}

function lessonsForDate(schedule, dateKey) {
  var d = dateKeyToDate(dateKey)
  if (!d) return []
  var s = normalize(schedule)
  var result = []
  for (var i = 0; i < s.entries.length; i++) {
    if (isEntryActiveOnDate(s.entries[i], d)) {
      result.push(s.entries[i])
    }
  }
  result.sort(function(a, b) { return a.startTime.localeCompare(b.startTime) })
  return result
}

function subjectsForDay(schedule, dayOfWeek) {
  var entries = entriesForDay(schedule, dayOfWeek)
  var seen = {}
  var result = []
  for (var i = 0; i < entries.length; i++) {
    if (!seen[entries[i].subject]) {
      seen[entries[i].subject] = true
      result.push(entries[i].subject)
    }
  }
  return result
}

function nextLessonTime(schedule, date) {
  var now = date || new Date()
  var today = dayNameFromDate(now)
  var nowMinutes = now.getHours() * 60 + now.getMinutes()
  var todayEntries = entriesForDay(schedule, today)
  for (var i = 0; i < todayEntries.length; i++) {
    var parts = todayEntries[i].startTime.split(":")
    var entryMinutes = parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10)
    if (entryMinutes > nowMinutes) return todayEntries[i]
  }
  return null
}

function pendingLessons(schedule, date) {
  var now = date || new Date()
  var today = dayNameFromDate(now)
  var nowMinutes = now.getHours() * 60 + now.getMinutes()
  var todayEntries = entriesForDay(schedule, today)
  var pending = []
  for (var i = 0; i < todayEntries.length; i++) {
    var parts = todayEntries[i].startTime.split(":")
    var entryMinutes = parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10)
    if (entryMinutes <= nowMinutes) pending.push(todayEntries[i])
  }
  return pending
}

function calendarDays(year, month) {
  var first = new Date(year, month, 1)
  var last = new Date(year, month + 1, 0)
  var startDay = first.getDay()
  var map = [6, 0, 1, 2, 3, 4, 5]
  var offset = map[startDay]
  var days = []
  for (var i = 0; i < offset; i++) {
    days.push({ day: 0, dateKey: "" })
  }
  for (var d = 1; d <= last.getDate(); d++) {
    var dd = String(d).padStart(2, "0")
    var mm = String(month + 1).padStart(2, "0")
    days.push({ day: d, dateKey: year + "-" + mm + "-" + dd })
  }
  return days
}

function entriesForMonth(schedule, year, month) {
  var s = normalize(schedule)
  var first = new Date(year, month, 1)
  var last = new Date(year, month + 1, 0)
  var result = []
  var d = new Date(first)
  while (d <= last) {
    var key = dateToDateKey(d)
    var dayLessons = lessonsForDate(s, key)
    if (dayLessons.length > 0) {
      result.push({ dateKey: key, lessons: dayLessons })
    }
    d.setDate(d.getDate() + 1)
  }
  return result
}

function detectPattern(existingDates) {
  if (!existingDates || existingDates.length < 2) return { type: "weekly" }
  var sorted = existingDates.slice().sort()
  var diffs = []
  for (var i = 1; i < sorted.length; i++) {
    var d1 = dateKeyToDate(sorted[i - 1])
    var d2 = dateKeyToDate(sorted[i])
    if (d1 && d2) diffs.push(weeksBetween(d1, d2))
  }
  if (diffs.length === 0) return { type: "weekly" }
  var allSame = true
  for (var j = 1; j < diffs.length; j++) {
    if (diffs[j] !== diffs[0]) { allSame = false; break }
  }
  if (allSame && diffs[0] === 1) return { type: "weekly" }
  if (allSame && diffs[0] === 2) return { type: "biweekly", startDate: sorted[0] }
  if (allSame && diffs[0] > 2) {
    var cycleWeeks = diffs[0]
    var pat = []
    for (var c = 0; c < cycleWeeks; c++) pat.push(c === 0)
    return { type: "cycle", cycleWeeks: cycleWeeks, cyclePattern: pat, startDate: sorted[0] }
  }
  return { type: "weekly" }
}
