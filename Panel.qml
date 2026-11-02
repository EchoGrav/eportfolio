import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "i18n/I18n.js" as I18n
import "model/DataStore.js" as DataStore
import "model/DayEntry.js" as DayEntry
import "model/JournalEntry.js" as JournalEntry
import "model/Schedule.js" as Schedule
import "model/HistoryDraft.js" as HistoryDraft

Panel {
  id: root
  moduleName: "io.github.echograv.eportfolio"
  ipcTarget: "io.github.echograv.eportfolio"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var service: null

  readonly property bool serviceConfigReady: service && service.configReady === true
  readonly property string lang: I18n.resolveLanguage(Qt.locale().name,
    root.serviceConfigReady ? String(service.config.language || "") : setting("language", ""))
  readonly property var locale: Qt.locale(I18n.localeName(lang))

  property date today: new Date()
  property string currentTab: "overview"
  property string overviewMode: "main"
  property string selectedLessonId: ""
  property string selectedLessonDate: ""
  property string pendingLessonId: ""

  property string editStudent: ""
  property string editSchool: ""
  property string editClass: ""
  property bool profileDirty: false
  property bool profileSaving: false
  property string profileError: ""

  property string lessonSubject: ""
  property string lessonStartTime: ""
  property string lessonDuration: "45"
  property string lessonStatus: "planned"
  property string lessonTitle: ""
  property string lessonNote: ""
  property string lessonCancellationReason: ""
  property string lessonEventDetails: ""
  property bool lessonScheduleManaged: false
  property bool lessonDirty: false
  property bool lessonSaving: false
  property string lessonError: ""

  property int calYear: today.getFullYear()
  property int calMonth: today.getMonth()
  property string calSelectedDate: ""
  property bool scheduleAdding: false
  property string scheduleSubject: ""
  property string scheduleStartTime: "08:00"
  property string scheduleDuration: "45"
  property string schedulePatternType: ""
  property string scheduleCycleWeeks: "2"
  property string scheduleEndDate: ""
  property string scheduleError: ""
  property bool scheduleSaving: false

  property string entryKind: "single"
  property string entryDate: ""
  property string entrySubject: ""
  property string entryStartTime: "08:00"
  property string entryDuration: "45"
  property string entryStatus: "planned"
  property string entryTitle: ""
  property string entryNotes: ""
  property string entryJournalSummary: ""
  property string entryCancellationReason: ""
  property string entryEventDetails: ""
  property string entryRecurrence: ""
  property string entryCycleWeeks: "2"
  property string entryEndDate: ""
  property string entryError: ""
  property bool entrySaving: false

  property var historyDates: []
  property bool historyDatesLoading: false
  property string selectedHistoryDate: ""
  property var historyDayDraft: null
  property var historyJournalDraft: null
  property string historySnapshot: ""
  property bool historyLoading: false
  property bool historyEditing: false
  property bool historyDirty: false
  property bool historySaving: false
  property string historyError: ""
  property int historyRevision: 0
  property int historyLoadToken: 0
  property int historySaveToken: 0

  property string exportScope: "day"
  property string exportDay: ""
  property string exportFrom: ""
  property string exportTo: ""
  property string exportSubject: ""
  property string exportStatus: ""
  property bool exportStatusError: false

  property int weekOpen: 0
  property int weekCompleted: 0
  property int weekCancelled: 0
  property bool weekStatsLoading: false
  property int weekLoadToken: 0

  property string toastText: ""
  property bool toastError: false
  property int toastGeneration: 0
  property string confirmKind: ""
  property string confirmValue: ""
  property int textFocusCount: 0

  readonly property bool serviceReady: service && service.ready === true
  readonly property bool serviceLoading: service && service.initializing === true
  readonly property string serviceError: service ? String(service.lastError || "") : ""
  readonly property string dataSaveError: service
    ? String(service.daySaveError || service.journalSaveError || "") : ""
  readonly property bool storageBlocked: root.serviceReady && service
    && (service.profileWriteBlocked === true || service.subjectsWriteBlocked === true
      || service.scheduleWriteBlocked === true || service.configWriteBlocked === true
      || service.dayWriteBlocked === true || service.journalWriteBlocked === true)
  readonly property string storageMessage: !root.storageBlocked ? ""
    : (root.serviceError !== "" ? root.serviceError : root.t("panel.storageProtected"))
  readonly property string notificationError: root.serviceReady && service
    ? String(service.notificationError || "") : ""

  readonly property var profile: root.serviceReady && service.profile ? service.profile : ({})
  readonly property var dailyLessons: root.serviceReady && service.day
    && Array.isArray(service.day.lessons) ? service.day.lessons : []
  readonly property var scheduleEntries: root.serviceReady && service.schedule
    && Array.isArray(service.schedule.entries) ? service.schedule.entries : []
  readonly property var selectedScheduleEntries: {
    if (!root.serviceReady || root.calSelectedDate === "") return []
    return Schedule.lessonsForDate(service.schedule, root.calSelectedDate, true)
  }
  readonly property var dueLessons: {
    var result = []
    if (!root.serviceReady || !service.journalReady) return result
    var now = root.today.getHours() * 60 + root.today.getMinutes()
    for (var i = 0; i < root.dailyLessons.length; i++) {
      var lesson = root.dailyLessons[i]
      if (String(lesson.status || "planned") !== "planned") continue
      if (String(lesson.scheduleId || "") === "") continue
      if (root.lessonHasEntry(lesson)) continue
      var start = root.minutesFromTime(lesson.startTime)
      if (start < 0 || start >= now) continue
      result.push(lesson)
    }
    return result
  }
  readonly property var todayLessons: {
    var result = []
    for (var i = 0; i < root.dailyLessons.length; i++) {
      var lesson = root.dailyLessons[i]
      if (!root.lessonHasEntry(lesson)) continue
      result.push(lesson)
    }
    return result
  }
  readonly property var profileFields: {
    var rows = []
    var p = root.profile || {}
    var fields = [
      { key: "student", label: root.t("profile.student") },
      { key: "school", label: root.t("profile.school") },
      { key: "className", label: root.t("profile.class") }
    ]
    for (var i = 0; i < fields.length; i++) {
      var value = String(p[fields[i].key] == null ? "" : p[fields[i].key]).trim()
      if (value !== "") rows.push({ label: fields[i].label, value: value })
    }
    return rows
  }
  readonly property string todaySummary: {
    var total = root.todayLessons.length
    if (total === 0) return ""
    var open = 0
    for (var i = 0; i < total; i++) {
      if (String(root.todayLessons[i].status || "planned") === "planned") open++
    }
    if (open === 0) return root.t("today.allDone")
    return root.lessonCountText(total) + " · "
      + root.tf("overview.openCount", [String(open)])
  }
  readonly property var statusOptions: DayEntry.STATUSES
  readonly property var statusLabels: {
    var labels = []
    for (var i = 0; i < root.statusOptions.length; i++) {
      labels.push(I18n.t(root.lang, "status." + root.statusOptions[i]))
    }
    return labels
  }
  readonly property var recurrenceOptions: ["weekly", "biweekly", "cycle"]
  readonly property var recurrenceLabels: [
    I18n.t(root.lang, "pattern.weekly"),
    I18n.t(root.lang, "pattern.biweekly"),
    I18n.tf(root.lang, "pattern.cycle", [String(root.scheduleCycleWeeks || 2)])
  ]
  readonly property var entryRecurrenceLabels: [
    I18n.t(root.lang, "pattern.weekly"),
    I18n.t(root.lang, "pattern.biweekly"),
    I18n.tf(root.lang, "pattern.cycle", [String(root.entryCycleWeeks || 2)])
  ]
  readonly property var entryKindOptions: ["single", "recurring"]
  readonly property var entryKindLabels: [
    I18n.t(root.lang, "entry.form.single"),
    I18n.t(root.lang, "entry.form.recurring")
  ]
  readonly property var exportScopeOptions: ["day", "range", "all"]
  readonly property var exportScopeLabels: [
    I18n.t(root.lang, "export.scope.currentDay"),
    I18n.t(root.lang, "export.scope.range"),
    I18n.t(root.lang, "export.scope.all")
  ]
  readonly property var journalFieldKeys: [
    "theme", "summary", "whatWasDone", "individualWork", "groupWork",
    "classTest", "whatLearned", "whatWasNew", "skillsApplied", "skillsImproved",
    "wantToUnderstand", "openQuestions", "participation", "concentration",
    "timeManagement", "whatWentWell", "whatWasDifficult", "whatCanBeImproved",
    "collaboration", "groupWorkBehavior", "socialWhatWorked", "socialWhatDidnt",
    "socialCanBeImproved", "socialLearned", "personalReflection"
  ]

  readonly property color contentForeground: bar ? bar.foreground : Color.foreground
  readonly property color secondaryForeground: Qt.darker(contentForeground, 1.35)
  readonly property color tertiaryForeground: Qt.darker(contentForeground, 1.45)
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property int panelWidth: Style.space(560)
  readonly property int maxPanelHeight: Style.space(680)

  readonly property string stateMessage: {
    if (!root.service) return I18n.t(root.lang, "panel.serviceUnavailable")
    if (root.serviceLoading) return I18n.t(root.lang, "panel.loadingNotice")
    if (!root.serviceReady) {
      return root.serviceError !== "" ? root.serviceError
        : I18n.t(root.lang, "panel.serviceError")
    }
    return ""
  }
  readonly property bool stateIsError: root.service && !root.serviceLoading && !root.serviceReady

  function t(key) { return I18n.t(root.lang, key) }
  function tf(key, args) { return I18n.tf(root.lang, key, args) }
  function deepCopy(value) { return JSON.parse(JSON.stringify(value)) }
  function todayKey() { return DataStore.todayKeyFor(root.today) }
  function formatDate(dateKey) { return I18n.formatDate(root.lang, dateKey) }
  function formatToday() { return root.formatDate(root.todayKey()) }
  function statusLabel(status) { return I18n.t(root.lang, "status." + String(status || "planned")) }
  function statusColor(status) {
    if (status === "completed") return Color.accent
    if (status === "cancelled") return Color.urgent
    if (status === "event") return Color.accent
    if (status === "skipped") return Color.muted
    return root.tertiaryForeground
  }
  function subjectInitial(subject) {
    var text = String(subject || "").trim()
    return text !== "" ? text.charAt(0).toUpperCase() : "?"
  }
  function minutesFromTime(value) {
    var parts = String(value == null ? "" : value).split(":")
    if (parts.length !== 2) return -1
    var hours = parseInt(parts[0], 10)
    var minutes = parseInt(parts[1], 10)
    if (!isFinite(hours) || !isFinite(minutes)) return -1
    if (hours < 0 || hours > 23 || minutes < 0 || minutes > 59) return -1
    return hours * 60 + minutes
  }
  function lessonHasEntry(lesson) {
    if (!lesson) return false
    if (String(lesson.status || "planned") !== "planned") return true
    if (String(lesson.title || "").trim() !== "") return true
    if (String(lesson.note || "").trim() !== "") return true
    if (String(lesson.cancellationReason || "").trim() !== "") return true
    if (String(lesson.eventDetails || "").trim() !== "") return true
    if (!root.serviceReady || !service.journalReady || !service.journal) return false
    var entry = JournalEntry.findForLesson(service.journal, lesson.id)
    return entry ? JournalEntry.hasContent(entry) : false
  }
  function lessonCountText(count) {
    return I18n.tf(root.lang, Number(count) === 1
      ? "overview.lessonOne" : "overview.lessonMany", [String(count)])
  }
  function durationText(minutes) {
    return I18n.tf(root.lang, "common.minutes", [String(minutes == null ? "" : minutes)])
  }
  function patternLabel(pattern) {
    var p = pattern || { type: "weekly" }
    if (p.type === "biweekly") return I18n.t(root.lang, "pattern.biweekly")
    if (p.type === "cycle") return I18n.tf(root.lang, "pattern.cycle", [String(p.cycleWeeks || 2)])
    return I18n.t(root.lang, "pattern.weekly")
  }
  function setToast(text, isError) {
    root.toastText = String(text || "")
    root.toastError = isError === true
    root.toastGeneration++
    toastTimer.restart()
  }
  function noteTextFocus(active) {
    root.textFocusCount = Math.max(0, root.textFocusCount + (active ? 1 : -1))
  }
  function setConfirm(kind, value) {
    root.confirmKind = String(kind || "")
    root.confirmValue = String(value || "")
  }
  function clearConfirm() {
    root.confirmKind = ""
    root.confirmValue = ""
  }

  function refresh() { root.today = new Date() }

  function open() {
    if (root.historySaving) return
    root.refresh()
    if (root.hasDirtyHistory()) {
      // Never reset the tab or reload today's data over an unsaved history
      // draft. Show the panel with its existing dirty banner/confirmation.
      root.controller.show()
      return
    }
    root.textFocusCount = 0
    root.currentTab = "overview"
    root.overviewMode = "main"
    root.clearConfirm()
    if (root.entryDate === "") root.entryDate = root.todayKey()
    if (root.exportDay === "") root.exportDay = root.todayKey()
    if (root.exportFrom === "") root.exportFrom = root.weekStartKey()
    if (root.exportTo === "") root.exportTo = root.todayKey()
    if (root.serviceReady) service.loadDay(root.todayKey(), true)
    root.refreshWeekStats()
    root.controller.show()
  }

  function close() {
    if (root.historySaving) return
    if (root.hasDirtyHistory()) {
      root.setConfirm("close", "")
      return
    }
    root.textFocusCount = 0
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function") {
      return root.bar.switchPanelFrom(root.hostWidget || root, direction)
    }
    return false
  }

  function openConfig() {
    if (!root.service || !service.configReady) {
      root.setToast(I18n.t(root.lang, "panel.serviceUnavailable"), true)
      return
    }
    if (service.openConfigFile()) root.close()
  }

  function navigateTab(tab) {
    root.textFocusCount = 0
    root.currentTab = tab
    root.overviewMode = "main"
    root.historyLoadToken++
    root.historyLoading = false
    if (tab === "history") {
      root.selectedHistoryDate = ""
      root.historyDayDraft = null
      root.historyJournalDraft = null
      root.historySnapshot = ""
      root.historyEditing = false
      root.historyDirty = false
      root.historyError = ""
      root.loadHistoryDates()
    } else if (tab === "overview") root.refreshWeekStats()
    else if (tab === "newEntry") {
      if (root.entryDate === "") root.entryDate = root.todayKey()
    } else if (tab === "export") {
      if (root.exportDay === "") root.exportDay = root.todayKey()
      if (root.exportFrom === "") root.exportFrom = root.weekStartKey()
      if (root.exportTo === "") root.exportTo = root.todayKey()
    }
  }

  function requestTab(tab) {
    if (root.historySaving) return
    if (tab === root.currentTab) {
      if (tab === "overview") root.overviewMode = "main"
      return
    }
    if (root.hasDirtyHistory()) {
      root.setConfirm("tab", tab)
      return
    }
    root.navigateTab(tab)
  }

  function openOverviewMode(mode) {
    if (root.historySaving) return
    if (root.hasDirtyHistory()) {
      root.setConfirm("overviewMode", String(mode || ""))
      return
    }
    root._openOverviewModeNow(mode)
  }

  function _openOverviewModeNow(mode) {
    root.navigateTab("overview")
    if (mode === "profile") root.openProfileEditor()
    else if (mode === "schedule") root.openScheduleManager()
  }

  function hasDirtyHistory() {
    return root.historyEditing && root.historyDirty
  }

  function _historyDraftSignature() {
    return HistoryDraft.signature(root.historyDayDraft, root.historyJournalDraft)
  }

  function _refreshHistoryDirty() {
    root.historyDirty = root.historyEditing
      && HistoryDraft.isDirty(root.historySnapshot, root.historyDayDraft,
        root.historyJournalDraft)
  }

  function saveActiveForm() {
    if (!root.opened) return
    if (root.currentTab === "newEntry") return root.saveNewEntry()
    if (root.currentTab === "history" && root.historyEditing) return root.saveHistoryDate()
    if (root.currentTab === "overview") {
      if (root.overviewMode === "lesson") return root.saveLesson()
      if (root.overviewMode === "profile") return root.saveProfileEditor()
      if (root.overviewMode === "schedule" && root.scheduleAdding) {
        return root.saveScheduleEntry()
      }
    }
  }

  function validateValues(subject, startTime, durationMinutes, status, cancellationReason) {
    if (String(subject == null ? "" : subject).trim() === "") {
      return I18n.t(root.lang, "entry.error.subject")
    }
    if (!DayEntry.isValidTime(startTime)) return I18n.t(root.lang, "entry.error.time")
    if (DayEntry.normalizeDuration(durationMinutes, null) === null) {
      return I18n.t(root.lang, "entry.error.duration")
    }
    if (!DayEntry.isValidStatus(status)) return I18n.t(root.lang, "entry.error.status")
    if (status === "cancelled" && String(cancellationReason || "").trim() === "") {
      return I18n.t(root.lang, "entry.error.cancellationReason")
    }
    return ""
  }

  function buildPattern(startDate, type, cycleWeeks, endDate) {
    if (type !== "weekly" && type !== "biweekly" && type !== "cycle") return null
    var pattern = { type: type, startDate: startDate }
    if (type === "cycle") {
      var weeks = Math.floor(Number(cycleWeeks))
      if (!isFinite(weeks) || weeks < 2) return null
      pattern.cycleWeeks = weeks
      pattern.cyclePattern = []
      for (var i = 0; i < weeks; i++) pattern.cyclePattern.push(i === 0)
    }
    if (String(endDate || "").trim() !== "") {
      if (!DataStore.isValidDateKey(endDate) || String(endDate) < String(startDate)) {
        return null
      }
      pattern.endDate = String(endDate)
    }
    return pattern
  }

  function weekStartKey() {
    var d = new Date(root.today.getFullYear(), root.today.getMonth(), root.today.getDate())
    d.setDate(d.getDate() - ((d.getDay() + 6) % 7))
    return DataStore.todayKeyFor(d)
  }

  function weekDateKeys() {
    var d = new Date(root.today.getFullYear(), root.today.getMonth(), root.today.getDate())
    d.setDate(d.getDate() - ((d.getDay() + 6) % 7))
    var keys = []
    for (var i = 0; i < 7; i++) {
      keys.push(DataStore.todayKeyFor(d))
      d.setDate(d.getDate() + 1)
    }
    return keys
  }

  function refreshWeekStats() {
    root.weekLoadToken++
    var token = root.weekLoadToken
    root.weekOpen = 0
    root.weekCompleted = 0
    root.weekCancelled = 0
    if (!root.serviceReady) {
      root.weekStatsLoading = false
      return
    }
    var keys = root.weekDateKeys()
    var today = root.todayKey()
    var remaining = keys.length
    root.weekStatsLoading = true
    var applyDay = function(day) {
      if (!day || !Array.isArray(day.lessons)) return
      for (var i = 0; i < day.lessons.length; i++) {
        var status = String(day.lessons[i].status || "planned")
        if (status === "planned") root.weekOpen++
        else if (status === "completed") root.weekCompleted++
        else if (status === "cancelled") root.weekCancelled++
      }
    }
    var finishOne = function() {
      if (token !== root.weekLoadToken) return
      remaining--
      if (remaining <= 0) root.weekStatsLoading = false
    }
    for (var i = 0; i < keys.length; i++) {
      (function(key) {
        if (key === today && service.dayReady && service.loadedDayKey === key) {
          applyDay(service.day)
          finishOne()
          return
        }
        service.loadHistoryDayAsync(key, function(day, journal, error) {
          if (token !== root.weekLoadToken) return
          if (error === "") applyDay(day)
          finishOne()
        })
      })(keys[i])
    }
  }

  function openProfileEditor() {
    var p = root.profile || {}
    root.editStudent = String(p.student || "")
    root.editSchool = String(p.school || "")
    root.editClass = String(p.className || "")
    root.profileError = ""
    root.profileDirty = false
    root.overviewMode = "profile"
  }

  function saveProfileEditor() {
    if (root.profileSaving) return
    if (!root.serviceReady) {
      root.profileError = I18n.t(root.lang, "panel.serviceUnavailable")
      return
    }
    if (service.profileWriteBlocked) {
      root.profileError = I18n.t(root.lang, "common.readOnly")
      return
    }
    root.profileSaving = true
    root.profileError = ""
    service.saveProfile({
      schemaVersion: 1,
      student: root.editStudent,
      school: root.editSchool,
      className: root.editClass
    }, function(ok, message) {
      root.profileSaving = false
      if (!ok) {
        root.profileError = String(message || I18n.t(root.lang, "error.saveFailed"))
        return
      }
      root.profileDirty = false
      root.profileError = ""
      root.setToast(I18n.t(root.lang, "profile.saved"), false)
      root.overviewMode = "main"
    })
  }

  function fillLessonDraft(lessonId) {
    var id = String(lessonId || "")
    for (var i = 0; i < root.dailyLessons.length; i++) {
      var lesson = root.dailyLessons[i]
      if (String(lesson.id) !== id) continue
      root.selectedLessonId = id
      root.selectedLessonDate = root.serviceReady && service.loadedDayKey !== ""
        ? String(service.loadedDayKey) : root.todayKey()
      root.lessonSubject = String(lesson.subject || "")
      root.lessonStartTime = String(lesson.startTime || "")
      root.lessonDuration = String(lesson.durationMinutes == null ? 45 : lesson.durationMinutes)
      root.lessonStatus = String(lesson.status || "planned")
      root.lessonTitle = String(lesson.title || "")
      root.lessonNote = String(lesson.note || "")
      root.lessonCancellationReason = String(lesson.cancellationReason || "")
      root.lessonEventDetails = String(lesson.eventDetails || "")
      root.lessonScheduleManaged = String(lesson.scheduleId || "") !== ""
      root.lessonDirty = false
      root.lessonSaving = false
      root.lessonError = ""
      root.pendingLessonId = ""
      return true
    }
    return false
  }

  function openLessonEditor(lessonId) {
    root.currentTab = "overview"
    root.overviewMode = "lesson"
    root.selectedLessonId = String(lessonId || "")
    root.pendingLessonId = String(lessonId || "")
    root.lessonScheduleManaged = false
    root.lessonError = ""
    if (root.fillLessonDraft(lessonId)) return
    if (root.serviceReady) service.loadDay(root.todayKey(), true)
  }

  function openLesson(lessonId) {
    if (root.historySaving) return
    var id = String(lessonId || "")
    root.refresh()
    if (root.hasDirtyHistory()) {
      root.setConfirm("openLesson", id)
      root.controller.show()
      return
    }
    root._openLessonNow(id)
  }

  function _openLessonNow(lessonId) {
    var id = String(lessonId || "")
    root.textFocusCount = 0
    root.currentTab = "overview"
    root.overviewMode = "lesson"
    root.selectedLessonId = id
    root.selectedLessonDate = root.todayKey()
    root.pendingLessonId = id
    root.lessonScheduleManaged = false
    root.lessonError = id === "" ? I18n.t(root.lang, "lesson.notFound", [""]) : ""
    if (root.serviceReady) {
      var key = root.todayKey()
      if (service.loadedDayKey !== key || !service.dayReady) service.loadDay(key, true)
      root.fillLessonDraft(id)
    }
    root.controller.show()
  }

  function saveLesson() {
    if (root.lessonSaving) return
    if (!root.serviceReady) {
      root.lessonError = I18n.t(root.lang, "panel.serviceUnavailable")
      return
    }
    var validation = root.validateValues(root.lessonSubject, root.lessonStartTime,
      root.lessonDuration, root.lessonStatus, root.lessonCancellationReason)
    if (validation !== "") {
      root.lessonError = validation
      return
    }
    if (!DataStore.isValidDateKey(root.selectedLessonDate)) {
      root.lessonError = I18n.tf(root.lang, "history.invalidDate", [root.selectedLessonDate])
      return
    }
    root.lessonSaving = true
    root.lessonError = ""
    service.saveEntryForDate(root.selectedLessonDate, {
      id: root.selectedLessonId,
      subject: root.lessonSubject,
      startTime: root.lessonStartTime,
      durationMinutes: parseInt(root.lessonDuration, 10),
      status: root.lessonStatus,
      title: root.lessonTitle,
      note: root.lessonNote,
      cancellationReason: root.lessonCancellationReason,
      eventDetails: root.lessonEventDetails
    }, function(ok, message) {
      root.lessonSaving = false
      if (!ok) {
        root.lessonError = String(message || I18n.t(root.lang, "error.saveFailed"))
        return
      }
      root.lessonDirty = false
      root.lessonError = ""
      root.setToast(I18n.t(root.lang, "lesson.saved"), false)
      root.refreshWeekStats()
    })
  }

  function openScheduleManager() {
    root.calSelectedDate = root.todayKey()
    root.calYear = root.today.getFullYear()
    root.calMonth = root.today.getMonth()
    root.scheduleAdding = false
    root.scheduleError = ""
    root.overviewMode = "schedule"
  }

  function calMonthLabel() {
    return I18n.formatMonthYear(root.lang, root.calYear, root.calMonth)
  }

  function calPrevMonth() {
    if (root.calMonth === 0) { root.calMonth = 11; root.calYear-- }
    else root.calMonth--
  }

  function calNextMonth() {
    if (root.calMonth === 11) { root.calMonth = 0; root.calYear++ }
    else root.calMonth++
  }

  function calToday() {
    root.calYear = root.today.getFullYear()
    root.calMonth = root.today.getMonth()
    root.calSelectedDate = root.todayKey()
  }

  function selectCalendarDate(dateKey) {
    if (!DataStore.isValidDateKey(dateKey)) return
    var date = DataStore.dateKeyToDate(dateKey)
    if (date) {
      root.calYear = date.getFullYear()
      root.calMonth = date.getMonth()
    }
    root.calSelectedDate = String(dateKey)
    root.scheduleError = ""
  }

  function scheduleHasLessons(dateKey) {
    if (!root.serviceReady || !DataStore.isValidDateKey(dateKey)) return false
    return Schedule.lessonsForDate(service.schedule, dateKey).length > 0
  }

  function toggleScheduleEntry(entry) {
    if (!root.serviceReady || !entry) return
    var entryId = String(entry.id)
    var enabled = entry.enabled !== true
    service.updateScheduleEntry(entryId, { enabled: enabled }, function(ok, message) {
      if (!ok) root.setToast(String(message || I18n.t(root.lang, "error.saveFailed")), true)
      else root.refreshWeekStats()
    })
  }

  function removeScheduleEntry(entry) {
    if (!root.serviceReady || !entry) return
    service.removeScheduleEntry(String(entry.id), function(ok, message) {
      if (!ok) {
        root.setToast(String(message || I18n.t(root.lang, "error.saveFailed")), true)
        return
      }
      root.setToast(I18n.t(root.lang, "schedule.removed"), false)
      root.refreshWeekStats()
    })
  }

  function resetScheduleForm() {
    root.scheduleSubject = ""
    root.scheduleStartTime = "08:00"
    root.scheduleDuration = "45"
    root.schedulePatternType = ""
    root.scheduleCycleWeeks = "2"
    root.scheduleEndDate = ""
    root.scheduleError = ""
  }

  function saveScheduleEntry() {
    if (root.scheduleSaving) return
    if (!root.serviceReady) {
      root.scheduleError = I18n.t(root.lang, "panel.serviceUnavailable")
      return
    }
    if (!DataStore.isValidDateKey(root.calSelectedDate)) {
      root.scheduleError = I18n.t(root.lang, "schedule.selectDate")
      return
    }
    var validation = root.validateValues(root.scheduleSubject, root.scheduleStartTime,
      root.scheduleDuration, "planned", "")
    if (validation !== "") {
      root.scheduleError = validation
      return
    }
    if (root.schedulePatternType === "") {
      root.scheduleError = I18n.t(root.lang, "schedule.error.recurrence")
      return
    }
    var pattern = root.buildPattern(root.calSelectedDate, root.schedulePatternType,
      root.scheduleCycleWeeks, root.scheduleEndDate)
    if (!pattern) {
      root.scheduleError = root.schedulePatternType === "cycle"
        && Math.floor(Number(root.scheduleCycleWeeks)) < 2
        ? I18n.t(root.lang, "schedule.error.cycleWeeks")
        : I18n.t(root.lang, "entry.error.endDate")
      return
    }
    root.scheduleSaving = true
    root.scheduleError = ""
    var date = Schedule.dateKeyToDate(root.calSelectedDate)
    service.addScheduleEntry(root.scheduleSubject,
      Schedule.dayNameFromDate(date), root.scheduleStartTime,
      parseInt(root.scheduleDuration, 10), pattern, false,
      function(ok, entryOrError) {
        root.scheduleSaving = false
        if (!ok) {
          root.scheduleError = String(entryOrError || I18n.t(root.lang, "error.saveFailed"))
          return
        }
        root.resetScheduleForm()
        root.scheduleAdding = false
        root.setToast(I18n.t(root.lang, "schedule.saved"), false)
        root.refreshWeekStats()
      })
  }

  function resetNewEntryForm() {
    root.entryKind = "single"
    root.entryDate = root.todayKey()
    root.entrySubject = ""
    root.entryStartTime = "08:00"
    root.entryDuration = "45"
    root.entryStatus = "planned"
    root.entryTitle = ""
    root.entryNotes = ""
    root.entryJournalSummary = ""
    root.entryCancellationReason = ""
    root.entryEventDetails = ""
    root.entryRecurrence = ""
    root.entryCycleWeeks = "2"
    root.entryEndDate = ""
    root.entryError = ""
  }

  function saveNewEntry() {
    if (root.entrySaving) return
    if (!root.serviceReady) {
      root.entryError = I18n.t(root.lang, "panel.serviceUnavailable")
      return
    }
    if (!DataStore.isValidDateKey(root.entryDate)) {
      root.entryError = I18n.tf(root.lang, "history.invalidDate", [root.entryDate])
      return
    }
    var validation = root.validateValues(root.entrySubject, root.entryStartTime,
      root.entryDuration, root.entryStatus, root.entryCancellationReason)
    if (validation !== "") {
      root.entryError = validation
      return
    }
    var pattern = null
    if (root.entryKind === "recurring") {
      if (root.entryRecurrence === "") {
        root.entryError = I18n.t(root.lang, "entry.error.recurrence")
        return
      }
      pattern = root.buildPattern(root.entryDate, root.entryRecurrence,
        root.entryCycleWeeks, root.entryEndDate)
      if (!pattern) {
        root.entryError = root.entryRecurrence === "cycle"
          && Math.floor(Number(root.entryCycleWeeks)) < 2
          ? I18n.t(root.lang, "entry.error.cycleWeeks")
          : I18n.t(root.lang, "entry.error.endDate")
        return
      }
    }

    root.entrySaving = true
    root.entryError = ""
    console.log("ePortfolio trace: saveNewEntry start date=" + root.entryDate
      + " kind=" + root.entryKind)
    var journal = {}
    if (String(root.entryTitle || "").trim() !== "") journal.theme = root.entryTitle
    if (String(root.entryJournalSummary || "").trim() !== "") {
      journal.summary = root.entryJournalSummary
    }
    var fields = {
      subject: root.entrySubject,
      startTime: root.entryStartTime,
      durationMinutes: parseInt(root.entryDuration, 10),
      status: root.entryStatus,
      title: root.entryTitle,
      note: root.entryNotes,
      cancellationReason: root.entryCancellationReason,
      eventDetails: root.entryEventDetails,
      journal: journal
    }

    var persistEntry = function(scheduleEntry) {
      if (scheduleEntry) fields.scheduleId = String(scheduleEntry.id)
      var completed = false
      var fail = function(message) {
        if (completed) return
        completed = true
        root.entryError = String(message || I18n.t(root.lang, "error.saveFailed"))
        if (scheduleEntry) {
          service.removeScheduleEntry(String(scheduleEntry.id), function(removeOk, removeMessage) {
            if (!removeOk) {
              root.entryError += " " + I18n.tf(root.lang, "entry.error.scheduleRollback",
                [String(removeMessage || "")])
            }
            root.entrySaving = false
          })
        } else {
          root.entrySaving = false
        }
      }
      var accepted = false
      try {
        accepted = service.saveEntryForDate(root.entryDate, fields,
          function(ok, message) {
            if (!ok) {
              fail(message)
              return
            }
            if (completed) return
            completed = true
            root.entrySaving = false
            root.entryError = ""
            root.setToast(I18n.t(root.lang, "entry.form.saved"), false)
            root.resetNewEntryForm()
            root.refreshWeekStats()
          })
      } catch (error) {
        fail(String(error))
        return
      }
      if (!accepted) {
        fail(String(service.lastError || root.serviceError
          || I18n.t(root.lang, "error.saveFailed")))
      }
    }

    if (pattern) {
      var date = Schedule.dateKeyToDate(root.entryDate)
      var scheduleAccepted = false
      try {
        scheduleAccepted = service.addScheduleEntry(root.entrySubject,
          Schedule.dayNameFromDate(date), root.entryStartTime,
          parseInt(root.entryDuration, 10), pattern, true,
          function(ok, entryOrError) {
            if (!ok) {
              root.entrySaving = false
              root.entryError = String(entryOrError || I18n.t(root.lang, "error.saveFailed"))
              return
            }
            persistEntry(entryOrError)
          })
      } catch (error) {
        root.entrySaving = false
        root.entryError = String(error)
        return
      }
      if (!scheduleAccepted) {
        root.entrySaving = false
        root.entryError = String(service.lastError || root.serviceError
          || I18n.t(root.lang, "error.saveFailed"))
      }
    } else {
      persistEntry(null)
    }
  }

  function loadHistoryDates() {
    if (!root.serviceReady) return
    root.historyDatesLoading = true
    service.listHistoryDates(function(dates) {
      root.historyDates = Array.isArray(dates) ? dates : []
      root.historyDatesLoading = false
    })
  }

  function _setHistoryDrafts(day, journal) {
    root.historyDayDraft = root.deepCopy(day)
    root.historyJournalDraft = root.deepCopy(journal)
    root.historySnapshot = HistoryDraft.signature(root.historyDayDraft,
      root.historyJournalDraft)
    root.historyEditing = false
    root.historyDirty = false
    root.historyRevision++
  }

  function _loadHistoryDate(dateKey) {
    var key = String(dateKey || "")
    if (!root.serviceReady || !DataStore.isValidDateKey(key)) return
    var token = ++root.historyLoadToken
    root.selectedHistoryDate = key
    root.historyLoading = true
    root.historyError = ""
    service.loadHistoryDayAsync(key, function(day, journal, error) {
      if (token !== root.historyLoadToken || root.selectedHistoryDate !== key) return
      root.historyLoading = false
      if (String(error || "") !== "") {
        root.historyError = String(error)
        root.historyDayDraft = null
        root.historyJournalDraft = null
        return
      }
      root._setHistoryDrafts(day, journal)
    })
  }

  function requestHistoryDate(dateKey) {
    if (root.historySaving) return
    var key = String(dateKey || "")
    if (key === root.selectedHistoryDate && root.historyError === "") return
    if (root.hasDirtyHistory()) {
      root.setConfirm("historyDate", key)
      return
    }
    if (key === root.selectedHistoryDate && root.serviceReady) {
      service.invalidateHistoryDay(key)
    }
    root._loadHistoryDate(key)
  }

  function requestHistoryList() {
    if (root.historySaving) return
    if (root.hasDirtyHistory()) {
      root.setConfirm("historyList", "")
      return
    }
    root.historyLoadToken++
    root.historyLoading = false
    root.selectedHistoryDate = ""
    root.historyDayDraft = null
    root.historyJournalDraft = null
    root.historySnapshot = ""
    root.historyEditing = false
    root.historyDirty = false
    root.historyError = ""
  }

  function historyMeta() {
    if (!root.service || root.selectedHistoryDate === "") return {}
    return service.historyMeta[root.selectedHistoryDate] || {}
  }

  function historyBlocked() {
    var meta = root.historyMeta()
    return meta.dayBlocked === true || meta.journalBlocked === true
  }

  function unlockHistory() {
    if (!root.historyDayDraft || root.historyBlocked() || root.historySaving) return
    root.historySnapshot = HistoryDraft.signature(root.historyDayDraft,
      root.historyJournalDraft)
    root.historyEditing = true
    root.historyDirty = false
    root.historyError = ""
    root.historyRevision++
  }

  function requestHistoryLock() {
    if (root.historySaving) return
    if (!root.historyEditing) return
    if (root.historyDirty) {
      root.setConfirm("lock", "")
      return
    }
    root.historyEditing = false
    root.historyError = ""
    root.historyRevision++
  }

  function _restoreHistoryDraft() {
    if (root.historySnapshot === "") return true
    try {
      var data = JSON.parse(root.historySnapshot)
      root.historyDayDraft = data[0]
      root.historyJournalDraft = data[1]
      root.historyRevision++
      return true
    } catch (error) {
      root.historyError = I18n.t(root.lang, "error.invalidData")
      return false
    }
  }

  function discardAndContinue() {
    if (root.historySaving) return
    var kind = root.confirmKind
    var value = root.confirmValue
    if (!root._restoreHistoryDraft()) {
      root.clearConfirm()
      return
    }
    root.historyDirty = false
    root.historyEditing = false
    root.clearConfirm()
    if (kind === "close") root.controller.hide()
    else if (kind === "tab") root.navigateTab(value)
    else if (kind === "overviewMode") root._openOverviewModeNow(value)
    else if (kind === "historyDate") root._loadHistoryDate(value)
    else if (kind === "openLesson") root._openLessonNow(value)
    else if (kind === "historyList") {
      root.selectedHistoryDate = ""
      root.historyDayDraft = null
      root.historyJournalDraft = null
      root.historySnapshot = ""
      root.historyError = ""
    } else if (kind === "lock") root.historyError = ""
  }

  function stayInHistoryEditor() { root.clearConfirm() }

  function updateHistoryLesson(lessonId, field, value) {
    if (!root.historyDayDraft || !Array.isArray(root.historyDayDraft.lessons)) return
    for (var i = 0; i < root.historyDayDraft.lessons.length; i++) {
      var lesson = root.historyDayDraft.lessons[i]
      if (String(lesson.id) !== String(lessonId)) continue
      lesson[field] = value
      if (field === "status") root.historyRevision++
      root._refreshHistoryDirty()
      return
    }
  }

  function historyJournalEntry(lessonId) {
    if (!root.historyJournalDraft) return null
    return JournalEntry.findForLesson(root.historyJournalDraft, lessonId)
  }

  function historyJournalValue(lessonId, field) {
    var entry = root.historyJournalEntry(lessonId)
    return entry && entry.content ? String(entry.content[field] || "") : ""
  }

  function historyJournalNonEmptyKeys(lessonId) {
    var entry = root.historyJournalEntry(lessonId)
    if (!entry || !entry.content) return []
    var keys = []
    for (var i = 0; i < root.journalFieldKeys.length; i++) {
      var key = root.journalFieldKeys[i]
      if (String(entry.content[key] || "").trim() !== "") keys.push(key)
    }
    return keys
  }

  function updateHistoryJournal(lessonId, subject, field, value) {
    if (!root.historyJournalDraft) {
      root.historyJournalDraft = JournalEntry.defaultsForDate(root.selectedHistoryDate)
    }
    var entry = JournalEntry.findForLesson(root.historyJournalDraft, lessonId)
    var created = false
    if (!entry) {
      entry = JournalEntry.createEntry(lessonId, subject)
      if (!entry) return
      root.historyJournalDraft.entries.push(entry)
      created = true
    }
    if (!entry.content) entry.content = JournalEntry.emptyContent()
    entry.subject = String(subject || "")
    entry.content[field] = String(value == null ? "" : value)
    // Typing into a previously empty journal and deleting it again must not
    // leave a synthetic empty entry that makes the draft look dirty.
    if (created && !JournalEntry.hasContent(entry)) {
      var entries = root.historyJournalDraft.entries
      for (var i = entries.length - 1; i >= 0; i--) {
        if (String(entries[i].id) === String(entry.id)) {
          entries.splice(i, 1)
          break
        }
      }
    }
    root._refreshHistoryDirty()
  }

  function validateHistoryDraft() {
    if (!root.historyDayDraft || !Array.isArray(root.historyDayDraft.lessons)) return ""
    for (var i = 0; i < root.historyDayDraft.lessons.length; i++) {
      var lesson = root.historyDayDraft.lessons[i]
      var validation = root.validateValues(lesson.subject, lesson.startTime,
        lesson.durationMinutes, lesson.status, lesson.cancellationReason)
      if (validation !== "") return validation
    }
    return ""
  }

  function saveHistoryDate() {
    if (root.historySaving) return
    if (!root.serviceReady || !root.historyDayDraft) {
      root.historyError = I18n.t(root.lang, "panel.serviceUnavailable")
      return
    }
    if (root.historyBlocked()) {
      root.historyError = I18n.t(root.lang, "history.blocked")
      return
    }
    var validation = root.validateHistoryDraft()
    if (validation !== "") {
      root.historyError = validation
      return
    }
    root.historySaving = true
    root.historyError = ""
    var token = ++root.historySaveToken
    var submitted = root._historyDraftSignature()
    var key = root.selectedHistoryDate
    var day = DayEntry.normalize(root.historyDayDraft)
    day.date = key
    var journal = JournalEntry.normalize(root.historyJournalDraft || {})
    journal.date = key
    service.saveHistoryPair(key, day, journal, function(ok, message) {
      if (token !== root.historySaveToken) return
      root.historySaving = false
      if (!ok) {
        if (key === root.selectedHistoryDate) {
          root.historyError = String(message || I18n.t(root.lang, "error.saveFailed"))
        } else {
          root.setToast(String(message || I18n.t(root.lang, "error.saveFailed")), true)
        }
        return
      }
      if (key !== root.selectedHistoryDate) {
        root.setToast(I18n.t(root.lang, "history.saved"), false)
        return
      }
      var unchanged = root._historyDraftSignature() === submitted
      root.historyError = ""
      root.historyRevision++
      if (unchanged) {
        root.historyDayDraft = root.deepCopy(day)
        root.historyJournalDraft = root.deepCopy(journal)
        root.historySnapshot = HistoryDraft.signature(root.historyDayDraft,
          root.historyJournalDraft)
        root.historyDirty = false
        root.historyEditing = false
      } else {
        // Text typed while the write was in flight was not part of the saved
        // payload. Keep the editor and the draft marked dirty.
        root.historySnapshot = HistoryDraft.signature(day, journal)
        root.historyEditing = true
        root._refreshHistoryDirty()
      }
      if (key === root.todayKey()) service.loadDay(key, true)
      root.setToast(I18n.t(root.lang, "history.saved"), false)
      root.refreshWeekStats()
    })
  }

  function startExport() {
    if (!root.serviceReady) {
      root.exportStatus = I18n.t(root.lang, "panel.serviceUnavailable")
      root.exportStatusError = true
      return
    }
    if (service.exportRunning) {
      root.exportStatus = I18n.t(root.lang, "export.running")
      root.exportStatusError = false
      return
    }
    var options = { scope: root.exportScope, subjectFilter: root.exportSubject }
    if (root.exportScope === "day") {
      if (!DataStore.isValidDateKey(root.exportDay)) {
        root.exportStatus = I18n.t(root.lang, "export.errorFrom")
        root.exportStatusError = true
        return
      }
      options.dateKey = root.exportDay
    } else if (root.exportScope === "range") {
      if (!DataStore.isValidDateKey(root.exportFrom)) {
        root.exportStatus = I18n.t(root.lang, "export.errorFrom")
        root.exportStatusError = true
        return
      }
      if (!DataStore.isValidDateKey(root.exportTo)) {
        root.exportStatus = I18n.t(root.lang, "export.errorTo")
        root.exportStatusError = true
        return
      }
      if (String(root.exportFrom) > String(root.exportTo)) {
        root.exportStatus = I18n.t(root.lang, "export.errorRange")
        root.exportStatusError = true
        return
      }
      options.dateFrom = root.exportFrom
      options.dateTo = root.exportTo
    }
    root.exportStatus = I18n.t(root.lang, "export.progress")
    root.exportStatusError = false
    service.exportPortfolio(options, function(ok, message) {
      root.exportStatus = ok
        ? I18n.tf(root.lang, "export.savedTo", [String(message)])
        : String(message || I18n.t(root.lang, "export.failed"))
      root.exportStatusError = !ok
      if (ok) root.setToast(I18n.t(root.lang, "export.success"), false)
    })
  }

  // ---- shared components --------------------------------------------------
  component TabButton: Rectangle {
    id: tab
    property string label: ""
    property string iconText: ""
    property bool active: false
    signal clicked()
    implicitHeight: Style.space(32)
    radius: Style.cornerRadius
    color: tab.active ? Qt.alpha(Color.accent, Style.selectedFillAlpha)
      : tabMouse.containsMouse ? Qt.alpha(root.contentForeground, Style.hoverFillAlpha)
      : "transparent"
    border.color: tab.active ? Qt.alpha(Color.accent, Style.selectedBorderAlpha)
      : tabMouse.containsMouse ? Qt.alpha(root.contentForeground, Style.hoverBorderAlpha)
      : "transparent"
    border.width: 1
    Row {
      anchors.centerIn: parent
      spacing: Style.space(4)
      Text {
        visible: tab.iconText !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: tab.iconText
        color: tab.active ? Color.accent : root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: tab.label
        color: tab.active ? Color.accent : root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: tab.active
      }
    }
    MouseArea {
      id: tabMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tab.clicked()
    }
  }

  component ActionButton: Rectangle {
    id: button
    property string label: ""
    property bool primary: false
    property bool dangerous: false
    signal clicked()
    implicitWidth: Math.max(Style.space(76), buttonText.implicitWidth + Style.space(20))
    implicitHeight: Style.space(34)
    radius: Style.cornerRadius
    color: !button.enabled ? Qt.alpha(root.contentForeground, 0.04)
      : button.dangerous ? Qt.alpha(Color.urgent, 0.16)
      : button.primary ? Qt.alpha(Color.accent, Style.selectedFillAlpha)
      : Qt.alpha(root.contentForeground, 0.07)
    border.width: button.primary ? 0 : 1
    border.color: Qt.alpha(root.contentForeground, 0.16)
    Text {
      id: buttonText
      anchors.centerIn: parent
      text: button.label
      color: !button.enabled ? root.tertiaryForeground
        : button.dangerous ? Color.urgent
        : button.primary ? Color.accent
        : root.contentForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: button.primary
    }
    MouseArea {
      anchors.fill: parent
      enabled: button.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: button.clicked()
    }
  }

  component FieldLabel: Text {
    width: parent ? parent.width : implicitWidth
    wrapMode: Text.Wrap
    color: root.secondaryForeground
    font.family: root.contentFontFamily
    font.pixelSize: Style.font.bodySmall
    font.bold: true
  }

  component FormError: Text {
    width: parent ? parent.width : implicitWidth
    wrapMode: Text.Wrap
    visible: text !== ""
    color: Color.urgent
    font.family: root.contentFontFamily
    font.pixelSize: Style.font.caption
  }

  component FormField: Rectangle {
    id: field
    property string value: ""
    property string placeholder: ""
    property int maxLength: 0
    property bool readOnly: false
    signal edited(string text)
    implicitHeight: Style.space(34)
    color: Qt.alpha(root.contentForeground, 0.05)
    radius: Style.cornerRadius
    border.width: 1
    border.color: input.activeFocus
      ? Qt.alpha(root.contentForeground, 0.32) : Qt.alpha(root.contentForeground, 0.08)
    TextInput {
      id: input
      anchors.fill: parent
      anchors.leftMargin: Style.space(9)
      anchors.rightMargin: Style.space(9)
      text: field.value
      readOnly: field.readOnly
      activeFocusOnPress: !field.readOnly
      activeFocusOnTab: !field.readOnly
      cursorVisible: !field.readOnly && activeFocus
      color: field.readOnly ? root.tertiaryForeground : root.contentForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
      clip: true
      selectByMouse: true
      verticalAlignment: TextInput.AlignVCenter
      onTextChanged: {
        if (field.maxLength > 0 && text.length > field.maxLength) {
          text = text.substring(0, field.maxLength)
        }
        if (input.activeFocus && text !== field.value) field.edited(text)
      }
      Keys.onEscapePressed: input.focus = false
      Keys.onReturnPressed: input.focus = false
      Keys.onTabPressed: function(event) {
        var next = input.nextItemInFocusChain(true)
        if (next && next !== input) next.forceActiveFocus()
        event.accepted = true
      }
      Keys.onBacktabPressed: function(event) {
        var previous = input.nextItemInFocusChain(false)
        if (previous && previous !== input) previous.forceActiveFocus()
        event.accepted = true
      }
      onActiveFocusChanged: {
        root.noteTextFocus(activeFocus)
        if (activeFocus) {
          Qt.callLater(function() {
            if (input.activeFocus) input.selectAll()
          })
        }
      }
    }
    Text {
      visible: input.text === ""
      anchors.left: parent.left
      anchors.leftMargin: Style.space(9)
      anchors.verticalCenter: parent.verticalCenter
      text: field.placeholder
      color: root.tertiaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
    }
    function forceActiveFocus() { input.forceActiveFocus() }
  }

  component FormTextArea: Rectangle {
    id: area
    property string value: ""
    property string placeholder: ""
    property int minHeight: Style.space(64)
    signal edited(string text)
    implicitHeight: Math.max(area.minHeight, edit.implicitHeight + Style.space(16))
    color: Qt.alpha(root.contentForeground, 0.05)
    radius: Style.cornerRadius
    border.width: 1
    border.color: edit.activeFocus
      ? Qt.alpha(root.contentForeground, 0.32) : Qt.alpha(root.contentForeground, 0.08)
    Flickable {
      anchors.fill: parent
      anchors.margins: Style.space(8)
      contentWidth: width
      contentHeight: edit.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      interactive: contentHeight > height
      TextEdit {
        id: edit
        width: parent.width
        text: area.value
        color: root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: TextEdit.Wrap
        selectByMouse: true
        onTextChanged: {
          if (edit.activeFocus && text !== area.value) area.edited(text)
        }
        Keys.onEscapePressed: edit.focus = false
        onActiveFocusChanged: root.noteTextFocus(activeFocus)
      }
    }
    Text {
      visible: edit.text === ""
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.top: parent.top
      anchors.topMargin: Style.space(9)
      text: area.placeholder
      color: root.tertiaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
    }
    function forceActiveFocus() { edit.forceActiveFocus() }
  }

  component OptionSelector: Flow {
    id: selector
    property var options: []
    property var labels: []
    property string value: ""
    signal selected(string value)
    width: parent ? parent.width : implicitWidth
    spacing: Style.space(5)
    Repeater {
      model: selector.options
      Rectangle {
        id: option
        property string optionValue: String(modelData)
        width: optionText.implicitWidth + Style.space(18)
        height: Style.space(28)
        radius: Style.cornerRadius
        color: selector.value === option.optionValue
          ? Qt.alpha(root.contentForeground, 0.16) : Qt.alpha(root.contentForeground, 0.04)
        border.width: 1
        border.color: selector.value === option.optionValue
          ? Qt.alpha(root.contentForeground, 0.28) : "transparent"
        Text {
          id: optionText
          anchors.centerIn: parent
          text: selector.labels && selector.labels[index] !== undefined
            ? String(selector.labels[index]) : option.optionValue
          color: selector.value === option.optionValue
            ? root.contentForeground : root.tertiaryForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          font.bold: selector.value === option.optionValue
        }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: selector.selected(option.optionValue)
        }
      }
    }
  }

  component InfoLine: Row {
    id: info
    required property string label
    required property string value
    property color valueColor: root.contentForeground
    property int valueAlignment: Text.AlignLeft
    width: parent ? parent.width : implicitWidth
    height: Math.max(labelText.implicitHeight, valueText.implicitHeight)
    spacing: Style.space(8)
    Text {
      id: labelText
      width: Math.floor(info.width * 0.32)
      text: info.label
      color: root.secondaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
    Text {
      id: valueText
      width: info.width - labelText.width - info.spacing
      text: info.value
      horizontalAlignment: info.valueAlignment
      color: info.valueColor
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
  }

  component OverviewHeading: Text {
    textFormat: Text.PlainText
    color: Color.accent
    font.family: root.contentFontFamily
    font.pixelSize: Style.font.body
    font.bold: true
  }

  component EmptyState: Rectangle {
    id: empty
    property string message: ""
    property string hint: ""
    width: parent ? parent.width : implicitWidth
    implicitHeight: emptyColumn.implicitHeight + Style.space(20)
    radius: Style.cornerRadius
    color: Qt.alpha(root.contentForeground, 0.025)
    border.width: 1
    border.color: Qt.alpha(root.contentForeground, 0.06)
    Column {
      id: emptyColumn
      anchors.fill: parent
      anchors.margins: Style.space(10)
      spacing: Style.space(2)
      Text {
        width: parent.width
        wrapMode: Text.Wrap
        text: empty.message
        color: root.secondaryForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        visible: empty.hint !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: empty.hint
        color: root.tertiaryForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  component StatLine: RowLayout {
    id: statLine
    required property string label
    required property int value
    width: parent ? parent.width : implicitWidth
    spacing: Style.space(8)
    Text {
      Layout.fillWidth: true
      text: statLine.label
      color: root.secondaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
    Text {
      text: String(statLine.value)
      color: Color.accent
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.title
      font.bold: true
    }
  }

  component WeeklyStatsBlock: Column {
    width: parent ? parent.width : implicitWidth
    spacing: Style.space(6)
    OverviewHeading { text: root.t("overview.weeklyStats") }
    Rectangle {
      width: parent.width
      implicitHeight: statsBody.implicitHeight + Style.space(20)
      radius: Style.cornerRadius
      color: Qt.alpha(root.contentForeground, 0.035)
      border.width: 1
      border.color: Qt.alpha(root.contentForeground, 0.08)
      Column {
        id: statsBody
        anchors.fill: parent
        anchors.margins: Style.space(10)
        spacing: Style.space(6)
        StatLine {
          width: statsBody.width
          label: root.t("stats.open")
          value: root.weekOpen
        }
        PanelSeparator {
          width: parent.width
          foreground: root.contentForeground
          strength: 0.06
        }
        StatLine {
          width: statsBody.width
          label: root.t("stats.completed")
          value: root.weekCompleted
        }
        PanelSeparator {
          width: parent.width
          foreground: root.contentForeground
          strength: 0.06
        }
        StatLine {
          width: statsBody.width
          label: root.t("stats.cancelled")
          value: root.weekCancelled
        }
      }
    }
    Text {
      visible: root.weekStatsLoading
      text: root.t("common.loading")
      color: root.tertiaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component StudentProfileBlock: Column {
    width: parent ? parent.width : implicitWidth
    spacing: Style.space(6)
    OverviewHeading { text: root.t("overview.studentProfile") }
    Rectangle {
      width: parent.width
      implicitHeight: profileBody.implicitHeight + Style.space(20)
      radius: Style.cornerRadius
      color: Qt.alpha(root.contentForeground, 0.035)
      border.width: 1
      border.color: Qt.alpha(root.contentForeground, 0.08)
      Column {
        id: profileBody
        anchors.fill: parent
        anchors.margins: Style.space(10)
        spacing: Style.space(6)
        Repeater {
          model: root.profileFields
          InfoLine {
            width: profileBody.width
            label: modelData.label
            value: modelData.value
            valueColor: Color.accent
            valueAlignment: Text.AlignRight
          }
        }
        Text {
          visible: root.profileFields.length === 0
          width: parent.width
          wrapMode: Text.Wrap
          text: root.t("overview.profileEmpty")
          color: root.tertiaryForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }
    }
  }

  component LessonRow: Rectangle {
    id: row
    required property var lesson
    property bool due: false
    signal clicked()
    width: parent ? parent.width : implicitWidth
    implicitHeight: rowLayout.implicitHeight + Style.space(14)
    radius: Style.cornerRadius
    color: rowMouse.containsMouse
      ? Qt.alpha(root.contentForeground, Style.hoverFillAlpha)
      : Qt.alpha(root.contentForeground, 0.025)
    border.width: 1
    border.color: row.due
      ? Qt.alpha(Color.accent, Style.normalBorderAlpha)
      : Qt.alpha(root.contentForeground, 0.06)
    Row {
      id: rowLayout
      width: parent.width - Style.space(16)
      x: Style.space(8)
      y: Style.space(7)
      spacing: Style.space(9)
      Rectangle {
        width: Style.space(30)
        height: Style.space(30)
        radius: width / 2
        color: Qt.alpha(Color.accent, 0.14)
        Text {
          anchors.centerIn: parent
          text: root.subjectInitial(row.lesson ? row.lesson.subject : "")
          color: Color.accent
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }
      }
      Column {
        width: rowLayout.width - Style.space(30) - rowLayout.spacing
        spacing: Style.space(2)
        Text {
          width: parent.width
          text: row.lesson ? String(row.lesson.subject || "") : ""
          color: root.contentForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          elide: Text.ElideRight
        }
        Text {
          width: parent.width
          text: (row.lesson ? String(row.lesson.startTime || "") : "")
            + "  ·  " + (row.lesson ? root.durationText(row.lesson.durationMinutes) : "")
            + "  ·  " + root.statusLabel(row.lesson ? row.lesson.status : "planned")
            + (row.due ? "  ·  " + root.t("overview.dueLabel") : "")
          color: row.due
            ? Color.accent
            : root.statusColor(row.lesson ? row.lesson.status : "planned")
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
        Text {
          visible: row.lesson && String(row.lesson.title || "").trim() !== ""
          width: parent.width
          text: row.lesson ? String(row.lesson.title || "") : ""
          color: root.secondaryForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }
    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.clicked()
    }
  }

  component HistoryLessonCard: Rectangle {
    id: card
    required property var lesson
    property bool editing: false
    readonly property bool scheduleManaged: card.lesson
      && String(card.lesson.scheduleId || "") !== ""
    readonly property string currentStatus: {
      var revision = root.historyRevision
      return String(card.lesson ? card.lesson.status || "planned" : "planned")
    }
    readonly property bool isCancelled: card.currentStatus === "cancelled"
    readonly property bool isEvent: card.currentStatus === "event"
    width: parent ? parent.width : implicitWidth
    implicitHeight: cardColumn.implicitHeight + Style.space(18)
    radius: Style.cornerRadius
    color: Qt.alpha(root.contentForeground, 0.035)
    border.width: 1
    border.color: Qt.alpha(root.contentForeground, 0.07)
    Column {
      id: cardColumn
      x: Style.space(9)
      y: Style.space(9)
      width: parent.width - Style.space(18)
      spacing: Style.space(6)
      Text {
        visible: !card.editing
        width: parent.width
        wrapMode: Text.Wrap
        text: String(card.lesson ? card.lesson.subject || "" : "")
        color: root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }
      Text {
        visible: !card.editing
        width: parent.width
        wrapMode: Text.Wrap
        text: (card.lesson ? String(card.lesson.startTime || "") : "")
          + "  ·  " + (card.lesson ? root.durationText(card.lesson.durationMinutes) : "")
          + "  ·  " + root.statusLabel(card.currentStatus)
        color: root.statusColor(card.currentStatus)
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        visible: !card.editing && card.lesson && String(card.lesson.title || "").trim() !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: card.lesson ? String(card.lesson.title || "") : ""
        color: root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        visible: !card.editing && card.lesson && String(card.lesson.note || "").trim() !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: card.lesson ? String(card.lesson.note || "") : ""
        color: root.secondaryForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        visible: !card.editing && card.isCancelled
          && String(card.lesson.cancellationReason || "").trim() !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: root.t("lesson.cancellationReason") + ": "
          + String(card.lesson.cancellationReason || "")
        color: root.tertiaryForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        visible: !card.editing && card.isEvent
          && String(card.lesson.eventDetails || "").trim() !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: root.t("lesson.eventDetails") + ": " + String(card.lesson.eventDetails || "")
        color: root.tertiaryForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        visible: card.editing && card.scheduleManaged
        width: parent.width
        wrapMode: Text.Wrap
        text: root.t("history.scheduleManaged")
        color: root.tertiaryForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.caption
      }
      Column {
        visible: card.editing
        width: parent.width
        spacing: Style.space(3)
        FieldLabel { text: root.t("lesson.subject") }
        FormField {
          width: parent.width
          value: card.lesson ? String(card.lesson.subject || "") : ""
          readOnly: card.scheduleManaged
          onEdited: function(text) {
            root.updateHistoryLesson(card.lesson.id, "subject", text)
          }
        }
      }
      Row {
        visible: card.editing
        width: parent.width
        spacing: Style.space(8)
        Column {
          width: (parent.width - parent.spacing) / 2
          spacing: Style.space(3)
          FieldLabel { text: root.t("lesson.startTime") }
          FormField {
            width: parent.width
            value: card.lesson ? String(card.lesson.startTime || "") : ""
            readOnly: card.scheduleManaged
            onEdited: function(text) {
              root.updateHistoryLesson(card.lesson.id, "startTime", text)
            }
          }
        }
        Column {
          width: (parent.width - parent.spacing) / 2
          spacing: Style.space(3)
          FieldLabel { text: root.t("lesson.duration") }
          FormField {
            width: parent.width
            value: card.lesson ? String(card.lesson.durationMinutes || "") : ""
            readOnly: card.scheduleManaged
            onEdited: function(text) {
              root.updateHistoryLesson(card.lesson.id, "durationMinutes", text)
            }
          }
        }
      }
      Column {
        visible: card.editing
        width: parent.width
        spacing: Style.space(3)
        FieldLabel { text: root.t("lesson.status") }
        OptionSelector {
          options: root.statusOptions
          labels: root.statusLabels
          value: card.currentStatus
          onSelected: function(value) {
            root.updateHistoryLesson(card.lesson.id, "status", value)
          }
        }
      }
      Column {
        visible: card.editing
        width: parent.width
        spacing: Style.space(3)
        FieldLabel { text: root.t("lesson.title") }
        FormField {
          width: parent.width
          value: card.lesson ? String(card.lesson.title || "") : ""
          onEdited: function(text) {
            root.updateHistoryLesson(card.lesson.id, "title", text)
          }
        }
      }
      Column {
        visible: card.editing
        width: parent.width
        spacing: Style.space(3)
        FieldLabel { text: root.t("lesson.note") }
        FormTextArea {
          width: parent.width
          value: card.lesson ? String(card.lesson.note || "") : ""
          minHeight: Style.space(48)
          onEdited: function(text) {
            root.updateHistoryLesson(card.lesson.id, "note", text)
          }
        }
      }
      Column {
        visible: card.editing && card.isCancelled
        width: parent.width
        spacing: Style.space(3)
        FieldLabel { text: root.t("lesson.cancellationReason") }
        FormTextArea {
          width: parent.width
          value: card.lesson ? String(card.lesson.cancellationReason || "") : ""
          placeholder: root.t("lesson.cancellationReason.placeholder")
          minHeight: Style.space(44)
          onEdited: function(text) {
            root.updateHistoryLesson(card.lesson.id, "cancellationReason", text)
          }
        }
      }
      Column {
        visible: card.editing && card.isEvent
        width: parent.width
        spacing: Style.space(3)
        FieldLabel { text: root.t("lesson.eventDetails") }
        FormTextArea {
          width: parent.width
          value: card.lesson ? String(card.lesson.eventDetails || "") : ""
          placeholder: root.t("lesson.eventDetails.placeholder")
          minHeight: Style.space(44)
          onEdited: function(text) {
            root.updateHistoryLesson(card.lesson.id, "eventDetails", text)
          }
        }
      }
      PanelSeparator {
        width: parent.width
        visible: card.editing || root.historyJournalNonEmptyKeys(card.lesson.id).length > 0
        foreground: root.contentForeground
      }
      FieldLabel {
        visible: card.editing || root.historyJournalNonEmptyKeys(card.lesson.id).length > 0
        text: root.t("history.journal")
      }
      Text {
        visible: !card.editing && root.historyJournalNonEmptyKeys(card.lesson.id).length === 0
        width: parent.width
        wrapMode: Text.Wrap
        text: root.t("history.noJournal")
        color: root.tertiaryForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.caption
      }
      Repeater {
        model: card.editing ? root.journalFieldKeys : root.historyJournalNonEmptyKeys(card.lesson.id)
        Column {
          width: cardColumn.width
          spacing: Style.space(2)
          FieldLabel { text: root.t("entry." + modelData) }
          FormTextArea {
            visible: card.editing
            width: parent.width
            value: root.historyJournalValue(card.lesson.id, modelData)
            minHeight: Style.space(44)
            onEdited: function(text) {
              root.updateHistoryJournal(card.lesson.id, card.lesson.subject, modelData, text)
            }
          }
          Text {
            visible: !card.editing
            width: parent.width
            wrapMode: Text.Wrap
            text: root.historyJournalValue(card.lesson.id, modelData)
            color: root.secondaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }

  Timer {
    id: toastTimer
    interval: 4200
    repeat: false
    onTriggered: root.toastText = ""
  }

  Timer {
    interval: 60000
    repeat: true
    running: root.opened
    onTriggered: root.refresh()
  }

  Timer {
    id: entrySaveWatchdog
    interval: 15000
    running: root.entrySaving
    repeat: false
    onTriggered: {
      if (!root.entrySaving) return
      console.warn("ePortfolio: entry save timed out for " + root.entryDate
        + " historyBusy=" + (root.service ? root.service._historyBusy : "?")
        + " historyKey=" + (root.service ? root.service._historyLoadKey : "?")
        + " dayWriting=" + (root.service ? root.service._dayWriting : "?")
        + " journalWriting=" + (root.service ? root.service._journalWriting : "?")
        + " dayQueue=" + (root.service && root.service._dayWriterState
          ? root.service._dayWriterState.items.length : "?")
        + " journalQueue=" + (root.service && root.service._journalWriterState
          ? root.service._journalWriterState.items.length : "?"))
      root.entrySaving = false
      root.entryError = root.t("entry.error.saveTimeout")
    }
  }

  Connections {
    target: root.service
    ignoreUnknownSignals: true
    function onReadyChanged() {
      if (!root.serviceReady) return
      root.refreshWeekStats()
      if (root.pendingLessonId !== "" && service.dayReady) {
        root.fillLessonDraft(root.pendingLessonId)
      }
    }
    function onDayReadyChanged() {
      root.refreshWeekStats()
      if (root.pendingLessonId !== "" && service.dayReady) {
        var id = root.pendingLessonId
        if (!root.fillLessonDraft(id) && service.loadedDayKey === root.todayKey()) {
          root.lessonError = I18n.tf(root.lang, "lesson.notFound", [id])
          root.pendingLessonId = ""
        }
      }
    }
    function onDayChanged() { root.refreshWeekStats() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(root.panelWidth)
    contentHeight: panel.fittedContentHeight(contentCol.implicitHeight, root.maxPanelHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.textFocusCount > 0
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        var step = Style.space(48)
        var maxY = Math.max(0, scroll.contentHeight - scroll.height)
        scroll.contentY = Math.max(0, Math.min(maxY, scroll.contentY + dy * step))
      }

      Shortcut {
        sequence: "Ctrl+S"
        enabled: root.opened
        onActivated: root.saveActiveForm()
      }

      Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: contentCol
          width: parent.width
          spacing: Style.space(12)

          // ---- header --------------------------------------------------------
          RowLayout {
            width: parent.width
            spacing: Style.space(10)
            Text {
              text: "\uF02D"
              color: root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.title
            }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(1)
              Text {
                Layout.fillWidth: true
                text: root.t("panel.title")
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                elide: Text.ElideRight
              }
              Text {
                Layout.fillWidth: true
                text: root.t("panel.subtitle")
                color: root.tertiaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
            Text {
              Layout.alignment: Qt.AlignVCenter
              text: root.formatToday()
              color: root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
            PanelActionButton {
              Layout.alignment: Qt.AlignVCenter
              iconText: "\uF007"
              tooltipText: root.t("header.profile")
              size: Style.space(28)
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              onClicked: root.openOverviewMode("profile")
            }
            PanelActionButton {
              Layout.alignment: Qt.AlignVCenter
              iconText: "\uF073"
              tooltipText: root.t("header.schedule")
              size: Style.space(28)
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              onClicked: root.openOverviewMode("schedule")
            }
            PanelActionButton {
              Layout.alignment: Qt.AlignVCenter
              iconText: "\uF013"
              tooltipText: root.t("header.settings")
              size: Style.space(28)
              foreground: root.contentForeground
              fontFamily: root.contentFontFamily
              onClicked: root.openConfig()
            }
          }

          Rectangle {
            visible: root.stateMessage !== ""
            width: parent.width
            height: stateText.implicitHeight + Style.space(14)
            radius: Style.cornerRadius
            color: root.stateIsError
              ? Qt.alpha(Color.urgent, 0.16) : Qt.alpha(root.contentForeground, 0.05)
            Text {
              id: stateText
              anchors.fill: parent
              anchors.margins: Style.space(7)
              wrapMode: Text.Wrap
              text: root.stateMessage
              color: root.stateIsError ? Color.urgent : root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            visible: root.toastText !== ""
            width: parent.width
            height: toastLabel.implicitHeight + Style.space(14)
            radius: Style.cornerRadius
            color: root.toastError
              ? Qt.alpha(Color.urgent, 0.14) : Qt.alpha(root.contentForeground, 0.06)
            Text {
              id: toastLabel
              anchors.fill: parent
              anchors.margins: Style.space(7)
              wrapMode: Text.Wrap
              text: root.toastText
              color: root.toastError ? Color.urgent : root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            visible: root.dataSaveError !== ""
            width: parent.width
            height: dataSaveText.implicitHeight + Style.space(14)
            radius: Style.cornerRadius
            color: Qt.alpha(Color.urgent, 0.16)
            Text {
              id: dataSaveText
              anchors.fill: parent
              anchors.margins: Style.space(7)
              wrapMode: Text.Wrap
              text: root.dataSaveError
              color: Color.urgent
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            visible: root.storageMessage !== ""
            width: parent.width
            height: storageText.implicitHeight + Style.space(14)
            radius: Style.cornerRadius
            color: Qt.alpha(Color.urgent, 0.16)
            Text {
              id: storageText
              anchors.fill: parent
              anchors.margins: Style.space(7)
              wrapMode: Text.Wrap
              text: root.storageMessage
              color: Color.urgent
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            visible: root.notificationError !== ""
            width: parent.width
            height: notificationText.implicitHeight + Style.space(14)
            radius: Style.cornerRadius
            color: Qt.alpha(Color.urgent, 0.16)
            Text {
              id: notificationText
              anchors.fill: parent
              anchors.margins: Style.space(7)
              wrapMode: Text.Wrap
              text: root.notificationError
              color: Color.urgent
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            visible: root.confirmKind !== ""
            width: parent.width
            height: confirmColumn.implicitHeight + Style.space(16)
            radius: Style.cornerRadius
            color: Qt.alpha(Color.accent, 0.10)
            Column {
              id: confirmColumn
              x: Style.space(8)
              y: Style.space(8)
              width: parent.width - Style.space(16)
              spacing: Style.space(8)
              Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: root.t("history.discardWarning")
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
              }
              Row {
                spacing: Style.space(8)
                ActionButton {
                  label: root.t("history.discard")
                  dangerous: true
                  onClicked: root.discardAndContinue()
                }
                ActionButton {
                  label: root.t("history.stay")
                  primary: true
                  onClicked: root.stayInHistoryEditor()
                }
              }
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(5)
            TabButton {
              width: (parent.width - parent.spacing * 3) / 4
              label: root.t("nav.newEntry")
              iconText: "\uF067"
              active: root.currentTab === "newEntry"
              onClicked: root.requestTab("newEntry")
            }
            TabButton {
              width: (parent.width - parent.spacing * 3) / 4
              label: root.t("nav.overview")
              active: root.currentTab === "overview"
              onClicked: root.requestTab("overview")
            }
            TabButton {
              width: (parent.width - parent.spacing * 3) / 4
              label: root.t("nav.history")
              active: root.currentTab === "history"
              onClicked: root.requestTab("history")
            }
            TabButton {
              width: (parent.width - parent.spacing * 3) / 4
              label: root.t("nav.export")
              active: root.currentTab === "export"
              onClicked: root.requestTab("export")
            }
          }

          PanelSeparator { foreground: root.contentForeground }

          // ---- overview: main ------------------------------------------------
          Column {
            id: overviewMain
            visible: root.currentTab === "overview" && root.overviewMode === "main"
            width: parent.width
            spacing: Style.space(14)

            // A: today's actual entries
            Column {
              width: parent.width
              spacing: Style.space(6)
              RowLayout {
                width: parent.width
                spacing: Style.space(8)
                OverviewHeading {
                  Layout.fillWidth: true
                  text: root.t("overview.today")
                }
                Text {
                  visible: root.todaySummary !== ""
                  text: root.todaySummary
                  color: root.secondaryForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.caption
                }
              }
              Column {
                width: parent.width
                spacing: Style.space(5)
                Repeater {
                  model: root.todayLessons
                  LessonRow {
                    width: parent.width
                    lesson: modelData
                    onClicked: root.openLessonEditor(modelData.id)
                  }
                }
              }
              EmptyState {
                visible: root.todayLessons.length === 0
                width: parent.width
                message: root.t("overview.noLessons")
                hint: root.t("overview.noLessonsHint")
              }
            }

            PanelSeparator {
              foreground: root.contentForeground
              strength: 0.08
            }

            // B: scheduled lessons that are due and not entered yet
            Column {
              width: parent.width
              spacing: Style.space(6)
              RowLayout {
                width: parent.width
                spacing: Style.space(8)
                OverviewHeading {
                  Layout.fillWidth: true
                  text: root.t("overview.due")
                }
                Text {
                  text: root.tf("overview.dueCount", [String(root.dueLessons.length)])
                  color: root.secondaryForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.caption
                }
              }
              Text {
                text: root.t("overview.dueHint")
                color: root.tertiaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
              }
              Column {
                width: parent.width
                spacing: Style.space(5)
                Repeater {
                  model: root.dueLessons
                  LessonRow {
                    width: parent.width
                    lesson: modelData
                    due: true
                    onClicked: root.openLessonEditor(modelData.id)
                  }
                }
              }
              EmptyState {
                visible: root.dueLessons.length === 0
                width: parent.width
                message: root.t("overview.noDue")
                hint: root.t("overview.noDueHint")
              }
            }

            PanelSeparator {
              foreground: root.contentForeground
              strength: 0.08
            }

            // C + D: weekly stats and the selected student's profile
            Row {
              id: lowerWide
              width: parent.width
              spacing: Style.space(14)
              visible: contentCol.width >= Style.space(460)
              WeeklyStatsBlock {
                id: statsWide
                width: (lowerWide.width - lowerWide.spacing * 2 - lowerWideDivider.width) / 2
              }
              Rectangle {
                id: lowerWideDivider
                width: 1
                height: Math.max(statsWide.implicitHeight, profileWide.implicitHeight)
                color: Qt.alpha(root.contentForeground, 0.10)
              }
              StudentProfileBlock {
                id: profileWide
                width: statsWide.width
              }
            }
            Column {
              width: parent.width
              spacing: Style.space(12)
              visible: contentCol.width < Style.space(460)
              WeeklyStatsBlock { width: parent.width }
              PanelSeparator {
                foreground: root.contentForeground
                strength: 0.08
              }
              StudentProfileBlock { width: parent.width }
            }
          }

          // ---- overview: profile editor --------------------------------------
          Column {
            visible: root.currentTab === "overview" && root.overviewMode === "profile"
            enabled: !root.profileSaving
            width: parent.width
            spacing: Style.space(8)
            Row {
              spacing: Style.space(8)
              ActionButton {
                label: "\u2190 " + root.t("common.back")
                onClicked: root.overviewMode = "main"
              }
              Text {
                text: root.t("profile.editTitle")
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            PanelSeparator { foreground: root.contentForeground }
            FieldLabel { text: root.t("profile.student") }
            FormField {
              width: parent.width
              value: root.editStudent
              placeholder: root.t("profile.student")
              onEdited: function(text) { root.editStudent = text; root.profileDirty = true }
            }
            FieldLabel { text: root.t("profile.school") }
            FormField {
              width: parent.width
              value: root.editSchool
              placeholder: root.t("profile.school")
              onEdited: function(text) { root.editSchool = text; root.profileDirty = true }
            }
            FieldLabel { text: root.t("profile.class") }
            FormField {
              width: parent.width
              value: root.editClass
              placeholder: root.t("profile.class")
              onEdited: function(text) { root.editClass = text; root.profileDirty = true }
            }
            FormError { text: root.profileError }
            Row {
              spacing: Style.space(8)
              ActionButton {
                label: root.profileSaving ? root.t("common.loading") : root.t("common.save")
                primary: true
                enabled: !root.profileSaving
                onClicked: root.saveProfileEditor()
              }
              ActionButton {
                label: root.t("common.cancel")
                onClicked: root.overviewMode = "main"
              }
            }
          }

          // ---- overview: lesson editor ---------------------------------------
          Column {
            visible: root.currentTab === "overview" && root.overviewMode === "lesson"
            enabled: !root.lessonSaving
            width: parent.width
            spacing: Style.space(8)
            Row {
              spacing: Style.space(8)
              ActionButton {
                label: "\u2190 " + root.t("common.back")
                onClicked: root.overviewMode = "main"
              }
              Text {
                text: root.t("lesson.editTitle")
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            PanelSeparator { foreground: root.contentForeground }
            Text {
              visible: root.lessonScheduleManaged
              width: parent.width
              wrapMode: Text.Wrap
              text: root.t("history.scheduleManaged")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
            FieldLabel { text: root.t("lesson.subject") }
            FormField {
              width: parent.width
              value: root.lessonSubject
              readOnly: root.lessonScheduleManaged
              onEdited: function(text) { root.lessonSubject = text; root.lessonDirty = true }
            }
            Row {
              width: parent.width
              spacing: Style.space(8)
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(3)
                FieldLabel { text: root.t("lesson.startTime") }
                FormField {
                  width: parent.width
                  value: root.lessonStartTime
                  readOnly: root.lessonScheduleManaged
                  onEdited: function(text) { root.lessonStartTime = text; root.lessonDirty = true }
                }
              }
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(3)
                FieldLabel { text: root.t("lesson.duration") }
                FormField {
                  width: parent.width
                  value: root.lessonDuration
                  readOnly: root.lessonScheduleManaged
                  onEdited: function(text) { root.lessonDuration = text; root.lessonDirty = true }
                }
              }
            }
            FieldLabel { text: root.t("lesson.status") }
            OptionSelector {
              options: root.statusOptions
              labels: root.statusLabels
              value: root.lessonStatus
              onSelected: function(value) {
                root.lessonStatus = value
                root.lessonDirty = true
              }
            }
            FieldLabel { text: root.t("lesson.title") }
            FormField {
              width: parent.width
              value: root.lessonTitle
              onEdited: function(text) { root.lessonTitle = text; root.lessonDirty = true }
            }
            FieldLabel { text: root.t("lesson.note") }
            FormTextArea {
              width: parent.width
              value: root.lessonNote
              minHeight: Style.space(64)
              onEdited: function(text) { root.lessonNote = text; root.lessonDirty = true }
            }
            Column {
              visible: root.lessonStatus === "cancelled"
              width: parent.width
              spacing: Style.space(3)
              FieldLabel { text: root.t("lesson.cancellationReason") }
              FormTextArea {
                width: parent.width
                value: root.lessonCancellationReason
                placeholder: root.t("lesson.cancellationReason.placeholder")
                minHeight: Style.space(48)
                onEdited: function(text) {
                  root.lessonCancellationReason = text
                  root.lessonDirty = true
                }
              }
            }
            Column {
              visible: root.lessonStatus === "event"
              width: parent.width
              spacing: Style.space(3)
              FieldLabel { text: root.t("lesson.eventDetails") }
              FormTextArea {
                width: parent.width
                value: root.lessonEventDetails
                placeholder: root.t("lesson.eventDetails.placeholder")
                minHeight: Style.space(48)
                onEdited: function(text) {
                  root.lessonEventDetails = text
                  root.lessonDirty = true
                }
              }
            }
            FormError { text: root.lessonError }
            Row {
              spacing: Style.space(8)
              ActionButton {
                label: root.lessonSaving ? root.t("common.loading") : root.t("lesson.save")
                primary: true
                enabled: !root.lessonSaving
                onClicked: root.saveLesson()
              }
              ActionButton {
                label: root.t("common.cancel")
                onClicked: root.overviewMode = "main"
              }
            }
          }

          // ---- overview: schedule manager ------------------------------------
          Column {
            id: scheduleView
            visible: root.currentTab === "overview" && root.overviewMode === "schedule"
            enabled: !root.scheduleSaving
            width: parent.width
            spacing: Style.space(8)
            Row {
              spacing: Style.space(8)
              ActionButton {
                label: "\u2190 " + root.t("common.back")
                onClicked: root.overviewMode = "main"
              }
              Text {
                text: root.t("schedule.manageTitle")
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            PanelSeparator { foreground: root.contentForeground }
            Row {
              width: parent.width
              spacing: Style.space(6)
              ActionButton { label: "\u2190"; onClicked: root.calPrevMonth() }
              ActionButton { label: "\u2302 " + root.t("calendar.today"); onClicked: root.calToday() }
              ActionButton { label: "\u2192"; onClicked: root.calNextMonth() }
              Text {
                text: root.calMonthLabel()
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            Row {
              width: parent.width
              spacing: 0
              Repeater {
                model: 7
                Text {
                  width: scheduleView.width / 7
                  horizontalAlignment: Text.AlignHCenter
                  text: I18n.t(root.lang, "calendar.weekdays.short." + modelData)
                  color: root.tertiaryForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }
            Grid {
              id: scheduleGrid
              columns: 7
              width: parent.width
              spacing: 0
              Repeater {
                model: Schedule.calendarDays(root.calYear, root.calMonth)
                Item {
                  id: dayCell
                  width: scheduleGrid.width / 7
                  height: Style.space(34)
                  opacity: modelData.inMonth ? 1 : 0.38
                  property bool selected: modelData.dateKey === root.calSelectedDate
                  property bool current: modelData.dateKey === root.todayKey()
                  property bool hasLessons: root.scheduleHasLessons(modelData.dateKey)
                  Rectangle {
                    anchors.fill: parent
                    anchors.margins: Style.space(2)
                    radius: Style.cornerRadius
                    color: dayCell.selected ? Qt.alpha(root.contentForeground, 0.20)
                      : dayCell.current ? Qt.alpha(root.contentForeground, 0.08) : "transparent"
                    Text {
                      anchors.centerIn: parent
                      text: String(modelData.day)
                      color: dayCell.selected || dayCell.current
                        ? root.contentForeground : root.tertiaryForeground
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.bold: dayCell.selected || dayCell.current
                    }
                    Rectangle {
                      visible: dayCell.hasLessons
                      width: Style.space(4)
                      height: Style.space(4)
                      radius: width / 2
                      color: root.contentForeground
                      anchors.bottom: parent.bottom
                      anchors.bottomMargin: Style.space(2)
                      anchors.horizontalCenter: parent.horizontalCenter
                    }
                  }
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectCalendarDate(modelData.dateKey)
                  }
                }
              }
            }

            PanelSeparator { foreground: root.contentForeground }
            Text {
              visible: root.calSelectedDate === ""
              text: root.t("schedule.selectDate")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Text {
              visible: root.calSelectedDate !== ""
              width: parent.width
              wrapMode: Text.Wrap
              text: root.tf("schedule.entriesForDate", [root.formatDate(root.calSelectedDate)])
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }
            Repeater {
              model: root.selectedScheduleEntries
              Rectangle {
                width: parent.width
                height: scheduleEntryRow.implicitHeight + Style.space(12)
                radius: Style.cornerRadius
                color: Qt.alpha(root.contentForeground, 0.035)
                Row {
                  id: scheduleEntryRow
                  x: Style.space(8)
                  y: Style.space(6)
                  width: parent.width - Style.space(16)
                  spacing: Style.space(8)
                  Column {
                    width: parent.width - 200
                    spacing: Style.space(1)
                    Text {
                      width: parent.width
                      text: String(modelData.subject || "")
                      color: root.contentForeground
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      elide: Text.ElideRight
                    }
                    Text {
                      width: parent.width
                      text: String(modelData.startTime || "") + "  ·  "
                        + root.durationText(modelData.durationMinutes) + "  ·  "
                        + root.patternLabel(modelData.pattern) + "  ·  "
                        + root.t(modelData.enabled ? "common.enabled" : "common.disabled")
                      color: root.tertiaryForeground
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }
                  ActionButton {
                    label: root.t(modelData.enabled ? "common.disable" : "common.enable")
                    onClicked: root.toggleScheduleEntry(modelData)
                  }
                  ActionButton {
                    label: root.t("common.remove")
                    dangerous: true
                    onClicked: root.removeScheduleEntry(modelData)
                  }
                }
              }
            }
            Text {
              visible: root.calSelectedDate !== "" && root.selectedScheduleEntries.length === 0
              text: root.t("schedule.noEntries")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ActionButton {
              visible: root.calSelectedDate !== "" && !root.scheduleAdding
              label: "+ " + root.t("schedule.addEntry")
              primary: true
              onClicked: root.scheduleAdding = true
            }
            Column {
              visible: root.scheduleAdding
              width: parent.width
              spacing: Style.space(5)
              Text {
                text: root.t("schedule.addTitle")
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }
              FormField {
                width: parent.width
                value: root.scheduleSubject
                placeholder: root.t("schedule.subject")
                onEdited: function(text) { root.scheduleSubject = text }
              }
              Row {
                width: parent.width
                spacing: Style.space(8)
                Column {
                  width: (parent.width - parent.spacing) / 2
                  spacing: Style.space(3)
                  FieldLabel { text: root.t("schedule.time") }
                  FormField {
                    width: parent.width
                    value: root.scheduleStartTime
                    placeholder: "08:00"
                    onEdited: function(text) { root.scheduleStartTime = text }
                  }
                }
                Column {
                  width: (parent.width - parent.spacing) / 2
                  spacing: Style.space(3)
                  FieldLabel { text: root.t("schedule.duration") }
                  FormField {
                    width: parent.width
                    value: root.scheduleDuration
                    placeholder: "45"
                    onEdited: function(text) { root.scheduleDuration = text }
                  }
                }
              }
              FieldLabel { text: root.t("schedule.recurrence") }
              OptionSelector {
                options: root.recurrenceOptions
                labels: root.recurrenceLabels
                value: root.schedulePatternType
                onSelected: function(value) { root.schedulePatternType = value }
              }
              Row {
                visible: root.schedulePatternType === "cycle"
                width: parent.width
                spacing: Style.space(8)
                Column {
                  width: (parent.width - parent.spacing) / 2
                  spacing: Style.space(3)
                  FieldLabel { text: root.t("schedule.cycleWeeks") }
                  FormField {
                    width: parent.width
                    value: root.scheduleCycleWeeks
                    placeholder: "2"
                    onEdited: function(text) { root.scheduleCycleWeeks = text }
                  }
                }
                Column {
                  width: (parent.width - parent.spacing) / 2
                  spacing: Style.space(3)
                  FieldLabel { text: root.t("entry.form.endDate") }
                  FormField {
                    width: parent.width
                    value: root.scheduleEndDate
                    placeholder: "YYYY-MM-DD"
                    onEdited: function(text) { root.scheduleEndDate = text }
                  }
                }
              }
              Column {
                visible: root.schedulePatternType !== "cycle"
                width: parent.width
                spacing: Style.space(3)
                FieldLabel { text: root.t("pattern.endDate") }
                FormField {
                  width: parent.width
                  value: root.scheduleEndDate
                  placeholder: "YYYY-MM-DD"
                  onEdited: function(text) { root.scheduleEndDate = text }
                }
              }
              FormError { text: root.scheduleError }
              Row {
                spacing: Style.space(8)
                ActionButton {
                  label: root.scheduleSaving ? root.t("common.loading") : root.t("schedule.add")
                  primary: true
                  enabled: !root.scheduleSaving
                  onClicked: root.saveScheduleEntry()
                }
                ActionButton {
                  label: root.t("common.cancel")
                  onClicked: { root.scheduleAdding = false; root.resetScheduleForm() }
                }
              }
            }
          }

          // ---- new entry -----------------------------------------------------
          Column {
            visible: root.currentTab === "newEntry"
            enabled: !root.entrySaving
            width: parent.width
            spacing: Style.space(7)
            Text {
              text: root.t("entry.newTitle")
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            Text {
              width: parent.width
              wrapMode: Text.Wrap
              text: root.t("entry.newSubtitle")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
            PanelSeparator { foreground: root.contentForeground }
            FieldLabel { text: root.t("entry.form.kind") }
            OptionSelector {
              options: root.entryKindOptions
              labels: root.entryKindLabels
              value: root.entryKind
              onSelected: function(value) {
                root.entryKind = value
                root.entryRecurrence = ""
                root.entryError = ""
              }
            }
            Text {
              width: parent.width
              wrapMode: Text.Wrap
              text: root.t(root.entryKind === "recurring"
                ? "entry.form.recurringHint" : "entry.form.singleHint")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
            FieldLabel { text: root.t("entry.form.date") }
            FormField {
              width: parent.width
              value: root.entryDate
              placeholder: root.t("entry.form.date.placeholder")
              onEdited: function(text) { root.entryDate = text }
            }
            FieldLabel { text: root.t("entry.form.subject") }
            FormField {
              width: parent.width
              value: root.entrySubject
              placeholder: root.t("entry.form.subject.placeholder")
              onEdited: function(text) { root.entrySubject = text }
            }
            Row {
              width: parent.width
              spacing: Style.space(8)
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(3)
                FieldLabel { text: root.t("entry.form.startTime") }
                FormField {
                  width: parent.width
                  value: root.entryStartTime
                  placeholder: root.t("entry.form.startTime.placeholder")
                  onEdited: function(text) { root.entryStartTime = text }
                }
              }
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(3)
                FieldLabel { text: root.t("entry.form.duration") }
                FormField {
                  width: parent.width
                  value: root.entryDuration
                  placeholder: root.t("entry.form.duration.placeholder")
                  onEdited: function(text) { root.entryDuration = text }
                }
              }
            }
            FieldLabel { text: root.t("entry.form.status") }
            OptionSelector {
              options: root.statusOptions
              labels: root.statusLabels
              value: root.entryStatus
              onSelected: function(value) {
                root.entryStatus = value
                if (value !== "cancelled") root.entryCancellationReason = ""
                if (value !== "event") root.entryEventDetails = ""
              }
            }
            Column {
              visible: root.entryStatus === "cancelled"
              width: parent.width
              spacing: Style.space(3)
              FieldLabel { text: root.t("entry.form.cancellationReason") }
              FormTextArea {
                width: parent.width
                value: root.entryCancellationReason
                minHeight: Style.space(48)
                onEdited: function(text) { root.entryCancellationReason = text }
              }
            }
            Column {
              visible: root.entryStatus === "event"
              width: parent.width
              spacing: Style.space(3)
              FieldLabel { text: root.t("entry.form.eventDetails") }
              FormTextArea {
                width: parent.width
                value: root.entryEventDetails
                minHeight: Style.space(48)
                onEdited: function(text) { root.entryEventDetails = text }
              }
            }
            FieldLabel { text: root.t("entry.form.title") }
            FormField {
              width: parent.width
              value: root.entryTitle
              placeholder: root.t("entry.form.title.placeholder")
              onEdited: function(text) { root.entryTitle = text }
            }
            FieldLabel { text: root.t("entry.form.notes") }
            FormTextArea {
              width: parent.width
              value: root.entryNotes
              placeholder: root.t("entry.form.notes.placeholder")
              minHeight: Style.space(58)
              onEdited: function(text) { root.entryNotes = text }
            }
            FieldLabel { text: root.t("entry.summary") }
            FormTextArea {
              width: parent.width
              value: root.entryJournalSummary
              placeholder: root.t("entry.summary.placeholder")
              minHeight: Style.space(50)
              onEdited: function(text) { root.entryJournalSummary = text }
            }
            Column {
              visible: root.entryKind === "recurring"
              width: parent.width
              spacing: Style.space(4)
              FieldLabel { text: root.t("entry.form.recurrence") }
              OptionSelector {
                options: root.recurrenceOptions
                labels: root.entryRecurrenceLabels
                value: root.entryRecurrence
                onSelected: function(value) { root.entryRecurrence = value }
              }
              Row {
                visible: root.entryRecurrence === "cycle"
                width: parent.width
                spacing: Style.space(8)
                Column {
                  width: (parent.width - parent.spacing) / 2
                  spacing: Style.space(3)
                  FieldLabel { text: root.t("entry.form.cycleWeeks") }
                  FormField {
                    width: parent.width
                    value: root.entryCycleWeeks
                    placeholder: "2"
                    onEdited: function(text) { root.entryCycleWeeks = text }
                  }
                }
                Column {
                  width: (parent.width - parent.spacing) / 2
                  spacing: Style.space(3)
                  FieldLabel { text: root.t("entry.form.endDate") }
                  FormField {
                    width: parent.width
                    value: root.entryEndDate
                    placeholder: "YYYY-MM-DD"
                    onEdited: function(text) { root.entryEndDate = text }
                  }
                }
              }
              Column {
                visible: root.entryRecurrence !== "cycle"
                width: parent.width
                spacing: Style.space(3)
                FieldLabel { text: root.t("entry.form.endDate") }
                FormField {
                  width: parent.width
                  value: root.entryEndDate
                  placeholder: "YYYY-MM-DD"
                  onEdited: function(text) { root.entryEndDate = text }
                }
              }
            }
            FormError { text: root.entryError }
            ActionButton {
              label: root.entrySaving ? root.t("entry.form.saving") : root.t("entry.form.save")
              primary: true
              enabled: !root.entrySaving
              onClicked: root.saveNewEntry()
            }
          }

          // ---- history -------------------------------------------------------
          Column {
            visible: root.currentTab === "history"
            enabled: !root.historySaving
            width: parent.width
            spacing: Style.space(7)
            Row {
              width: parent.width
              spacing: Style.space(8)
              Text {
                text: root.t("history.title")
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }
              ActionButton {
                label: root.t("common.refresh")
                onClicked: root.loadHistoryDates()
              }
              ActionButton {
                visible: root.selectedHistoryDate !== ""
                label: "\u2190 " + root.t("history.listTitle")
                onClicked: root.requestHistoryList()
              }
            }
            PanelSeparator { foreground: root.contentForeground }
            Text {
              visible: root.selectedHistoryDate === "" && root.historyDatesLoading
              text: root.t("history.loadingDates")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Text {
              visible: root.selectedHistoryDate === "" && !root.historyDatesLoading
                && root.historyDates.length === 0
              text: root.t("history.noDates")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Column {
              visible: root.selectedHistoryDate === ""
              width: parent.width
              spacing: Style.space(3)
              Repeater {
                model: root.historyDates
                Rectangle {
                  width: parent.width
                  height: Style.space(30)
                  radius: Style.cornerRadius
                  color: root.selectedHistoryDate === modelData
                    ? Qt.alpha(root.contentForeground, 0.13) : "transparent"
                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.formatDate(modelData)
                    color: root.selectedHistoryDate === modelData
                      ? root.contentForeground : root.secondaryForeground
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: root.selectedHistoryDate === modelData
                  }
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.requestHistoryDate(modelData)
                  }
                }
              }
            }
            Text {
              visible: root.historyLoading
              text: root.t("history.loading")
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Column {
              visible: root.selectedHistoryDate !== "" && !root.historyLoading
                && root.historyDayDraft !== null
              width: parent.width
              spacing: Style.space(7)
              PanelSeparator { foreground: root.contentForeground }
              Row {
                width: parent.width
                spacing: Style.space(8)
                Text {
                  text: root.t("history.detailTitle") + ": "
                    + root.formatDate(root.selectedHistoryDate)
                  color: root.contentForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }
                Text {
                  text: root.historyEditing ? "\uF09C" : "\uF023"
                  color: root.historyEditing ? root.contentForeground : root.tertiaryForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.body
                  anchors.verticalCenter: parent.verticalCenter
                }
                ActionButton {
                  visible: !root.historyEditing
                  label: root.t("history.unlock")
                  enabled: !root.historyBlocked()
                  onClicked: root.unlockHistory()
                }
                ActionButton {
                  visible: root.historyEditing
                  label: root.t("history.lock")
                  onClicked: root.requestHistoryLock()
                }
                ActionButton {
                  label: root.historySaving ? root.t("history.saving") : root.t("history.save")
                  primary: true
                  enabled: root.historyEditing && !root.historySaving
                  onClicked: root.saveHistoryDate()
                }
              }
              Text {
                visible: !root.historyEditing || root.historyBlocked()
                width: parent.width
                wrapMode: Text.Wrap
                text: root.historyBlocked() ? root.t("history.blocked")
                  : root.t("history.readOnly")
                color: root.historyBlocked() ? Color.urgent : root.tertiaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
              }
              Text {
                visible: root.historyEditing && root.historyDirty
                text: root.t("history.dirty")
                color: Color.accent
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
              }
              Text {
                visible: root.historyEditing
                text: root.t("history.editMode")
                color: root.tertiaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
              }
              FormError { text: root.historyError }
              Column {
                width: parent.width
                spacing: Style.space(6)
                Repeater {
                  model: root.historyDayDraft
                    ? root.historyDayDraft.lessons : []
                  HistoryLessonCard {
                    width: parent.width
                    lesson: modelData
                    editing: root.historyEditing
                  }
                }
              }
              Text {
                visible: !root.historyDayDraft
                  || !root.historyDayDraft.lessons
                  || root.historyDayDraft.lessons.length === 0
                text: root.t("today.noLessons")
                color: root.tertiaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }
          }

          // ---- export --------------------------------------------------------
          Column {
            visible: root.currentTab === "export"
            width: parent.width
            spacing: Style.space(7)
            Text {
              text: root.t("export.pageTitle")
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            PanelSeparator { foreground: root.contentForeground }
            FieldLabel { text: root.t("export.scope") }
            OptionSelector {
              options: root.exportScopeOptions
              labels: root.exportScopeLabels
              value: root.exportScope
              onSelected: function(value) { root.exportScope = value; root.exportStatus = "" }
            }
            Column {
              visible: root.exportScope === "day"
              width: parent.width
              spacing: Style.space(3)
              FieldLabel { text: root.t("export.scope.currentDay") }
              FormField {
                width: parent.width
                value: root.exportDay
                placeholder: "YYYY-MM-DD"
                onEdited: function(text) { root.exportDay = text }
              }
            }
            Row {
              visible: root.exportScope === "range"
              width: parent.width
              spacing: Style.space(8)
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(3)
                FieldLabel { text: root.t("export.dateFrom") }
                FormField {
                  width: parent.width
                  value: root.exportFrom
                  placeholder: "YYYY-MM-DD"
                  onEdited: function(text) { root.exportFrom = text }
                }
              }
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(3)
                FieldLabel { text: root.t("export.dateTo") }
                FormField {
                  width: parent.width
                  value: root.exportTo
                  placeholder: "YYYY-MM-DD"
                  onEdited: function(text) { root.exportTo = text }
                }
              }
            }
            FieldLabel { text: root.t("export.subjectFilter") }
            FormField {
              width: parent.width
              value: root.exportSubject
              placeholder: root.t("export.subjectFilter.placeholder")
              onEdited: function(text) { root.exportSubject = text }
            }
            ActionButton {
              label: root.service && root.service.exportRunning
                ? root.t("export.progress") : root.t("export.start")
              primary: true
              enabled: root.serviceReady && !root.service.exportRunning
              onClicked: root.startExport()
            }
            Text {
              visible: root.exportStatus !== ""
              width: parent.width
              wrapMode: Text.Wrap
              text: root.exportStatus
              color: root.exportStatusError ? Color.urgent : root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
            }
          }

          PanelSeparator {
            foreground: root.contentForeground
            strength: 0.08
          }
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.t("hints.save") + "  ·  " + root.t("hints.navigation")
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
