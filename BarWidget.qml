import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "i18n/I18n.js" as I18n

BarWidget {
  id: root
  moduleName: "io.github.echograv.eportfolio"

  readonly property string lang: I18n.resolveLanguage(Qt.locale().name, setting("language", ""))
  readonly property string iconGlyph: "\uF02D"

  readonly property var eportfolioService: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(root.moduleName)
    : null

  readonly property bool opened: panelLoader.item
    ? panelLoader.item.opened === true
    : false
  readonly property bool popoutSwitchClosing: panelLoader.item
    ? panelLoader.item.popoutSwitchClosing === true
    : false

  readonly property bool hasPending: eportfolioService && eportfolioService.pendingCount > 0
  readonly property bool isAllDone: eportfolioService && eportfolioService.allDone

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function toggle() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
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

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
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
