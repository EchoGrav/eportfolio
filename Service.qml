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
import "model/Config.js" as Config
import "model/Export.js" as Export
import "model/TaskQueue.js" as TaskQueue
import "model/WriteGate.js" as WriteGate
import "model/WriteState.js" as WriteState
import "i18n/I18n.js" as I18n

Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateDir: home + "/.local/state/eportfolio"
  readonly property string daysDir: stateDir + "/days"
  readonly property string journalDir: stateDir + "/journal"
  readonly property string configPath: stateDir + "/config.json"
  property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"

  // ---- lifecycle states ---------------------------------------------------
  property bool initializing: true
  property bool profileReady: false
  property bool subjectsReady: false
  property bool scheduleReady: false
  property bool configReady: false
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

  // ---- write protection ---------------------------------------------------
  // Set when an existing file is unreadable, invalid JSON, or a future schema
  // version. The in-memory defaults must never be written back over it.
  property bool profileWriteBlocked: false
  property bool subjectsWriteBlocked: false
  property bool scheduleWriteBlocked: false
  property bool configWriteBlocked: false
  property bool dayWriteBlocked: false
  property bool journalWriteBlocked: false

  // All day/journal writes (debounced current-day saves and history writes)
  // share one queue per file. Two FileViews writing the same path would
  // otherwise race and the last writer would silently win.
  property var _dayWriterState: TaskQueue.create()
  property bool _dayWriting: false
  property var _dayCurrent: null
  property var _journalWriterState: TaskQueue.create()
  property bool _journalWriting: false
  property var _journalCurrent: null

  property int _dayRevision: 0
  property int _dayWrittenRevision: 0
  property bool _dayDirty: false
  property int _journalRevision: 0
  property int _journalWrittenRevision: 0
  property bool _journalDirty: false
  property bool daySaving: false
  property bool journalSaving: false
  property var _dayWriteState: WriteState.create()
  property var _journalWriteState: WriteState.create()
  property int _dayWriteStateVersion: 0
  property int _journalWriteStateVersion: 0
  readonly property string daySaveError: root._writeError(root._dayWriteState,
    root._dayWriteStateVersion, root.loadedDayKey)
  readonly property string journalSaveError: root._writeError(root._journalWriteState,
    root._journalWriteStateVersion, root.loadedDayKey)

  // Read-modify-write operations on a day/journal pair are serialized as a
  // whole transaction, not just at the FileView write. Otherwise two callers
  // can load the same base, merge independently and overwrite each other.
  property var _pairQueueState: TaskQueue.create()
  property var _writeGate: WriteGate.create()
  property string _pendingDayReloadKey: ""

  // Serialize profile/schedule writes so callbacks always correspond to a
  // completed FileView write and no queued mutation is lost or reported early.
  property var _profileWriteQueue: []
  property bool _profileWriting: false
  property var _profileCurrent: null
  property var _scheduleWriteQueue: []
  property bool _scheduleWriting: false
  property var _scheduleCurrent: null
  property var _scheduleResult: null

  // ---- config -------------------------------------------------------------
  property var config: Config.defaults()
  // Panel compatibility: the full config also contains the reminder settings.
  readonly property var reminderConfig: root.config
  property bool configExists: false
  property bool _openConfigPending: false
  property bool _editorFallbackUsed: false
  property double _editorStartedAt: 0
  property var _configSaveCallbacks: []

  // ---- reminder state -----------------------------------------------------
  property var lastReminderTimes: ({})
  property var reminderCounts: ({})
  property string reminderDayKey: ""
  property int pendingCount: 0
  property bool allDone: false
  property bool _reminderCheckPending: false
  property bool _reminderSending: false
  property var _pendingNotifyCommand: []
  property var _pendingReminderLesson: null
  property string notificationError: ""

  readonly property bool ready: profileReady && subjectsReady && scheduleReady && configReady && !initializing
  readonly property string lang: I18n.resolveLanguage(Qt.locale().name, root.config.language)

  // ---- config -------------------------------------------------------------
  // Patch only the requested keys, then normalize the complete config so
  // language/exportDir (or any other key) can never be dropped by a partial
  // reminder update.
  function saveConfig(patch, callback) {
    if (!root.configReady) {
      root.lastError = I18n.t(root.lang, "config.notReady")
      if (callback) callback(false, root.lastError)
      return false
    }
    if (root.configWriteBlocked) {
      root.lastError = I18n.t(root.lang, "config.readOnly")
      if (callback) callback(false, root.lastError)
      return false
    }
    root.config = Config.merge(root.config, patch)
    root.configExists = true
    if (callback) root._configSaveCallbacks.push(callback)
    configFile.setText(root._configText())
    return true
  }

  function openConfigFile() {
    if (!root.configReady) {
      root._openConfigPending = true
      return true
    }
    if (root.configWriteBlocked || root.configExists) {
      return root._launchConfigEditor()
    }

    // Missing file (e.g. first run before the async write finished): create a
    // valid default and launch the editor once it has actually been saved.
    root._openConfigPending = true
    if (!root.saveConfig({})) {
      root._openConfigPending = false
      root.lastError = I18n.t(root.lang, "config.ensureFailed")
      return false
    }
    return true
  }

  function _launchConfigEditor() {
    root._openConfigPending = false
    if (editorProc.running) return true
    root._editorFallbackUsed = false
    root._editorStartedAt = Date.now()
    editorProc.command = [root.omarchyPath + "/bin/omarchy-launch-editor", root.configPath]
    editorProc.running = true
    return true
  }

  function _configText() {
    var json = DataStore.stringifyJSON(root.config)
    var comments = {
      schemaVersion: I18n.t(root.lang, "config.comment.schemaVersion"),
      language: I18n.t(root.lang, "config.comment.language"),
      remindersEnabled: I18n.t(root.lang, "config.comment.remindersEnabled"),
      reminderOffsetMinutes: I18n.t(root.lang, "config.comment.reminderOffsetMinutes"),
      reminderIntervalMinutes: I18n.t(root.lang, "config.comment.reminderIntervalMinutes"),
      reminderMaxCount: I18n.t(root.lang, "config.comment.reminderMaxCount"),
      exportDir: I18n.t(root.lang, "config.comment.exportDir")
    }
    var lines = json.split("\n")
    var out = []
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      var match = /^(\s*)"([^"]+)":/.exec(line)
      if (match && comments[match[2]] !== undefined) {
        out.push(match[1] + "// " + comments[match[2]])
      }
      out.push(line)
    }
    return out.join("\n") + "\n"
  }

  function _configSaveDone(ok, message) {
    var callbacks = root._configSaveCallbacks || []
    root._configSaveCallbacks = []
    for (var i = 0; i < callbacks.length; i++) {
      try { callbacks[i](ok, message) } catch (e) {}
    }
    if (!ok) root.lastError = message
    if (ok && root._openConfigPending) root._launchConfigEditor()
  }

  // ---- profile ------------------------------------------------------------
  function saveProfile(data, callback) {
    if (root.profileWriteBlocked) {
      var blocked = I18n.t(root.lang, "common.readOnly")
      root.lastError = blocked
      if (callback) callback(false, blocked)
      return false
    }
    root._profileWriteQueue.push({
      data: Profile.normalize(data),
      callback: callback
    })
    Qt.callLater(root._pumpProfileWrites)
    return true
  }

  function _pumpProfileWrites() {
    if (root._profileWriting) return
    if (!root._profileWriteQueue || root._profileWriteQueue.length === 0) return
    var request = root._profileWriteQueue.shift()
    root._profileWriting = true
    root._profileCurrent = request
    request.previous = Profile.normalize(root.profile)
    root.profile = request.data
    profileFile.setText(DataStore.stringifyJSON(root.profile))
  }

  // ---- subjects -----------------------------------------------------------
  function saveSubjects(data) {
    if (root.subjectsWriteBlocked) return
    root.subjects = Subjects.normalize(data)
    subjectsFile.setText(DataStore.stringifyJSON(root.subjects))
  }

  function addSubject(subject) {
    if (root.subjectsWriteBlocked) return
    root.subjects = Subjects.normalize(root.subjects)
    root.subjects.subjects = Subjects.add(root.subjects.subjects, subject)
    subjectsFile.setText(DataStore.stringifyJSON(root.subjects))
  }

  function removeSubject(id) {
    if (root.subjectsWriteBlocked) return
    root.subjects = Subjects.normalize(root.subjects)
    root.subjects.subjects = Subjects.remove(root.subjects.subjects, id)
    subjectsFile.setText(DataStore.stringifyJSON(root.subjects))
  }

  // ---- schedule -----------------------------------------------------------
  // All schedule mutations run through one queue. A task mutates the in-memory
  // schedule, then the FileView write completes before the callback fires.
  function _enqueueScheduleWrite(task, callback, skipMaterialize) {
    root._scheduleWriteQueue.push({
      task: task,
      callback: callback,
      skipMaterialize: skipMaterialize === true
    })
    Qt.callLater(root._pumpScheduleWrites)
  }

  function _scheduleFailure(callback, message) {
    root.lastError = message
    root._invokeWriteCallback(callback, false, message)
    return false
  }

  function _pumpScheduleWrites() {
    if (root._scheduleWriting) return
    if (!root._scheduleWriteQueue || root._scheduleWriteQueue.length === 0) return
    var request = root._scheduleWriteQueue.shift()
    root._scheduleWriting = true
    root._scheduleCurrent = request
    request.previous = Schedule.normalize(root.schedule)

    var outcome = null
    try {
      outcome = request.task()
    } catch (error) {
      outcome = {
        ok: false,
        error: I18n.tf(root.lang, "schedule.saveFailed", [String(error)])
      }
    }
    if (!outcome || outcome.ok !== true) {
      root._scheduleWriting = false
      root._scheduleCurrent = null
      root.schedule = request.previous
      var message = outcome && outcome.error
        ? String(outcome.error)
        : I18n.tf(root.lang, "schedule.saveFailed", [""])
      root.lastError = message
      if (request.callback) {
        root._invokeWriteCallback(request.callback, false, message)
      }
      root._pumpScheduleWrites()
      return
    }

    root._scheduleResult = outcome
    scheduleFile.setText(DataStore.stringifyJSON(root.schedule))
  }

  function saveSchedule(data, callback) {
    if (root.scheduleWriteBlocked) {
      return root._scheduleFailure(callback, I18n.t(root.lang, "common.readOnly"))
    }
    root._enqueueScheduleWrite(function() {
      root.schedule = Schedule.normalize(data)
      return { ok: true }
    }, callback, false)
    return true
  }

  // Returns immediately; the optional callback receives (ok, entryOrError)
  // only after the schedule file write has completed. Callers must not report
  // success before that callback fires.
  function addScheduleEntry(subject, day, startTime, durationMinutes, pattern,
      skipMaterialize, callback) {
    if (root.scheduleWriteBlocked) {
      return root._scheduleFailure(callback, I18n.t(root.lang, "common.readOnly"))
    }
    root._enqueueScheduleWrite(function() {
      var previous = Schedule.normalize(root.schedule)
      var before = {}
      for (var i = 0; i < previous.entries.length; i++) before[previous.entries[i].id] = true

      root.schedule = Schedule.addEntry(root.schedule, subject, day, startTime,
        durationMinutes, pattern)

      var entries = root.schedule && Array.isArray(root.schedule.entries)
        ? root.schedule.entries : []
      for (var j = entries.length - 1; j >= 0; j--) {
        if (!before[entries[j].id]) return { ok: true, entry: entries[j] }
      }
      return { ok: false, error: I18n.t(root.lang, "error.invalidData") }
    }, callback, skipMaterialize === true)
    return true
  }

  function removeScheduleEntry(entryId, callback) {
    if (root.scheduleWriteBlocked) {
      return root._scheduleFailure(callback, I18n.t(root.lang, "common.readOnly"))
    }
    root._enqueueScheduleWrite(function() {
      var normalized = Schedule.normalize(root.schedule)
      var found = false
      for (var i = 0; i < normalized.entries.length; i++) {
        if (normalized.entries[i].id === String(entryId || "")) {
          found = true
          break
        }
      }
      if (!found) {
        return { ok: false, error: I18n.t(root.lang, "schedule.error.notFound") }
      }
      root.schedule = Schedule.removeEntry(root.schedule, entryId)
      return { ok: true }
    }, callback, false)
    return true
  }

  function updateScheduleEntry(entryId, changes, callback) {
    if (root.scheduleWriteBlocked) {
      return root._scheduleFailure(callback, I18n.t(root.lang, "common.readOnly"))
    }
    root._enqueueScheduleWrite(function() {
      var normalized = Schedule.normalize(root.schedule)
      var found = false
      for (var i = 0; i < normalized.entries.length; i++) {
        if (normalized.entries[i].id === String(entryId || "")) {
          found = true
          break
        }
      }
      if (!found) {
        return { ok: false, error: I18n.t(root.lang, "schedule.error.notFound") }
      }
      root.schedule = Schedule.updateEntry(root.schedule, entryId, changes)
      return { ok: true }
    }, callback, false)
    return true
  }

  function _onProfileSaved() {
    var request = root._profileCurrent
    root._profileWriting = false
    root._profileCurrent = null
    if (request && request.callback) {
      root._invokeWriteCallback(request.callback, true,
        root.stateDir + "/profile.json")
    }
    Qt.callLater(root._pumpProfileWrites)
  }

  function _onProfileSaveFailed(error) {
    var request = root._profileCurrent
    root._profileWriting = false
    root._profileCurrent = null
    if (request && request.previous) root.profile = request.previous
    var message = I18n.tf(root.lang, "profile.saveFailed", [String(error)])
    root.lastError = message
    if (request && request.callback) {
      root._invokeWriteCallback(request.callback, false, message)
    }
    Qt.callLater(root._pumpProfileWrites)
  }

  function _onScheduleSaved() {
    var request = root._scheduleCurrent
    var result = root._scheduleResult
    root._scheduleWriting = false
    root._scheduleCurrent = null
    root._scheduleResult = null
    if (request && request.skipMaterialize !== true) root.materializeDayFromSchedule()
    if (request && request.callback) {
      var payload = result && result.entry !== undefined ? result.entry : ""
      root._invokeWriteCallback(request.callback, true, payload)
    }
    Qt.callLater(root._pumpScheduleWrites)
  }

  function _onScheduleSaveFailed(error) {
    var request = root._scheduleCurrent
    root._scheduleWriting = false
    root._scheduleCurrent = null
    root._scheduleResult = null
    if (request && request.previous) root.schedule = request.previous
    var message = I18n.tf(root.lang, "schedule.saveFailed", [String(error)])
    root.lastError = message
    if (request && request.callback) {
      root._invokeWriteCallback(request.callback, false, message)
    }
    Qt.callLater(root._pumpScheduleWrites)
  }

  // ---- serialized day/journal writers ------------------------------------
  function _jsonSnapshot(value) {
    return DataStore.parseJSON(DataStore.stringifyJSON(value))
  }

  function _invokeWriteCallback(callback, ok, payload) {
    if (!callback) return
    try { callback(ok, payload) } catch (error) {}
  }

  function _writeError(state, version, key) {
    return version >= 0 ? WriteState.errorFor(state, key) : ""
  }

  function _hasPendingWriteFor(key) {
    var wanted = String(key || "")
    if (root._dayWriting && root._dayCurrent
        && String(root._dayCurrent.key) === wanted) return true
    if (TaskQueue.hasKey(root._dayWriterState, wanted)) return true
    if (root._journalWriting && root._journalCurrent
        && String(root._journalCurrent.key) === wanted) return true
    return TaskQueue.hasKey(root._journalWriterState, wanted)
  }

  function _enqueueDayWrite(key, data, revision, callback) {
    TaskQueue.enqueue(root._dayWriterState, {
      key: String(key), data: data, revision: revision, callback: callback
    })
    Qt.callLater(root._pumpDayWrites)
  }

  function _enqueueJournalWrite(key, data, revision, callback) {
    TaskQueue.enqueue(root._journalWriterState, {
      key: String(key), data: data, revision: revision, callback: callback
    })
    Qt.callLater(root._pumpJournalWrites)
  }

  function _pumpDayWrites() {
    if (root._dayWriting) return
    var request = TaskQueue.begin(root._dayWriterState)
    if (!request) {
      root._afterWriteFinished()
      return
    }
    root._dayWriting = true
    root.daySaving = true
    root._dayCurrent = request
    dayWriteFile._key = request.key
    dayWriteFile._data = request.data
    dayWriteFile._textPending = true
    var dayPath = root.daysDir + "/" + request.key + ".json"
    console.log("ePortfolio trace: day write start key=" + request.key
      + " samePath=" + (dayWriteFile.path === dayPath))
    if (dayWriteFile.path === dayPath) {
      Qt.callLater(root._flushDayWrite)
    } else {
      dayWriteFile.path = dayPath
    }
  }

  // Do not write in the same tick as a path change. FileView loads the new path
  // asynchronously; a setText() before that load settles can be dropped, which
  // leaves the serialized writer busy forever and the UI stuck on "saving".
  function _flushDayWrite() {
    console.log("ePortfolio trace: day flush writing=" + root._dayWriting
      + " pending=" + dayWriteFile._textPending + " path=" + dayWriteFile.path)
    if (!root._dayWriting || !dayWriteFile._textPending) return
    var request = root._dayCurrent
    if (!request) return
    if (dayWriteFile.path !== root.daysDir + "/" + request.key + ".json") return
    dayWriteFile._textPending = false
    dayWriteFile.setText(DataStore.stringifyJSON(request.data))
  }

  function _pumpJournalWrites() {
    if (root._journalWriting) return
    var request = TaskQueue.begin(root._journalWriterState)
    if (!request) {
      root._afterWriteFinished()
      return
    }
    root._journalWriting = true
    root.journalSaving = true
    root._journalCurrent = request
    journalWriteFile._key = request.key
    journalWriteFile._data = request.data
    journalWriteFile._textPending = true
    var journalPath = root.journalDir + "/" + request.key + ".json"
    console.log("ePortfolio trace: journal write start key=" + request.key
      + " samePath=" + (journalWriteFile.path === journalPath))
    if (journalWriteFile.path === journalPath) {
      Qt.callLater(root._flushJournalWrite)
    } else {
      journalWriteFile.path = journalPath
    }
  }

  function _flushJournalWrite() {
    console.log("ePortfolio trace: journal flush writing=" + root._journalWriting
      + " pending=" + journalWriteFile._textPending + " path=" + journalWriteFile.path)
    if (!root._journalWriting || !journalWriteFile._textPending) return
    var request = root._journalCurrent
    if (!request) return
    if (journalWriteFile.path !== root.journalDir + "/" + request.key + ".json") return
    journalWriteFile._textPending = false
    journalWriteFile.setText(DataStore.stringifyJSON(request.data))
  }

  function _notifyWriteWaiters() {
    WriteGate.notify(root._writeGate, function(key) {
      return root._hasPendingWriteFor(key)
    })
  }

  function _waitForWrites(key, callback) {
    console.log("ePortfolio trace: write wait registered key=" + key)
    WriteGate.wait(root._writeGate, root._hasPendingWriteFor(key), key, callback)
  }

  function _maybeReloadPendingDay() {
    var key = root._pendingDayReloadKey
    if (key === "") return
    if (root._hasPendingWriteFor(key) || root._hasPendingWriteFor(root.loadedDayKey)) return
    root._pendingDayReloadKey = ""
    root.loadDay(key, true)
  }

  function _afterWriteFinished() {
    console.log("ePortfolio trace: after write finished waiters="
      + WriteGate.size(root._writeGate))
    root._notifyWriteWaiters()
    root._maybeReloadPendingDay()
  }

  // ---- day entries --------------------------------------------------------
  function loadDay(dateKey, force) {
    var key = String(dateKey || DataStore.todayKey())
    if (!DataStore.isValidDateKey(key)) {
      root.lastError = "Invalid date key: " + key
      return
    }
    if (!force && key === root.loadedDayKey && root.dayReady) return

    // Flush pending edits before switching files. When the key stays the same
    // the in-memory data is already the source of truth, so a forced reload
    // must not replace it with an older on-disk state.
    if (root._dayDirty) root.saveDay()
    if (root._journalDirty) root.saveJournal()
    if (key === root.loadedDayKey && root.dayReady && root.journalReady
        && (root._dayDirty || root._journalDirty)) return

    // Do not switch away from the loaded day while its writes are unsettled:
    // a failed write must leave the edited data visible for a retry.
    if (root._hasPendingWriteFor(root.loadedDayKey) || root._hasPendingWriteFor(key)) {
      root._pendingDayReloadKey = key
      return
    }

    daySaveTimer.stop()
    journalSaveTimer.stop()
    root._dayDirty = false
    root._journalDirty = false
    root._dayRevision = 0
    root._dayWrittenRevision = 0
    root._journalRevision = 0
    root._journalWrittenRevision = 0
    root.loadedDayKey = key
    root.dayReady = false
    root.journalReady = false
    root.dayWriteBlocked = false
    root.journalWriteBlocked = false
    dayFile.path = root.daysDir + "/" + key + ".json"
    dayFile.reload()
    journalFile.path = root.journalDir + "/" + key + ".json"
    journalFile.reload()
  }

  function saveDay() {
    if (root.dayWriteBlocked) return false
    if (!root.dayReady || root.loadedDayKey === "") return false
    if (!DataStore.isValidDateKey(root.loadedDayKey)) return false
    if (!root._dayDirty) return true
    if (root._dayWriting && root._dayCurrent
        && String(root._dayCurrent.key) === root.loadedDayKey
        && root._dayCurrent.revision === root._dayRevision) return true
    var snapshot = root._jsonSnapshot(root.day)
    if (!snapshot) return false
    root._enqueueDayWrite(root.loadedDayKey, snapshot, root._dayRevision, null)
    return true
  }

  function _journalHasContent(lessonId) {
    if (!root.journalReady || !root.journal) return false
    var entry = JournalEntry.findForLesson(root.journal, lessonId)
    return entry ? JournalEntry.hasContent(entry) : false
  }

  // Deterministic schedule materialization by stable scheduleId.
  // Idempotent: a changed time/subject updates the existing lesson instead of
  // creating a duplicate. Terminal lessons are never overwritten.
  function materializeDayFromSchedule() {
    if (!root.scheduleReady || !root.dayReady) return
    if (root.scheduleWriteBlocked || root.dayWriteBlocked) return
    if (!DataStore.isValidDateKey(root.loadedDayKey)) return

    var scheduled = Schedule.lessonsForDate(root.schedule, root.loadedDayKey)
    var next = DayEntry.materializeFromSchedule(root.day, scheduled, root.loadedDayKey, {
      // Do not prune until the journal is known, otherwise a lesson with only
      // journal content but no title/note could be removed.
      prune: root.journalReady && !root.journalWriteBlocked,
      hasJournalContent: function(lessonId) { return root._journalHasContent(lessonId) }
    })

    var before = DataStore.stringifyJSON(root.day)
    var after = DataStore.stringifyJSON(next)
    root.day = next
    root.updatePendingCount()
    if (before !== after) scheduleDaySave()
  }

  // Backwards-compatible alias for existing callers.
  function rebuildDayFromSchedule() {
    root.materializeDayFromSchedule()
  }

  function addLesson(subject, startTime, durationMinutes) {
    if (root.dayWriteBlocked) return
    root.day = DayEntry.addLesson(root.day, subject, startTime, durationMinutes)
    root.updatePendingCount()
    scheduleDaySave()
  }

  function updateLesson(lessonId, changes) {
    if (root.dayWriteBlocked) return
    root.day = DayEntry.updateLesson(root.day, lessonId, changes)
    root.updatePendingCount()
    scheduleDaySave()
  }

  function removeLesson(lessonId) {
    if (root.dayWriteBlocked) return
    root.day = DayEntry.removeLesson(root.day, lessonId)
    root.updatePendingCount()
    scheduleDaySave()
  }

  // ---- journal entries ----------------------------------------------------
  function saveJournal() {
    if (root.journalWriteBlocked) return false
    if (!root.journalReady || root.loadedDayKey === "") return false
    if (!DataStore.isValidDateKey(root.loadedDayKey)) return false
    if (!root._journalDirty) return true
    if (root._journalWriting && root._journalCurrent
        && String(root._journalCurrent.key) === root.loadedDayKey
        && root._journalCurrent.revision === root._journalRevision) return true
    var snapshot = root._jsonSnapshot(root.journal)
    if (!snapshot) return false
    root._enqueueJournalWrite(root.loadedDayKey, snapshot, root._journalRevision, null)
    return true
  }

  function saveJournalEntry(journalEntry) {
    if (root.journalWriteBlocked) return
    root.journal = JournalEntry.mergeEntry(root.journal, journalEntry)
    root.updatePendingCount()
    scheduleJournalSave()
  }

  function getJournalForLesson(lessonId) {
    return JournalEntry.findForLesson(root.journal, lessonId)
  }

  // ---- debounced saves ----------------------------------------------------
  Timer {
    id: daySaveTimer
    interval: 300
    repeat: false
    onTriggered: root.saveDay()
  }

  Timer {
    id: journalSaveTimer
    interval: 300
    repeat: false
    onTriggered: root.saveJournal()
  }

  function scheduleDaySave() {
    WriteState.reset(root._dayWriteState, root.loadedDayKey)
    root._dayWriteStateVersion++
    root._dayRevision++
    root._dayDirty = true
    daySaveTimer.restart()
  }

  function scheduleJournalSave() {
    WriteState.reset(root._journalWriteState, root.loadedDayKey)
    root._journalWriteStateVersion++
    root._journalRevision++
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

  function _resetReminderStateForDay(dayKey) {
    if (root.reminderDayKey === dayKey) return
    root.reminderDayKey = dayKey
    root.lastReminderTimes = ({})
    root.reminderCounts = ({})
  }

  function checkReminders() {
    if (!root.configReady || !root.config.remindersEnabled) {
      root.notificationError = ""
      return
    }
    if (root._reminderSending) return

    var today = DataStore.todayKey()
    root._resetReminderStateForDay(today)
    if (root.loadedDayKey !== today) {
      // Midnight rollover (or a different day was loaded): load today first,
      // then re-check once it is ready.
      root._reminderCheckPending = true
      root.loadDay(today)
      return
    }
    if (!root.dayReady) {
      root._reminderCheckPending = true
      return
    }

    root._reminderCheckPending = false
    var pending = ReminderManager.computePendingReminders(root.schedule, root.day, new Date())
    var lesson = ReminderManager.shouldSendReminder(
      pending, root.config, root.lastReminderTimes, new Date(), root.reminderCounts)

    if (lesson) root.sendReminder(lesson)
  }

  function _recordReminderSent(lesson) {
    if (!lesson) return
    var next = ReminderManager.markSent(
      root.lastReminderTimes, root.reminderCounts, lesson.id, Date.now())
    root.lastReminderTimes = next.lastReminderTimes
    root.reminderCounts = next.reminderCounts
  }

  function sendReminder(lesson) {
    if (!lesson || root._reminderSending) return false
    var subject = lesson && lesson.subject ? String(lesson.subject) : "?"
    var headline = I18n.tf(root.lang, "notification.reminder.title", [subject])
    var description = I18n.tf(root.lang, "notification.reminder.body", [subject])
    var pluginId = root.manifest && root.manifest.id
      ? String(root.manifest.id) : "io.github.echograv.eportfolio"
    var lessonId = lesson && lesson.id !== undefined ? String(lesson.id) : ""

    var cmd = [
      root.omarchyPath + "/bin/omarchy-notification-send",
      "--app-name", "ePortfolio",
      "-g", "\uF02D",
      "-u", "low",
      headline,
      description
    ]
    // omarchy-notification-send --exec takes an argv directly (no shell).
    // There is no native multi-button API, so the click action is the only
    // notification action. Phase 2B adds the BarWidget IpcHandler method
    // `openLesson`; until then the command exits non-zero and the failure is
    // reported instead of pretending the click worked.
    if (lessonId !== "") {
      cmd = cmd.concat([
        "--exec",
        root.omarchyPath + "/bin/omarchy-shell", pluginId, "openLesson", lessonId
      ])
    }

    root.lastError = ""
    root.notificationError = ""
    root._pendingReminderLesson = lesson
    root._reminderSending = true
    root._pendingNotifyCommand = cmd
    notifyCheckProc.command = ["test", "-x", root.omarchyPath + "/bin/omarchy-notification-send"]
    notifyCheckProc.running = true
    return true
  }

  // Compatibility with the current Panel: always writes the complete config.
  function updateReminderConfig(patch) {
    return root.saveConfig(patch)
  }

  // ---- load handlers ------------------------------------------------------
  function _isPlainObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value)
  }

  // Quickshell exposes FileView content as text() in current releases, but
  // some packaged versions expose it as a text property. Read both forms so a
  // single API difference cannot leave every loader stuck at startup.
  function _fileText(view) {
    if (!view) return ""
    var value = view.text
    if (typeof value === "function") value = value.call(view)
    return String(value === undefined || value === null ? "" : value)
  }

  function loadProfile(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.profileWriteBlocked = true
      root.lastError = "profile.json: invalid JSON or unexpected data; not overwriting"
      root.profile = Profile.defaults()
    } else if (DataStore.isFutureVersion(parsed, "profile")) {
      root.profileWriteBlocked = true
      root.lastError = "profile.json: unsupported schema version; not overwriting"
      root.profile = Profile.defaults()
    } else {
      root.profileWriteBlocked = false
      var migrated = Profile.migrate(parsed)
      root.profile = migrated || Profile.defaults()
    }
    root.profileReady = true
  }

  function loadSubjects(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.subjectsWriteBlocked = true
      root.lastError = "subjects.json: invalid JSON or unexpected data; not overwriting"
      root.subjects = Subjects.defaults()
    } else if (DataStore.isFutureVersion(parsed, "subjects")) {
      root.subjectsWriteBlocked = true
      root.lastError = "subjects.json: unsupported schema version; not overwriting"
      root.subjects = Subjects.defaults()
    } else {
      var report = Subjects.migrateReport(parsed)
      if (report === null) {
        root.subjectsWriteBlocked = true
        root.lastError = "subjects.json: unsupported schema version; not overwriting"
        root.subjects = Subjects.defaults()
      } else if (report.droppedSubjects > 0) {
        root.subjectsWriteBlocked = true
        root.subjects = report.value
        root.lastError = "subjects.json: " + report.droppedSubjects
          + " invalid entries omitted; not overwriting"
      } else {
        root.subjectsWriteBlocked = false
        root.subjects = report.value
      }
    }
    root.subjectsReady = true
  }

  function loadScheduleData(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.scheduleWriteBlocked = true
      root.lastError = "schedule.json: invalid JSON or unexpected data; not overwriting"
      root.schedule = Schedule.defaults()
    } else if (DataStore.isFutureVersion(parsed, "schedule")) {
      root.scheduleWriteBlocked = true
      root.lastError = "schedule.json: unsupported schema version; not overwriting"
      root.schedule = Schedule.defaults()
    } else {
      var report = Schedule.migrateReport(parsed)
      if (report === null) {
        root.scheduleWriteBlocked = true
        root.lastError = "schedule.json: unsupported schema version; not overwriting"
        root.schedule = Schedule.defaults()
      } else if (report.droppedEntries > 0) {
        root.scheduleWriteBlocked = true
        root.schedule = report.value
        root.lastError = "schedule.json: " + report.droppedEntries
          + " invalid entries omitted; not overwriting"
      } else {
        root.scheduleWriteBlocked = false
        root.schedule = report.value
      }
    }
    root.scheduleReady = true
    root.materializeDayFromSchedule()
  }

  function loadDayData(raw) {
    var key = root._historyKeyFromPath(dayFile.path, root.daysDir)
    if (key !== root.loadedDayKey) return
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.dayWriteBlocked = true
      root.lastError = "days/" + key + ".json: invalid JSON or unexpected data; not overwriting"
      root.day = DayEntry.defaultsForDate(key)
    } else if (DataStore.isFutureVersion(parsed, "day")) {
      root.dayWriteBlocked = true
      root.lastError = "days/" + key + ".json: unsupported schema version; not overwriting"
      root.day = DayEntry.defaultsForDate(key)
    } else {
      var report = DayEntry.migrateReport(parsed)
      if (report === null) {
        root.dayWriteBlocked = true
        root.lastError = "days/" + key + ".json: unsupported schema version; not overwriting"
        root.day = DayEntry.defaultsForDate(key)
      } else if (report.droppedLessons > 0) {
        root.dayWriteBlocked = true
        root.day = report.value
        root.lastError = "days/" + key + ".json: " + report.droppedLessons
          + " invalid lesson(s) omitted; not overwriting"
      } else {
        root.dayWriteBlocked = false
        root.day = report.value
      }
    }
    root.dayReady = true
    if (!root.dayWriteBlocked) {
      WriteState.markSaved(root._dayWriteState, key)
      root._dayWriteStateVersion++
    }
    root.updatePendingCount()
    root.materializeDayFromSchedule()
    if (root._reminderCheckPending && key === DataStore.todayKey()) {
      root.checkReminders()
    }
  }

  function loadJournalData(raw) {
    var key = root._historyKeyFromPath(journalFile.path, root.journalDir)
    if (key !== root.loadedDayKey) return
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.journalWriteBlocked = true
      root.lastError = "journal/" + key + ".json: invalid JSON or unexpected data; not overwriting"
      root.journal = JournalEntry.defaultsForDate(key)
    } else if (DataStore.isFutureVersion(parsed, "journal")) {
      root.journalWriteBlocked = true
      root.lastError = "journal/" + key + ".json: unsupported schema version; not overwriting"
      root.journal = JournalEntry.defaultsForDate(key)
    } else {
      var report = JournalEntry.migrateReport(parsed)
      if (report === null) {
        root.journalWriteBlocked = true
        root.lastError = "journal/" + key + ".json: unsupported schema version; not overwriting"
        root.journal = JournalEntry.defaultsForDate(key)
      } else if (report.droppedEntries > 0 || report.droppedContentFields > 0) {
        root.journalWriteBlocked = true
        root.journal = report.value
        root.lastError = "journal/" + key
          + ".json: invalid entries or unknown content fields omitted; not overwriting"
      } else {
        root.journalWriteBlocked = false
        root.journal = report.value
      }
    }
    root.journalReady = true
    if (!root.journalWriteBlocked) {
      WriteState.markSaved(root._journalWriteState, key)
      root._journalWriteStateVersion++
    }
    // Journal readiness enables safe pruning of stale auto-created lessons.
    root.materializeDayFromSchedule()
    if (root._reminderCheckPending && key === DataStore.todayKey()) {
      root.checkReminders()
    }
  }

  function loadConfig(raw) {
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.configWriteBlocked = true
      root.config = Config.defaults()
      root.lastError = "config.json: invalid JSON or unexpected data; not overwriting"
    } else if (DataStore.isFutureVersion(parsed, "config")) {
      root.configWriteBlocked = true
      root.config = Config.defaults()
      root.lastError = "config.json: unsupported schema version; not overwriting"
    } else {
      var migrated = Config.migrate(parsed)
      if (migrated === null) {
        root.configWriteBlocked = true
        root.config = Config.defaults()
        root.lastError = "config.json: unsupported schema version; not overwriting"
      } else {
        root.configWriteBlocked = false
        root.config = migrated
      }
    }
    root.configExists = true
    root.configReady = true
    if (root._openConfigPending) {
      if (root.configWriteBlocked) {
        root._openConfigPending = false
        root._launchConfigEditor()
      } else {
        // The existing file is valid; no write is required before opening.
        root._launchConfigEditor()
      }
    }
  }

  function _createDefaultConfig() {
    root.config = Config.defaults()
    root.configWriteBlocked = false
    root.configExists = true
    Qt.callLater(root._writeDefaultConfig)
  }

  function _writeDefaultConfig() {
    if (!root.configExists || root.configWriteBlocked) return
    configFile.setText(root._configText())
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
        // Load today's day in the background so reminder checks work without
        // opening the panel. Force a reload in case an earlier call raced the
        // directory creation.
        root.loadDay(DataStore.todayKey(), true)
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
    onLoaded: root.loadProfile(root._fileText(profileFile))
    onSaved: root._onProfileSaved()
    onSaveFailed: function(error) { root._onProfileSaveFailed(error) }
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound) {
        root.profileWriteBlocked = false
      } else {
        root.profileWriteBlocked = true
        root.lastError = "profile.json: could not read (" + String(error) + "); not overwriting"
      }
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
    onLoaded: root.loadSubjects(root._fileText(subjectsFile))
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound) {
        root.subjectsWriteBlocked = false
      } else {
        root.subjectsWriteBlocked = true
        root.lastError = "subjects.json: could not read (" + String(error) + "); not overwriting"
      }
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
    onLoaded: root.loadScheduleData(root._fileText(scheduleFile))
    onSaved: root._onScheduleSaved()
    onSaveFailed: function(error) { root._onScheduleSaveFailed(error) }
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound) {
        root.scheduleWriteBlocked = false
      } else {
        root.scheduleWriteBlocked = true
        root.lastError = "schedule.json: could not read (" + String(error) + "); not overwriting"
      }
      root.schedule = Schedule.defaults()
      root.scheduleReady = true
      root.materializeDayFromSchedule()
    }
  }

  FileView {
    id: dayFile
    path: ""
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadDayData(root._fileText(dayFile))
    onLoadFailed: function(error) {
      var key = root._historyKeyFromPath(dayFile.path, root.daysDir)
      if (key !== root.loadedDayKey) return
      if (error === FileViewError.FileNotFound) {
        root.dayWriteBlocked = false
      } else {
        root.dayWriteBlocked = true
        root.lastError = "days/" + key + ".json: could not read (" + String(error) + "); not overwriting"
      }
      root.day = DayEntry.defaultsForDate(key)
      root.dayReady = true
      root.updatePendingCount()
      root.materializeDayFromSchedule()
      if (root._reminderCheckPending && key === DataStore.todayKey()) {
        root.checkReminders()
      }
    }
  }

  FileView {
    id: journalFile
    path: ""
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadJournalData(root._fileText(journalFile))
    onLoadFailed: function(error) {
      var key = root._historyKeyFromPath(journalFile.path, root.journalDir)
      if (key !== root.loadedDayKey) return
      if (error === FileViewError.FileNotFound) {
        root.journalWriteBlocked = false
      } else {
        root.journalWriteBlocked = true
        root.lastError = "journal/" + key + ".json: could not read (" + String(error) + "); not overwriting"
      }
      root.journal = JournalEntry.defaultsForDate(key)
      root.journalReady = true
      root.materializeDayFromSchedule()
    }
  }

  FileView {
    id: configFile
    path: root.configPath
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadConfig(root._fileText(configFile))
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound) {
        // First run: create a valid config, but never open an editor.
        root.configReady = true
        root._createDefaultConfig()
      } else {
        root.configWriteBlocked = true
        root.config = Config.defaults()
        root.configExists = true
        root.configReady = true
        root.lastError = "config.json: could not read (" + String(error) + "); not overwriting"
      }
      root._checkInitDone()
    }
    onSaved: {
      root._configSaveDone(true, I18n.t(root.lang, "config.saved"))
      root._checkInitDone()
    }
    onSaveFailed: function(error) {
      root.configWriteBlocked = true
      root._configSaveDone(false, I18n.tf(root.lang, "config.saveFailed", [String(error)]))
    }
  }

  // ---- arbitrary day/journal reads ---------------------------------------
  // One pair is loaded at a time. Callbacks fire only after day AND journal are
  // done, so callers can never observe a half-loaded history entry.
  FileView {
    id: historyDayFile
    path: ""
    atomicWrites: false
    watchChanges: false
    printErrors: false
    onLoaded: root._onHistoryDayText(root._fileText(historyDayFile))
    onLoadFailed: function(error) { root._onHistoryDayFailure(error) }
  }

  FileView {
    id: historyJournalFile
    path: ""
    atomicWrites: false
    watchChanges: false
    printErrors: false
    onLoaded: root._onHistoryJournalText(root._fileText(historyJournalFile))
    onLoadFailed: function(error) { root._onHistoryJournalFailure(error) }
  }

  // ---- serialized day/journal writes -------------------------------------
  // Paths are set per queued write. onSaved/onSaveFailed guarantee that a
  // callback only reports success after the bytes reached disk. Current-day
  // debounced saves use the same FileViews as history writes.
  FileView {
    id: dayWriteFile
    path: ""
    atomicWrites: true
    watchChanges: false
    printErrors: false
    property string _key: ""
    property var _data: null
    property bool _textPending: false
    onLoaded: Qt.callLater(root._flushDayWrite)
    onLoadFailed: Qt.callLater(root._flushDayWrite)
    onSaved: {
      var request = root._dayCurrent
      console.log("ePortfolio trace: day write saved key=" + String(_key))
      root._dayWriting = false
      root._dayCurrent = null
      root.daySaving = false
      var key = String(_key)
      root.historyCache[key] = _data
      var meta = root.historyMeta[key] || {}
      meta.dayLoaded = true
      meta.dayBlocked = false
      meta.dayError = ""
      root.historyMeta[key] = meta
      WriteState.markSaved(root._dayWriteState, key)
      root._dayWriteStateVersion++
      if (request && request.revision !== null
          && key === root.loadedDayKey) {
        root._dayWrittenRevision = Math.max(root._dayWrittenRevision,
          Number(request.revision) || 0)
        if (root._dayRevision <= root._dayWrittenRevision) {
          root._dayDirty = false
          daySaveTimer.stop()
        } else {
          daySaveTimer.restart()
        }
      }
      TaskQueue.finish(root._dayWriterState)
      var cb = request ? request.callback : null
      root._invokeWriteCallback(cb, true, root.daysDir + "/" + key + ".json")
      Qt.callLater(root._pumpDayWrites)
      Qt.callLater(root._afterWriteFinished)
    }
    onSaveFailed: function(error) {
      var request = root._dayCurrent
      console.warn("ePortfolio trace: day write failed key=" + String(_key)
        + " error=" + String(error))
      root._dayWriting = false
      root._dayCurrent = null
      root.daySaving = false
      var key = String(_key)
      var message = I18n.tf(root.lang, "error.saveFailed", [String(error)])
      WriteState.markFailed(root._dayWriteState, key, message)
      root._dayWriteStateVersion++
      if (key === root.loadedDayKey || key === root._pendingDayReloadKey) {
        root._pendingDayReloadKey = ""
      }
      if (key === root.loadedDayKey) root.lastError = message
      TaskQueue.finish(root._dayWriterState)
      var cb = request ? request.callback : null
      root._invokeWriteCallback(cb, false, message)
      Qt.callLater(root._pumpDayWrites)
      Qt.callLater(root._afterWriteFinished)
    }
  }

  FileView {
    id: journalWriteFile
    path: ""
    atomicWrites: true
    watchChanges: false
    printErrors: false
    property string _key: ""
    property var _data: null
    property bool _textPending: false
    onLoaded: Qt.callLater(root._flushJournalWrite)
    onLoadFailed: Qt.callLater(root._flushJournalWrite)
    onSaved: {
      var request = root._journalCurrent
      console.log("ePortfolio trace: journal write saved key=" + String(_key))
      root._journalWriting = false
      root._journalCurrent = null
      root.journalSaving = false
      var key = String(_key)
      root.historyCache[key + "_journal"] = _data
      var meta = root.historyMeta[key] || {}
      meta.journalLoaded = true
      meta.journalBlocked = false
      meta.journalError = ""
      root.historyMeta[key] = meta
      WriteState.markSaved(root._journalWriteState, key)
      root._journalWriteStateVersion++
      if (request && request.revision !== null
          && key === root.loadedDayKey) {
        root._journalWrittenRevision = Math.max(root._journalWrittenRevision,
          Number(request.revision) || 0)
        if (root._journalRevision <= root._journalWrittenRevision) {
          root._journalDirty = false
          journalSaveTimer.stop()
        } else {
          journalSaveTimer.restart()
        }
      }
      TaskQueue.finish(root._journalWriterState)
      var cb = request ? request.callback : null
      root._invokeWriteCallback(cb, true, root.journalDir + "/" + key + ".json")
      Qt.callLater(root._pumpJournalWrites)
      Qt.callLater(root._afterWriteFinished)
    }
    onSaveFailed: function(error) {
      var request = root._journalCurrent
      console.warn("ePortfolio trace: journal write failed key=" + String(_key)
        + " error=" + String(error))
      root._journalWriting = false
      root._journalCurrent = null
      root.journalSaving = false
      var key = String(_key)
      var message = I18n.tf(root.lang, "error.saveFailed", [String(error)])
      WriteState.markFailed(root._journalWriteState, key, message)
      root._journalWriteStateVersion++
      if (key === root.loadedDayKey || key === root._pendingDayReloadKey) {
        root._pendingDayReloadKey = ""
      }
      if (key === root.loadedDayKey) root.lastError = message
      TaskQueue.finish(root._journalWriterState)
      var cb = request ? request.callback : null
      root._invokeWriteCallback(cb, false, message)
      Qt.callLater(root._pumpJournalWrites)
      Qt.callLater(root._afterWriteFinished)
    }
  }

  // ---- export HTML --------------------------------------------------------
  FileView {
    id: exportHtmlFile
    path: ""
    atomicWrites: true
    watchChanges: false
    printErrors: false
    property string _htmlPath: ""
    property string _pdfPath: ""
    onSaved: root._checkChromiumAndStart()
    onSaveFailed: function(error) {
      root._finishExport(false, I18n.tf(root.lang, "export.htmlFailed", [String(error)]))
    }
  }

  // ---- notifications process ----------------------------------------------
  Process {
    id: notifyCheckProc
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var missing = I18n.t(root.lang, "notification.reminder.missingCli")
        root.lastError = missing
        root.notificationError = missing
        root._pendingNotifyCommand = []
        root._pendingReminderLesson = null
        root._reminderSending = false
        return
      }
      notifyProc.command = root._pendingNotifyCommand
      notifyProc.running = true
    }
  }

  Process {
    id: notifyProc
    running: false
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root._recordReminderSent(root._pendingReminderLesson)
        root.lastError = ""
        root.notificationError = ""
      } else {
        var failed = I18n.tf(root.lang, "notification.reminder.failed",
          ["exit code " + exitCode])
        root.lastError = failed
        root.notificationError = failed
      }
      root._pendingNotifyCommand = []
      root._pendingReminderLesson = null
      root._reminderSending = false
    }
  }

  // ---- config editor process ----------------------------------------------
  Process {
    id: editorProc
    running: false
    onExited: function(exitCode) {
      // The config file is the only settings UI. Re-read it after the editor
      // exits so later panel saves cannot overwrite external changes with the
      // stale in-memory copy.
      var elapsed = root._editorStartedAt > 0 ? Date.now() - root._editorStartedAt : 0
      root._editorStartedAt = 0
      configFile.reload()
      if (exitCode === 0) return
      if (root._editorFallbackUsed) {
        root.lastError = I18n.tf(root.lang, "config.openFailed", ["exit code " + exitCode])
        return
      }
      // A normal editor session can end with a non-zero code (e.g. nvim :q).
      // Only fall back when the launcher failed immediately.
      if (elapsed < 3000) {
        root._editorFallbackUsed = true
        root.lastError = I18n.t(root.lang, "config.editorFallback")
        editorProc.command = ["xdg-open", root.configPath]
        editorProc.running = true
      }
    }
  }

  // ---- export processes ---------------------------------------------------
  Process {
    id: exportDirProc
    running: false
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root._writeExportHtml()
      } else {
        root._finishExport(false, I18n.tf(root.lang, "export.dirFailed",
          ["exit code " + exitCode]))
      }
    }
  }

  Process {
    id: chromiumCheckProc
    running: false
    onExited: function(exitCode) {
      if (exitCode === 0) root._startChromium()
      else root._finishExport(false, I18n.t(root.lang, "export.chromiumMissing"))
    }
  }

  Process {
    id: exportProc
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finishExport(false, I18n.tf(root.lang, "export.chromiumFailed",
          [String(exitCode)]))
        return
      }
      exportVerifyProc.command = ["test", "-s", exportHtmlFile._pdfPath]
      exportVerifyProc.running = true
    }
  }

  Process {
    id: exportVerifyProc
    running: false
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.lastExportPath = exportHtmlFile._pdfPath
        root._finishExport(true, exportHtmlFile._pdfPath)
      } else {
        root._finishExport(false, I18n.t(root.lang, "export.pdfMissing"))
      }
    }
  }

  // ---- list dates process -------------------------------------------------
  Process {
    id: listDatesProc
    running: false
    stdout: StdioCollector { waitForEnd: true }
    onExited: function(exitCode) {
      var dates = []
      if (exitCode === 0) {
        var lines = String(listDatesProc.stdout.text || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
          var line = lines[i].trim()
          if (/^\d{4}-\d{2}-\d{2}\.json$/.test(line)) {
            var key = line.replace(".json", "")
            if (DataStore.isValidDateKey(key)) dates.push(key)
          }
        }
        dates.sort().reverse()
      }
      var callbacks = root._listDatesCallbacks || []
      root._listDatesCallbacks = []
      root._listDatesRunning = false
      for (var c = 0; c < callbacks.length; c++) {
        try { callbacks[c](dates) } catch (e) {}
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

  // ---- history: arbitrary day + journal ----------------------------------
  property var historyCache: ({})
  property var historyMeta: ({})
  property string historyLoadingKey: ""

  property var _historyQueue: []
  property bool _historyBusy: false
  property string _historyLoadKey: ""
  property bool _historyDayDone: false
  property bool _historyJournalDone: false
  property var _historyLoadCallbacks: []

  function _historyKeyFromPath(filePath, directory) {
    var s = String(filePath || "")
    var prefix = String(directory || "") + "/"
    if (s.indexOf(prefix) === 0) s = s.substring(prefix.length)
    return s.replace(/\.json$/, "")
  }

  // Synchronous access to an already loaded cache entry (compatibility).
  function loadHistoryDay(dateKey) {
    var key = String(dateKey || "")
    if (key === "") return null
    return root.historyCache[key] || null
  }

  // Drop cached load state so an explicit retry reads from disk again.
  function invalidateHistoryDay(dateKey) {
    var key = String(dateKey || "")
    if (!DataStore.isValidDateKey(key)) return
    delete root.historyCache[key]
    delete root.historyCache[key + "_journal"]
    delete root.historyMeta[key]
  }

  function _cachedHistoryReady(key) {
    var meta = root.historyMeta[key]
    return !!(root.historyCache[key] && root.historyCache[key + "_journal"]
      && meta && meta.dayLoaded && meta.journalLoaded)
  }

  function loadHistoryDayAsync(dateKey, callback) {
    var key = String(dateKey || "")
    console.log("ePortfolio trace: history request key=" + key
      + " loadedKey=" + root.loadedDayKey + " dayReady=" + root.dayReady
      + " dayDirty=" + root._dayDirty + " journalDirty=" + root._journalDirty
      + " pending=" + root._hasPendingWriteFor(key)
      + " cached=" + root._cachedHistoryReady(key)
      + " busy=" + root._historyBusy + "/" + root._historyLoadKey)
    if (!DataStore.isValidDateKey(key)) {
      var invalid = I18n.tf(root.lang, "history.invalidDate", [key])
      root.lastError = invalid
      if (callback) callback(null, null, invalid)
      return
    }

    // A history read must not race a pending write for the same day. Flush
    // debounced current-day edits first and wait until both files are settled.
    if (key === root.loadedDayKey && root.dayReady) {
      var blocked = ""
      if (root._dayDirty && WriteState.hasFailure(root._dayWriteState, key)) {
        blocked = WriteState.errorFor(root._dayWriteState, key)
          || I18n.t(root.lang, "error.saveFailed")
      }
      if (root._journalDirty && WriteState.hasFailure(root._journalWriteState, key)) {
        blocked = WriteState.errorFor(root._journalWriteState, key) || blocked
          || I18n.t(root.lang, "error.saveFailed")
      }
      if (blocked !== "") {
        console.log("ePortfolio trace: history request blocked: " + blocked)
        if (callback) callback(null, null, blocked)
        return
      }
      if (root._dayDirty) root.saveDay()
      if (root._journalDirty) root.saveJournal()
    }
    if (root._hasPendingWriteFor(key)) {
      console.log("ePortfolio trace: history request waits for writes key=" + key)
      root._waitForWrites(key, function() {
        root.loadHistoryDayAsync(key, callback)
      })
      return
    }

    if (root._cachedHistoryReady(key)) {
      console.log("ePortfolio trace: history request served from cache key=" + key)
      var meta = root.historyMeta[key] || {}
      if (callback) callback(root.historyCache[key], root.historyCache[key + "_journal"],
        meta.dayError || meta.journalError || "")
      return
    }
    if (root._historyBusy && root._historyLoadKey === key) {
      console.log("ePortfolio trace: history request attached to running load key=" + key)
      if (callback) root._historyLoadCallbacks.push(callback)
      return
    }
    console.log("ePortfolio trace: history request queued key=" + key)
    root._historyQueue.push({ key: key, callback: callback })
    Qt.callLater(root._pumpHistoryQueue)
  }

  function _pumpHistoryQueue() {
    if (root._historyBusy) {
      console.log("ePortfolio trace: history pump skipped (busy key=" + root._historyLoadKey + ")")
      return
    }
    if (!root._historyQueue || root._historyQueue.length === 0) {
      console.log("ePortfolio trace: history pump empty")
      return
    }
    var request = root._historyQueue.shift()
    console.log("ePortfolio trace: history load start key=" + request.key)
    root._historyBusy = true
    root._historyLoadKey = request.key
    root.historyLoadingKey = request.key
    root._historyDayDone = false
    root._historyJournalDone = false
    root._historyLoadCallbacks = request.callback ? [request.callback] : []

    historyDayFile.path = root.daysDir + "/" + request.key + ".json"
    historyJournalFile.path = root.journalDir + "/" + request.key + ".json"
    historyDayFile.reload()
    historyJournalFile.reload()
  }

  function _setHistoryMeta(key, patch) {
    var meta = root.historyMeta[key] || {}
    for (var k in patch) meta[k] = patch[k]
    root.historyMeta[key] = meta
  }

  function _onHistoryDayText(raw) {
    var key = root._historyKeyFromPath(historyDayFile.path, root.daysDir)
    console.log("ePortfolio trace: history day loaded key=" + key
      + " expected=" + root._historyLoadKey + " bytes=" + String(raw || "").length)
    if (!root._historyBusy || key !== root._historyLoadKey) return
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.historyCache[key] = DayEntry.defaultsForDate(key)
      root._setHistoryMeta(key, {
        dayLoaded: true, dayBlocked: true,
        dayError: "days/" + key + ".json: invalid JSON; not overwriting"
      })
    } else if (DataStore.isFutureVersion(parsed, "day")) {
      root.historyCache[key] = DayEntry.defaultsForDate(key)
      root._setHistoryMeta(key, {
        dayLoaded: true, dayBlocked: true,
        dayError: "days/" + key + ".json: unsupported schema version; not overwriting"
      })
    } else {
      var report = DayEntry.migrateReport(parsed)
      if (report === null) {
        root.historyCache[key] = DayEntry.defaultsForDate(key)
        root._setHistoryMeta(key, {
          dayLoaded: true, dayBlocked: true,
          dayError: "days/" + key + ".json: unsupported schema version; not overwriting"
        })
      } else if (report.droppedLessons > 0) {
        var lessonError = "days/" + key + ".json: " + report.droppedLessons
          + " invalid lesson(s) omitted; not overwriting"
        root.historyCache[key] = report.value
        root._setHistoryMeta(key, {
          dayLoaded: true, dayBlocked: true, dayError: lessonError
        })
        root.lastError = lessonError
      } else {
        root.historyCache[key] = report.value
        root._setHistoryMeta(key, { dayLoaded: true, dayBlocked: false, dayError: "" })
      }
    }
    root._historyDayDone = true
    root._finishHistoryLoadIfReady()
  }

  function _onHistoryDayFailure(error) {
    var key = root._historyKeyFromPath(historyDayFile.path, root.daysDir)
    console.log("ePortfolio trace: history day failed key=" + key
      + " expected=" + root._historyLoadKey + " error=" + String(error))
    if (!root._historyBusy || key !== root._historyLoadKey) return
    var missing = error === FileViewError.FileNotFound
    root.historyCache[key] = DayEntry.defaultsForDate(key)
    root._setHistoryMeta(key, {
      dayLoaded: true,
      dayBlocked: !missing,
      dayError: missing ? "" : ("days/" + key + ".json: could not read (" + String(error) + ")")
    })
    if (!missing) root.lastError = root.historyMeta[key].dayError
    root._historyDayDone = true
    root._finishHistoryLoadIfReady()
  }

  function _onHistoryJournalText(raw) {
    var key = root._historyKeyFromPath(historyJournalFile.path, root.journalDir)
    console.log("ePortfolio trace: history journal loaded key=" + key
      + " expected=" + root._historyLoadKey + " bytes=" + String(raw || "").length)
    if (!root._historyBusy || key !== root._historyLoadKey) return
    var parsed = DataStore.parseJSON(raw)
    if (!_isPlainObject(parsed)) {
      root.historyCache[key + "_journal"] = JournalEntry.defaultsForDate(key)
      root._setHistoryMeta(key, {
        journalLoaded: true, journalBlocked: true,
        journalError: "journal/" + key + ".json: invalid JSON; not overwriting"
      })
    } else if (DataStore.isFutureVersion(parsed, "journal")) {
      root.historyCache[key + "_journal"] = JournalEntry.defaultsForDate(key)
      root._setHistoryMeta(key, {
        journalLoaded: true, journalBlocked: true,
        journalError: "journal/" + key + ".json: unsupported schema version; not overwriting"
      })
    } else {
      var report = JournalEntry.migrateReport(parsed)
      if (report === null) {
        root.historyCache[key + "_journal"] = JournalEntry.defaultsForDate(key)
        root._setHistoryMeta(key, {
          journalLoaded: true, journalBlocked: true,
          journalError: "journal/" + key + ".json: unsupported schema version; not overwriting"
        })
      } else if (report.droppedEntries > 0 || report.droppedContentFields > 0) {
        var journalError = "journal/" + key
          + ".json: invalid entries or unknown content fields omitted; not overwriting"
        root.historyCache[key + "_journal"] = report.value
        root._setHistoryMeta(key, {
          journalLoaded: true, journalBlocked: true, journalError: journalError
        })
        root.lastError = journalError
      } else {
        root.historyCache[key + "_journal"] = report.value
        root._setHistoryMeta(key, { journalLoaded: true, journalBlocked: false, journalError: "" })
      }
    }
    root._historyJournalDone = true
    root._finishHistoryLoadIfReady()
  }

  function _onHistoryJournalFailure(error) {
    var key = root._historyKeyFromPath(historyJournalFile.path, root.journalDir)
    console.log("ePortfolio trace: history journal failed key=" + key
      + " expected=" + root._historyLoadKey + " error=" + String(error))
    if (!root._historyBusy || key !== root._historyLoadKey) return
    var missing = error === FileViewError.FileNotFound
    root.historyCache[key + "_journal"] = JournalEntry.defaultsForDate(key)
    root._setHistoryMeta(key, {
      journalLoaded: true,
      journalBlocked: !missing,
      journalError: missing ? "" : ("journal/" + key + ".json: could not read (" + String(error) + ")")
    })
    if (!missing) root.lastError = root.historyMeta[key].journalError
    root._historyJournalDone = true
    root._finishHistoryLoadIfReady()
  }

  function _finishHistoryLoadIfReady() {
    console.log("ePortfolio trace: history check dayDone=" + root._historyDayDone
      + " journalDone=" + root._historyJournalDone + " key=" + root._historyLoadKey)
    if (!root._historyDayDone || !root._historyJournalDone) return
    var key = root._historyLoadKey
    var day = root.historyCache[key] || DayEntry.defaultsForDate(key)
    var journal = root.historyCache[key + "_journal"] || JournalEntry.defaultsForDate(key)
    var meta = root.historyMeta[key] || {}
    var error = meta.dayError || meta.journalError || ""
    var callbacks = root._historyLoadCallbacks || []
    console.log("ePortfolio trace: history finished key=" + key + " callbacks="
      + callbacks.length + " error=" + error)

    root._historyLoadCallbacks = []
    root._historyBusy = false
    root._historyLoadKey = ""
    root.historyLoadingKey = ""

    for (var i = 0; i < callbacks.length; i++) {
      try { callbacks[i](day, journal, error) } catch (e) {}
    }
    Qt.callLater(root._pumpHistoryQueue)
  }

  function getHistoryJournalEntry(dateKey, lessonId) {
    var key = String(dateKey || "")
    var journal = root.historyCache[key + "_journal"]
    if (!journal) return null
    return JournalEntry.findForLesson(journal, lessonId)
  }

  // ---- history writes -----------------------------------------------------
  function saveHistoryDay(dateKey, day, callback) {
    var key = String(dateKey || "")
    console.log("ePortfolio trace: saveHistoryDay key=" + key)
    if (!DataStore.isValidDateKey(key)) {
      var invalid = I18n.tf(root.lang, "history.invalidDate", [key])
      root.lastError = invalid
      if (callback) callback(false, invalid)
      return
    }
    root.loadHistoryDayAsync(key, function(dayOnDisk, journal, error) {
      if (error !== "") {
        root.lastError = error
        if (callback) callback(false, error)
        return
      }
      var meta = root.historyMeta[key] || {}
      if (meta.dayBlocked) {
        var blocked = I18n.t(root.lang, "history.blocked")
        root.lastError = blocked
        if (callback) callback(false, blocked)
        return
      }
      var normalized = DayEntry.normalize(day)
      normalized.date = key
      root._enqueueDayWrite(key, normalized, null, callback)
    })
  }

  function saveHistoryJournal(dateKey, journal, callback) {
    var key = String(dateKey || "")
    console.log("ePortfolio trace: saveHistoryJournal key=" + key)
    if (!DataStore.isValidDateKey(key)) {
      var invalid = I18n.tf(root.lang, "history.invalidDate", [key])
      root.lastError = invalid
      if (callback) callback(false, invalid)
      return
    }
    root.loadHistoryDayAsync(key, function(dayOnDisk, journalOnDisk, error) {
      if (error !== "") {
        root.lastError = error
        if (callback) callback(false, error)
        return
      }
      var meta = root.historyMeta[key] || {}
      if (meta.journalBlocked) {
        var blocked = I18n.t(root.lang, "history.blocked")
        root.lastError = blocked
        if (callback) callback(false, blocked)
        return
      }
      var normalized = JournalEntry.normalize(journal)
      normalized.date = key
      root._enqueueJournalWrite(key, normalized, null, callback)
    })
  }

  // Day/journal pair operations are enqueued as one transaction. The queue is
  // held for the whole read -> merge -> journal write -> day write sequence so
  // two callers cannot base their changes on the same stale snapshot.
  function _enqueuePairOperation(run, callback) {
    console.log("ePortfolio trace: pair enqueue busy=" + TaskQueue.isBusy(root._pairQueueState)
      + " queued=" + TaskQueue.size(root._pairQueueState))
    TaskQueue.enqueue(root._pairQueueState, { run: run, callback: callback })
    Qt.callLater(root._pumpPairQueue)
  }

  function _pumpPairQueue() {
    if (TaskQueue.isBusy(root._pairQueueState)) {
      console.log("ePortfolio trace: pair pump skipped (busy)")
      return
    }
    var request = TaskQueue.begin(root._pairQueueState)
    if (!request) {
      console.log("ePortfolio trace: pair pump empty")
      return
    }
    console.log("ePortfolio trace: pair run start")
    var completed = false
    var done = function(ok, payload) {
      if (completed) return
      completed = true
      console.log("ePortfolio trace: pair done ok=" + ok)
      TaskQueue.finish(root._pairQueueState)
      if (request.callback) {
        try { request.callback(ok, payload) } catch (error) {}
      }
      Qt.callLater(root._pumpPairQueue)
    }
    try {
      request.run(done)
    } catch (error) {
      done(false, String(error))
    }
  }

  function _journalCacheMatches(key, data) {
    var cached = root.historyCache[key + "_journal"]
    if (!cached || !data) return false
    return DataStore.stringifyJSON(JournalEntry.normalize(cached))
      === DataStore.stringifyJSON(JournalEntry.normalize(data))
  }

  function _rollbackJournalSafely(key, expected, previous, message, done) {
    if (!root._journalCacheMatches(key, expected)) {
      done(false, message + " " + I18n.t(root.lang, "history.rollbackSkipped"))
      return
    }
    root.saveHistoryJournal(key, previous, function(rollbackOk, rollbackMessage) {
      var combined = message
      if (!rollbackOk) {
        combined += " " + I18n.tf(root.lang, "history.rollbackFailed",
          [String(rollbackMessage || "")])
      }
      done(false, combined)
    })
  }

  // Journal-first write for a day/journal pair. If the day write fails after a
  // successful journal write, the previous journal is restored only when the
  // cache still contains our own journal version. The callback only reports
  // success after both FileView writes completed.
  function saveHistoryPair(dateKey, day, journal, callback) {
    var key = String(dateKey || "")
    if (!DataStore.isValidDateKey(key)) {
      var invalid = I18n.tf(root.lang, "history.invalidDate", [key])
      root.lastError = invalid
      if (callback) callback(false, invalid)
      return false
    }
    root._enqueuePairOperation(function(done) {
      root.loadHistoryDayAsync(key, function(dayOnDisk, journalOnDisk, error) {
        if (error !== "") {
          root.lastError = error
          done(false, error)
          return
        }
        var meta = root.historyMeta[key] || {}
        if (meta.dayBlocked || meta.journalBlocked) {
          var blocked = I18n.t(root.lang, "history.blocked")
          root.lastError = blocked
          done(false, blocked)
          return
        }

        var nextDay = DayEntry.normalize(day)
        nextDay.date = key
        var nextJournal = JournalEntry.normalize(journal)
        nextJournal.date = key
        var previousJournal = JournalEntry.normalize(journalOnDisk)
        previousJournal.date = key

        root.saveHistoryJournal(key, nextJournal, function(journalOk, journalMessage) {
          if (!journalOk) {
            root.lastError = String(journalMessage || I18n.t(root.lang, "error.saveFailed"))
            done(false, root.lastError)
            return
          }
          root.saveHistoryDay(key, nextDay, function(dayOk, dayMessage) {
            if (dayOk) {
              done(true, String(dayMessage || ""))
              return
            }
            var combined = String(dayMessage || I18n.tf(root.lang, "history.saveFailed", [""]))
            root.lastError = combined
            root._rollbackJournalSafely(key, nextJournal, previousJournal, combined, done)
          })
        })
      })
    }, callback)
    return true
  }

  // Add or update one journal entry for an arbitrary date. New entries are
  // created when no entry exists for lessonId; existing entries keep their
  // stable id/createdAt while content fields are updated.
  function addEntryForDate(dateKey, fields, callback) {
    var key = String(dateKey || "")
    var f = _isPlainObject(fields) ? fields : {}
    if (!DataStore.isValidDateKey(key)) {
      var invalid = I18n.tf(root.lang, "history.invalidDate", [key])
      root.lastError = invalid
      if (callback) callback(false, invalid)
      return
    }
    root._enqueuePairOperation(function(done) {
      root.loadHistoryDayAsync(key, function(dayOnDisk, journalOnDisk, error) {
        if (error !== "") {
          root.lastError = error
          done(false, error)
          return
        }
        var meta = root.historyMeta[key] || {}
        if (meta.journalBlocked) {
          var blocked = I18n.t(root.lang, "history.blocked")
          root.lastError = blocked
          done(false, blocked)
          return
        }

        var lessonId = String(f.lessonId || "")
        var entry = lessonId !== "" ? JournalEntry.findForLesson(journalOnDisk, lessonId) : null
        if (entry) {
          entry = JournalEntry.normalizeEntry(entry)
        } else if (_isPlainObject(f.entry)) {
          entry = JournalEntry.normalizeEntry(f.entry)
        } else {
          entry = JournalEntry.createEntry(lessonId, f.subject)
        }
        if (!entry) {
          var bad = I18n.t(root.lang, "history.saveFailed")
          root.lastError = bad
          done(false, bad)
          return
        }

        if (f.id !== undefined && f.id !== "") entry.id = String(f.id)
        if (f.subject !== undefined) entry.subject = String(f.subject == null ? "" : f.subject)
        if (f.mode !== undefined) entry.mode = String(f.mode || "full")

        var content = _isPlainObject(f.content) ? f.content : {}
        var contentKeys = JournalEntry.emptyContent()
        for (var ck in contentKeys) {
          var value = content[ck] !== undefined ? content[ck] : f[ck]
          if (value !== undefined) entry.content[ck] = String(value == null ? "" : value)
        }
        entry.modifiedAt = Date.now()

        var next = JournalEntry.mergeEntry(journalOnDisk, entry)
        root.saveHistoryJournal(key, next, function(ok, message) {
          done(ok, ok ? entry : message)
        })
      })
    }, callback)
  }

  // Create or update a day lesson for an arbitrary date and, when journal
  // fields are supplied, the matching journal entry. The journal is written
  // first; the day is only written after that succeeds, and a day failure
  // triggers a best-effort journal rollback to the previously loaded state.
  // Both writes complete before the callback reports success. This
  // intentionally uses the atomic history writers instead of the debounced
  // current-day timers: the New Entry form must not report a save before the
  // bytes reached disk. Today's in-memory day is reloaded after a successful
  // write so the Overview stays consistent.
  function saveEntryForDate(dateKey, fields, callback) {
    var key = String(dateKey || "")
    var f = _isPlainObject(fields) ? fields : {}
    console.log("ePortfolio trace: saveEntryForDate key=" + key)

    if (!DataStore.isValidDateKey(key)) {
      var invalid = I18n.tf(root.lang, "history.invalidDate", [key])
      root.lastError = invalid
      if (callback) callback(false, invalid)
      return false
    }

    var subject = String(f.subject == null ? "" : f.subject).trim()
    if (subject === "") {
      var noSubject = I18n.t(root.lang, "entry.error.subject")
      root.lastError = noSubject
      if (callback) callback(false, noSubject)
      return false
    }
    var startTime = DayEntry.normalizeTime(f.startTime)
    if (startTime === null) {
      var badTime = I18n.t(root.lang, "entry.error.time")
      root.lastError = badTime
      if (callback) callback(false, badTime)
      return false
    }
    var duration = DayEntry.normalizeDuration(f.durationMinutes, null)
    if (duration === null) {
      var badDuration = I18n.t(root.lang, "entry.error.duration")
      root.lastError = badDuration
      if (callback) callback(false, badDuration)
      return false
    }
    var status = String(f.status || "planned")
    if (!DayEntry.isValidStatus(status)) {
      var badStatus = I18n.t(root.lang, "entry.error.status")
      root.lastError = badStatus
      if (callback) callback(false, badStatus)
      return false
    }
    var cancellationReason = String(f.cancellationReason == null ? "" : f.cancellationReason)
    if (status === DayEntry.STATUS_CANCELLED && cancellationReason.trim() === "") {
      var noReason = I18n.t(root.lang, "entry.error.cancellationReason")
      root.lastError = noReason
      if (callback) callback(false, noReason)
      return false
    }

    root._enqueuePairOperation(function(done) {
      root.loadHistoryDayAsync(key, function(dayOnDisk, journalOnDisk, error) {
        if (error !== "") {
          root.lastError = error
          done(false, error)
          return
        }
        var meta = root.historyMeta[key] || {}
        if (meta.dayBlocked || meta.journalBlocked) {
          var blocked = I18n.t(root.lang, "history.blocked")
          root.lastError = blocked
          done(false, blocked)
          return
        }

        var nextDay = DayEntry.normalize(dayOnDisk)
      nextDay.date = key
      var lessonId = String(f.id || "")
      var scheduleId = String(f.scheduleId == null ? "" : f.scheduleId)
      var lesson = null
      for (var i = 0; i < nextDay.lessons.length; i++) {
        if (lessonId !== "" && nextDay.lessons[i].id === lessonId) {
          lesson = nextDay.lessons[i]
          break
        }
      }
      // A schedule entry may already have materialized a lesson for this date.
      // Update it instead of creating a duplicate manual lesson.
      if (!lesson && scheduleId !== "") {
        for (var s = 0; s < nextDay.lessons.length; s++) {
          if (String(nextDay.lessons[s].scheduleId || "") === scheduleId) {
            lesson = nextDay.lessons[s]
            lessonId = lesson.id
            break
          }
        }
      }

      if (lesson) {
        nextDay = DayEntry.updateLesson(nextDay, lessonId, {
          subject: subject,
          startTime: startTime,
          durationMinutes: duration,
          status: status,
          title: String(f.title == null ? "" : f.title),
          note: String(f.note == null ? "" : f.note),
          cancellationReason: cancellationReason,
          eventDetails: String(f.eventDetails == null ? "" : f.eventDetails),
          scheduleId: String(f.scheduleId == null ? lesson.scheduleId || "" : f.scheduleId)
        })
      } else {
        var created = DayEntry.createLesson(subject, startTime, duration)
        if (!created) {
          var createFailed = I18n.t(root.lang, "error.saveFailed")
          root.lastError = createFailed
          done(false, createFailed)
          return
        }
        created.subject = subject
        created.status = status
        created.title = String(f.title == null ? "" : f.title)
        created.note = String(f.note == null ? "" : f.note)
        created.cancellationReason = cancellationReason
        created.eventDetails = String(f.eventDetails == null ? "" : f.eventDetails)
        if (f.scheduleId !== undefined) created.scheduleId = String(f.scheduleId || "")
        nextDay.lessons.push(created)
        lessonId = created.id
      }

      nextDay.lessons.sort(function(a, b) {
        var byTime = String(a.startTime).localeCompare(String(b.startTime))
        if (byTime !== 0) return byTime
        return String(a.id).localeCompare(String(b.id))
      })

      // Optional journal update. Existing content is preserved; only the
      // explicitly supplied fields are overwritten.
      var nextJournal = JournalEntry.normalize(journalOnDisk)
      nextJournal.date = key
      var writeJournal = false
      var journalFields = _isPlainObject(f.journal) ? f.journal : null
      if (journalFields) {
        var hasJournalValue = false
        var contentKeys = JournalEntry.emptyContent()
        for (var ck in contentKeys) {
          if (journalFields[ck] !== undefined
              && String(journalFields[ck] == null ? "" : journalFields[ck]).trim() !== "") {
            hasJournalValue = true
            break
          }
        }
        if (hasJournalValue) {
          var existing = JournalEntry.findForLesson(nextJournal, lessonId)
          var entry = existing
            ? JournalEntry.normalizeEntry(existing)
            : JournalEntry.createEntry(lessonId, subject)
          if (entry) {
            entry.subject = subject
            for (var jk in contentKeys) {
              if (journalFields[jk] !== undefined) {
                entry.content[jk] = String(journalFields[jk] == null ? "" : journalFields[jk])
              }
            }
            entry.modifiedAt = Date.now()
            nextJournal = JournalEntry.mergeEntry(nextJournal, entry)
            nextJournal.date = key
            writeJournal = true
          }
        }
      }

      var previousJournal = JournalEntry.normalize(journalOnDisk)
      previousJournal.date = key

        var finish = function(ok, message) {
          console.log("ePortfolio trace: saveEntryForDate finish ok=" + ok
            + " message=" + String(message || ""))
          done(ok, ok ? lessonId : message)
          if (ok && key === DataStore.todayKey()) root.loadDay(key, true)
        }

        var writeDay = function() {
          root.saveHistoryDay(key, nextDay, function(dayOk, dayMessage) {
            if (dayOk) {
              finish(true, lessonId)
              return
            }
            if (!writeJournal) {
              finish(false, dayMessage)
              return
            }
            var combined = String(dayMessage || I18n.tf(root.lang, "history.saveFailed", [""]))
            root.lastError = combined
            root._rollbackJournalSafely(key, nextJournal, previousJournal, combined, finish)
          })
        }

        // Journal first: a journal failure must leave the day untouched so a
        // retry cannot accumulate orphan lessons.
        if (writeJournal) {
          root.saveHistoryJournal(key, nextJournal, function(journalOk, journalMessage) {
            if (!journalOk) {
              finish(false, journalMessage)
              return
            }
            writeDay()
          })
        } else {
          writeDay()
        }
      })
    }, callback)
    return true
  }

  // ---- PDF export --------------------------------------------------------
  readonly property string exportDir: Config.resolveExportDir(root.config.exportDir, root.home)
  property string lastExportPath: ""
  property bool exportRunning: false

  property var _exportCallback: null
  property string _exportLanguage: "en"
  property string _exportSubjectFilter: ""
  property var _exportOptions: ({})
  property var _exportDateKeys: []
  property int _exportGatherIndex: 0
  property string _exportHtml: ""
  property string _exportHtmlPath: ""
  property string _exportPdfPath: ""

  // Backwards-compatible entry point used by the current Panel.
  function exportPdf(dateFrom, dateTo, subjectFilter, callback) {
    return root.exportPortfolio({
      scope: "range",
      dateFrom: dateFrom,
      dateTo: dateTo,
      subjectFilter: subjectFilter
    }, callback)
  }

  function exportDay(dateKey, subjectFilter, callback) {
    return root.exportPortfolio({
      scope: "day", dateKey: dateKey, subjectFilter: subjectFilter
    }, callback)
  }

  function exportAll(subjectFilter, callback) {
    return root.exportPortfolio({
      scope: "all", subjectFilter: subjectFilter
    }, callback)
  }

  function exportPortfolio(options, callback) {
    if (root.exportRunning) {
      var busy = I18n.t(root.lang, "export.running")
      root.lastError = busy
      if (callback) callback(false, busy)
      return false
    }

    var opts = _isPlainObject(options) ? options : {}
    var scope = Export.normalizeScope(opts.scope)
    opts.scope = scope

    if (scope === "day") {
      var dayKey = String(opts.dateKey || opts.dateFrom || "")
      if (!DataStore.isValidDateKey(dayKey)) {
        var invalidDay = I18n.tf(root.lang, "error.invalidDate", [dayKey])
        root.lastError = invalidDay
        if (callback) callback(false, invalidDay)
        return false
      }
      opts.dateKey = dayKey
    } else if (scope === "range") {
      if (!DataStore.isValidDateKey(opts.dateFrom) || !DataStore.isValidDateKey(opts.dateTo)
          || String(opts.dateFrom) > String(opts.dateTo)) {
        var invalidRange = I18n.tf(root.lang, "error.invalidDate",
          [String(opts.dateFrom || "") + " - " + String(opts.dateTo || "")])
        root.lastError = invalidRange
        if (callback) callback(false, invalidRange)
        return false
      }
    }

    root.exportRunning = true
    root.lastExportPath = ""
    root._exportCallback = callback || null
    root._exportOptions = opts
    root._exportLanguage = I18n.resolveLanguage(Qt.locale().name, root.config.language)
    root._exportSubjectFilter = String(opts.subjectFilter == null ? "" : opts.subjectFilter).trim()
    root._exportDateKeys = []
    root._exportGatherIndex = 0

    if (scope === "all") {
      root.listHistoryDates(function(dates) {
        if (!root.exportRunning) return
        root._beginExportWithKeys(Export.selectDateKeys(dates, opts))
      })
    } else {
      root._beginExportWithKeys(Export.selectDateKeys([], opts))
    }
    return true
  }

  function _beginExportWithKeys(keys) {
    root._exportDateKeys = Array.isArray(keys) ? keys : []
    root._exportGatherIndex = 0
    root._loadNextExportKey()
  }

  function _loadNextExportKey() {
    if (!root.exportRunning) return
    var keys = root._exportDateKeys || []
    if (root._exportGatherIndex >= keys.length) {
      root._buildAndWriteExport()
      return
    }

    var key = keys[root._exportGatherIndex]
    if (key === root.loadedDayKey && root.dayReady && root.journalReady) {
      root._exportGatherIndex++
      root._loadNextExportKey()
      return
    }

    root.loadHistoryDayAsync(key, function(day, journal, error) {
      if (!root.exportRunning) return
      if (error !== "") {
        root._finishExport(false,
          I18n.tf(root._exportLanguage, "export.loadFailed", [key + ": " + error]))
        return
      }
      root._exportGatherIndex++
      root._loadNextExportKey()
    })
  }

  function _dayForExport(key) {
    if (key === root.loadedDayKey && root.dayReady) return root.day
    return root.historyCache[key] || DayEntry.defaultsForDate(key)
  }

  function _journalForExport(key) {
    if (key === root.loadedDayKey && root.journalReady) return root.journal
    return root.historyCache[key + "_journal"] || JournalEntry.defaultsForDate(key)
  }

  function _buildExportEntries(keys) {
    var raw = []
    for (var k = 0; k < keys.length; k++) {
      var key = keys[k]
      var day = root._dayForExport(key)
      var journal = root._journalForExport(key)
      var lessons = day && Array.isArray(day.lessons) ? day.lessons : []
      for (var i = 0; i < lessons.length; i++) {
        var lesson = lessons[i]
        raw.push({
          date: key,
          subject: lesson.subject || "",
          startTime: lesson.startTime || "",
          durationMinutes: lesson.durationMinutes,
          status: lesson.status || "planned",
          title: lesson.title || "",
          note: lesson.note || "",
          cancellationReason: lesson.cancellationReason || "",
          eventDetails: lesson.eventDetails || "",
          journal: JournalEntry.findForLesson(journal, lesson.id)
        })
      }
    }
    var filterOptions = {
      scope: root._exportOptions.scope,
      dateKey: root._exportOptions.dateKey || root._exportOptions.dateFrom,
      dateFrom: root._exportOptions.dateFrom,
      dateTo: root._exportOptions.dateTo,
      subjectFilter: root._exportSubjectFilter
    }
    return Export.sortEntries(Export.filterEntries(raw, filterOptions))
  }

  function _buildAndWriteExport() {
    var entries = root._buildExportEntries(root._exportDateKeys || [])
    root._exportHtml = root.buildPdfHtml(entries, root._exportSubjectFilter, root._exportLanguage)

    var scope = root._exportOptions.scope
    var baseName = ""
    if (scope === "day") {
      baseName = root._exportOptions.dateKey
    } else if (scope === "range") {
      baseName = root._exportOptions.dateFrom + "-" + root._exportOptions.dateTo
    } else {
      baseName = "all-" + DataStore.todayKey()
    }

    root._exportHtmlPath = root.stateDir + "/export.html"
    root._exportPdfPath = root.exportDir + "/ePortfolio-" + baseName + ".pdf"

    exportDirProc.command = ["mkdir", "-p", root.exportDir]
    exportDirProc.running = true
  }

  function _writeExportHtml() {
    if (!root.exportRunning) return
    exportHtmlFile.path = root._exportHtmlPath
    exportHtmlFile._htmlPath = root._exportHtmlPath
    exportHtmlFile._pdfPath = root._exportPdfPath
    exportHtmlFile.setText(root._exportHtml)
  }

  function _checkChromiumAndStart() {
    if (!root.exportRunning) return
    chromiumCheckProc.command = ["sh", "-c", "command -v chromium >/dev/null 2>&1"]
    chromiumCheckProc.running = true
  }

  function _startChromium() {
    if (!root.exportRunning) return
    // No --no-sandbox: run Chromium with its normal sandbox.
    exportProc.command = ["chromium", "--headless", "--disable-gpu",
      "--print-to-pdf=" + root._exportPdfPath, root._exportHtmlPath]
    exportProc.running = true
  }

  function _finishExport(ok, message) {
    if (!root.exportRunning && root._exportCallback === null) return
    root.exportRunning = false
    if (ok) {
      root.lastExportPath = message
      root.lastError = ""
    } else {
      root.lastError = message
      root.lastExportPath = ""
    }
    var cb = root._exportCallback
    root._exportCallback = null
    root._invokeWriteCallback(cb, ok, message)
  }

  function buildPdfHtml(entries, subjectFilter, language) {
    var lang = language === "de" || language === "en"
      ? language : (root._exportLanguage || root.lang)
    var profile = root.profile || {}
    var studentName = profile.student || ""
    var schoolName = profile.school || ""
    var className = profile.className || ""
    var now = new Date()
    var year = now.getFullYear()

    var html = '<!DOCTYPE html>\n<html lang="' + lang + '">\n<head>\n<meta charset="utf-8">\n'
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
    html += '.meta-line { color: #555; margin-bottom: 6px; }\n'
    html += '.field-label { font-weight: bold; color: #555; margin-top: 6px; }\n'
    html += '.field-value { margin-left: 0; margin-bottom: 4px; white-space: pre-wrap; }\n'
    html += '.empty { color: #999; font-style: italic; }\n'
    html += '@media print { body { margin: 20px; } .entry { break-inside: avoid; } }\n'
    html += '</style>\n</head>\n<body>\n'

    html += '<div class="cover">\n'
    html += '<h1>' + root.escapeHtml(I18n.t(lang, "export.title")) + '</h1>\n'
    html += '<div class="meta">\n'
    if (studentName) html += '<div>' + root.escapeHtml(studentName) + '</div>\n'
    if (className) {
      html += '<div>' + root.escapeHtml(I18n.t(lang, "profile.class")) + ': '
        + root.escapeHtml(className) + '</div>\n'
    }
    if (schoolName) html += '<div>' + root.escapeHtml(schoolName) + '</div>\n'
    html += '<div>' + root.escapeHtml(I18n.tf(lang, "export.schoolYear",
      [String(year), String(year + 1)])) + '</div>\n'
    if (subjectFilter) {
      html += '<div>' + root.escapeHtml(I18n.t(lang, "export.subject")) + ': '
        + root.escapeHtml(subjectFilter) + '</div>\n'
    }
    html += '<div>' + root.escapeHtml(I18n.tf(lang, "export.generated",
      [I18n.formatDate(lang, DataStore.todayKey())])) + '</div>\n'
    html += '</div>\n</div>\n'

    if (entries.length === 0) {
      html += '<p class="empty">' + root.escapeHtml(I18n.t(lang, "export.noEntries")) + '</p>\n'
    } else {
      var currentDate = ""
      for (var i = 0; i < entries.length; i++) {
        var e = entries[i]
        if (e.date !== currentDate) {
          currentDate = e.date
          html += '<h2>' + root.escapeHtml(I18n.formatDate(lang, e.date)) + '</h2>\n'
        }
        var statusText = I18n.t(lang, "status." + String(e.status || "planned"))
        html += '<div class="entry">\n'
        html += '<div class="entry-header">' + root.escapeHtml(e.subject) + ' — '
          + root.escapeHtml(e.startTime) + '</div>\n'
        html += '<div class="meta-line">' + root.escapeHtml(I18n.t(lang, "export.date")) + ': '
          + root.escapeHtml(I18n.formatDate(lang, e.date)) + ' · '
          + root.escapeHtml(I18n.t(lang, "export.startTime")) + ': '
          + root.escapeHtml(e.startTime) + ' · '
          + root.escapeHtml(I18n.t(lang, "export.duration")) + ': '
          + root.escapeHtml(I18n.tf(lang, "export.minutes",
            [String(e.durationMinutes == null ? "" : e.durationMinutes)])) + ' · '
          + root.escapeHtml(I18n.t(lang, "export.status")) + ': '
          + root.escapeHtml(statusText) + '</div>\n'

        html += '<div class="field-label">' + root.escapeHtml(I18n.t(lang, "export.titleField")) + '</div>\n'
        html += '<div class="field-value">' + root.escapeHtml(e.title || "—") + '</div>\n'
        html += '<div class="field-label">' + root.escapeHtml(I18n.t(lang, "export.note")) + '</div>\n'
        html += '<div class="field-value">' + root.escapeHtml(e.note || "—") + '</div>\n'
        html += '<div class="field-label">' + root.escapeHtml(I18n.t(lang, "export.cancellationReason")) + '</div>\n'
        html += '<div class="field-value">' + root.escapeHtml(e.cancellationReason || "—") + '</div>\n'
        html += '<div class="field-label">' + root.escapeHtml(I18n.t(lang, "export.eventDetails")) + '</div>\n'
        html += '<div class="field-value">' + root.escapeHtml(e.eventDetails || "—") + '</div>\n'

        if (e.journal && e.journal.content) {
          var c = e.journal.content
          var fields = [
            "theme", "summary", "whatWasDone", "individualWork", "groupWork",
            "groupWorkBehavior", "classTest", "whatLearned", "whatWasNew",
            "skillsApplied", "skillsImproved", "wantToUnderstand", "openQuestions",
            "participation", "concentration", "timeManagement", "whatWentWell",
            "whatWasDifficult", "whatCanBeImproved", "collaboration",
            "socialWhatWorked", "socialWhatDidnt", "socialCanBeImproved",
            "socialLearned", "personalReflection"
          ]
          var wroteJournal = false
          for (var f = 0; f < fields.length; f++) {
            var val = String(c[fields[f]] || "").trim()
            if (!val) continue
            wroteJournal = true
            html += '<div class="field-label">'
              + root.escapeHtml(I18n.t(lang, "entry." + fields[f])) + '</div>\n'
            html += '<div class="field-value">' + root.escapeHtml(val) + '</div>\n'
          }
          if (!wroteJournal) {
            html += '<p class="empty">' + root.escapeHtml(I18n.t(lang, "export.noJournal")) + '</p>\n'
          }
        } else {
          html += '<p class="empty">' + root.escapeHtml(I18n.t(lang, "export.noJournal")) + '</p>\n'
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
      .replace(/'/g, "&#39;")
  }

  function formatDateDe(dateKey) {
    return I18n.formatDate("de", dateKey)
  }

  // ---- listHistoryDates: get all available date keys --------------------
  property var _listDatesCallbacks: []
  property bool _listDatesRunning: false

  function listHistoryDates(callback) {
    if (callback) root._listDatesCallbacks.push(callback)
    if (root._listDatesRunning) return
    root._listDatesRunning = true
    listDatesProc.command = ["ls", "-1", root.daysDir]
    listDatesProc.running = true
  }

  // ---- finish initialization once all files are ready ---------------------
  Connections {
    target: root
    function onProfileReadyChanged() { root._checkInitDone() }
    function onSubjectsReadyChanged() { root._checkInitDone() }
    function onScheduleReadyChanged() { root._checkInitDone() }
    function onConfigReadyChanged() { root._checkInitDone() }
  }

  function _checkInitDone() {
    if (root.profileReady && root.subjectsReady && root.scheduleReady && root.configReady) {
      root.initializing = false
    }
  }
}
