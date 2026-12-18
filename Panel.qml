import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "model/EntryDate.js" as EntryDate

Panel {
  id: root
  moduleName: "io.github.echograv.eportfolio"
  ipcTarget: "io.github.echograv.eportfolio"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var service: null

  property string dayText: ""
  property string monthText: ""
  property string yearText: ""
  property string statusText: ""
  property bool statusIsError: false
  property bool busy: false
  property int textFocusCount: 0
  property bool alive: true
  property string activeTab: "new"
  property string mediaDateKey: ""
  property bool mediaPickerOpen: false
  property bool mediaRulePending: false
  property var mediaKnownToplevels: []
  property int mediaFloatAttempts: 0
  property int mediaFloatSettled: 0
  property string mediaReturnTab: "new"
  property string mediaReturnDay: ""
  property string mediaReturnMonth: ""
  property string mediaReturnYear: ""
  property bool deleteConfirmOpen: false
  property string pendingDeleteKind: ""
  property string pendingDeleteDate: ""
  property string pendingDeleteName: ""
  property string exportName: ""
  property string exportSchool: ""
  property string exportYear: ""
  property string exportClass: ""
  property string exportSubject: ""
  property string exportFont: "IBM Plex Mono"
  property int exportFontSize: 100
  property string editor: "omawrite"
  readonly property string selectedEditor: root._normalizeEditor(root.editor)
  property string exportDestination: "~/Documents/"
  property string exportFilename: "ePortfolio-{date}.pdf"
  property bool settingsFieldsLoaded: false

  readonly property color contentForeground: root.barForeground
  readonly property color secondaryForeground: Qt.darker(contentForeground, 1.35)
  readonly property color tertiaryForeground: Qt.darker(contentForeground, 1.45)
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property int panelWidth: Style.space(430)
  readonly property int maxPanelHeight: Style.space(root.activeTab === "export" || root.activeTab === "overview" ? 1100 : 560)
  readonly property bool serviceReady: root.service && root.service.ready === true
  readonly property bool settingsReady: root.service && root.service.settingsReady === true
  readonly property bool exporting: root.service && root.service.exporting === true
  readonly property bool addingMedia: root.service && root.service.importingMedia === true
  readonly property bool openingTags: root.service && root.service.openingTags === true
  readonly property bool openingAllEntries: root.service && root.service.openingAllEntries === true
  readonly property bool writingFinalReview: root.service && root.service.writingFinalReview === true
  readonly property bool dependenciesMissing: root.service && root.service.dependenciesMissing === true
  readonly property var missingDependencies: root.service ? (root.service.missingDependencies || []) : []
  readonly property var stats: root.service && root.service.stats ? root.service.stats : ({})
  readonly property bool statsReady: root.service && root.service.statsReady === true
  readonly property bool deletingPortfolioItem: root.service && root.service.deletingPortfolioItem === true
  readonly property var portfolioEntries: root._arrayFrom(root.stats.entries)
  readonly property string deleteConfirmMessage: {
    if (root.pendingDeleteKind === "entry") {
      return "Delete entry " + EntryDate.formatKey(root.pendingDeleteDate) + "? Attachments are kept."
    }
    if (root.pendingDeleteKind === "media") {
      return "Delete attachment " + root.pendingDeleteName + " from " + EntryDate.formatKey(root.pendingDeleteDate) + "?"
    }
    return ""
  }

  function _arrayFrom(value) {
    if (!value || typeof value.length !== "number" || typeof value === "string") return []
    var out = []
    for (var index = 0; index < value.length; index++) out.push(value[index])
    return out
  }

  function _normalizeEditor(value) {
    var token = String(value || "").trim()
    if (token === "" || /[\u0000-\u001f\u007f]/.test(token)) return "omawrite"
    var lower = token.toLowerCase()
    if (lower === "omawrite" || lower === "typora" || lower === "nvim") return lower
    if (lower === "neovim") return "nvim"
    return token
  }

  function _statValue(value, available) {
    if (!available) return "—"
    var number = Number(value)
    if (isNaN(number)) return "—"
    return String(Math.max(0, Math.round(number)))
  }

  function _resetDeleteConfirm() {
    root.deleteConfirmOpen = false
    root.pendingDeleteKind = ""
    root.pendingDeleteDate = ""
    root.pendingDeleteName = ""
  }

  function requestDeleteEntry(dateKey) {
    if (root.busy || root.deletingPortfolioItem || !root.serviceReady) return
    if (!EntryDate.isValidKey(dateKey)) return
    root.pendingDeleteKind = "entry"
    root.pendingDeleteDate = String(dateKey)
    root.pendingDeleteName = ""
    root.deleteConfirmOpen = true
  }

  function requestDeleteMedia(dateKey, name) {
    if (root.busy || root.deletingPortfolioItem || !root.serviceReady) return
    if (!EntryDate.isValidKey(dateKey)) return
    var value = String(name || "")
    if (value === "") return
    root.pendingDeleteKind = "media"
    root.pendingDeleteDate = String(dateKey)
    root.pendingDeleteName = value
    root.deleteConfirmOpen = true
  }

  function cancelDelete() {
    root._resetDeleteConfirm()
    if (root.opened) keyCatcher.forceActiveFocus()
  }

  function confirmDelete() {
    if (!root.deleteConfirmOpen) return
    var kind = root.pendingDeleteKind
    var dateKey = root.pendingDeleteDate
    var name = root.pendingDeleteName
    root._resetDeleteConfirm()
    if (!root.service || !root.serviceReady) {
      root._setStatus("Service is not ready.", true)
      return
    }
    if (kind === "entry" && typeof root.service.deleteEntry !== "function") {
      root._setStatus("Deleting entries is not available.", true)
      return
    }
    if (kind === "media" && typeof root.service.deleteMedia !== "function") {
      root._setStatus("Deleting attachments is not available.", true)
      return
    }

    root._clearStatus()
    root._setStatus("Deleting ...", false)
    var callback = function(ok, message) {
      if (!root.alive) return
      root._setStatus(String(message || (ok ? "Deleted." : "The item could not be deleted.")), !ok)
    }
    var started = kind === "entry"
      ? root.service.deleteEntry(dateKey, callback)
      : root.service.deleteMedia(dateKey, name, callback)
    if (!started && root.statusText === "Deleting ...") {
      root._setStatus(String(root.service.lastError || "The item could not be deleted."), true)
    }
  }

  function noteTextFocus(active) {
    root.textFocusCount = Math.max(0, root.textFocusCount + (active ? 1 : -1))
  }

  function _resetDate() {
    var parts = EntryDate.todayParts()
    root.dayText = parts.day
    root.monthText = parts.month
    root.yearText = parts.year
  }

  function _setStatus(message, isError) {
    root.statusText = String(message || "")
    root.statusIsError = isError === true
  }

  function _clearStatus() {
    root._setStatus("", false)
  }

  function _showLaunchError(message, fallback) {
    if (!root.alive) return
    root._setStatus(String(message || fallback || "The window could not be opened."), true)
    if (!root.opened) root.controller.show()
  }

  function _fileUrlToPath(url) {
    var value = String(url || "")
    if (value.indexOf("file://") === 0) value = value.substring(7)
    try {
      value = decodeURIComponent(value)
    } catch (error) {
      // Keep the raw path if decoding fails.
    }
    return value
  }

  function _syncSettingsFields(force) {
    if (!root.service || !root.service.settingsReady) return
    if (!force && root.activeTab === "export" && root.textFocusCount > 0) return
    var settings = root.service.settings || {}
    var cover = settings.cover || {}
    root.exportName = String(cover.name || "")
    root.exportSchool = String(cover.school || "")
    root.exportYear = String(cover.year || "")
    root.exportClass = String(cover.class || "")
    root.exportSubject = String(cover.subject || "")
    root.exportFont = String(settings.entryFont || "IBM Plex Mono")
    var fontSize = Number(settings.entryFontSize)
    root.exportFontSize = fontSize === 90 || fontSize === 100 || fontSize === 110 ? fontSize : 100
    root.editor = root._normalizeEditor(settings.editor)
    root.exportDestination = String(settings.destination || "~/Documents/")
    root.exportFilename = String(settings.filename || "ePortfolio-{date}.pdf")
    root.settingsFieldsLoaded = true
  }

  function _setExportField(field, text) {
    if (field === "name") root.exportName = String(text || "")
    else if (field === "school") root.exportSchool = String(text || "")
    else if (field === "year") root.exportYear = String(text || "")
    else if (field === "class") root.exportClass = String(text || "")
    else if (field === "subject") root.exportSubject = String(text || "")
    else if (field === "editor") root.editor = String(text || "")
    else if (field === "destination") root.exportDestination = String(text || "")
    else if (field === "filename") root.exportFilename = String(text || "")
  }

  function saveExportFields() {
    if (!root.service || !root.settingsReady || !root.settingsFieldsLoaded) return
    root.service.saveSettings({
      cover: {
        name: root.exportName,
        school: root.exportSchool,
        year: root.exportYear,
        class: root.exportClass,
        subject: root.exportSubject
      },
      entryFont: root.exportFont,
      entryFontSize: root.exportFontSize,
      editor: root.editor,
      destination: root.exportDestination,
      filename: root.exportFilename
    })
  }

  function setExportFont(font) {
    var value = String(font || "")
    if (value !== "Outfit" && value !== "Barlow Condensed" && value !== "IBM Plex Mono") {
      value = "IBM Plex Mono"
    }
    if (root.exportFont === value) return
    root.exportFont = value
    root.saveExportFields()
  }

  function setExportFontSize(size) {
    var value = Number(size)
    if (value !== 90 && value !== 100 && value !== 110) value = 100
    if (root.exportFontSize === value) return
    root.exportFontSize = value
    root.saveExportFields()
  }

  function setEditor(editor) {
    var value = root._normalizeEditor(editor)
    if (root.opened) keyCatcher.forceActiveFocus()
    if (root.editor === value) return
    root.editor = value
    root.saveExportFields()
  }

  function _commitExportField(field, text) {
    root._setExportField(field, text)
    if (field === "editor") root.editor = root._normalizeEditor(root.editor)
    root.saveExportFields()
  }

  function open() {
    root._resetDate()
    root._clearStatus()
    root._resetDeleteConfirm()
    root.busy = false
    root.textFocusCount = 0
    root.activeTab = "new"
    root.settingsFieldsLoaded = false
    root._syncSettingsFields(true)
    if (root.service && root.service.scheduleStatsRefresh) root.service.scheduleStatsRefresh()
    root.controller.show()
  }

  function close() {
    root.saveExportFields()
    root._resetDeleteConfirm()
    root.textFocusCount = 0
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function setTab(tab) {
    var next = String(tab || "new")
    if (next === root.activeTab) return
    root.activeTab = next
    root._clearStatus()
    if (next === "new" && root.opened) keyCatcher.forceActiveFocus()
    if (next === "export") root._syncSettingsFields(true)
    if (next === "overview" && root.service && root.service.scheduleStatsRefresh) {
      root.service.scheduleStatsRefresh()
    }
  }

  function submitEntry() {
    if (root.busy) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }
    if (!root.serviceReady) {
      root._setStatus("Service is not ready.", true)
      return
    }

    var key = EntryDate.dateKey(root.dayText, root.monthText, root.yearText)
    if (key === "") {
      root._setStatus("Enter a valid date.", true)
      return
    }

    root.busy = true
    root._setStatus("Opening entry ...", false)
    root.close()
    var started = root.service.openEntry(key, function(ok, message) {
      if (!root.alive) return
      root.busy = false
      if (!ok) root._showLaunchError(message, "The entry could not be opened.")
    })
    if (!started && root.busy) {
      root.busy = false
      root._showLaunchError("", "The entry could not be opened.")
    }
  }

  function openAllEntries() {
    if (root.busy || root.openingAllEntries) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }

    root.busy = true
    root._setStatus("Opening all entries ...", false)
    root.close()
    var started = root.service.openAllEntries(function(ok, message) {
      if (!root.alive) return
      root.busy = false
      if (!ok) root._showLaunchError(message, "The combined entries could not be opened.")
    })
    if (!started) {
      root.busy = false
      root._showLaunchError("", "The combined entries could not be opened.")
    }
  }

  function openEntriesFolder() {
    if (root.busy) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }

    root.busy = true
    root._setStatus("Opening entries folder ...", false)
    root.close()
    var started = root.service.openEntriesFolder(function(ok, message) {
      if (!root.alive) return
      root.busy = false
      if (!ok) root._showLaunchError(message, "The entries folder could not be opened.")
    })
    if (!started) {
      root.busy = false
      root._showLaunchError(root.service.lastError || "", "The entries folder could not be opened.")
    }
  }

  function _rememberPanelState() {
    root.mediaReturnTab = root.activeTab
    root.mediaReturnDay = root.dayText
    root.mediaReturnMonth = root.monthText
    root.mediaReturnYear = root.yearText
  }

  function _restorePanelState() {
    root.activeTab = root.mediaReturnTab || "new"
    root.dayText = root.mediaReturnDay
    root.monthText = root.mediaReturnMonth
    root.yearText = root.mediaReturnYear
    root.textFocusCount = 0
    root.controller.show()
  }

  function _toplevelAddresses() {
    var addresses = []
    var windows = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var index = 0; index < windows.length; index++) {
      var address = String(windows[index].address || "")
      if (address !== "") addresses.push(address)
    }
    return addresses
  }

  function _windowSelector(address) {
    var value = String(address || "")
    if (value === "") return ""
    return value.indexOf("0x") === 0 ? "address:" + value : "address:0x" + value
  }

  function _mediaRuleExpression() {
    return 'hl.window_rule({ name = "eportfolio-media-picker", match = { title = "Add media" }, float = true, center = true, size = { 875, 600 } }); ' +
      'hl.window_rule({ name = "eportfolio-portal-picker", match = { class = "xdg-desktop-portal.*" }, float = true, center = true, size = { 875, 600 } })'
  }

  function _openMediaPicker() {
    if (!root.alive || !root.mediaPickerOpen || !root.mediaRulePending) return
    root.mediaRulePending = false
    mediaRuleTimer.stop()
    mediaDialog.open()
    mediaFloatTimer.restart()
  }

  function _installMediaWindowRule() {
    if (!Hyprland.usingLua) {
      root._openMediaPicker()
      return
    }
    mediaRuleTimer.restart()
    mediaRuleProcess.command = ["hyprctl", "eval", root._mediaRuleExpression()]
    mediaRuleProcess.running = true
  }

  function _floatMediaDialog() {
    if (!root.mediaPickerOpen) return false
    var windows = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var index = 0; index < windows.length; index++) {
      var client = windows[index]
      var address = String(client.address || "")
      if (address === "") continue
      var ipc = client.lastIpcObject || {}
      var title = String(client.title || ipc.title || "")
      var className = String(ipc.class || "").toLowerCase()
      var known = root.mediaKnownToplevels.indexOf(address) >= 0
      var portalWindow = className.indexOf("xdg-desktop-portal") >= 0 || className.indexOf("nautilus") >= 0
      if (title.indexOf("Add media") < 0 && (known || !portalWindow)) continue
      var target = root._windowSelector(address)
      if (target === "") continue
      if (Hyprland.usingLua) {
        Hyprland.dispatch('hl.dsp.window.float({ action = "on", window = "' + target + '" })')
        Hyprland.dispatch('hl.dsp.window.resize({ x = 875, y = 600, relative = false, window = "' + target + '" })')
        Hyprland.dispatch('hl.dsp.window.center({ window = "' + target + '" })')
      } else {
        Hyprland.dispatch("setfloating " + target)
        Hyprland.dispatch("resizeactive exact 875 600")
        Hyprland.dispatch("centerwindow")
      }
      return true
    }
    return false
  }

  function _handleMediaRejected() {
    mediaFloatTimer.stop()
    mediaRuleTimer.stop()
    root.mediaRulePending = false
    root.mediaPickerOpen = false
    root._restorePanelState()
    root._clearStatus()
  }

  function addMedia() {
    if (root.busy || root.addingMedia || root.mediaPickerOpen) return
    if (!root.serviceReady) {
      root._setStatus("Service is not available.", true)
      return
    }

    var key = EntryDate.dateKey(root.dayText, root.monthText, root.yearText)
    if (key === "") {
      root._setStatus("Enter a valid date.", true)
      return
    }

    root._rememberPanelState()
    root.mediaDateKey = key
    root._clearStatus()
    root.mediaKnownToplevels = root._toplevelAddresses()
    root.mediaFloatAttempts = 0
    root.mediaFloatSettled = 0
    root.mediaPickerOpen = true
    root.mediaRulePending = true
    root.close()
    Qt.callLater(function() {
      if (root.alive && root.mediaPickerOpen) root._installMediaWindowRule()
    })
  }

  function _handleMediaAccepted() {
    mediaFloatTimer.stop()
    mediaRuleTimer.stop()
    root.mediaRulePending = false
    root.mediaPickerOpen = false
    root._restorePanelState()
    var selected = mediaDialog.selectedFiles || []
    var paths = []
    for (var index = 0; index < selected.length; index++) {
      var path = root._fileUrlToPath(selected[index])
      if (path !== "") paths.push(path)
    }
    if (paths.length === 0) {
      root._setStatus("No media selected.", true)
      return
    }

    root._setStatus("Adding media ...", false)
    var started = root.service.importMedia(root.mediaDateKey, paths, function(ok, message) {
      if (!root.alive) return
      root._setStatus(String(message || (ok ? "Media added." : "Media could not be added.")), !ok)
    })
    if (!started && root.statusText === "Adding media ...") {
      root._setStatus("Media could not be added.", true)
    }
  }

  function openSettings() {
    if (root.busy) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }

    root.busy = true
    root._setStatus("Opening settings ...", false)
    root.close()
    var started = root.service.openSettings(function(ok, message) {
      if (!root.alive) return
      root.busy = false
      if (!ok) root._showLaunchError(message, "The settings could not be opened.")
    })
    if (!started) {
      root.busy = false
      root._showLaunchError("", "The settings could not be opened.")
    }
  }

  function openTags() {
    if (root.busy || root.openingTags) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }

    root.busy = true
    root._setStatus("Opening tags ...", false)
    root.close()
    var started = root.service.openTags(function(ok, message) {
      if (!root.alive) return
      root.busy = false
      if (!ok) root._showLaunchError(message, "The tags could not be opened.")
    })
    if (!started) {
      root.busy = false
      root._showLaunchError("", "The tags could not be opened.")
    }
  }

  function installDependencies() {
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }
    if (!root.dependenciesMissing) return

    var started = root.service.installDependencies(function(ok, message) {
      if (!root.alive) return
      if (ok) {
        root.close()
        return
      }
      root._setStatus(String(message || "The dependency installation could not be started."), true)
    })
    if (!started && root.statusText === "") {
      root._setStatus("The dependency installation could not be started.", true)
    }
  }

  function writeFinalReview() {
    if (root.writingFinalReview || root.exporting || root.addingMedia) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }

    root._setStatus("Opening final review ...", false)
    root.close()
    var started = root.service.writeFinalReview(function(ok, message) {
      if (!root.alive) return
      if (!ok) root._showLaunchError(message, "The final review could not be opened.")
    })
    if (!started) root._showLaunchError("", "The final review could not be started.")
  }

  function exportPdf() {
    if (root.exporting || root.addingMedia || root.writingFinalReview) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }
    if (!root.settingsReady) {
      root._setStatus("Settings are not ready.", true)
      return
    }

    root.saveExportFields()
    root._clearStatus()
    var started = root.service.exportPdf(function(ok, message) {
      if (!root.alive) return
      if (ok) {
        root._setStatus("PDF saved: " + String(message || ""), false)
        return
      }
      root._setStatus(String(message || "PDF export failed."), true)
    })
    if (!started) root._setStatus("PDF export could not be started.", true)
  }

  onServiceChanged: {
    root._clearStatus()
    if (root.service && root.service.settingsReady) root._syncSettingsFields(false)
  }

  Connections {
    target: root.service
    function onSettingsReadyChanged() {
      if (root.service && root.service.settingsReady) root._syncSettingsFields(false)
    }
  }

  Component.onDestruction: root.alive = false

  Process {
    id: mediaRuleProcess
    running: false
    onExited: root._openMediaPicker()
  }

  Timer {
    id: mediaRuleTimer
    interval: 300
    onTriggered: root._openMediaPicker()
  }

  Timer {
    id: mediaFloatTimer
    interval: 100
    repeat: true
    onTriggered: {
      if (!root.mediaPickerOpen) {
        stop()
        return
      }
      root.mediaFloatAttempts += 1
      if (root._floatMediaDialog()) {
        if (!root.opened) {
          root.mediaFloatSettled += 1
          if (root.mediaFloatSettled >= 2) stop()
        }
        return
      }
      if (root.mediaFloatAttempts >= 50) stop()
    }
  }

  FileDialog {
    id: mediaDialog
    title: "Add media"
    fileMode: FileDialog.OpenFiles
    nameFilters: [
      "Images and PDFs (*.png *.jpg *.jpeg *.jpe *.webp *.gif *.bmp *.tif *.tiff *.pdf)"
    ]
    onAccepted: root._handleMediaAccepted()
    onRejected: root._handleMediaRejected()
  }

  component FormField: Rectangle {
    id: field
    property string value: ""
    property string placeholder: ""
    property int maxLength: 0
    property bool readOnly: false
    signal edited(string text)
    signal committed(string text)
    signal accepted()
    signal shiftAccepted()

    function focusInput() {
      if (!field.readOnly) input.forceActiveFocus()
    }

    onValueChanged: {
      if (!input) return
      if (!input.activeFocus && input.text !== field.value) input.text = field.value
    }

    implicitHeight: Style.space(34)
    color: Qt.alpha(root.contentForeground, 0.05)
    radius: Style.cornerRadius
    border.width: 1
    border.color: input.activeFocus
      ? Qt.alpha(root.contentForeground, 0.32)
      : Qt.alpha(root.contentForeground, 0.08)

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
      Keys.onReturnPressed: function(event) {
        if (event.modifiers & Qt.ShiftModifier) field.shiftAccepted()
        else field.accepted()
        input.focus = false
      }
      Keys.onEnterPressed: function(event) {
        if (event.modifiers & Qt.ShiftModifier) field.shiftAccepted()
        else field.accepted()
        input.focus = false
      }
      onActiveFocusChanged: {
        root.noteTextFocus(activeFocus)
        if (!activeFocus && !field.readOnly) field.committed(input.text)
        if (activeFocus) Qt.callLater(function() {
          if (input.activeFocus) input.selectAll()
        })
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
  }

  component ActionButton: Rectangle {
    id: button
    property string label: ""
    property string iconText: ""
    property bool primary: false
    property bool busy: false
    signal clicked()

    implicitHeight: Style.space(34)
    radius: Style.cornerRadius
    color: !button.enabled
      ? Qt.alpha(root.contentForeground, 0.04)
      : button.primary
        ? Qt.alpha(Commons.Color.accent, Style.selectedFillAlpha)
        : Qt.alpha(root.contentForeground, 0.07)
    border.width: button.primary ? 0 : 1
    border.color: Qt.alpha(root.contentForeground, 0.16)

    RowLayout {
      anchors.centerIn: parent
      spacing: Style.space(6)

      Text {
        visible: button.iconText !== "" && !button.busy
        Layout.alignment: Qt.AlignVCenter
        text: button.iconText
        color: !button.enabled
          ? root.tertiaryForeground
          : button.primary ? Commons.Color.accent : root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        Layout.alignment: Qt.AlignVCenter
        text: button.label
        color: !button.enabled
          ? root.tertiaryForeground
          : button.primary ? Commons.Color.accent : root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: button.primary
      }

      Row {
        visible: button.busy
        Layout.alignment: Qt.AlignVCenter
        spacing: Style.space(2)

        Repeater {
          model: 3

          Rectangle {
            id: dot
            property int dotIndex: index
            width: Style.space(4)
            height: width
            radius: width / 2
            color: !button.enabled
              ? root.tertiaryForeground
              : button.primary ? Commons.Color.accent : root.contentForeground
            opacity: 0.25

            SequentialAnimation on opacity {
              loops: Animation.Infinite
              running: button.busy
              PauseAnimation { duration: dot.dotIndex * 140 }
              NumberAnimation { to: 1.0; duration: 220 }
              NumberAnimation { to: 0.25; duration: 420 }
              PauseAnimation { duration: (2 - dot.dotIndex) * 140 }
            }
          }
        }
      }
    }

    MouseArea {
      anchors.fill: parent
      enabled: button.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: button.clicked()
    }
  }

  component TabButton: Rectangle {
    id: tab
    property string label: ""
    property bool active: false
    signal clicked()

    implicitHeight: Style.space(32)
    radius: Style.cornerRadius
    color: tab.active
      ? Qt.alpha(Commons.Color.accent, Style.selectedFillAlpha)
      : Qt.alpha(root.contentForeground, 0.04)
    border.width: 1
    border.color: tab.active
      ? Qt.alpha(Commons.Color.accent, 0.42)
      : Qt.alpha(root.contentForeground, 0.10)

    Text {
      anchors.centerIn: parent
      text: tab.label
      color: tab.active ? Commons.Color.accent : root.secondaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: tab.active
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: tab.clicked()
    }
  }

  component StatItem: ColumnLayout {
    id: item
    property string label: ""
    property string value: "—"
    spacing: Style.space(1)

    Text {
      Layout.alignment: Qt.AlignHCenter
      text: item.value
      color: root.contentForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.body
      font.bold: true
    }

    Text {
      Layout.alignment: Qt.AlignHCenter
      text: item.label
      color: root.tertiaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component EntryCard: Rectangle {
    id: card
    property var entryData: ({})
    readonly property string dateKey: String(card.entryData && card.entryData.date ? card.entryData.date : "")
    readonly property bool hasEntry: card.entryData && card.entryData.hasEntry === true
    readonly property var attachments: root._arrayFrom(card.entryData ? card.entryData.attachments : null)
    readonly property int attachmentCount: card.attachments.length

    width: parent ? parent.width : 0
    height: entryCardCol.implicitHeight + Style.space(20)
    radius: Style.cornerRadius
    color: Qt.alpha(root.contentForeground, 0.03)
    border.width: 1
    border.color: Qt.alpha(root.contentForeground, 0.09)

    ColumnLayout {
      id: entryCardCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(5)

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(6)

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(1)

          Text {
            Layout.fillWidth: true
            text: EntryDate.formatKey(card.dateKey) || card.dateKey
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            Layout.fillWidth: true
            text: (card.hasEntry ? "" : "No entry · ") + (card.attachmentCount === 1 ? "1 attachment" : card.attachmentCount + " attachments")
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        PanelActionButton {
          visible: card.hasEntry
          enabled: root.serviceReady && !root.deletingPortfolioItem
          Layout.alignment: Qt.AlignVCenter
          iconText: "\uF00D"
          tooltipText: "Delete entry " + (EntryDate.formatKey(card.dateKey) || card.dateKey)
          size: Style.space(26)
          foreground: root.secondaryForeground
          hoverColor: Commons.Color.urgent
          fontFamily: root.contentFontFamily
          onClicked: root.requestDeleteEntry(card.dateKey)
        }
      }

      Repeater {
        model: card.attachments

        delegate: RowLayout {
          required property string modelData
          Layout.fillWidth: true
          spacing: Style.space(6)

          Text {
            text: "\uF0C6"
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            Layout.fillWidth: true
            text: modelData
            color: root.secondaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideMiddle
          }

          PanelActionButton {
            enabled: root.serviceReady && !root.deletingPortfolioItem
            Layout.alignment: Qt.AlignVCenter
            iconText: "\uF00D"
            tooltipText: "Delete attachment " + modelData
            size: Style.space(24)
            foreground: root.secondaryForeground
            hoverColor: Commons.Color.urgent
            fontFamily: root.contentFontFamily
            onClicked: root.requestDeleteMedia(card.dateKey, modelData)
          }
        }
      }
    }
  }

  component LabeledField: ColumnLayout {
    id: field
    property string label: ""
    property string fieldName: ""
    property string value: ""
    property string placeholder: ""
    spacing: Style.space(4)

    Text {
      text: field.label
      color: root.secondaryForeground
      font.family: root.contentFontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    FormField {
      Layout.fillWidth: true
      value: field.value
      placeholder: field.placeholder
      onEdited: function(text) { root._setExportField(field.fieldName, text) }
      onCommitted: function(text) { root._commitExportField(field.fieldName, text) }
    }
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
      blocked: root.textFocusCount > 0 || root.deleteConfirmOpen
      onCloseRequested: root.close()
      onTabRequested: function(direction) {
        if (root.activeTab !== "new" || root.textFocusCount > 0 || root.busy || root.deleteConfirmOpen) return
        if (direction > 0) dayField.focusInput()
        else yearField.focusInput()
      }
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
              text: "ePortfolio"
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              Layout.fillWidth: true
              text: "New entry, media and PDF export"
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          PanelActionButton {
            Layout.alignment: Qt.AlignVCenter
            iconText: "\uF0C9"
            tooltipText: "Edit all entries"
            size: Style.space(28)
            foreground: root.contentForeground
            fontFamily: root.contentFontFamily
            onClicked: root.openAllEntries()
          }

          PanelActionButton {
            Layout.alignment: Qt.AlignVCenter
            iconText: "\uF02B"
            tooltipText: "Edit tags"
            size: Style.space(28)
            foreground: root.contentForeground
            fontFamily: root.contentFontFamily
            onClicked: root.openTags()
          }

          PanelActionButton {
            Layout.alignment: Qt.AlignVCenter
            iconText: "\uF013"
            tooltipText: "Settings"
            size: Style.space(28)
            foreground: root.contentForeground
            fontFamily: root.contentFontFamily
            onClicked: root.openSettings()
          }

          PanelActionButton {
            Layout.alignment: Qt.AlignVCenter
            iconText: "\uF07C"
            tooltipText: "Open entries folder"
            size: Style.space(28)
            foreground: root.contentForeground
            fontFamily: root.contentFontFamily
            onClicked: root.openEntriesFolder()
          }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: Qt.alpha(root.contentForeground, 0.10)
        }

        RowLayout {
          width: parent.width
          spacing: Style.space(4)

          TabButton {
            Layout.fillWidth: true
            label: "New / Add"
            active: root.activeTab === "new"
            onClicked: root.setTab("new")
          }

          TabButton {
            Layout.fillWidth: true
            label: "Overview"
            active: root.activeTab === "overview"
            onClicked: root.setTab("overview")
          }

          TabButton {
            Layout.fillWidth: true
            label: "Export"
            active: root.activeTab === "export"
            onClicked: root.setTab("export")
          }
        }

        Rectangle {
          width: parent.width
          height: dependencyCol.implicitHeight + Style.space(20)
          visible: root.dependenciesMissing
          radius: Style.space(6)
          color: Qt.alpha(Commons.Color.urgent, 0.12)
          border.width: 1
          border.color: Qt.alpha(Commons.Color.urgent, 0.35)

          ColumnLayout {
            id: dependencyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(6)

            Text {
              Layout.fillWidth: true
              text: "Missing dependencies detected."
              color: Commons.Color.urgent
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              wrapMode: Text.Wrap
            }

            Text {
              Layout.fillWidth: true
              text: "Missing packages: " + root.missingDependencies.join(", ")
              color: root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }

            Text {
              Layout.fillWidth: true
              text: "The installation opens a terminal, shows the exact command and pacman output, and asks for your password through Omarchy."
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }

            ActionButton {
              Layout.fillWidth: true
              iconText: "\uF019"
              label: "Install dependencies"
              primary: true
              onClicked: root.installDependencies()
            }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(12)
          visible: root.activeTab === "new"

          Text {
            width: parent.width
            text: "New entry"
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Text {
            width: parent.width
            text: "Choose a date. Create/Change the Markdown entry in omawrite, or add media for that date."
            color: root.secondaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            ColumnLayout {
              Layout.fillWidth: true
              Layout.minimumWidth: Style.space(64)
              spacing: Style.space(4)

              Text {
                text: "Day"
                color: root.secondaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              FormField {
                id: dayField
                Layout.fillWidth: true
                value: root.dayText
                placeholder: "DD"
                maxLength: 2
                readOnly: root.busy
                onEdited: function(text) {
                  root.dayText = text
                  root._clearStatus()
                }
                onAccepted: root.submitEntry()
                onShiftAccepted: root.addMedia()
              }
            }

            ColumnLayout {
              Layout.fillWidth: true
              Layout.minimumWidth: Style.space(64)
              spacing: Style.space(4)

              Text {
                text: "Month"
                color: root.secondaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              FormField {
                Layout.fillWidth: true
                value: root.monthText
                placeholder: "MM"
                maxLength: 2
                readOnly: root.busy
                onEdited: function(text) {
                  root.monthText = text
                  root._clearStatus()
                }
                onAccepted: root.submitEntry()
                onShiftAccepted: root.addMedia()
              }
            }

            ColumnLayout {
              Layout.fillWidth: true
              Layout.minimumWidth: Style.space(92)
              spacing: Style.space(4)

              Text {
                text: "Year"
                color: root.secondaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              FormField {
                id: yearField
                Layout.fillWidth: true
                value: root.yearText
                placeholder: "YYYY"
                maxLength: 4
                readOnly: root.busy
                onEdited: function(text) {
                  root.yearText = text
                  root._clearStatus()
                }
                onAccepted: root.submitEntry()
                onShiftAccepted: root.addMedia()
              }
            }
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            ActionButton {
              Layout.fillWidth: true
              iconText: "\uF03E"
              label: root.addingMedia ? "Adding ..." : "Add media"
              enabled: !root.busy && !root.addingMedia && root.serviceReady
              onClicked: root.addMedia()
            }

            ActionButton {
              Layout.fillWidth: true
              iconText: "\uF067"
              label: root.busy ? "Please wait ..." : "Create & open"
              primary: true
              enabled: !root.busy && root.serviceReady
              onClicked: root.submitEntry()
            }
          }

          Text {
            width: parent.width
            text: "Entries: ~/.local/state/eportfolio/entries/YYYY-MM-DD.md · All: entries/all-entries.md"
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideMiddle
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(10)
          visible: root.activeTab === "export"

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              text: "Export"
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }

            ActionButton {
              Layout.alignment: Qt.AlignVCenter
              Layout.preferredWidth: Style.space(184)
              iconText: "\uF044"
              label: root.writingFinalReview ? "Opening ..." : "Write Final Review"
              enabled: !root.writingFinalReview && root.serviceReady
              onClicked: root.writeFinalReview()
            }
          }

          Text {
            width: parent.width
            text: "Cover details and output file. Values are saved automatically."
            color: root.secondaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          LabeledField {
            width: parent.width
            label: "Name"
            fieldName: "name"
            value: root.exportName
            placeholder: "Max Mustermann"
          }

          LabeledField {
            width: parent.width
            label: "School"
            fieldName: "school"
            value: root.exportSchool
            placeholder: "School"
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            LabeledField {
              Layout.fillWidth: true
              label: "Year"
              fieldName: "year"
              value: root.exportYear
              placeholder: "2026"
            }

            LabeledField {
              Layout.fillWidth: true
              label: "Class"
              fieldName: "class"
              value: root.exportClass
              placeholder: "BG12"
            }
          }

          LabeledField {
            width: parent.width
            label: "Subject"
            fieldName: "subject"
            value: root.exportSubject
            placeholder: "Biology"
          }

          ColumnLayout {
            width: parent.width
            spacing: Style.space(4)

            Text {
              text: "Entry font"
              color: root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(8)

              TabButton {
                Layout.fillWidth: true
                label: "IBM Plex Mono"
                active: root.exportFont === "IBM Plex Mono"
                onClicked: root.setExportFont("IBM Plex Mono")
              }

              TabButton {
                Layout.fillWidth: true
                label: "Outfit"
                active: root.exportFont === "Outfit"
                onClicked: root.setExportFont("Outfit")
              }

              TabButton {
                Layout.fillWidth: true
                label: "Barlow Condensed"
                active: root.exportFont === "Barlow Condensed"
                onClicked: root.setExportFont("Barlow Condensed")
              }
            }
          }

          ColumnLayout {
            width: parent.width
            spacing: Style.space(4)

            Text {
              text: "Font size"
              color: root.secondaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(8)

              TabButton {
                Layout.fillWidth: true
                label: "90%"
                active: root.exportFontSize === 90
                onClicked: root.setExportFontSize(90)
              }

              TabButton {
                Layout.fillWidth: true
                label: "100%"
                active: root.exportFontSize === 100
                onClicked: root.setExportFontSize(100)
              }

              TabButton {
                Layout.fillWidth: true
                label: "110%"
                active: root.exportFontSize === 110
                onClicked: root.setExportFontSize(110)
              }
            }

            Text {
              Layout.fillWidth: true
              text: "IBM Plex Mono is rendered at 85% of the selected size to stay narrower than Outfit."
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }
          }

          LabeledField {
            width: parent.width
            label: "Export folder"
            fieldName: "destination"
            value: root.exportDestination
            placeholder: "~/Documents/"
          }

          LabeledField {
            width: parent.width
            label: "File name"
            fieldName: "filename"
            value: root.exportFilename
            placeholder: "ePortfolio-{date}.pdf"
          }

          Text {
            width: parent.width
            text: "Use {date} in the file name for today's date."
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          ActionButton {
            width: parent.width
            iconText: "\uF019"
            label: root.exporting ? "Exporting" : "Export PDF"
            primary: true
            busy: root.exporting
            enabled: !root.exporting && !root.addingMedia && !root.writingFinalReview && root.serviceReady && root.settingsReady
            onClicked: root.exportPdf()
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Qt.alpha(root.contentForeground, 0.10)
          }

          Text {
            width: parent.width
            text: "Settings"
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Text {
            width: parent.width
            text: "Default editor"
            color: root.secondaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Text {
            width: parent.width
            text: "Used when opening entries, all entries and the final review."
            color: root.secondaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            TabButton {
              Layout.fillWidth: true
              label: "Omawrite"
              active: root.selectedEditor === "omawrite"
              onClicked: root.setEditor("omawrite")
            }

            TabButton {
              Layout.fillWidth: true
              label: "Typora"
              active: root.selectedEditor === "typora"
              onClicked: root.setEditor("typora")
            }

            TabButton {
              Layout.fillWidth: true
              label: "Neovim"
              active: root.selectedEditor === "nvim"
              onClicked: root.setEditor("nvim")
            }
          }

          LabeledField {
            width: parent.width
            label: "Editor command"
            fieldName: "editor"
            value: root.editor
            placeholder: "omawrite, typora, nvim or /path/to/editor"
          }

          Text {
            width: parent.width
            text: "Neovim opens in a terminal window. Other commands run directly with the file path; optional arguments are separated by spaces."
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          Text {
            width: parent.width
            text: "Settings: ~/.local/state/eportfolio/settings.json"
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideMiddle
          }

          Text {
            width: parent.width
            text: "Tags: ~/.local/state/eportfolio/tags.json · Final review: entries/final-review.md"
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideMiddle
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(10)
          visible: root.activeTab === "overview"

          Rectangle {
            width: parent.width
            height: statsLayout.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: Qt.alpha(root.contentForeground, 0.03)
            border.width: 1
            border.color: Qt.alpha(root.contentForeground, 0.09)

            ColumnLayout {
              id: statsLayout
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(7)

              Text {
                text: "Portfolio stats"
                color: root.secondaryForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(4)

                StatItem {
                  Layout.fillWidth: true
                  label: "Words"
                  value: root._statValue(root.stats.words, root.statsReady)
                }

                StatItem {
                  Layout.fillWidth: true
                  label: "Pages"
                  value: root._statValue(root.stats.pages, root.statsReady && root.stats.pagesAvailable !== false)
                }

                StatItem {
                  Layout.fillWidth: true
                  label: "Lines"
                  value: root._statValue(root.stats.lines, root.statsReady)
                }

                StatItem {
                  Layout.fillWidth: true
                  label: "Media"
                  value: root._statValue(root.stats.media, root.statsReady)
                }
              }
            }
          }

          Text {
            width: parent.width
            text: "Entries and attachments"
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Text {
            width: parent.width
            text: "Every dated entry with its attachments. Deleting asks for confirmation first."
            color: root.secondaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          Column {
            id: portfolioList
            width: parent.width
            spacing: Style.space(8)

            Repeater {
              model: root.portfolioEntries

              EntryCard {
                entryData: modelData
              }
            }
          }

          Text {
            width: parent.width
            visible: root.statsReady && root.portfolioEntries.length === 0
            text: "No entries or attachments yet."
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          Text {
            width: parent.width
            visible: !root.statsReady
            text: "Loading portfolio stats ..."
            color: root.tertiaryForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }

        Text {
          width: parent.width
          visible: root.statusText !== ""
          text: root.statusText
          color: root.statusIsError ? Commons.Color.urgent : root.secondaryForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
        }
      }
    }

    ConfirmDialog {
      id: deleteConfirm
      anchors.fill: parent
      z: 20
      opened: root.deleteConfirmOpen
      message: root.deleteConfirmMessage
      cancelText: "Cancel"
      confirmText: "OK"
      background: Commons.Color.background
      foreground: root.contentForeground
      selectedText: Commons.Color.accent
      fontFamily: root.contentFontFamily
      onOpenedChanged: {
        if (opened) {
          selectedIndex = 1
          forceActiveFocus()
        } else if (root.opened) {
          keyCatcher.forceActiveFocus()
        }
      }
      Keys.onPressed: function(event) {
        handleKey(event)
        event.accepted = true
      }
      onCanceled: root.cancelDelete()
      onConfirmed: root.confirmDelete()
    }
  }
}
