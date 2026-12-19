import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import "model/EntryDate.js" as EntryDate

Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: String(Quickshell.env("HOME") || "")
  readonly property string stateDir: home + "/.local/state/eportfolio"
  readonly property string pluginDir: {
    var value = Qt.resolvedUrl(".").toString()
    if (value.indexOf("file://") === 0) value = value.substring(7)
    try {
      value = decodeURIComponent(value)
    } catch (error) {
      // Keep the raw path if decoding fails.
    }
    while (value.length > 1 && value.charAt(value.length - 1) === "/") {
      value = value.substring(0, value.length - 1)
    }
    return value
  }
  readonly property string defaultSettingsPath: pluginDir + "/conf/settings.json"
  readonly property string settingsPath: stateDir + "/settings.json"
  readonly property string defaultTagsPath: pluginDir + "/conf/tags.json"
  readonly property string tagsPath: stateDir + "/tags.json"
  readonly property string entriesDir: stateDir + "/entries"
  readonly property string mediaDir: stateDir + "/media"
  readonly property string finalReviewPath: entriesDir + "/final-review.md"
  readonly property string allEntriesPath: entriesDir + "/all-entries.md"
  readonly property string allEntriesStatePath: stateDir + "/all-entries-sync.json"
  readonly property string templatePath: pluginDir + "/ePortfolioTemplate.pdf"
  readonly property string exportScriptPath: pluginDir + "/scripts/export_pdf.py"
  readonly property string prepareEntryScriptPath: pluginDir + "/scripts/prepare_entry.py"
  readonly property string syncEntriesScriptPath: pluginDir + "/scripts/sync_entries.py"
  readonly property string checkDependenciesScriptPath: pluginDir + "/scripts/check_dependencies.py"
  readonly property string installDependenciesScriptPath: pluginDir + "/scripts/install_dependencies.sh"
  readonly property string statsScriptPath: pluginDir + "/scripts/portfolio_stats.py"
  readonly property string deleteScriptPath: pluginDir + "/scripts/delete_portfolio_item.py"

  property bool initializing: true
  property bool ready: false
  property bool settingsReady: false
  property bool settingsRecoveryAttempted: false
  property bool settingsFallbackApplied: false
  property bool exporting: false
  property bool openingEntry: false
  property bool openingAllEntries: false
  property string allEntriesWatchPath: ""
  property bool openingTags: false
  property bool writingFinalReview: false
  property bool importingMedia: false
  property bool dependenciesChecked: false
  property bool checkingDependencies: false
  property bool installingDependencies: false
  property var missingDependencies: []
  readonly property bool dependenciesMissing: missingDependencies.length > 0
  property var stats: ({ words: 0, pages: 0, lines: 0, media: 0, pagesAvailable: false, entries: [] })
  property bool statsReady: false
  property bool statsLoading: false
  property bool statsRefreshPending: false
  property string statsError: ""
  property bool deletingPortfolioItem: false
  property string deletingKind: ""
  property string deletingDate: ""
  property string deletingName: ""
  property string lastError: ""

  readonly property var mediaSuffixes: [
    ".png", ".jpg", ".jpeg", ".jpe", ".webp", ".gif", ".bmp", ".tif", ".tiff", ".pdf"
  ]

  property var settings: root._normalizeSettings({})
  property var ipcHosts: []
  readonly property string focusedScreenName: {
    var monitor = Hyprland.focusedMonitor
    return monitor ? String(monitor.name || "") : ""
  }
  property var _entryCallback: null
  property string _entryPath: ""
  property var _allEntriesCallback: null
  property var _settingsCallback: null
  property var _tagsCallback: null
  property var _finalReviewCallback: null
  property var _exportCallback: null
  property var _mediaCallback: null
  property var _deleteCallback: null
  property var _mediaFiles: []
  property string _mediaDateKey: ""

  function registerIpcHost(host) {
    if (!host || root.ipcHosts.indexOf(host) !== -1) return
    root.ipcHosts = root.ipcHosts.concat([host])
  }

  function unregisterIpcHost(host) {
    var index = root.ipcHosts.indexOf(host)
    if (index === -1) return
    var next = root.ipcHosts.slice()
    next.splice(index, 1)
    root.ipcHosts = next
  }

  function _ipcHost() {
    var focused = root.focusedScreenName
    var fallback = null
    for (var index = 0; index < root.ipcHosts.length; index++) {
      var host = root.ipcHosts[index]
      if (!host) continue
      if (!fallback) fallback = host
      if (focused !== "" && String(host.screenName || "") === focused) return host
    }
    return fallback
  }

  function _callIpcHost(method) {
    var host = root._ipcHost()
    if (!host || typeof host[method] !== "function") return false
    host[method]()
    return true
  }

  function _stringValue(value, fallback) {
    if (value === undefined || value === null) return fallback
    var text = String(value).trim()
    return text === "" ? fallback : text
  }

  function _isSupportedMedia(path) {
    var value = String(path || "").toLowerCase()
    var dot = value.lastIndexOf(".")
    if (dot < 0) return false
    return root.mediaSuffixes.indexOf(value.substring(dot)) !== -1
  }

  function _normalizeEntryFont(value) {
    var token = String(value || "").trim().toLowerCase().replace(/[\s_-]+/g, " ")
    if (token === "outfit") return "Outfit"
    if (token === "barlow condensed" || token === "barlowcondensed" || token === "barlow") {
      return "Barlow Condensed"
    }
    return "IBM Plex Mono"
  }

  function _normalizeEntryFontSize(value) {
    var token = String(value === undefined || value === null ? "" : value).trim().replace(/%$/, "")
    var percent = Number(token)
    if (token === "" || isNaN(percent)) return 100
    percent = Math.round(percent)
    return percent === 90 || percent === 100 || percent === 110 ? percent : 100
  }

  function _normalizeLanguage(value) {
    var token = String(value || "").trim().toLowerCase()
    if (token === "de" || token === "deutsch" || token === "german") return "de"
    return "en"
  }

  function _normalizeEditor(value) {
    var token = String(value || "").trim()
    if (token === "" || /[\u0000-\u001f\u007f]/.test(token)) return "omawrite"
    var lower = token.toLowerCase()
    if (lower === "omawrite" || lower === "typora" || lower === "nvim") return lower
    if (lower === "neovim") return "nvim"
    return token
  }

  function _normalizeSettings(raw) {
    var source = raw && typeof raw === "object" ? raw : {}
    var cover = source.cover && typeof source.cover === "object" ? source.cover : {}
    var fontValue = source.entryFont !== undefined ? source.entryFont : source.font
    return {
      schemaVersion: 1,
      cover: {
        name: root._stringValue(cover.name, ""),
        school: root._stringValue(cover.school, ""),
        year: root._stringValue(cover.year, ""),
        class: root._stringValue(cover.class, ""),
        subject: root._stringValue(cover.subject, "")
      },
      entryFont: root._normalizeEntryFont(fontValue),
      entryFontSize: root._normalizeEntryFontSize(source.entryFontSize),
      language: root._normalizeLanguage(source.language),
      editor: root._normalizeEditor(source.editor),
      destination: root._stringValue(source.destination, "~/Documents/"),
      filename: root._stringValue(source.filename, "ePortfolio-{date}.pdf")
    }
  }

  function _applySettings(text) {
    var parsed = null
    var valid = true
    try {
      parsed = JSON.parse(String(text || ""))
    } catch (error) {
      valid = false
    }
    if (!valid || parsed === null || typeof parsed !== "object" || Array.isArray(parsed)) {
      root.settings = root._normalizeSettings({})
      root.settingsReady = true
      root.settingsRecoveryAttempted = false
      root.settingsFallbackApplied = false
      root.lastError = "Settings file was invalid; defaults restored"
      if (root.ready) {
        settingsFile.setText(JSON.stringify(root.settings, null, 2) + "\n")
        root.scheduleStatsRefresh()
      }
      return
    }
    root.settings = root._normalizeSettings(parsed)
    root.settingsReady = true
    root.settingsRecoveryAttempted = false
    root.settingsFallbackApplied = false
    root.lastError = ""
    if (root.ready) root.scheduleStatsRefresh()
  }

  function _useFallbackSettings() {
    root.settingsFallbackApplied = true
    root.settings = root._normalizeSettings({})
    root.settingsReady = true
    if (root.ready) {
      settingsFile.setText(JSON.stringify(root.settings, null, 2) + "\n")
      root.scheduleStatsRefresh()
    }
  }

  function _editorCommand() {
    return root._normalizeEditor(root.settings ? root.settings.editor : "")
  }

  function _launchEditor(path) {
    var parts = root._editorCommand().split(/\s+/)
    var args = []
    for (var index = 0; index < parts.length; index++) {
      if (parts[index] !== "") args.push(parts[index])
    }
    if (args.length === 0) return false
    var executable = args[0]
    var slash = executable.lastIndexOf("/")
    var base = (slash >= 0 ? executable.substring(slash + 1) : executable).toLowerCase()
    var terminalEditors = ["nvim", "neovim", "vim", "vi", "nano", "micro", "helix", "hx"]
    args.push(String(path || ""))
    if (terminalEditors.indexOf(base) !== -1) {
      return Quickshell.execDetached(["omarchy-launch-tui"].concat(args))
    }
    return Quickshell.execDetached(args)
  }

  function saveSettings(values) {
    if (!root.ready) return false
    var next = root._normalizeSettings(values)
    root.settings = next
    root.settingsReady = true
    settingsFile.setText(JSON.stringify(next, null, 2) + "\n")
    root.scheduleStatsRefresh()
    return true
  }

  function openEntry(dateKey, callback) {
    if (root.openingEntry || root.openingAllEntries) return false
    if (!EntryDate.isValidKey(dateKey)) {
      if (callback) callback(false, "Invalid date")
      return false
    }
    if (!root.ready) {
      if (callback) callback(false, root.lastError || "Data directory is not ready")
      return false
    }

    root.openingEntry = true
    root.lastError = ""
    root._entryPath = root.entriesDir + "/" + String(dateKey) + ".md"
    root._entryCallback = callback
    touchEntryProcess.command = [
      "sh", "-c",
      'command -v python3 >/dev/null 2>&1 || { echo "python3 was not found" >&2; exit 127; }; exec python3 "$1" --entries-dir "$2" --tags "$3" --date "$4"',
      "eportfolio-entry",
      root.prepareEntryScriptPath,
      root.entriesDir,
      root.tagsPath,
      String(dateKey)
    ]
    touchEntryProcess.running = true
    return true
  }

  function openAllEntries(callback) {
    if (root.openingAllEntries || root.openingEntry) return false
    if (!root.ready) {
      if (callback) callback(false, root.lastError || "Data directory is not ready")
      return false
    }

    root.openingAllEntries = true
    root.lastError = ""
    root._allEntriesCallback = callback
    allEntriesImportTimer.stop()
    allEntriesOpenProcess.command = [
      "sh", "-c",
      'command -v python3 >/dev/null 2>&1 || { echo "python3 was not found" >&2; exit 127; }; exec python3 "$1" --mode open --entries-dir "$2" --combined "$3" --state "$4" --tags "$5"',
      "eportfolio-all-entries-open",
      root.syncEntriesScriptPath,
      root.entriesDir,
      root.allEntriesPath,
      root.allEntriesStatePath,
      root.tagsPath
    ]
    allEntriesOpenProcess.running = true
    return true
  }

  function openEntriesFolder(callback) {
    if (!root.ready) {
      root.lastError = "The entries folder is not ready"
      return false
    }
    var launched = Quickshell.execDetached(["xdg-open", root.entriesDir])
    if (launched === false) {
      root.lastError = "The entries folder could not be opened"
      return false
    }
    root.lastError = ""
    if (callback) callback(true, root.entriesDir)
    return true
  }

  function _refreshAllEntriesWatcher() {
    if (!root.ready) return
    root.allEntriesWatchPath = ""
    Qt.callLater(function() { root.allEntriesWatchPath = root.allEntriesPath })
  }

  function scheduleAllEntriesImport() {
    if (!root.ready) return
    allEntriesImportTimer.restart()
  }

  function importAllEntries() {
    if (!root.ready) return false
    if (allEntriesImportProcess.running) {
      allEntriesImportTimer.restart()
      return false
    }
    allEntriesImportProcess.command = [
      "sh", "-c",
      'command -v python3 >/dev/null 2>&1 || { echo "python3 was not found" >&2; exit 127; }; exec python3 "$1" --mode import --entries-dir "$2" --combined "$3" --state "$4" --tags "$5"',
      "eportfolio-all-entries-import",
      root.syncEntriesScriptPath,
      root.entriesDir,
      root.allEntriesPath,
      root.allEntriesStatePath,
      root.tagsPath
    ]
    allEntriesImportProcess.running = true
    return true
  }

  function openSettings(callback) {
    if (settingsCheckProcess.running) return false
    root.lastError = ""
    root._settingsCallback = callback
    settingsCheckProcess.command = ["test", "-f", root.settingsPath]
    settingsCheckProcess.running = true
    return true
  }

  function openTags(callback) {
    if (root.openingTags || tagsCheckProcess.running) return false
    root.openingTags = true
    root.lastError = ""
    root._tagsCallback = callback
    tagsCheckProcess.command = [
      "sh", "-c",
      'umask 077; if [ -L "$1" ] || [ -L "$2" ]; then exit 1; fi; if [ ! -e "$1" ]; then cp -f --remove-destination -- "$2" "$1" || exit 1; fi; if [ -L "$1" ] || [ ! -f "$1" ]; then exit 1; fi; chmod 600 -- "$1"',
      "eportfolio-tags",
      root.tagsPath,
      root.defaultTagsPath
    ]
    tagsCheckProcess.running = true
    return true
  }

  function writeFinalReview(callback) {
    if (root.writingFinalReview || root.openingEntry) return false
    if (!root.ready) {
      if (callback) callback(false, root.lastError || "Data directory is not ready")
      return false
    }

    root.writingFinalReview = true
    root.lastError = ""
    root._finalReviewCallback = callback
    finalReviewProcess.command = [
      "sh", "-c",
      'command -v python3 >/dev/null 2>&1 || { echo "python3 was not found" >&2; exit 127; }; exec python3 "$1" --entries-dir "$2" --tags "$3" --final-review',
      "eportfolio-final-review",
      root.prepareEntryScriptPath,
      root.entriesDir,
      root.tagsPath
    ]
    finalReviewProcess.running = true
    return true
  }

  function scheduleStatsRefresh() {
    if (!root.ready) return
    statsRefreshTimer.restart()
  }

  function refreshStats() {
    if (!root.ready) return false
    if (statsProcess.running) {
      root.statsRefreshPending = true
      return false
    }

    root.statsLoading = true
    root.statsError = ""
    statsProcess.command = [
      "sh", "-c",
      'command -v python3 >/dev/null 2>&1 || { echo "python3 was not found" >&2; exit 127; }; exec python3 "$1" --settings "$2" --entries-dir "$3" --media-dir "$4" --tags "$5"',
      "eportfolio-stats",
      root.statsScriptPath,
      root.settingsPath,
      root.entriesDir,
      root.mediaDir,
      root.tagsPath
    ]
    statsProcess.running = true
    return true
  }

  function _arrayFrom(value) {
    if (!value || typeof value.length !== "number" || typeof value === "string") return []
    var out = []
    for (var index = 0; index < value.length; index++) out.push(value[index])
    return out
  }

  function _applyStats(text) {
    var parsed = null
    try {
      parsed = JSON.parse(String(text || ""))
    } catch (error) {
      root.statsError = "Stats output is invalid"
      return
    }
    if (!parsed || typeof parsed !== "object") {
      root.statsError = "Stats output is invalid"
      return
    }

    var pagesAvailable = parsed.pages !== null && parsed.pages !== undefined && !isNaN(Number(parsed.pages))
    var entries = []
    var rawEntries = root._arrayFrom(parsed.entries)
    for (var index = 0; index < rawEntries.length; index++) {
      var rawEntry = rawEntries[index]
      if (!rawEntry || typeof rawEntry !== "object") continue
      var dateKey = typeof rawEntry.date === "string" ? rawEntry.date : ""
      if (!EntryDate.isValidKey(dateKey)) continue
      var attachments = []
      var rawAttachments = root._arrayFrom(rawEntry.attachments)
      for (var attachmentIndex = 0; attachmentIndex < rawAttachments.length; attachmentIndex++) {
        var attachment = rawAttachments[attachmentIndex]
        if (typeof attachment === "string" && attachment !== "") attachments.push(attachment)
      }
      entries.push({
        date: dateKey,
        hasEntry: rawEntry.hasEntry === true,
        attachmentCount: attachments.length,
        attachments: attachments
      })
    }

    root.stats = {
      words: Math.max(0, Math.floor(Number(parsed.words) || 0)),
      pages: pagesAvailable ? Math.max(0, Math.floor(Number(parsed.pages))) : 0,
      lines: Math.max(0, Math.floor(Number(parsed.lines) || 0)),
      media: Math.max(0, Math.floor(Number(parsed.media) || 0)),
      pagesAvailable: pagesAvailable,
      entries: entries
    }
    root.statsReady = true
    root.statsError = ""
  }

  function _finishDelete(ok, message) {
    var callback = root._deleteCallback
    root._deleteCallback = null
    root.deletingPortfolioItem = false
    root.deletingKind = ""
    root.deletingDate = ""
    root.deletingName = ""
    if (!ok) root.lastError = String(message || "The item could not be deleted")
    if (ok) root.refreshStats()
    if (callback) callback(ok, message)
  }

  function _startDelete(kind, dateKey, name, callback) {
    if (root.deletingPortfolioItem) {
      root.lastError = "Another deletion is already running"
      if (callback) callback(false, root.lastError)
      return false
    }
    if (!root.ready) {
      root.lastError = "The portfolio state is not ready"
      if (callback) callback(false, root.lastError)
      return false
    }
    if (!EntryDate.isValidKey(dateKey)) {
      root.lastError = "Invalid entry date"
      if (callback) callback(false, root.lastError)
      return false
    }
    var itemName = String(name || "")
    if (kind === "media") {
      if (itemName === "" || itemName.indexOf("/") !== -1 || itemName === "." || itemName === "..") {
        root.lastError = "Invalid attachment name"
        if (callback) callback(false, root.lastError)
        return false
      }
    } else {
      itemName = ""
    }

    root.deletingPortfolioItem = true
    root.deletingKind = kind
    root.deletingDate = dateKey
    root.deletingName = itemName
    root._deleteCallback = callback
    root.lastError = ""
    deleteProcess.command = [
      "sh", "-c",
      'command -v python3 >/dev/null 2>&1 || { echo "python3 was not found" >&2; exit 127; }; exec python3 "$1" --state-dir "$2" --tags "$3" --kind "$4" --date "$5" "--name=$6"',
      "eportfolio-delete",
      root.deleteScriptPath,
      root.stateDir,
      root.tagsPath,
      kind,
      dateKey,
      itemName
    ]
    deleteProcess.running = true
    return true
  }

  function deleteEntry(dateKey, callback) {
    return root._startDelete("entry", dateKey, "", callback)
  }

  function deleteMedia(dateKey, name, callback) {
    return root._startDelete("media", dateKey, name, callback)
  }

  function checkDependencies() {
    if (root.checkingDependencies) return false
    root.checkingDependencies = true
    checkDependenciesProcess.command = [
      "sh", "-c",
      'if ! command -v python3 >/dev/null 2>&1 || [ ! -f "$1" ]; then printf "python\npython-charset-normalizer\npython-pillow\npython-pypdf\npython-reportlab\n"; exit 0; fi; exec python3 "$1"',
      "eportfolio-dependencies",
      root.checkDependenciesScriptPath
    ]
    checkDependenciesProcess.running = true
    return true
  }

  function installDependencies(callback) {
    if (root.installingDependencies) return false
    if (!root.dependenciesMissing) {
      if (callback) callback(false, "No dependencies are missing")
      return false
    }

    root.installingDependencies = true
    root.lastError = ""
    var scriptPath = root.installDependenciesScriptPath
    var launched = Quickshell.execDetached(["omarchy-launch-terminal", "bash", scriptPath])
    if (launched === false) {
      launched = Quickshell.execDetached(["xdg-terminal-exec", "bash", scriptPath])
    }
    root.installingDependencies = false
    if (launched === false) {
      root.lastError = "No terminal launcher was found"
      if (callback) callback(false, root.lastError)
      return false
    }
    if (callback) callback(true, scriptPath)
    return true
  }

  function importMedia(dateKey, paths, callback) {
    if (root.importingMedia) return false
    if (!EntryDate.isValidKey(dateKey)) {
      if (callback) callback(false, "Invalid date")
      return false
    }
    if (!root.ready) {
      if (callback) callback(false, root.lastError || "Data directory is not ready")
      return false
    }

    var files = []
    var unsupported = []
    var source = paths || []
    for (var index = 0; index < source.length; index++) {
      var path = String(source[index] || "").trim()
      if (path === "") continue
      if (!root._isSupportedMedia(path)) unsupported.push(path)
      else files.push(path)
    }
    if (unsupported.length > 0) {
      if (callback) callback(false, "Unsupported media: " + unsupported.join(", ") + ". Use images or PDFs.")
      return false
    }
    if (files.length === 0) {
      if (callback) callback(false, "No media selected")
      return false
    }

    root.importingMedia = true
    root.lastError = ""
    root._mediaCallback = callback
    root._mediaFiles = files
    root._mediaDateKey = String(dateKey)
    mkdirMediaProcess.command = [
      "sh", "-c",
      'umask 077; if [ -L "$1" ] || [ -L "$2" ] || [ -L "$3" ] || [ -L "$4" ]; then exit 1; fi; mkdir -p -- "$1" "$2" "$3" "$4" || exit 1; if [ -L "$1" ] || [ -L "$2" ] || [ -L "$3" ] || [ -L "$4" ] || [ ! -d "$1" ] || [ ! -d "$2" ] || [ ! -d "$3" ] || [ ! -d "$4" ]; then exit 1; fi; chmod 700 -- "$1" "$2" "$3" "$4"',
      "eportfolio-media-mkdir",
      root.mediaDir + "/" + root._mediaDateKey,
      root.mediaDir,
      root.stateDir,
      root.entriesDir
    ]
    mkdirMediaProcess.running = true
    return true
  }

  function exportPdf(callback) {
    if (root.exporting) return false
    if (!root.ready || !root.settingsReady) {
      if (callback) callback(false, root.lastError || "Settings are not ready")
      return false
    }

    root.exporting = true
    root.lastError = ""
    root._exportCallback = callback
    pythonCheckProcess.command = ["sh", "-c", "command -v python3 >/dev/null 2>&1"]
    pythonCheckProcess.running = true
    return true
  }

  function _finishEntry(ok, message) {
    var callback = root._entryCallback
    root._entryCallback = null
    root.openingEntry = false
    if (!ok) root.lastError = String(message || "The entry could not be opened")
    if (callback) callback(ok, message)
  }

  function _finishAllEntries(ok, message) {
    var callback = root._allEntriesCallback
    root._allEntriesCallback = null
    root.openingAllEntries = false
    if (!ok) root.lastError = String(message || "The combined entries could not be opened")
    if (ok) root._refreshAllEntriesWatcher()
    if (callback) callback(ok, message)
  }

  function _finishSettings(ok, message) {
    var callback = root._settingsCallback
    root._settingsCallback = null
    if (!ok) root.lastError = String(message || "The settings could not be opened")
    if (callback) callback(ok, message)
  }

  function _finishTags(ok, message) {
    var callback = root._tagsCallback
    root._tagsCallback = null
    root.openingTags = false
    if (!ok) root.lastError = String(message || "The tags could not be opened")
    if (callback) callback(ok, message)
  }

  function _finishFinalReview(ok, message) {
    var callback = root._finalReviewCallback
    root._finalReviewCallback = null
    root.writingFinalReview = false
    if (!ok) root.lastError = String(message || "The final review could not be opened")
    if (callback) callback(ok, message)
  }

  function _finishExport(ok, message) {
    var callback = root._exportCallback
    root._exportCallback = null
    root.exporting = false
    if (!ok) root.lastError = String(message || "PDF export failed")
    if (callback) callback(ok, message)
  }

  function _finishMedia(ok, message) {
    var callback = root._mediaCallback
    root._mediaCallback = null
    root.importingMedia = false
    root._mediaFiles = []
    root._mediaDateKey = ""
    if (!ok) root.lastError = String(message || "Media could not be added")
    else root.scheduleStatsRefresh()
    if (callback) callback(ok, message)
  }

  ShellIpc {
    target: "io.github.echograv.eportfolio"

    function open() { root._callIpcHost("open") }
    function close() { root._callIpcHost("close") }
    function show() { root._callIpcHost("open") }
    function hide() { root._callIpcHost("close") }
    function toggle() { root._callIpcHost("toggle") }
  }

  Process {
    id: mkdirProcess
    command: [
      "sh", "-c",
      'umask 077; if [ -L "$1" ] || [ -L "$2" ] || [ -L "$3" ] || [ -L "$4" ] || [ -L "$6" ] || [ -L "$7" ]; then exit 1; fi; mkdir -p -- "$1" "$2" "$3" || exit 1; if [ -L "$1" ] || [ -L "$2" ] || [ -L "$3" ]; then exit 1; fi; chmod 700 -- "$1" "$2" "$3" || exit 1; init_file() { target=$1; default=$2; if [ -e "$target" ] && [ ! -f "$target" ]; then return 1; fi; if [ ! -e "$target" ]; then if [ -f "$default" ]; then cp -f --remove-destination -- "$default" "$target" || return 1; else : > "$target" || return 1; fi; fi; if [ -L "$target" ] || [ ! -f "$target" ]; then return 1; fi; chmod 600 -- "$target"; }; init_file "$4" "$5" || exit 1; init_file "$6" "$7" || exit 1',
      "eportfolio-init",
      root.stateDir,
      root.entriesDir,
      root.mediaDir,
      root.settingsPath,
      root.defaultSettingsPath,
      root.tagsPath,
      root.defaultTagsPath
    ]
    running: true
    onExited: function(exitCode) {
      if (exitCode === 0) {
        stateMigrationProcess.running = true
      } else {
        root.initializing = false
        root.ready = false
        root.lastError = "The portfolio storage is unsafe or could not be created"
      }
    }
  }

  Process {
    id: stateMigrationProcess
    running: false
    command: [
      "sh", "-c",
      'if command -v python3 >/dev/null 2>&1; then python3 "$1" --state-dir "$2" --default-tags "$3"; fi',
      "eportfolio-migrate",
      root.pluginDir + "/scripts/migrate_state.py",
      root.stateDir,
      root.defaultTagsPath
    ]
    onExited: function(exitCode) {
      root.initializing = false
      root.ready = true
      root.lastError = ""
      Qt.callLater(function() {
        settingsFile.reload()
        root.allEntriesWatchPath = root.allEntriesPath
        root.checkDependencies()
        root.scheduleStatsRefresh()
      })
    }
  }

  Process {
    id: checkDependenciesProcess
    running: false
    stdout: StdioCollector {
      id: dependenciesStdout
      waitForEnd: true
    }
    stderr: StdioCollector {
      id: dependenciesStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      root.checkingDependencies = false
      root.dependenciesChecked = true
      if (exitCode !== 0) {
        var errorText = String(dependenciesStderr.text || "").trim()
        root.lastError = errorText || "The dependency check failed"
        root.missingDependencies = [
          "python",
          "python-charset-normalizer",
          "python-pillow",
          "python-pypdf",
          "python-reportlab"
        ]
        return
      }

      var output = String(dependenciesStdout.text || "").trim()
      var packages = []
      if (output !== "") {
        var lines = output.split("\n")
        for (var index = 0; index < lines.length; index++) {
          var packageName = String(lines[index]).trim()
          if (packageName !== "" && packages.indexOf(packageName) === -1) {
            packages.push(packageName)
          }
        }
      }
      root.missingDependencies = packages
      if (packages.length === 0) root.scheduleStatsRefresh()
    }
  }

  Timer {
    interval: 10000
    repeat: true
    running: root.ready && root.dependenciesChecked && root.dependenciesMissing && !root.checkingDependencies
    onTriggered: root.checkDependencies()
  }

  FileView {
    id: settingsFile
    path: root.ready ? root.settingsPath : ""
    watchChanges: true
    atomicWrites: true
    blockWrites: true
    printErrors: false
    onLoaded: root._applySettings(text())
    onLoadFailed: {
      if (!root.ready || root.settingsFallbackApplied) return
      if (root.settingsRecoveryAttempted) {
        root._useFallbackSettings()
        return
      }
      root.settingsRecoveryAttempted = true
      if (!settingsCopyProcess.running) {
        settingsCopyProcess.command = [
          "sh", "-c",
          'umask 077; if [ -L "$1" ]; then exit 1; fi; if [ ! -e "$1" ]; then cp -f --remove-destination -- "$2" "$1" || exit 1; fi; if [ -L "$1" ] || [ ! -f "$1" ]; then exit 1; fi; chmod 600 -- "$1"',
          "eportfolio-settings",
          root.settingsPath,
          root.defaultSettingsPath
        ]
        settingsCopyProcess.running = true
      }
    }
    onFileChanged: reload()
  }

  Process {
    id: settingsCopyProcess
    running: false
    onExited: function(exitCode) {
      if (exitCode === 0) settingsFile.reload()
      else root._useFallbackSettings()
    }
  }

  FileView {
    id: allEntriesFile
    path: root.ready ? root.allEntriesWatchPath : ""
    watchChanges: true
    printErrors: false
    onLoaded: root.scheduleAllEntriesImport()
    onFileChanged: {
      reload()
      root.scheduleAllEntriesImport()
    }
  }

  Timer {
    id: allEntriesImportTimer
    interval: 900
    repeat: false
    onTriggered: root.importAllEntries()
  }

  Timer {
    id: statsRefreshTimer
    interval: 400
    repeat: false
    onTriggered: root.refreshStats()
  }

  Process {
    id: statsProcess
    running: false
    stdout: StdioCollector {
      id: statsStdout
      waitForEnd: true
    }
    stderr: StdioCollector {
      id: statsStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      root.statsLoading = false
      if (exitCode === 0) root._applyStats(String(statsStdout.text || ""))
      else root.statsError = String(statsStderr.text || "").trim() || "Portfolio stats could not be loaded"
      if (root.statsRefreshPending) {
        root.statsRefreshPending = false
        Qt.callLater(root.refreshStats)
      }
    }
  }

  Process {
    id: deleteProcess
    running: false
    stderr: StdioCollector {
      id: deleteStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var errorText = String(deleteStderr.text || "").trim()
        root._finishDelete(false, errorText || "The item could not be deleted")
        return
      }
      root._finishDelete(true, root.deletingKind === "entry" ? "Entry deleted" : "Attachment deleted")
    }
  }

  Process {
    id: touchEntryProcess
    running: false
    stderr: StdioCollector {
      id: entryStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var errorText = String(entryStderr.text || "").trim()
        root._finishEntry(false, errorText || "The Markdown file could not be created or its location is unsafe")
        return
      }

      var launched = root._launchEditor(root._entryPath)
      if (launched === false) {
        root._finishEntry(false, root._editorCommand() + " was not found")
        return
      }
      root._finishEntry(true, root._entryPath)
    }
  }

  Process {
    id: allEntriesOpenProcess
    running: false
    stderr: StdioCollector {
      id: allEntriesOpenStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var errorText = String(allEntriesOpenStderr.text || "").trim()
        root._finishAllEntries(false, errorText || "The combined entries could not be prepared")
        return
      }

      var launched = root._launchEditor(root.allEntriesPath)
      if (launched === false) {
        root._finishAllEntries(false, root._editorCommand() + " was not found")
        return
      }
      root._finishAllEntries(true, root.allEntriesPath)
    }
  }

  Process {
    id: allEntriesImportProcess
    running: false
    stderr: StdioCollector {
      id: allEntriesImportStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.scheduleStatsRefresh()
        return
      }
      var errorText = String(allEntriesImportStderr.text || "").trim()
      if (errorText.indexOf("Another entry sync is already running") !== -1) {
        root.scheduleAllEntriesImport()
        return
      }
      root.lastError = errorText || "Combined entry changes could not be synchronized"
    }
  }

  Process {
    id: settingsCheckProcess
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finishSettings(false, "Settings file is missing: " + root.settingsPath)
        return
      }
      var launched = Quickshell.execDetached(["xdg-open", root.settingsPath])
      if (launched === false) {
        root._finishSettings(false, "The settings could not be opened")
        return
      }
      root._finishSettings(true, root.settingsPath)
    }
  }

  Process {
    id: tagsCheckProcess
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finishTags(false, "Tags file is missing or unsafe: " + root.tagsPath)
        return
      }
      var launched = Quickshell.execDetached(["xdg-open", root.tagsPath])
      if (launched === false) {
        root._finishTags(false, "The tags could not be opened")
        return
      }
      root._finishTags(true, root.tagsPath)
    }
  }

  Process {
    id: finalReviewProcess
    running: false
    stderr: StdioCollector {
      id: finalReviewStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var errorText = String(finalReviewStderr.text || "").trim()
        root._finishFinalReview(false, errorText || "The final review could not be created")
        return
      }

      var launched = root._launchEditor(root.finalReviewPath)
      if (launched === false) {
        root._finishFinalReview(false, root._editorCommand() + " was not found")
        return
      }
      root._finishFinalReview(true, root.finalReviewPath)
    }
  }

  Process {
    id: mkdirMediaProcess
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finishMedia(false, "The media directory could not be created or its location is unsafe")
        return
      }
      copyMediaProcess.command = [
        "sh", "-c",
        'umask 077; target=$1; media=$2; state=$3; shift 3; if [ -L "$target" ] || [ -L "$media" ] || [ -L "$state" ] || [ ! -d "$target" ] || [ ! -d "$media" ] || [ ! -d "$state" ]; then exit 1; fi; for file in "$@"; do destination="$target/${file##*/}"; if [ -L "$destination" ]; then exit 1; fi; if [ -e "$destination" ] && [ ! -f "$destination" ]; then exit 1; fi; done; cp -f --remove-destination -t "$target" -- "$@" || exit 1; for file in "$@"; do destination="$target/${file##*/}"; if [ -L "$destination" ] || [ ! -f "$destination" ]; then exit 1; fi; chmod 600 -- "$destination" || exit 1; done',
        "eportfolio-media-copy",
        root.mediaDir + "/" + root._mediaDateKey,
        root.mediaDir,
        root.stateDir
      ].concat(root._mediaFiles)
      copyMediaProcess.running = true
    }
  }

  Process {
    id: copyMediaProcess
    running: false
    stderr: StdioCollector {
      id: mediaStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var errorText = String(mediaStderr.text || "").trim()
        root._finishMedia(false, errorText || "The media files could not be copied")
        return
      }
      root._finishMedia(true, root._mediaFiles.length + " media file(s) added")
    }
  }

  Process {
    id: pythonCheckProcess
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finishExport(false, "python3 was not found")
        return
      }
      exportProcess.command = [
        "python3",
        root.exportScriptPath,
        "--settings", root.settingsPath,
        "--entries-dir", root.entriesDir,
        "--media-dir", root.mediaDir,
        "--tags", root.tagsPath,
        "--template", root.templatePath
      ]
      exportProcess.running = true
    }
  }

  Process {
    id: exportProcess
    running: false
    stdout: StdioCollector {
      id: exportStdout
      waitForEnd: true
    }
    stderr: StdioCollector {
      id: exportStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      var output = String(exportStdout.text || "").trim()
      var errorOutput = String(exportStderr.text || "").trim()
      if (exitCode === 0 && output !== "") {
        var lines = output.split("\n")
        root._finishExport(true, String(lines[lines.length - 1]).trim())
        return
      }
      root._finishExport(false, errorOutput || output || ("PDF export failed (Exit " + exitCode + ")"))
    }
  }
}
