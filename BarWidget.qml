import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.echograv.eportfolio"

  property var eportfolioService: null

  readonly property string iconGlyph: "\uF02D"
  readonly property bool opened: panelLoader.item
    ? panelLoader.item.opened === true
    : false
  readonly property string screenName: {
    if (!button) return ""
    var window = button.QsWindow.window
    return window && window.screen ? String(window.screen.name || "") : ""
  }

  function refreshService() {
    var candidate = bar && bar.shell && typeof bar.shell.serviceFor === "function"
      ? bar.shell.serviceFor(root.moduleName)
      : null
    if (candidate === root.eportfolioService) return
    if (root.eportfolioService && typeof root.eportfolioService.unregisterIpcHost === "function") {
      root.eportfolioService.unregisterIpcHost(root)
    }
    root.eportfolioService = candidate
    if (candidate && typeof candidate.registerIpcHost === "function") {
      candidate.registerIpcHost(root)
    }
    root.injectPanel()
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

  implicitWidth: root.vertical ? root.barSize : button.implicitWidth
  implicitHeight: root.vertical ? button.implicitHeight : root.barSize

  onBarChanged: {
    root.refreshService()
    root.injectPanel()
  }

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

  Component.onCompleted: root.refreshService()

  Component.onDestruction: {
    if (root.eportfolioService && typeof root.eportfolioService.unregisterIpcHost === "function") {
      root.eportfolioService.unregisterIpcHost(root)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.iconGlyph
    slotSize: Style.bar.iconSlot
    active: root.opened
    activeColor: Commons.Color.accent
    foreground: root.bar ? root.bar.barForeground : Commons.Color.foreground
    tooltipText: "ePortfolio"

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton || mouseButton === Qt.MiddleButton) return
      root.toggle()
    }
  }
}
