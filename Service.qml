import QtQuick
import Quickshell
import Quickshell.Io
import "model/DataStore.js" as DataStore
import "model/Profile.js" as Profile
import "model/Subjects.js" as Subjects
import "model/Schedule.js" as Schedule
import "model/DayEntry.js" as DayEntry
import "model/JournalEntry.js" as JournalEntry
import "model/ReminderManager.js" as ReminderManager

Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateDir: home + "/.local/state/eportfolio"
  readonly property string daysDir: stateDir + "/days"
  readonly property string journalDir: stateDir + "/journal"
  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"

  // ---- lifecycle states ---------------------------------------------------
  property bool initializing: true
  property bool profileReady: false
  property bool subjectsReady: false
  property bool scheduleReady: false
  property bool dayReady: false
  property bool journalReady: false
  property string lastError: ""

  // ---- in-memory data (the source of truth for the UI) --------------------
  property var profile: Profile.defaults()
  property var subjects: Subjects.defaults()
  property var schedule: Schedule.defaults()
  property var day: DayEntry.defaults()
  property var journal: JournalEntry.defaults()
  property string loadedDayKey: ""

  // ---- reminder state -----------------------------------------------------
  property var reminderConfig: ReminderManager.defaults()
  property var lastReminderTimes: ({})
  property int pendingCount: 0
  property bool allDone: false

  readonly property bool ready: profileReady && subjectsReady && scheduleReady && !initializing

  // ---- profile ------------------------------------------------------------
  function saveProfile(data) {
    root.profile = Profile.normalize(data)
    profileFile.setText(DataStore.stringifyJSON(root.profile))
  }

  // ---- subjects -----------------------------------------------------------
  function saveSubjects(data) {
    root.subjects = Subjects.normalize(data)
    subjectsFile.setText(DataStore.stringifyJSON(root.subjects))
  }

  function addSubject(subject) {
    root.subjects = Subjects.normalize(root.subjects)
    root.subjects.subjects = Subjects.add(root.subjects.subjects, subject)
    subjectsFile.setText(DataStore.stringifyJSON(root.subjects))
  }

  function removeSubject(id) {
    root.subjects = Subjects.normalize(root.subjects)
    root.subjects.subjects = Subjects.remove(root.subjects.subjects, id)
    subjectsFile.setText(DataStore.stringifyJSON(root.subjects))
  }

  // ---- schedule -----------------------------------------------------------
  function saveSchedule(data) {
    root.schedule = Schedule.normalize(data)
    scheduleFile.setText(DataStore.stringifyJSON(root.schedule))
    root.rebuildDayFromSchedule()
  }

  function addScheduleEntry(subject, day, startTime, durationMinutes) {
    root.schedule = Schedule.addEntry(root.schedule, subject, day, startTime, durationMinutes)
    scheduleFile.setText(DataStore.stringifyJSON(root.schedule))
    root.rebuildDayFromSchedule()
  }

  function removeScheduleEntry(entryId) {
    root.schedule = Schedule.removeEntry(root.schedule, entryId)
    scheduleFile.setText(DataStore.stringifyJSON(root.schedule))
    root.rebuildDayFromSchedule()
  }

  function updateScheduleEntry(entryId, changes) {
    root.schedule = Schedule.updateEntry(root.schedule, entryId, changes)
    scheduleFile.setText(DataStore.stringifyJSON(root.schedule))
    root.rebuildDayFromSchedule()
  }

  // ---- day entries --------------------------------------------------------
  function loadDay(dateKey) {
    var key = String(dateKey || DataStore.todayKey())
    if (key === root.loadedDayKey && root.dayReady) return
    root.loadedDayKey = key
    root.dayReady = false
    root.journalReady = false
    dayFile.path = root.daysDir + "/" + key + ".json"
    dayFile.reload()
    journalFile.path = root.journalDir + "/" + key + ".json"
    journalFile.reload()
  }

  function saveDay() {
    if (!root.dayReady || root.loadedDayKey === "") return
    dayFile.setText(DataStore.stringifyJSON(root.day))
  }

  function rebuildDayFromSchedule() {
    if (root.loadedDayKey === "" || !root.scheduleReady) return
    var scheduled = Schedule.lessonsForDate(root.schedule, root.loadedDayKey)
    var existing = root.day.lessons || []
    var existingIds = {}
    for (var i = 0; i < existing.length; i++) {
      existingIds[existing[i].id] = true
    }
    var next = DayEntry.normalize(root.day)
    for (var j = 0; j < scheduled.length; j++) {
      var s = scheduled[j]
      var found = false
      for (var k = 0; k < next.lessons.length; k++) {
        if (next.lessons[k].subject === s.subject && next.lessons[k].startTime === s.startTime) {
          found = true
          break
        }
      }
      if (!found) {
        next.lessons.push(DayEntry.createLesson(s.subject, s.startTime, s.durationMinutes))
      }
    }
    root.day = next
    root.updatePendingCount()
    scheduleDaySave()
  }

  function addLesson(subject, startTime, durationMinutes) {
    root.day = DayEntry.addLesson(root.day, subject, startTime, durationMinutes)
    root.updatePendingCount()
    scheduleDaySave()
  }

  function updateLesson(lessonId, changes) {
    root.day = DayEntry.updateLesson(root.day, lessonId, changes)
    root.updatePendingCount()
    scheduleDaySave()
  }

  function removeLesson(lessonId) {
    root.day = DayEntry.removeLesson(root.day, lessonId)
    root.updatePendingCount()
    scheduleDaySave()
  }

  // ---- journal entries ----------------------------------------------------
  function saveJournal() {
    if (!root.journalReady || root.loadedDayKey === "") return
    journalFile.setText(DataStore.stringifyJSON(root.journal))
  }

  function saveJournalEntry(journalEntry) {
    root.journal = JournalEntry.mergeEntry(root.journal, journalEntry)
    root.updatePendingCount()
    scheduleJournalSave()
  }

  function getJournalForLesson(lessonId) {
    return JournalEntry.findForLesson(root.journal, lessonId)
  }

  // ---- debounced saves ----------------------------------------------------
  property bool _dayDirty: false
  property bool _journalDirty: false

  Timer {
    id: daySaveTimer
    interval: 300
    repeat: false
    onTriggered: {
      root._dayDirty = false
      root.saveDay()
    }
  }

  Timer {
    id: journalSaveTimer
    interval: 300
    repeat: false
    onTriggered: {
      root._journalDirty = false
      root.saveJournal()
    }
  }

  function scheduleDaySave() {
    root._dayDirty = true
    daySaveTimer.restart()
  }

  function scheduleJournalSave() {
    root._journalDirty = true
    journalSaveTimer.restart()
  }

  // ---- pending count / reminders ------------------------------------------
  function updatePendingCount() {
    var count = DayEntry.countPending(root.day)
    var all = DayEntry.allComplete(root.day)
    root.pendingCount = count
    root.allDone = all
  }

  function checkReminders() {
    if (!root.reminderConfig.remindersEnabled) return
    if (root.loadedDayKey !== DataStore.todayKey()) return

    var pending = ReminderManager.computePendingReminders(root.schedule, root.day, new Date())
    var lesson = ReminderManager.shouldSendReminder(
      pending, root.reminderConfig, root.lastReminderTimes, new Date())

    if (lesson) {
      root.lastReminderTimes[lesson.id] = Date.now()
      root.sendReminder(lesson)
    }
  }

  function sendReminder(lesson) {
    var subject = lesson.subject || "?"
    var headline = "ePortfolio: " + subject
    var description = "Eintrag für " + subject + " fehlt"
    var cmd = [
      root.omarchyPath + "/bin/omarchy-notification-send",
      "--app-name", "ePortfolio",
      "-g", "\uF02D",
      "-u", "low",
      headline,
      description
    ]
    notifyProc.command = cmd
    notifyProc.running = true
  }

  function updateReminderConfig(patch) {
    for (var k in patch) root.reminderConfig[k] = patch[k]
    configFile.setText(DataStore.stringifyJSON(root.reminderConfig))
  }

  // ---- load handlers ------------------------------------------------------
  function loadProfile(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (parsed === null) {
      root.profile = Profile.defaults()
    } else if (DataStore.isFutureVersion(parsed, "profile")) {
      root.lastError = "profile.json: unsupported schema version"
      root.profile = Profile.defaults()
    } else {
      var migrated = Profile.migrate(parsed)
      root.profile = migrated || Profile.defaults()
    }
    root.profileReady = true
  }

  function loadSubjects(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (parsed === null) {
      root.subjects = Subjects.defaults()
    } else if (DataStore.isFutureVersion(parsed, "subjects")) {
      root.lastError = "subjects.json: unsupported schema version"
      root.subjects = Subjects.defaults()
    } else {
      var migrated = Subjects.migrate(parsed)
      root.subjects = migrated || Subjects.defaults()
    }
    root.subjectsReady = true
  }

  function loadScheduleData(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (parsed === null) {
      root.schedule = Schedule.defaults()
    } else if (DataStore.isFutureVersion(parsed, "schedule")) {
      root.lastError = "schedule.json: unsupported schema version"
      root.schedule = Schedule.defaults()
    } else {
      var migrated = Schedule.migrate(parsed)
      root.schedule = migrated || Schedule.defaults()
    }
    root.scheduleReady = true
    root.rebuildDayFromSchedule()
  }

  function loadDayData(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (parsed === null) {
      root.day = DayEntry.defaultsForDate(root.loadedDayKey)
    } else if (DataStore.isFutureVersion(parsed, "day")) {
      root.lastError = root.loadedDayKey + ".json: unsupported schema version"
      root.day = DayEntry.defaultsForDate(root.loadedDayKey)
    } else {
      var migrated = DayEntry.migrate(parsed)
      root.day = migrated || DayEntry.defaultsForDate(root.loadedDayKey)
    }
    root.dayReady = true
    root.updatePendingCount()
  }

  function loadJournalData(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (parsed === null) {
      root.journal = JournalEntry.defaultsForDate(root.loadedDayKey)
    } else if (DataStore.isFutureVersion(parsed, "journal")) {
      root.lastError = root.loadedDayKey + "-journal.json: unsupported schema version"
      root.journal = JournalEntry.defaultsForDate(root.loadedDayKey)
    } else {
      var migrated = JournalEntry.migrate(parsed)
      root.journal = migrated || JournalEntry.defaultsForDate(root.loadedDayKey)
    }
    root.journalReady = true
  }

  function loadReminderConfig(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (parsed !== null && typeof parsed === "object") {
      for (var k in root.reminderConfig) {
        if (parsed[k] !== undefined) root.reminderConfig[k] = parsed[k]
      }
    }
  }

  // ---- directory creation --------------------------------------------------
  Process {
    id: mkdirProcess
    command: ["mkdir", "-p", root.daysDir, root.journalDir]
    running: true
    onExited: function(exitCode) {
      if (exitCode === 0) {
        profileFile.reload()
        subjectsFile.reload()
        scheduleFile.reload()
        configFile.reload()
      } else {
        root.lastError = "Failed to create state directory"
        root.initializing = false
      }
    }
  }

  // ---- file views ---------------------------------------------------------
  FileView {
    id: profileFile
    path: root.stateDir + "/profile.json"
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadProfile(text())
    onLoadFailed: function(error) {
      root.profile = Profile.defaults()
      root.profileReady = true
    }
  }

  FileView {
    id: subjectsFile
    path: root.stateDir + "/subjects.json"
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadSubjects(text())
    onLoadFailed: function(error) {
      root.subjects = Subjects.defaults()
      root.subjectsReady = true
    }
  }

  FileView {
    id: scheduleFile
    path: root.stateDir + "/schedule.json"
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadScheduleData(text())
    onLoadFailed: function(error) {
      root.schedule = Schedule.defaults()
      root.scheduleReady = true
    }
  }

  FileView {
    id: dayFile
    path: ""
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadDayData(text())
    onLoadFailed: function(error) {
      root.day = DayEntry.defaultsForDate(root.loadedDayKey)
      root.dayReady = true
    }
  }

  FileView {
    id: journalFile
    path: ""
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadJournalData(text())
    onLoadFailed: function(error) {
      root.journal = JournalEntry.defaultsForDate(root.loadedDayKey)
      root.journalReady = true
    }
  }

  FileView {
    id: configFile
    path: root.stateDir + "/config.json"
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadReminderConfig(text())
    onLoadFailed: function(error) {}
  }

  FileView {
    id: historyDayFile
    path: ""
    atomicWrites: false
    watchChanges: false
    printErrors: false
    property var _callback: null
    onLoaded: {
      var key = path.split("/").pop().replace(".json", "")
      var parsed = DataStore.parseJSON(text())
      var day = parsed ? (DayEntry.migrate(parsed) || DayEntry.defaultsForDate(key)) : DayEntry.defaultsForDate(key)
      root.historyCache[key] = day
      var jKey = key + "_journal"
      if (!root.historyCache[jKey]) root.historyCache[jKey] = JournalEntry.defaultsForDate(key)
      if (_callback) { var cb = _callback; _callback = null; cb(root.historyCache[key]) }
    }
    onLoadFailed: function(error) {
      var key = path.split("/").pop().replace(".json", "")
      root.historyCache[key] = DayEntry.defaultsForDate(key)
      if (_callback) { var cb = _callback; _callback = null; cb(root.historyCache[key]) }
    }
  }

  FileView {
    id: historyJournalFile
    path: ""
    atomicWrites: false
    watchChanges: false
    printErrors: false
    onLoaded: {
      var key = path.split("/").pop().replace(".json", "")
      var parsed = DataStore.parseJSON(text())
      var journal = parsed ? (JournalEntry.migrate(parsed) || JournalEntry.defaultsForDate(key)) : JournalEntry.defaultsForDate(key)
      root.historyCache[key + "_journal"] = journal
    }
    onLoadFailed: function(error) {
      var key = path.split("/").pop().replace(".json", "")
      root.historyCache[key + "_journal"] = JournalEntry.defaultsForDate(key)
    }
  }

  FileView {
    id: exportHtmlFile
    path: root.stateDir + "/export.html"
    atomicWrites: false
    watchChanges: false
    printErrors: false
    property string _htmlPath: ""
    property string _pdfPath: ""
    property var _callback: null
    onLoaded: {
      exportProc.command = ["chromium", "--headless", "--no-sandbox", "--disable-gpu",
        "--print-to-pdf=" + _pdfPath, _htmlPath]
      exportProc.running = true
    }
    onLoadFailed: function(error) {
      root.exportRunning = false
      if (_callback) { var cb = _callback; _callback = null; cb(false, "HTML write failed") }
    }
  }

  // ---- notifications process ----------------------------------------------
  Process {
    id: notifyProc
    running: false
  }

  // ---- export process -----------------------------------------------------
  Process {
    id: exportProc
    running: false
    onExited: function(exitCode) {
      root.exportRunning = false
      if (exitCode === 0) {
        root.lastExportPath = exportHtmlFile._pdfPath
        if (exportHtmlFile._callback) {
          var cb = exportHtmlFile._callback
          exportHtmlFile._callback = null
          cb(true, exportHtmlFile._pdfPath)
        }
      } else {
        if (exportHtmlFile._callback) {
          var cb2 = exportHtmlFile._callback
          exportHtmlFile._callback = null
          cb2(false, "chromium exit code " + exitCode)
        }
      }
    }
  }

  // ---- list dates process -------------------------------------------------
  Process {
    id: listDatesProc
    running: false
    onExited: function(exitCode, stdout) {
      if (exitCode === 0) {
        var lines = String(stdout).split("\n")
        var dates = []
        for (var i = 0; i < lines.length; i++) {
          var line = lines[i].trim()
          if (/^\d{4}-\d{2}-\d{2}\.json$/.test(line)) {
            dates.push(line.replace(".json", ""))
          }
        }
        dates.sort().reverse()
        if (root._listDatesCallback) root._listDatesCallback(dates)
      } else {
        if (root._listDatesCallback) root._listDatesCallback([])
      }
    }
  }

  // ---- reminder timer -----------------------------------------------------
  Timer {
    id: reminderTimer
    interval: 60000
    running: root.ready
    repeat: true
    onTriggered: root.checkReminders()
  }

  // ---- history: load an arbitrary day ------------------------------------
  property var historyCache: ({})
  property string historyLoadingKey: ""

  function loadHistoryDay(dateKey) {
    var key = String(dateKey || "")
    if (key === "") return null
    if (root.historyCache[key]) return root.historyCache[key]
    return null
  }

  function loadHistoryDayAsync(dateKey, callback) {
    var key = String(dateKey || "")
    if (key === "") return
    if (root.historyCache[key]) {
      if (callback) callback(root.historyCache[key])
      return
    }
    root.historyLoadingKey = key
    historyDayFile.path = root.daysDir + "/" + key + ".json"
    historyJournalFile.path = root.journalDir + "/" + key + ".json"
    historyDayFile._callback = callback
    historyDayFile.reload()
    historyJournalFile.reload()
  }

  // ---- PDF export --------------------------------------------------------
  property string exportDir: root.home + "/Documents"
  property string lastExportPath: ""
  property bool exportRunning: false

  function exportPdf(dateFrom, dateTo, subjectFilter, callback) {
    if (root.exportRunning) return
    root.exportRunning = true
    root.lastExportPath = ""

    var entries = []
    var d = new Date(dateFrom)
    var end = new Date(dateTo)
    while (d <= end) {
      var key = DataStore.todayKeyFor(d)
      var dayData = root.historyCache[key]
      if (dayData && dayData.lessons) {
        for (var i = 0; i < dayData.lessons.length; i++) {
          var lesson = dayData.lessons[i]
          if (subjectFilter && lesson.subject !== subjectFilter) continue
          var journal = null
          if (root.historyCache[key + "_journal"]) {
            var jc = root.historyCache[key + "_journal"]
            for (var j = 0; j < jc.entries.length; j++) {
              if (jc.entries[j].lessonId === lesson.id) {
                journal = jc.entries[j]
                break
              }
            }
          }
          entries.push({
            date: key,
            subject: lesson.subject,
            startTime: lesson.startTime,
            title: lesson.title || "",
            note: lesson.note || "",
            status: lesson.status,
            journal: journal
          })
        }
      }
      d.setDate(d.getDate() + 1)
    }

    var html = root.buildPdfHtml(entries, subjectFilter)
    var htmlPath = root.stateDir + "/export.html"
    exportHtmlFile.setText(html)
    exportHtmlFile._htmlPath = htmlPath
    exportHtmlFile._pdfPath = root.exportDir + "/ePortfolio-" + dateFrom + "-" + dateTo + ".pdf"
    exportHtmlFile._callback = callback
    exportHtmlFile.reload()
  }

  function buildPdfHtml(entries, subjectFilter) {
    var lang = "de"
    var profile = root.profile || {}
    var studentName = profile.student || ""
    var schoolName = profile.school || ""
    var className = profile.className || ""
    var now = new Date()
    var year = now.getFullYear()

    var html = '<!DOCTYPE html>\n<html lang="de">\n<head>\n<meta charset="utf-8">\n'
    html += '<style>\n'
    html += 'body { font-family: sans-serif; font-size: 11pt; color: #222; margin: 40px; line-height: 1.5; }\n'
    html += 'h1 { font-size: 22pt; border-bottom: 2px solid #333; padding-bottom: 6px; }\n'
    html += 'h2 { font-size: 16pt; color: #444; margin-top: 24px; }\n'
    html += 'h3 { font-size: 13pt; color: #555; margin-top: 18px; margin-bottom: 4px; }\n'
    html += '.cover { text-align: center; page-break-after: always; padding-top: 120px; }\n'
    html += '.cover h1 { font-size: 28pt; border: none; }\n'
    html += '.cover .meta { font-size: 13pt; color: #666; margin-top: 20px; line-height: 2; }\n'
    html += '.entry { page-break-inside: avoid; border: 1px solid #ddd; border-radius: 6px; padding: 14px 18px; margin-bottom: 18px; }\n'
    html += '.entry-header { font-weight: bold; font-size: 12pt; margin-bottom: 8px; color: #333; }\n'
    html += '.field-label { font-weight: bold; color: #555; margin-top: 6px; }\n'
    html += '.field-value { margin-left: 0; margin-bottom: 4px; }\n'
    html += '.empty { color: #999; font-style: italic; }\n'
    html += '@media print { body { margin: 20px; } .entry { break-inside: avoid; } }\n'
    html += '</style>\n</head>\n<body>\n'

    html += '<div class="cover">\n'
    html += '<h1>Lernjournal / ePortfolio</h1>\n'
    html += '<div class="meta">\n'
    if (studentName) html += '<div>' + root.escapeHtml(studentName) + '</div>\n'
    if (className) html += '<div>Klasse: ' + root.escapeHtml(className) + '</div>\n'
    if (schoolName) html += '<div>' + root.escapeHtml(schoolName) + '</div>\n'
    html += '<div>Schuljahr ' + year + '/' + (year + 1) + '</div>\n'
    if (subjectFilter) html += '<div>Fach: ' + root.escapeHtml(subjectFilter) + '</div>\n'
    html += '</div>\n</div>\n'

    if (entries.length === 0) {
      html += '<p class="empty">Keine Einträge vorhanden.</p>\n'
    } else {
      var currentDate = ""
      for (var i = 0; i < entries.length; i++) {
        var e = entries[i]
        if (e.date !== currentDate) {
          currentDate = e.date
          html += '<h2>' + root.escapeHtml(root.formatDateDe(e.date)) + '</h2>\n'
        }
        html += '<div class="entry">\n'
        html += '<div class="entry-header">' + root.escapeHtml(e.subject) + ' — ' + root.escapeHtml(e.startTime) + '</div>\n'
        if (e.title) {
          html += '<div class="field-label">Thema</div>\n'
          html += '<div class="field-value">' + root.escapeHtml(e.title) + '</div>\n'
        }
        if (e.note) {
          html += '<div class="field-label">Notiz</div>\n'
          html += '<div class="field-value">' + root.escapeHtml(e.note) + '</div>\n'
        }
        if (e.journal && e.journal.content) {
          var c = e.journal.content
          var fields = [
            ["summary", "Zusammenfassung"],
            ["whatWasDone", "Was wurde gemacht?"],
            ["individualWork", "Einzelarbeit"],
            ["groupWork", "Gruppenarbeit"],
            ["classTest", "Klassenarbeit"],
            ["whatLearned", "Was habe ich gelernt?"],
            ["whatWasNew", "Was war neu?"],
            ["skillsApplied", "Fähigkeiten angewendet"],
            ["skillsImproved", "Fähigkeiten verbessert"],
            ["wantToUnderstand", "Noch genauer verstehen"],
            ["openQuestions", "Offene Fragen"],
            ["participation", "Mitarbeit"],
            ["concentration", "Konzentration"],
            ["timeManagement", "Zeitmanagement"],
            ["whatWentWell", "Was ist gut gelungen?"],
            ["whatWasDifficult", "Was war schwierig?"],
            ["whatCanBeImproved", "Was kann verbessert werden?"],
            ["collaboration", "Zusammenarbeit"],
            ["socialWhatWorked", "Was hat gut funktioniert?"],
            ["socialWhatDidnt", "Was hat nicht funktioniert?"],
            ["socialCanBeImproved", "Was kann verbessert werden?"],
            ["socialLearned", "Was habe ich gelernt?"],
            ["personalReflection", "Persönliche Reflexion"]
          ]
          for (var f = 0; f < fields.length; f++) {
            var val = String(c[fields[f][0]] || "").trim()
            if (val) {
              html += '<div class="field-label">' + fields[f][1] + '</div>\n'
              html += '<div class="field-value">' + root.escapeHtml(val) + '</div>\n'
            }
          }
        }
        html += '</div>\n'
      }
    }

    html += '</body>\n</html>'
    return html
  }

  function escapeHtml(text) {
    return String(text)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
  }

  function formatDateDe(dateKey) {
    var parts = String(dateKey).split("-")
    if (parts.length !== 3) return dateKey
    var months = ["Januar", "Februar", "März", "April", "Mai", "Juni",
                  "Juli", "August", "September", "Oktober", "November", "Dezember"]
    var day = parseInt(parts[2], 10)
    var month = parseInt(parts[1], 10) - 1
    var year = parts[0]
    return day + ". " + (months[month] || "") + " " + year
  }

  // ---- listHistoryDates: get all available date keys --------------------
  property var _listDatesCallback: null

  function listHistoryDates(callback) {
    root._listDatesCallback = callback
    listDatesProc.command = ["ls", "-1", root.daysDir]
    listDatesProc.running = true
  }

  // ---- finish initialization once all files are ready ---------------------
  Connections {
    target: root
    function onProfileReadyChanged() { root._checkInitDone() }
    function onSubjectsReadyChanged() { root._checkInitDone() }
    function onScheduleReadyChanged() { root._checkInitDone() }
  }

  function _checkInitDone() {
    if (root.profileReady && root.subjectsReady && root.scheduleReady) {
      root.initializing = false
    }
  }
}
