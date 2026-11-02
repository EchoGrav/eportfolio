import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Ui
import "i18n/I18n.js" as I18n

BarWidget {
  id: root
  moduleName: "io.github.echograv.eportfolio"

  property var eportfolioService: null

  function refreshService() {
    var candidate = bar && bar.shell && typeof bar.shell.serviceFor === "function"
      ? bar.shell.serviceFor(root.moduleName)
      : null
    if (candidate === root.eportfolioService) return
    root.eportfolioService = candidate
    root.injectPanel()
  }

  // The service's config is authoritative once it has loaded. The widget
  // setting is only a pre-config fallback, never a competing panel setting.
  readonly property bool serviceConfigReady: root.eportfolioService
    && root.eportfolioService.configReady === true
  readonly property string lang: I18n.resolveLanguage(Qt.locale().name,
    root.serviceConfigReady ? String(root.eportfolioService.config.language || "") : setting("language", ""))
  readonly property string iconGlyph: "\uF02D"

  readonly property bool opened: panelLoader.item
    ? panelLoader.item.opened === true
    : false
  readonly property bool popoutSwitchClosing: panelLoader.item
    ? panelLoader.item.popoutSwitchClosing === true
    : false

  readonly property bool hasPending: eportfolioService && eportfolioService.pendingCount > 0
  readonly property bool isAllDone: eportfolioService && eportfolioService.allDone

  function open() {
    root.refreshService()
    root.injectPanel()
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function toggle() {
    root.refreshService()
    root.injectPanel()
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function _focusedMonitorName() {
    var monitor = Hyprland.focusedMonitor
    return monitor && monitor.name ? String(monitor.name) : ""
  }

  function _focusedMonitorWidget() {
    if (!root.bar || typeof root.bar.moduleWidgets !== "function") return null
    var wanted = root._focusedMonitorName()
    if (wanted === "") return null
    var peers = root.bar.moduleWidgets(root.moduleName) || []
    for (var i = 0; i < peers.length; i++) {
      var peer = peers[i]
      if (peer && peer.screen && String(peer.screen.name || "") === wanted) return peer
    }
    return null
  }

  function _openLessonHere(lessonId) {
    if (panelLoader.item && typeof panelLoader.item.openLesson === "function") {
      panelLoader.item.openLesson(String(lessonId || ""))
    } else {
      root.open()
    }
  }

  // openLesson is an IPC target. Route it to the instance on the focused
  // monitor; never broadcast to every bar widget.
  function openLesson(lessonId) {
    var peer = root._focusedMonitorWidget()
    if (peer && peer !== root && typeof peer._openLessonHere === "function") {
      peer._openLessonHere(lessonId)
      return
    }
    root._openLessonHere(lessonId)
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    if ("service" in target) target.service = root.eportfolioService
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: {
    root.refreshService()
    root.injectPanel()
  }
  onSettingsChanged: injectPanel()

  Timer {
    interval: 500
    repeat: true
    running: !root.eportfolioService
    onTriggered: root.refreshService()
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.refreshService()
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  IpcHandler {
    target: root.moduleName

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function openLesson(lessonId: string): void { root.openLesson(lessonId) }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.hasPending
      ? root.iconGlyph + " [" + root.eportfolioService.pendingCount + "]"
      : root.isAllDone
        ? root.iconGlyph + " \u2713"
        : root.iconGlyph

    active: root.hasPending
    foreground: root.bar ? root.bar.foreground : Color.foreground

    tooltipText: root.hasPending
      ? I18n.tf(root.lang, "bar.badge.pending", [root.eportfolioService.pendingCount])
      : I18n.t(root.lang, "bar.tooltip")

    onPressed: function(b) {
      if (b === Qt.RightButton || b === Qt.MiddleButton) return
      root.toggle()
    }
  }
}
