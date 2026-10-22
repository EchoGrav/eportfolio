// model/ReminderManager.js — Reminder state management.
// Pure functions for computing which lessons need reminders.
// The Service.qml uses these to drive timer logic.

.pragma library

function computePendingReminders(schedule, dayEntry, now) {
  var currentTime = now || new Date()
  var currentMinutes = currentTime.getHours() * 60 + currentTime.getMinutes()
  var lessons = dayEntry && Array.isArray(dayEntry.lessons) ? dayEntry.lessons : []
  var pending = []

  for (var i = 0; i < lessons.length; i++) {
    var lesson = lessons[i]
    if (lesson.status === "completed") continue

    var startParts = String(lesson.startTime || "").split(":")
    if (startParts.length !== 2) continue

    var lessonStart = parseInt(startParts[0], 10) * 60 + parseInt(startParts[1], 10)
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

function shouldSendReminder(pending, config, lastReminderTimes, currentTime) {
  if (!config || !config.remindersEnabled) return null
  if (!pending || pending.length === 0) return null

  var now = currentTime || new Date()
  var nowMs = now.getTime()

  for (var i = 0; i < pending.length; i++) {
    var item = pending[i]
    var lessonId = item.lesson.id
    var lessonEndMinutes = item.lessonEnd
    var lessonEndMs = nowMs - (item.minutesOverdue * 60000)

    var offsetMs = (config.reminderOffsetMinutes || 10) * 60000
    var intervalMs = (config.reminderIntervalMinutes || 15) * 60000

    var firstReminderAt = lessonEndMs + offsetMs
    if (nowMs < firstReminderAt) continue

    var lastReminder = lastReminderTimes[lessonId] || 0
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
    if (lessons[i].status !== "completed") {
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
