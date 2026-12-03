import QtQuick
import QtQuick.Layouts
import qs.Commons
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

  readonly property color contentForeground: bar ? bar.foreground : Color.foreground
  readonly property color secondaryForeground: Qt.darker(contentForeground, 1.35)
  readonly property color tertiaryForeground: Qt.darker(contentForeground, 1.45)
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property int panelWidth: Style.space(430)
  readonly property int maxPanelHeight: Style.space(430)
  readonly property bool serviceReady: root.service && root.service.ready === true
  readonly property bool exporting: root.service && root.service.exporting === true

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

  function open() {
    root._resetDate()
    root._clearStatus()
    root.busy = false
    root.textFocusCount = 0
    root.controller.show()
  }

  function close() {
    root.textFocusCount = 0
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function submitEntry() {
    if (root.busy) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }

    var key = EntryDate.dateKey(root.dayText, root.monthText, root.yearText)
    if (key === "") {
      root._setStatus("Enter a valid date.", true)
      return
    }

    root.busy = true
    root._setStatus("Opening entry ...", false)
    var started = root.service.openEntry(key, function(ok, message) {
      if (!root.alive) return
      root.busy = false
      if (ok) {
        root.close()
        return
      }
      root._setStatus(String(message || "The entry could not be opened."), true)
    })
    if (!started && root.busy) {
      root.busy = false
      root._setStatus("The entry could not be opened.", true)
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
    var started = root.service.openSettings(function(ok, message) {
      if (!root.alive) return
      root.busy = false
      if (ok) {
        root.close()
        return
      }
      root._setStatus(String(message || "The settings could not be opened."), true)
    })
    if (!started) {
      root.busy = false
      root._setStatus("The settings could not be opened.", true)
    }
  }

  function exportPdf() {
    if (root.exporting) return
    if (!root.service) {
      root._setStatus("Service is not available.", true)
      return
    }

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

  onServiceChanged: root._clearStatus()

  Component.onDestruction: root.alive = false

  component FormField: Rectangle {
    id: field
    property string value: ""
    property string placeholder: ""
    property int maxLength: 0
    property bool readOnly: false
    signal edited(string text)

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
      Keys.onReturnPressed: input.focus = false
      onActiveFocusChanged: {
        root.noteTextFocus(activeFocus)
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
    signal clicked()

    implicitHeight: Style.space(34)
    radius: Style.cornerRadius
    color: !button.enabled
      ? Qt.alpha(root.contentForeground, 0.04)
      : button.primary
        ? Qt.alpha(Color.accent, Style.selectedFillAlpha)
        : Qt.alpha(root.contentForeground, 0.07)
    border.width: button.primary ? 0 : 1
    border.color: Qt.alpha(root.contentForeground, 0.16)

    Row {
      anchors.centerIn: parent
      spacing: Style.space(6)

      Text {
        visible: button.iconText !== ""
        text: button.iconText
        color: !button.enabled
          ? root.tertiaryForeground
          : button.primary ? Color.accent : root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        text: button.label
        color: !button.enabled
          ? root.tertiaryForeground
          : button.primary ? Color.accent : root.contentForeground
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: button.primary
      }
    }

    MouseArea {
      anchors.fill: parent
      enabled: button.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: button.clicked()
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
      blocked: root.textFocusCount > 0
      onCloseRequested: root.close()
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
              text: "New entry, settings and PDF export"
              color: root.tertiaryForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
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
            iconText: "\uF019"
            tooltipText: "Export PDF"
            size: Style.space(28)
            foreground: root.exporting ? root.tertiaryForeground : root.contentForeground
            fontFamily: root.contentFontFamily
            onClicked: root.exportPdf()
          }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: Qt.alpha(root.contentForeground, 0.10)
        }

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
          text: "Choose a date, create a Markdown file and open it in omawrite."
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
              Layout.fillWidth: true
              value: root.dayText
              placeholder: "DD"
              maxLength: 2
              readOnly: root.busy
              onEdited: function(text) {
                root.dayText = text
                root._clearStatus()
              }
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
              Layout.fillWidth: true
              value: root.yearText
              placeholder: "YYYY"
              maxLength: 4
              readOnly: root.busy
              onEdited: function(text) {
                root.yearText = text
                root._clearStatus()
              }
            }
          }
        }

        ActionButton {
          width: parent.width
          iconText: "\uF067"
          label: root.busy ? "Please wait ..." : "Create & open"
          primary: true
          enabled: !root.busy && root.serviceReady
          onClicked: root.submitEntry()
        }

        Text {
          width: parent.width
          visible: root.statusText !== ""
          text: root.statusText
          color: root.statusIsError ? Color.urgent : root.secondaryForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width
          text: "Files: ~/.local/state/eportfolio/YYYY-MM-DD.md"
          color: root.tertiaryForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideMiddle
        }
      }
    }
  }
}
