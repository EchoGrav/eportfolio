import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "i18n/I18n.js" as I18n
import "model/DataStore.js" as DataStore
import "model/DayEntry.js" as DayEntry
import "model/JournalEntry.js" as JournalEntry
import "model/Schedule.js" as Schedule
import "model/MockData.js" as MockData

Panel {
  id: root
  moduleName: "io.github.echograv.eportfolio"
  ipcTarget: "io.github.echograv.eportfolio"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var service: null

  readonly property string lang: I18n.resolveLanguage(Qt.locale().name, setting("language", ""))
  readonly property var locale: Qt.locale(I18n.localeName(lang))
  property date today: new Date()

  property string currentView: "dashboard"
  property string editingLessonId: ""
  property bool editingIsNew: false
  property string editingMode: "quick"

  // Calendar state
  property int calYear: today.getFullYear()
  property int calMonth: today.getMonth()
  property string calSelectedDate: ""
  property var calDayLessons: []
  property bool calAddingNew: false

  // History state
  property var historyDates: []
  property string selectedHistoryDate: ""
  property var historyDayData: null
  property var historyJournalData: null

  // Settings edit buffers
  property string editStudent: ""
  property string editSchool: ""
  property string editClass: ""
  property bool settingsDirty: false

  // Export state
  property bool exportInProgress: false
  property string exportStatusText: ""

  readonly property bool serviceReady: service && service.ready
  readonly property bool serviceLoading: service && service.initializing
  readonly property string serviceError: service ? service.lastError : ""
  readonly property bool usingRealData: serviceReady

  readonly property var profile: usingRealData ? (service.profile || {}) : MockData.DEMO_PROFILE
  readonly property var entries: usingRealData ? (service.day && service.day.lessons ? service.day.lessons : []) : MockData.demoEntries(today.getTime())
  readonly property int entryCount: entries.length
  readonly property int pendingCount: usingRealData ? (service ? service.pendingCount : 0) : 0
  readonly property int weekCount: usingRealData ? entries.length : MockData.countInCurrentWeek(MockData.demoEntries(today.getTime()), today)
  readonly property int subjectCount: usingRealData ? (service.subjects ? service.subjects.subjects.length : 0) : MockData.uniqueSubjects(MockData.demoEntries(today.getTime())).length

  readonly property color contentForeground: bar ? bar.foreground : Color.foreground
  readonly property color secondaryForeground: Qt.darker(contentForeground, 1.35)
  readonly property color tertiaryForeground: Qt.darker(contentForeground, 1.45)
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property int panelWidth: Style.space(560)
  readonly property int maxPanelHeight: Style.space(680)

  function refresh() { root.today = new Date() }
  function open() {
    root.refresh()
    if (root.usingRealData && service) service.loadDay(DataStore.todayKey())
    root.currentView = "dashboard"
    root.controller.show()
  }
  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.hostWidget || root, direction)
    return false
  }
  function profileValue(value) {
    return String(value || "") !== "" ? String(value) : I18n.t(root.lang, "profile.notSet")
  }
  function formattedToday() {
    var d = root.today
    if (!d) return ""
    return Qt.formatDate(d, "dddd, d. MMMM yyyy")
  }
  function statusColor(status) {
    if (status === "completed") return Qt.rgba(0.2, 0.7, 0.3, 1)
    if (status === "draft") return Qt.rgba(0.9, 0.7, 0.1, 1)
    return Qt.darker(contentForeground, 1.3)
  }

  // ---- calendar helpers ---------------------------------------------------
  function calMonthName() {
    return I18n.t(root.lang, "calendar.months." + root.calMonth)
  }
  function calPrevMonth() {
    if (root.calMonth === 0) { root.calMonth = 11; root.calYear-- }
    else root.calMonth--
    root.calSelectedDate = ""
    root.calDayLessons = []
  }
  function calNextMonth() {
    if (root.calMonth === 11) { root.calMonth = 0; root.calYear++ }
    else root.calMonth++
    root.calSelectedDate = ""
    root.calDayLessons = []
  }
  function calGoToToday() {
    root.calYear = root.today.getFullYear()
    root.calMonth = root.today.getMonth()
    root.calSelectedDate = DataStore.todayKey()
    calLoadDay(root.calSelectedDate)
  }
  function calSelectDate(dateKey) {
    if (!dateKey || dateKey === "") return
    root.calSelectedDate = dateKey
    calLoadDay(dateKey)
  }
  function calLoadDay(dateKey) {
    if (!root.usingRealData || !service) {
      root.calDayLessons = []
      return
    }
    root.calDayLessons = service.schedule ? Schedule.lessonsForDate(service.schedule, dateKey) : []
  }
  function calTodayKey() {
    return DataStore.todayKeyFor(root.today)
  }
  function patternLabel(p) {
    if (!p) return I18n.t(root.lang, "pattern.weekly")
    if (p.type === "biweekly") return I18n.t(root.lang, "pattern.biweekly")
    if (p.type === "cycle") return I18n.tf(root.lang, "pattern.cycle", [p.cycleWeeks || 2])
    return I18n.t(root.lang, "pattern.weekly")
  }

  // ---- editor helpers ----------------------------------------------------
  property var editingJournalEntry: null

  function openEditor(lessonId, isNew) {
    root.editingLessonId = lessonId || ""
    root.editingIsNew = isNew === true
    root.editingMode = "quick"
    root.editingJournalEntry = null
    if (!root.editingIsNew && lessonId && root.usingRealData && service) {
      var entry = service.getJournalForLesson(lessonId)
      if (entry) {
        root.editingJournalEntry = JSON.parse(JSON.stringify(entry))
      } else {
        var lesson = null
        for (var i = 0; i < root.entries.length; i++) {
          if (root.entries[i].id === lessonId) { lesson = root.entries[i]; break }
        }
        var subject = lesson ? lesson.subject : ""
        root.editingJournalEntry = JournalEntry.createEntry(lessonId, subject)
      }
      if (root.editingJournalEntry) {
        root.editingMode = root.editingJournalEntry.mode || "quick"
      }
    }
    root.currentView = "editor"
  }

  function saveEditor() {
    if (!root.editingJournalEntry) return
    root.editingJournalEntry.mode = root.editingMode
    root.editingJournalEntry.modifiedAt = Date.now()
    if (root.usingRealData && service) {
      service.saveJournalEntry(root.editingJournalEntry)
      if (root.editingLessonId) {
        var changes = {}
        if (root.editingJournalEntry.content) {
          changes.title = root.editingJournalEntry.content.theme || ""
          changes.note = root.editingJournalEntry.content.summary || ""
        }
        service.updateLesson(root.editingLessonId, changes)
      }
    }
    root.currentView = "dashboard"
  }

  function updateEditingField(field, value) {
    if (!root.editingJournalEntry) return
    if (!root.editingJournalEntry.content) root.editingJournalEntry.content = JournalEntry.emptyContent()
    root.editingJournalEntry.content[field] = value
  }

  function editingField(field) {
    if (!root.editingJournalEntry || !root.editingJournalEntry.content) return ""
    return root.editingJournalEntry.content[field] || ""
  }

  // ---- history helpers ---------------------------------------------------
  function loadHistory() {
    if (!root.usingRealData || !service) return
    service.listHistoryDates(function(dates) { root.historyDates = dates })
  }

  function openHistoryDate(dateKey) {
    root.selectedHistoryDate = dateKey
    if (!root.usingRealData || !service) {
      root.historyDayData = null
      root.historyJournalData = null
      return
    }
    service.loadHistoryDayAsync(dateKey, function(dayData) {
      root.historyDayData = dayData
      root.historyJournalData = service.historyCache[dateKey + "_journal"] || null
    })
  }

  // ---- settings helpers --------------------------------------------------
  function initSettings() {
    if (root.usingRealData && service && service.profile) {
      root.editStudent = service.profile.student || ""
      root.editSchool = service.profile.school || ""
      root.editClass = service.profile.className || ""
    }
    root.settingsDirty = false
  }

  function saveSettings() {
    if (!root.usingRealData || !service) return
    service.saveProfile({
      schemaVersion: 1,
      student: root.editStudent,
      school: root.editSchool,
      className: root.editClass
    })
    root.settingsDirty = false
  }

  // ---- export helpers ----------------------------------------------------
  function startExport() {
    if (!root.usingRealData || !service || root.exportInProgress) return
    root.exportInProgress = true
    root.exportStatusText = I18n.t(root.lang, "common.loading")
    var dateKey = DataStore.todayKey()
    service.exportPdf(dateKey, dateKey, null, function(ok, path) {
      root.exportInProgress = false
      if (ok) {
        root.exportStatusText = I18n.t(root.lang, "export.success") + ": " + path
      } else {
        root.exportStatusText = I18n.t(root.lang, "export.failed") + ": " + path
      }
    })
  }

  // ---- components --------------------------------------------------------
  component StatTile: Rectangle {
    id: tile
    required property int value
    required property string label
    color: Qt.alpha(root.contentForeground, 0.05)
    radius: Style.cornerRadius
    implicitHeight: tileCol.implicitHeight + Style.space(16)
    Column { id: tileCol; anchors.centerIn: parent; spacing: Style.space(2)
      Text { anchors.horizontalCenter: parent.horizontalCenter; text: tile.value; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.title; font.bold: true }
      Text { anchors.horizontalCenter: parent.horizontalCenter; text: tile.label; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
    }
  }

  component ProfileLine: Row {
    id: line
    required property string label
    required property string value
    spacing: Style.space(8)
    Text { text: line.label; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.22); elide: Text.ElideRight }
    Text { text: line.value; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; elide: Text.ElideRight }
  }

  component LessonRow: Item {
    id: lr
    required property var modelData
    property bool isClickable: true
    readonly property string lessonId: String(modelData ? modelData.id : "")
    readonly property string subject: String(modelData ? modelData.subject : "")
    readonly property string startTime: String(modelData ? modelData.startTime : "")
    readonly property string status: String(modelData ? modelData.status : "draft")
    implicitHeight: lrRow.implicitHeight + Style.space(12)
    Row { id: lrRow; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(10)
      BorderSurface {
        width: Style.space(30); height: Style.space(30); radius: width / 2
        color: MockData.subjectColor(lr.subject)
        anchors.verticalCenter: parent.verticalCenter
        Text { anchors.centerIn: parent; text: lr.subject.charAt(0).toUpperCase(); color: "#ffffff"; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
      }
      Column { width: parent.width - Style.space(30) - parent.spacing; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(2)
        Row { width: parent.width; spacing: Style.space(8)
          Text { text: lr.subject; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
          Text { text: lr.startTime; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
        }
        Text { width: parent.width; text: lr.status === "completed" ? I18n.t(root.lang, "today.completed") : I18n.t(root.lang, "today.pending"); color: statusColor(lr.status); font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
      }
      Text { text: lr.status === "completed" ? "\u2713" : "\u26A0"; color: statusColor(lr.status); font.family: root.contentFontFamily; font.pixelSize: Style.font.body; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea { anchors.fill: parent; enabled: lr.isClickable; cursorShape: Qt.PointingHandCursor
      onClicked: root.openEditor(lr.lessonId, false)
    }
  }

  component NavBtn: Rectangle {
    id: nb
    property string label: ""
    property string glyph: ""
    property bool isActive: false
    signal clicked()
    color: isActive ? Qt.alpha(root.contentForeground, 0.12) : "transparent"
    radius: Style.cornerRadius
    height: Style.space(32)
    width: parent ? (parent.width - parent.children.length * 2) / Math.max(1, parent.children.length) : 100
    Row { anchors.centerIn: parent; spacing: Style.space(6)
      Text { text: nb.glyph; color: nb.isActive ? root.contentForeground : root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.body }
      Text { text: nb.label; color: nb.isActive ? root.contentForeground : root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: nb.isActive }
    }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: nb.clicked() }
  }

  component TextField: Rectangle {
    id: tf
    property string ph: ""
    property string val: ""
    property int maxLen: 0
    signal edited(string t)
    color: Qt.alpha(root.contentForeground, 0.05); radius: Style.cornerRadius; implicitHeight: Style.space(36)
    border.color: tf.activeFocus ? Qt.alpha(root.contentForeground, 0.3) : "transparent"; border.width: 1
    TextInput { id: tfi; anchors.fill: parent; anchors.margins: Style.space(8); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; clip: true; selectByMouse: true; text: tf.val
      Keys.onReturnPressed: tf.edited(text); Keys.onEscapePressed: tf.focus = false
      onTextChanged: { if (tf.maxLen > 0 && text.length > tf.maxLen) text = text.substring(0, tf.maxLen) }
      onActiveFocusChanged: { if (!activeFocus) tf.edited(text) }
    }
    Text { visible: tfi.text === "" && !tfi.activeFocus; anchors.left: parent.left; anchors.leftMargin: Style.space(8); anchors.verticalCenter: parent.verticalCenter; text: tf.ph; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }
    function forceActiveFocus() { tfi.forceActiveFocus() }
  }

  component TextArea: Rectangle {
    id: ta
    property string ph: ""
    property string val: ""
    property int minH: Style.space(80)
    signal edited(string t)
    color: Qt.alpha(root.contentForeground, 0.05); radius: Style.cornerRadius; implicitHeight: Math.max(minH, tae.implicitHeight + Style.space(16))
    border.color: ta.activeFocus ? Qt.alpha(root.contentForeground, 0.3) : "transparent"; border.width: 1
    Flickable { anchors.fill: parent; anchors.margins: Style.space(8); contentWidth: width; contentHeight: tae.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds; flickableDirection: Flickable.VerticalFlick; interactive: contentHeight > height
      TextEdit { id: tae; width: parent.width; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; wrapMode: TextEdit.Wrap; selectByMouse: true; text: ta.val
        Keys.onEscapePressed: ta.activeFocus = false
        onActiveFocusChanged: { if (!activeFocus) ta.edited(text) }
      }
    }
    Text { visible: tae.text === "" && !tae.activeFocus; anchors.left: parent.left; anchors.leftMargin: Style.space(10); anchors.top: parent.top; anchors.topMargin: Style.space(10); text: ta.ph; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }
    function forceActiveFocus() { tae.forceActiveFocus() }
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
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        var step = Style.space(48)
        var maxY = Math.max(0, scroll.contentHeight - scroll.height)
        scroll.contentY = Math.max(0, Math.min(maxY, scroll.contentY + dy * step))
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

          // ============ HEADER (always visible) ============
          RowLayout { width: parent.width; spacing: Style.space(10)
            Text { text: "\uF02D"; color: root.secondaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.title }
            ColumnLayout { Layout.fillWidth: true; spacing: Style.space(1)
              Text { Layout.fillWidth: true; text: I18n.t(root.lang, "panel.title"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.subtitle; font.bold: true }
              Text { Layout.fillWidth: true; text: I18n.t(root.lang, "panel.subtitle"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
            }
            Text { text: root.formattedToday(); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
          }

          Text { width: parent.width; wrapMode: Text.Wrap
            text: root.serviceLoading ? I18n.t(root.lang, "panel.loadingNotice") : root.serviceError !== "" ? I18n.t(root.lang, "panel.errorNotice") : root.usingRealData ? "" : I18n.t(root.lang, "panel.demoNotice")
            visible: text !== ""; color: root.serviceError !== "" ? Color.urgent : root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption
          }

          // ============ NAV ============
          Row { width: parent.width; spacing: Style.space(6)
            NavBtn { label: I18n.t(root.lang, "nav.dashboard"); glyph: "\uF015"; isActive: root.currentView === "dashboard"; onClicked: root.currentView = "dashboard" }
            NavBtn { label: I18n.t(root.lang, "nav.schedule"); glyph: "\uF073"; isActive: root.currentView === "schedule"; onClicked: { root.currentView = "schedule"; root.calGoToToday() } }
            NavBtn { label: I18n.t(root.lang, "nav.history"); glyph: "\uF017"; isActive: root.currentView === "history"; onClicked: { root.currentView = "history"; root.loadHistory() } }
            NavBtn { label: I18n.t(root.lang, "nav.settings"); glyph: "\uF013"; isActive: root.currentView === "settings"; onClicked: { root.currentView = "settings"; root.initSettings() } }
          }

          PanelSeparator { foreground: root.contentForeground }

          // ============ DASHBOARD ============
          Item { width: parent.width; height: dashboardCol.implicitHeight; visible: root.currentView === "dashboard"
            Column { id: dashboardCol; width: parent.width; spacing: Style.space(12)

              PanelSectionHeader { text: I18n.t(root.lang, "profile.section"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
              Column { width: parent.width; spacing: Style.space(4)
                ProfileLine { label: I18n.t(root.lang, "profile.student"); value: root.profileValue(root.profile.student) }
                ProfileLine { label: I18n.t(root.lang, "profile.school"); value: root.profileValue(root.profile.school) }
                ProfileLine { label: I18n.t(root.lang, "profile.class"); value: root.profileValue(root.profile.className) }
              }
              PanelSeparator { foreground: root.contentForeground }

              PanelSectionHeader { text: I18n.t(root.lang, "stats.section"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
              Row { id: statsRow; width: parent.width; spacing: Style.space(12)
                StatTile { width: (statsRow.width - statsRow.spacing * 2) / 3; value: root.entryCount; label: I18n.t(root.lang, "stats.label.entries") }
                StatTile { width: (statsRow.width - statsRow.spacing * 2) / 3; value: root.weekCount; label: I18n.t(root.lang, "stats.label.thisWeek") }
                StatTile { width: (statsRow.width - statsRow.spacing * 2) / 3; value: root.subjectCount; label: I18n.t(root.lang, "stats.label.subjects") }
              }
              PanelSeparator { foreground: root.contentForeground }

              PanelSectionHeader { text: I18n.t(root.lang, "today.section"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
              Column { width: parent.width; spacing: Style.space(4)
                Repeater { model: root.entries; LessonRow { width: parent.width } }
              }
              Text { visible: root.entryCount === 0; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: I18n.t(root.lang, "today.noLessons"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }

              Rectangle { width: parent.width; height: Style.space(36); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.08)
                Text { anchors.centerIn: parent; text: "+ " + I18n.t(root.lang, "entry.new"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openEditor("", true) }
              }
              PanelSeparator { foreground: root.contentForeground }
              Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: I18n.t(root.lang, "hints.navigation"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
            }
          }

          // ============ HISTORY ============
          Item { width: parent.width; height: historyCol.implicitHeight; visible: root.currentView === "history"
            Column { id: historyCol; width: parent.width; spacing: Style.space(12)
              Row { spacing: Style.space(8)
                Text { text: "\uF017"; color: root.secondaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.title }
                Text { text: I18n.t(root.lang, "history.title"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
              }
              PanelSeparator { foreground: root.contentForeground }

              Text { width: parent.width; wrapMode: Text.Wrap; text: I18n.t(root.lang, "history.noEntries"); visible: root.historyDates.length === 0; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }

              Repeater { model: root.historyDates
                Rectangle {
                  width: parent.width; height: Style.space(36); radius: Style.cornerRadius
                  color: root.selectedHistoryDate === modelData ? Qt.alpha(root.contentForeground, 0.12) : "transparent"
                  Row { anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); spacing: Style.space(8)
                    Text { text: "\uF017"; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: modelData; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; anchors.verticalCenter: parent.verticalCenter; Layout.fillWidth: true }
                    Text { text: modelData === DataStore.todayKey() ? "\u2302" : ""; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                  }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openHistoryDate(modelData) }
                }
              }

              // History detail for selected date
              Item { width: parent.width; height: historyDetailCol.implicitHeight; visible: root.selectedHistoryDate !== "" && root.historyDayData !== null
                Column { id: historyDetailCol; width: parent.width; spacing: Style.space(8)
                  PanelSeparator { foreground: root.contentForeground }
                  Text { text: I18n.tf(root.lang, "history.entriesFor", [root.selectedHistoryDate]); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }

                  Repeater {
                    model: root.historyDayData ? root.historyDayData.lessons : []
                    Item {
                      width: historyDetailCol.width; height: histRow.implicitHeight + Style.space(8)
                      Row { id: histRow; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(8)
                        BorderSurface {
                          width: Style.space(24); height: Style.space(24); radius: width / 2
                          color: MockData.subjectColor(modelData.subject)
                          anchors.verticalCenter: parent.verticalCenter
                          Text { anchors.centerIn: parent; text: modelData.subject.charAt(0).toUpperCase(); color: "#ffffff"; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        }
                        Column { width: parent.width - Style.space(24) - parent.spacing; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(1)
                          Row { spacing: Style.space(6)
                            Text { text: modelData.subject; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                            Text { text: modelData.startTime; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
                            Text { text: modelData.title || ""; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideRight; width: parent.width - 120 }
                          }
                          Text { text: modelData.status === "completed" ? I18n.t(root.lang, "today.completed") : I18n.t(root.lang, "today.pending"); color: statusColor(modelData.status); font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
                        }
                        Text { text: "\uF044"; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; anchors.verticalCenter: parent.verticalCenter
                          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openEditor(modelData.id, false) }
                        }
                      }
                    }
                  }

                  Text { visible: root.historyDayData && (!root.historyDayData.lessons || root.historyDayData.lessons.length === 0); width: parent.width; horizontalAlignment: Text.AlignHCenter; text: I18n.t(root.lang, "today.noLessons"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }
                }
              }
            }
          }

          // ============ EDITOR ============
          Item { width: parent.width; height: editorCol.implicitHeight; visible: root.currentView === "editor"
            Column { id: editorCol; width: parent.width; spacing: Style.space(12)
              Row { spacing: Style.space(8)
                Text { text: "\uF044"; color: root.secondaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.title }
                Text { text: root.editingIsNew ? I18n.t(root.lang, "entry.new") : I18n.t(root.lang, "entry.edit"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
              }
              PanelSeparator { foreground: root.contentForeground }

              Row { width: parent.width; spacing: Style.space(6)
                Rectangle { width: (parent.width - parent.spacing) / 2; height: Style.space(32); radius: Style.cornerRadius; color: root.editingMode === "quick" ? Qt.alpha(root.contentForeground, 0.12) : "transparent"
                  Text { anchors.centerIn: parent; text: I18n.t(root.lang, "entry.quickMode"); color: root.editingMode === "quick" ? root.contentForeground : root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: root.editingMode === "quick" }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.editingMode = "quick" }
                }
                Rectangle { width: (parent.width - parent.spacing) / 2; height: Style.space(32); radius: Style.cornerRadius; color: root.editingMode === "full" ? Qt.alpha(root.contentForeground, 0.12) : "transparent"
                  Text { anchors.centerIn: parent; text: I18n.t(root.lang, "entry.fullMode"); color: root.editingMode === "full" ? root.contentForeground : root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: root.editingMode === "full" }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.editingMode = "full" }
                }
              }

              Rectangle { width: parent.width; height: Style.space(32); radius: Style.cornerRadius; color: "transparent"; border.color: Qt.alpha(root.contentForeground, 0.15); border.width: 1
                Text { anchors.centerIn: parent; text: "\u2190 " + I18n.t(root.lang, "common.back"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.currentView = "dashboard" }
              }
              PanelSeparator { foreground: root.contentForeground }

              // Quick mode fields
              Item { width: parent.width; height: quickFields.implicitHeight; visible: root.editingMode === "quick"
                Column { id: quickFields; width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "entry.theme"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextField { width: parent.width; ph: I18n.t(root.lang, "entry.theme.placeholder"); val: root.editingField("theme"); onEdited: function(t) { root.updateEditingField("theme", t) } }
                  Text { text: I18n.t(root.lang, "entry.whatWasDone"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.whatWasDone.placeholder"); val: root.editingField("whatWasDone"); onEdited: function(t) { root.updateEditingField("whatWasDone", t) } }
                  Text { text: I18n.t(root.lang, "entry.summary"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.summary.placeholder"); minH: Style.space(60); val: root.editingField("summary"); onEdited: function(t) { root.updateEditingField("summary", t) } }
                  Text { text: I18n.t(root.lang, "entry.whatLearned"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.whatLearned.placeholder"); minH: Style.space(60); val: root.editingField("whatLearned"); onEdited: function(t) { root.updateEditingField("whatLearned", t) } }
                  Text { text: I18n.t(root.lang, "entry.reflection"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.reflection.placeholder"); minH: Style.space(100); val: root.editingField("personalReflection"); onEdited: function(t) { root.updateEditingField("personalReflection", t) } }
                }
              }

              // Full mode fields
              Item { width: parent.width; height: fullFields.implicitHeight; visible: root.editingMode === "full"
                Column { id: fullFields; width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "entry.theme"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextField { width: parent.width; ph: I18n.t(root.lang, "entry.theme.placeholder"); val: root.editingField("theme"); onEdited: function(t) { root.updateEditingField("theme", t) } }
                  Text { text: I18n.t(root.lang, "entry.whatWasDone"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.whatWasDone.placeholder"); val: root.editingField("whatWasDone"); onEdited: function(t) { root.updateEditingField("whatWasDone", t) } }
                  Text { text: I18n.t(root.lang, "entry.summary"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.summary.placeholder"); minH: Style.space(60); val: root.editingField("summary"); onEdited: function(t) { root.updateEditingField("summary", t) } }

                  PanelSeparator { foreground: root.contentForeground }
                  PanelSectionHeader { text: I18n.t(root.lang, "entry.results"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
                  Text { text: I18n.t(root.lang, "entry.individualWork"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("individualWork"); onEdited: function(t) { root.updateEditingField("individualWork", t) } }
                  Text { text: I18n.t(root.lang, "entry.groupWork"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("groupWork"); onEdited: function(t) { root.updateEditingField("groupWork", t) } }
                  Text { text: I18n.t(root.lang, "entry.classTest"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("classTest"); onEdited: function(t) { root.updateEditingField("classTest", t) } }

                  PanelSeparator { foreground: root.contentForeground }
                  PanelSectionHeader { text: I18n.t(root.lang, "entry.learning"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
                  Text { text: I18n.t(root.lang, "entry.whatLearned"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.whatLearned.placeholder"); minH: Style.space(60); val: root.editingField("whatLearned"); onEdited: function(t) { root.updateEditingField("whatLearned", t) } }
                  Text { text: I18n.t(root.lang, "entry.whatWasNew"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.whatWasNew.placeholder"); minH: Style.space(50); val: root.editingField("whatWasNew"); onEdited: function(t) { root.updateEditingField("whatWasNew", t) } }
                  Text { text: I18n.t(root.lang, "entry.skillsApplied"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("skillsApplied"); onEdited: function(t) { root.updateEditingField("skillsApplied", t) } }
                  Text { text: I18n.t(root.lang, "entry.skillsImproved"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("skillsImproved"); onEdited: function(t) { root.updateEditingField("skillsImproved", t) } }
                  Text { text: I18n.t(root.lang, "entry.wantToUnderstand"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("wantToUnderstand"); onEdited: function(t) { root.updateEditingField("wantToUnderstand", t) } }
                  Text { text: I18n.t(root.lang, "entry.openQuestions"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("openQuestions"); onEdited: function(t) { root.updateEditingField("openQuestions", t) } }

                  PanelSeparator { foreground: root.contentForeground }
                  PanelSectionHeader { text: I18n.t(root.lang, "entry.workBehavior"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
                  Text { text: I18n.t(root.lang, "entry.participation"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(40); val: root.editingField("participation"); onEdited: function(t) { root.updateEditingField("participation", t) } }
                  Text { text: I18n.t(root.lang, "entry.concentration"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(40); val: root.editingField("concentration"); onEdited: function(t) { root.updateEditingField("concentration", t) } }
                  Text { text: I18n.t(root.lang, "entry.timeManagement"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(40); val: root.editingField("timeManagement"); onEdited: function(t) { root.updateEditingField("timeManagement", t) } }
                  Text { text: I18n.t(root.lang, "entry.whatWentWell"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("whatWentWell"); onEdited: function(t) { root.updateEditingField("whatWentWell", t) } }
                  Text { text: I18n.t(root.lang, "entry.whatWasDifficult"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("whatWasDifficult"); onEdited: function(t) { root.updateEditingField("whatWasDifficult", t) } }
                  Text { text: I18n.t(root.lang, "entry.whatCanBeImproved"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("whatCanBeImproved"); onEdited: function(t) { root.updateEditingField("whatCanBeImproved", t) } }

                  PanelSeparator { foreground: root.contentForeground }
                  PanelSectionHeader { text: I18n.t(root.lang, "entry.social"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
                  Text { text: I18n.t(root.lang, "entry.collaboration"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("collaboration"); onEdited: function(t) { root.updateEditingField("collaboration", t) } }
                  Text { text: I18n.t(root.lang, "entry.socialWhatWorked"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("socialWhatWorked"); onEdited: function(t) { root.updateEditingField("socialWhatWorked", t) } }
                  Text { text: I18n.t(root.lang, "entry.socialWhatDidnt"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("socialWhatDidnt"); onEdited: function(t) { root.updateEditingField("socialWhatDidnt", t) } }
                  Text { text: I18n.t(root.lang, "entry.socialCanBeImproved"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("socialCanBeImproved"); onEdited: function(t) { root.updateEditingField("socialCanBeImproved", t) } }
                  Text { text: I18n.t(root.lang, "entry.socialLearned"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  TextArea { width: parent.width; minH: Style.space(50); val: root.editingField("socialLearned"); onEdited: function(t) { root.updateEditingField("socialLearned", t) } }

                  PanelSeparator { foreground: root.contentForeground }
                  PanelSectionHeader { text: I18n.t(root.lang, "entry.reflection"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
                  TextArea { width: parent.width; ph: I18n.t(root.lang, "entry.reflection.placeholder"); minH: Style.space(120); val: root.editingField("personalReflection"); onEdited: function(t) { root.updateEditingField("personalReflection", t) } }
                }
              }

              // Save / Discard buttons
              Row { width: parent.width; spacing: Style.space(8)
                Rectangle { width: (parent.width - parent.spacing) / 2; height: Style.space(36); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.15)
                  Text { anchors.centerIn: parent; text: I18n.t(root.lang, "entry.save"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.saveEditor() }
                }
                Rectangle { width: (parent.width - parent.spacing) / 2; height: Style.space(36); radius: Style.cornerRadius; color: "transparent"; border.color: Qt.alpha(root.contentForeground, 0.15); border.width: 1
                  Text { anchors.centerIn: parent; text: I18n.t(root.lang, "entry.discard"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.currentView = "dashboard" }
                }
              }
              PanelSeparator { foreground: root.contentForeground }
              Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: I18n.t(root.lang, "hints.save"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
            }
          }

          // ============ SCHEDULE (CALENDAR) ============
          Item { width: parent.width; height: scheduleCol.implicitHeight; visible: root.currentView === "schedule"
            Column { id: scheduleCol; width: parent.width; spacing: Style.space(12)

              // Header
              Row { spacing: Style.space(8)
                Text { text: "\uF073"; color: root.secondaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.title }
                Text { text: I18n.t(root.lang, "settings.schedule"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
              }
              PanelSeparator { foreground: root.contentForeground }

              // Month navigation
              Row { width: parent.width; spacing: Style.space(8); layoutDirection: Qt.RightToLeft
                Rectangle { width: Style.space(28); height: Style.space(28); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.08)
                  Text { anchors.centerIn: parent; text: "\u2192"; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.body }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calNextMonth() }
                }
                Rectangle { width: Style.space(28); height: Style.space(28); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.08)
                  Text { anchors.centerIn: parent; text: "\u2190"; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.body }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calPrevMonth() }
                }
                Rectangle { width: Style.space(28); height: Style.space(28); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.08)
                  Text { anchors.centerIn: parent; text: "\u2302"; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.body }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calGoToToday() }
                }
                Text { text: root.calMonthName() + " " + root.calYear; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
              }

              // Weekday headers
              Row { width: parent.width; spacing: 0
                Repeater {
                  model: 7
                  Text { width: root.panelWidth / 7; horizontalAlignment: Text.AlignHCenter; text: I18n.t(root.lang, "calendar.weekdays.short." + modelData); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
              }

              // Calendar grid
              Grid {
                columns: 7; width: parent.width; spacing: 0
                Repeater {
                  model: Schedule.calendarDays(root.calYear, root.calMonth)
                  Item {
                    width: root.panelWidth / 7; height: Style.space(36)
                    visible: modelData.day > 0
                    property bool isSelected: modelData.dateKey === root.calSelectedDate
                    property bool isToday: modelData.dateKey === root.calTodayKey()
                    property bool hasLessons: modelData.dateKey !== "" && root.usingRealData && service && service.schedule && Schedule.lessonsForDate(service.schedule, modelData.dateKey).length > 0
                    Rectangle {
                      anchors.fill: parent; anchors.margins: Style.space(2)
                      radius: Style.cornerRadius
                      color: parent.isSelected ? Qt.alpha(root.contentForeground, 0.2) : parent.isToday ? Qt.alpha(root.contentForeground, 0.08) : "transparent"
                    }
                    Text {
                      anchors.centerIn: parent
                      text: modelData.day
                      color: parent.isSelected ? root.contentForeground : parent.isToday ? root.contentForeground : root.tertiaryForeground
                      font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall
                      font.bold: parent.isSelected || parent.isToday
                    }
                    Rectangle { visible: parent.hasLessons; width: Style.space(4); height: Style.space(4); radius: width / 2; color: root.contentForeground; anchors.bottom: parent.bottom; anchors.bottomMargin: Style.space(2); anchors.horizontalCenter: parent.horizontalCenter }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calSelectDate(modelData.dateKey) }
                  }
                }
              }

              PanelSeparator { foreground: root.contentForeground }

              // Selected date details
              Item { width: parent.width; height: selectedDateCol.implicitHeight; visible: root.calSelectedDate !== ""
                Column { id: selectedDateCol; width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.tf(root.lang, "schedule.entriesForDate", [root.calSelectedDate]); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }

                  Repeater {
                    model: root.calDayLessons
                    Row { width: parent.width; spacing: Style.space(8)
                      BorderSurface {
                        width: Style.space(24); height: Style.space(24); radius: width / 2
                        color: MockData.subjectColor(modelData.subject)
                        anchors.verticalCenter: parent.verticalCenter
                        Text { anchors.centerIn: parent; text: modelData.subject.charAt(0).toUpperCase(); color: "#ffffff"; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                      }
                      Column { width: parent.width - Style.space(24) - Style.space(60) - parent.spacing * 2; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(1)
                        Text { text: modelData.subject; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                        Row { spacing: Style.space(4)
                          Text { text: modelData.startTime; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
                          Text { text: modelData.durationMinutes + " min"; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
                        }
                      }
                      Column { width: Style.space(50); anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(1)
                        Text { text: root.patternLabel(modelData.pattern); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; width: parent.width; elide: Text.ElideRight }
                      }
                      Text { text: "\u2716"; color: Qt.rgba(0.8, 0.3, 0.3, 1); font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; anchors.verticalCenter: parent.verticalCenter
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (service) service.removeScheduleEntry(modelData.id); root.calLoadDay(root.calSelectedDate) } }
                      }
                    }
                  }

                  Text { visible: root.calDayLessons.length === 0; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: I18n.t(root.lang, "schedule.noEntriesForDate"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }

                  // Add lesson button
                  Rectangle { width: parent.width; height: Style.space(36); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.08)
                    Text { anchors.centerIn: parent; text: "+ " + I18n.tf(root.lang, "schedule.addForDate", [root.calSelectedDate]); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calAddingNew = !root.calAddingNew }
                  }

                  // Inline add form
                  Item { width: parent.width; height: addFormCol.implicitHeight; visible: root.calAddingNew
                    Column { id: addFormCol; width: parent.width; spacing: Style.space(6)
                      Text { text: I18n.t(root.lang, "schedule.addEntry"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                      Row { width: parent.width; spacing: Style.space(6)
                        Text { text: I18n.t(root.lang, "schedule.subject"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.2); anchors.verticalCenter: parent.verticalCenter }
                        TextField { id: addSubjectField; width: parent.width - Math.floor(root.panelWidth * 0.2) - parent.spacing }
                      }
                      Row { width: parent.width; spacing: Style.space(6)
                        Text { text: I18n.t(root.lang, "schedule.time"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.2); anchors.verticalCenter: parent.verticalCenter }
                        TextField { id: addTimeField; width: Math.floor(parent.width * 0.3); ph: "08:00"; val: "08:00" }
                        Text { text: I18n.t(root.lang, "schedule.duration"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; anchors.verticalCenter: parent.verticalCenter }
                        TextField { id: addDurationField; width: Math.floor(parent.width * 0.2); ph: "45"; val: "45" }
                      }
                      Row { width: parent.width; spacing: Style.space(8)
                        Rectangle { width: (parent.width - parent.spacing) / 2; height: Style.space(32); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.15)
                          Text { anchors.centerIn: parent; text: I18n.t(root.lang, "common.save"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: {
                            if (!root.usingRealData || !service || !root.calSelectedDate) return
                            var dayKey = Schedule.dayNameFromDate(Schedule.dateKeyToDate(root.calSelectedDate))
                            service.addScheduleEntry(addSubjectField.val, dayKey, addTimeField.val, parseInt(addDurationField.val) || 45)
                            root.calLoadDay(root.calSelectedDate)
                            root.calAddingNew = false
                            addSubjectField.val = ""
                            addTimeField.val = "08:00"
                            addDurationField.val = "45"
                          }}
                        }
                        Rectangle { width: (parent.width - parent.spacing) / 2; height: Style.space(32); radius: Style.cornerRadius; color: "transparent"; border.color: Qt.alpha(root.contentForeground, 0.15); border.width: 1
                          Text { anchors.centerIn: parent; text: I18n.t(root.lang, "common.cancel"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }
                          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.calAddingNew = false }
                        }
                      }
                    }
                  }
                }
              }

              // Full schedule list
              Text { visible: root.calSelectedDate === ""; text: I18n.t(root.lang, "calendar.today") + ": " + I18n.t(root.lang, "hints.navigation"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
            }
          }

          // ============ SETTINGS ============
          Item { width: parent.width; height: settingsCol.implicitHeight; visible: root.currentView === "settings"
            Column { id: settingsCol; width: parent.width; spacing: Style.space(12)
              Row { spacing: Style.space(8)
                Text { text: "\uF013"; color: root.secondaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.title }
                Text { text: I18n.t(root.lang, "settings.title"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
              }
              PanelSeparator { foreground: root.contentForeground }

              // Profile section
              PanelSectionHeader { text: I18n.t(root.lang, "settings.profile"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
              Column { width: parent.width; spacing: Style.space(6)
                Row { width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "profile.student"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.22); anchors.verticalCenter: parent.verticalCenter }
                  TextField { width: parent.width - Math.floor(root.panelWidth * 0.22) - parent.spacing; ph: I18n.t(root.lang, "profile.student"); val: root.editStudent; onEdited: function(t) { root.editStudent = t; root.settingsDirty = true } }
                }
                Row { width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "profile.school"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.22); anchors.verticalCenter: parent.verticalCenter }
                  TextField { width: parent.width - Math.floor(root.panelWidth * 0.22) - parent.spacing; ph: I18n.t(root.lang, "profile.school"); val: root.editSchool; onEdited: function(t) { root.editSchool = t; root.settingsDirty = true } }
                }
                Row { width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "profile.class"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.22); anchors.verticalCenter: parent.verticalCenter }
                  TextField { width: parent.width - Math.floor(root.panelWidth * 0.22) - parent.spacing; ph: I18n.t(root.lang, "profile.class"); val: root.editClass; onEdited: function(t) { root.editClass = t; root.settingsDirty = true } }
                }
                Rectangle { visible: root.settingsDirty; width: parent.width; height: Style.space(36); radius: Style.cornerRadius; color: Qt.alpha(root.contentForeground, 0.15)
                  Text { anchors.centerIn: parent; text: I18n.t(root.lang, "common.save"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.saveSettings() }
                }
              }
              PanelSeparator { foreground: root.contentForeground }

              // Schedule section
              PanelSectionHeader { text: I18n.t(root.lang, "settings.schedule"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
              Column { width: parent.width; spacing: Style.space(4)
                Repeater {
                  model: root.usingRealData && service && service.schedule ? service.schedule.entries : []
                  Row { width: settingsCol.width; spacing: Style.space(6)
                    Text { text: I18n.t(root.lang, "schedule." + modelData.day); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.25) }
                    Text { text: modelData.startTime; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.15) }
                    Text { text: modelData.subject; color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; Layout.fillWidth: true }
                    Text { text: "\u2716"; color: Qt.rgba(0.8, 0.3, 0.3, 1); font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (service) service.removeScheduleEntry(modelData.id) } }
                    }
                  }
                }
                Text { visible: !root.usingRealData || !service || !service.schedule || service.schedule.entries.length === 0; text: I18n.t(root.lang, "today.noLessons"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall }
              }
              PanelSeparator { foreground: root.contentForeground }

              // Reminders section
              PanelSectionHeader { text: I18n.t(root.lang, "settings.reminders"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
              Column { width: parent.width; spacing: Style.space(6)
                Row { width: parent.width; spacing: Style.space(8); height: Style.space(32)
                  Text { text: I18n.t(root.lang, "reminder.enabled"); color: root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; anchors.verticalCenter: parent.verticalCenter; Layout.fillWidth: true }
                  Rectangle { width: Style.space(40); height: Style.space(22); radius: Style.space(11); color: (root.usingRealData && service && service.reminderConfig && service.reminderConfig.remindersEnabled) ? Qt.alpha(root.contentForeground, 0.3) : Qt.alpha(root.contentForeground, 0.08)
                    Rectangle { width: Style.space(18); height: Style.space(18); radius: Style.space(9); color: root.contentForeground; x: (root.usingRealData && service && service.reminderConfig && service.reminderConfig.remindersEnabled) ? parent.width - width - Style.space(2) : Style.space(2); anchors.verticalCenter: parent.verticalCenter
                      Behavior on x { NumberAnimation { duration: 120 } }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (service) service.updateReminderConfig({ remindersEnabled: !service.reminderConfig.remindersEnabled }) } }
                  }
                }
                Row { width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "reminder.offset"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.55); anchors.verticalCenter: parent.verticalCenter }
                  TextField { width: parent.width - Math.floor(root.panelWidth * 0.55) - parent.spacing; val: service && service.reminderConfig ? String(service.reminderConfig.reminderOffsetMinutes) : "10"; onEdited: function(t) { if (service) service.updateReminderConfig({ reminderOffsetMinutes: parseInt(t) || 10 }) } }
                }
                Row { width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "reminder.interval"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.55); anchors.verticalCenter: parent.verticalCenter }
                  TextField { width: parent.width - Math.floor(root.panelWidth * 0.55) - parent.spacing; val: service && service.reminderConfig ? String(service.reminderConfig.reminderIntervalMinutes) : "15"; onEdited: function(t) { if (service) service.updateReminderConfig({ reminderIntervalMinutes: parseInt(t) || 15 }) } }
                }
                Row { width: parent.width; spacing: Style.space(8)
                  Text { text: I18n.t(root.lang, "reminder.maxCount"); color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; width: Math.floor(root.panelWidth * 0.55); anchors.verticalCenter: parent.verticalCenter }
                  TextField { width: parent.width - Math.floor(root.panelWidth * 0.55) - parent.spacing; val: service && service.reminderConfig ? String(service.reminderConfig.reminderMaxCount) : "5"; onEdited: function(t) { if (service) service.updateReminderConfig({ reminderMaxCount: parseInt(t) || 5 }) } }
                }
              }
              PanelSeparator { foreground: root.contentForeground }

              // Export section
              PanelSectionHeader { text: I18n.t(root.lang, "settings.export"); foreground: root.contentForeground; fontFamily: root.contentFontFamily }
              Column { width: parent.width; spacing: Style.space(6)
                Rectangle { width: parent.width; height: Style.space(36); radius: Style.cornerRadius; color: root.exportInProgress ? Qt.alpha(root.contentForeground, 0.05) : Qt.alpha(root.contentForeground, 0.12)
                  Text { anchors.centerIn: parent; text: I18n.t(root.lang, "export.button"); color: root.exportInProgress ? root.tertiaryForeground : root.contentForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: !root.exportInProgress; onClicked: root.startExport() }
                }
                Text { visible: root.exportStatusText !== ""; width: parent.width; wrapMode: Text.Wrap; text: root.exportStatusText; color: root.tertiaryForeground; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
              }
            }
          }
        }
      }
    }
  }
}
