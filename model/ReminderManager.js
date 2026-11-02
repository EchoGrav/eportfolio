// model/ReminderManager.js — Reminder state management.
// Pure functions for computing which lessons need reminders.
// The Service.qml uses these to drive timer logic.
// No `.pragma library` on purpose so dependency-free Node tests can load it.

function computePendingReminders(schedule, dayEntry, now) {
  var currentTime = now || new Date()
  var currentMinutes = currentTime.getHours() * 60 + currentTime.getMinutes()
  var lessons = dayEntry && Array.isArray(dayEntry.lessons) ? dayEntry.lessons : []
  var pending = []

  for (var i = 0; i < lessons.length; i++) {
    var lesson = lessons[i]
    // Only planned lessons are actionable. completed/skipped/cancelled/event
    // lessons must never trigger reminders.
    var lessonStatus = String(lesson.status || "planned")
    if (lessonStatus !== "planned") continue

    var startParts = String(lesson.startTime || "").split(":")
    if (startParts.length !== 2) continue

    var startHour = parseInt(startParts[0], 10)
    var startMinute = parseInt(startParts[1], 10)
    if (!isFinite(startHour) || !isFinite(startMinute)) continue
    if (startHour < 0 || startHour > 23 || startMinute < 0 || startMinute > 59) continue

    var lessonStart = startHour * 60 + startMinute
    var duration = Number(lesson.durationMinutes) || 45
    var lessonEnd = lessonStart + duration

    if (currentMinutes >= lessonEnd) {
      pending.push({
        lesson: lesson,
        lessonEnd: lessonEnd,
        minutesOverdue: currentMinutes - lessonEnd
      })
    }
  }

  return pending
}

function normalizeCount(value) {
  var n = Number(value)
  if (!isFinite(n) || n < 0) return 0
  return Math.floor(n)
}

function maxCountFor(config) {
  var n = Number(config && config.reminderMaxCount)
  if (!isFinite(n) || n < 1) return 5
  return Math.floor(n)
}

function reminderCount(counts, lessonId) {
  if (!counts || lessonId === undefined || lessonId === null) return 0
  return normalizeCount(counts[String(lessonId)])
}

function isMaxReached(config, counts, lessonId) {
  return reminderCount(counts, lessonId) >= maxCountFor(config)
}

// Returns a new counts object; never mutates the caller's state.
function incrementCount(counts, lessonId) {
  var next = {}
  if (counts) {
    for (var k in counts) next[k] = normalizeCount(counts[k])
  }
  if (lessonId !== undefined && lessonId !== null) {
    var key = String(lessonId)
    next[key] = normalizeCount(next[key]) + 1
  }
  return next
}

function emptyState() {
  return {}
}

function markSent(lastReminderTimes, counts, lessonId, nowMs) {
  var nextTimes = {}
  if (lastReminderTimes) {
    for (var k in lastReminderTimes) nextTimes[k] = lastReminderTimes[k]
  }
  if (lessonId !== undefined && lessonId !== null) {
    var stamp = Number(nowMs)
    if (!isFinite(stamp) || stamp <= 0) stamp = Date.now()
    nextTimes[String(lessonId)] = stamp
  }
  return {
    lastReminderTimes: nextTimes,
    reminderCounts: incrementCount(counts, lessonId)
  }
}

// `reminderCounts` is optional for backwards compatibility. When supplied, a
// lesson that already reached reminderMaxCount is skipped permanently for that
// day (the Service resets counts at midnight).
function shouldSendReminder(pending, config, lastReminderTimes, currentTime, reminderCounts) {
  if (!config || !config.remindersEnabled) return null
  if (!pending || pending.length === 0) return null

  var now = currentTime || new Date()
  var nowMs = now.getTime()
  var maxCount = maxCountFor(config)
  var counts = reminderCounts || {}

  for (var i = 0; i < pending.length; i++) {
    var item = pending[i]
    var lessonId = item.lesson.id
    if (reminderCount(counts, lessonId) >= maxCount) continue

    var lessonEndMs = nowMs - (item.minutesOverdue * 60000)

    var offsetMs = (Number(config.reminderOffsetMinutes) || 10) * 60000
    var intervalMs = (Number(config.reminderIntervalMinutes) || 15) * 60000

    var firstReminderAt = lessonEndMs + offsetMs
    if (nowMs < firstReminderAt) continue

    var lastReminder = (lastReminderTimes && lastReminderTimes[lessonId]) || 0
    var nextDue = lastReminder + intervalMs

    if (lastReminder === 0 || nowMs >= nextDue) {
      return item.lesson
    }
  }

  return null
}

function buildPendingKey(schedule, dayEntry, now) {
  var lessons = dayEntry && Array.isArray(dayEntry.lessons) ? dayEntry.lessons : []
  var parts = []
  for (var i = 0; i < lessons.length; i++) {
    if (String(lessons[i].status || "planned") === "planned") {
      parts.push(lessons[i].id)
    }
  }
  return parts.sort().join(",")
}

function defaults() {
  return {
    remindersEnabled: false,
    reminderOffsetMinutes: 10,
    reminderIntervalMinutes: 15,
    reminderMaxCount: 5
  }
}
