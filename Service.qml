import QtQuick
import Quickshell
import Quickshell.Io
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
  readonly property string settingsPath: pluginDir + "/conf/settings.json"
  readonly property string templatePath: pluginDir + "/ePortfolioTemplate.pdf"
  readonly property string exportScriptPath: pluginDir + "/scripts/export_pdf.py"

  property bool initializing: true
  property bool ready: false
  property bool exporting: false
  property bool openingEntry: false
  property string lastError: ""

  property var _entryCallback: null
  property string _entryPath: ""
  property var _settingsCallback: null
  property var _exportCallback: null

  function openEntry(dateKey, callback) {
    if (root.openingEntry) return false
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
    root._entryPath = root.stateDir + "/" + String(dateKey) + ".md"
    root._entryCallback = callback
    touchEntryProcess.command = ["touch", root._entryPath]
    touchEntryProcess.running = true
    return true
  }

  function openSettings(callback) {
    if (settingsCheckProcess.running || settingsOpenProcess.running) return false
    root.lastError = ""
    root._settingsCallback = callback
    settingsCheckProcess.command = ["test", "-f", root.settingsPath]
    settingsCheckProcess.running = true
    return true
  }

  function exportPdf(callback) {
    if (root.exporting) return false
    if (!root.ready) {
      if (callback) callback(false, root.lastError || "Data directory is not ready")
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

  function _finishSettings(ok, message) {
    var callback = root._settingsCallback
    root._settingsCallback = null
    if (!ok) root.lastError = String(message || "The settings could not be opened")
    if (callback) callback(ok, message)
  }

  function _finishExport(ok, message) {
    var callback = root._exportCallback
    root._exportCallback = null
    root.exporting = false
    if (!ok) root.lastError = String(message || "PDF export failed")
    if (callback) callback(ok, message)
  }

  Process {
    id: mkdirProcess
    command: ["mkdir", "-p", root.stateDir, root.pluginDir + "/conf"]
    running: true
    onExited: function(exitCode) {
      root.initializing = false
      if (exitCode === 0) {
        root.ready = true
        root.lastError = ""
      } else {
        root.ready = false
        root.lastError = "The data directory could not be created"
      }
    }
  }

  Process {
    id: touchEntryProcess
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finishEntry(false, "The Markdown file could not be created")
        return
      }

      var launched = Quickshell.execDetached(["omawrite", root._entryPath])
      if (launched === false) {
        root._finishEntry(false, "omawrite was not found")
        return
      }
      root._finishEntry(true, root._entryPath)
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
      settingsOpenProcess.command = ["xdg-open", root.settingsPath]
      settingsOpenProcess.running = true
    }
  }

  Process {
    id: settingsOpenProcess
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finishSettings(false, "The settings could not be opened")
        return
      }
      root._finishSettings(true, root.settingsPath)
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
        "--entries-dir", root.stateDir,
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
