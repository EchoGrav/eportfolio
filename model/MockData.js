// DEV-ONLY mock data for the Step-1 dashboard preview.
//
// This file exists so the panel can be designed and tested before the real
// persistence layer (Step 2+) lands. The released plugin starts completely
// empty — no students, no school, no class, no entries. Nothing here may leak
// into release defaults; it is never written to disk.

.pragma library

var DEMO_PROFILE = {
  student: "Marie Muster",
  school: "Gymnasium Musterstadt",
  className: "7b"
}

function subjectColor(name) {
  var s = String(name || "")
  var hash = 0
  for (var i = 0; i < s.length; i++) {
    hash = (hash * 31 + s.charCodeAt(i)) % 360
  }
  return Qt.hsla(hash / 360, 0.42, 0.52, 1)
}

function demoEntries(now) {
  var day = 24 * 60 * 60 * 1000
  var t = now ? new Date(now) : new Date()
  function daysAgo(n) {
    var d = new Date(t.getTime() - n * day)
    var month = String(d.getMonth() + 1).padStart(2, "0")
    var date = String(d.getDate()).padStart(2, "0")
    return d.getFullYear() + "-" + month + "-" + date
  }
  return [
    { id: "demo-1", dateKey: daysAgo(0), subject: "NaWi", startTime: "08:00", title: "Versuch: Photosynthese", note: "Blatt im Wasser mit Lampe beleuchtet, Gaspfeife beobachtet und Protokoll begonnen.", status: "completed" },
    { id: "demo-2", dateKey: daysAgo(1), subject: "Mathematik", startTime: "10:00", title: "Bruchrechnung geübt", note: "Zehn Aufgaben aus dem Arbeitsheft, zwei Fehler beim Erweitern korrigiert.", status: "completed" },
    { id: "demo-3", dateKey: daysAgo(3), subject: "NaWi", startTime: "08:00", title: "Referat Zellbiologie vorbereitet", note: "Quellen gesammelt, Gliederung geschrieben, Bilder ausgewählt.", status: "draft" },
    { id: "demo-4", dateKey: daysAgo(5), subject: "Geschichte", startTime: "12:00", title: "Zeitstrahl Mittelalter", note: "Wichtige Ereignisse von 800–1500 auf dem Zeitstrahl markiert.", status: "completed" },
    { id: "demo-5", dateKey: daysAgo(9), subject: "Physik", startTime: "10:00", title: "Hausaufgabe Stromkreis", note: "Reihen- und Parallelschaltung skizziert und beschriftet.", status: "completed" },
    { id: "demo-6", dateKey: daysAgo(14), subject: "Chemie", startTime: "08:00", title: "Säuren und Basen", note: "Indikatorfarben mit Rotkohlsaft getestet.", status: "completed" }
  ]
}

function sortedByDateDesc(entries) {
  return entries.slice().sort(function(a, b) {
    return String(b.dateKey).localeCompare(String(a.dateKey))
  })
}

function uniqueSubjects(entries) {
  var seen = {}
  var list = []
  for (var i = 0; i < entries.length; i++) {
    var s = entries[i].subject
    if (!seen[s]) {
      seen[s] = true
      list.push(s)
    }
  }
  return list
}

function isoWeek(date) {
  var d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()))
  var dayNum = d.getUTCDay() || 7
  d.setUTCDate(d.getUTCDate() + 4 - dayNum)
  var yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1))
  return Math.ceil((((d - yearStart) / 86400000) + 1) / 7)
}

function countInCurrentWeek(entries, refDate) {
  var target = isoWeek(refDate)
  var count = 0
  for (var i = 0; i < entries.length; i++) {
    var parts = String(entries[i].dateKey).split("-")
    if (parts.length !== 3) continue
    var entryDate = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10))
    if (isoWeek(entryDate) === target) count++
  }
  return count
}
