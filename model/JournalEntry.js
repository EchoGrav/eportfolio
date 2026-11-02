// model/JournalEntry.js — Full ePortfolio journal entry content.
// Each lesson can have an associated journal entry with detailed fields.
// Pure functions: no imports, no side effects.

var CURRENT_VERSION = 1

function defaults() {
  return {
    schemaVersion: CURRENT_VERSION,
    entries: []
  }
}

function defaultsForDate(dateKey) {
  return {
    schemaVersion: CURRENT_VERSION,
    date: String(dateKey || ""),
    entries: []
  }
}

function migrate(data) {
  var report = migrateReport(data)
  return report === null ? null : report.value
}

// Same as migrate() but reports records/content that normalize() had to drop.
// A lossy read must make the file read-only so the next save cannot persist the
// shortened version over the original data.
function migrateReport(data) {
  if (!data || typeof data !== "object") {
    return { value: defaults(), droppedEntries: 0, droppedContentFields: 0 }
  }
  var v = Number(data.schemaVersion) || 0
  if (v > CURRENT_VERSION) return null
  return normalizeReport(data)
}

function normalize(raw) {
  return normalizeReport(raw).value
}

function normalizeReport(raw) {
  var d = raw && typeof raw === "object" ? raw : {}
  var list = Array.isArray(d.entries) ? d.entries : []
  var entries = []
  var droppedEntries = 0
  var droppedContentFields = 0
  for (var i = 0; i < list.length; i++) {
    var candidate = list[i]
    var e = normalizeEntry(candidate)
    if (!e) {
      droppedEntries++
      continue
    }
    if (candidate && candidate.content && typeof candidate.content === "object") {
      for (var key in candidate.content) {
        if (Object.prototype.hasOwnProperty.call(e.content, key)) continue
        if (String(candidate.content[key] == null ? "" : candidate.content[key]).trim() !== "") {
          droppedContentFields++
        }
      }
    } else if (candidate && candidate.content !== undefined
        && candidate.content !== null
        && String(candidate.content).trim() !== "") {
      droppedContentFields++
    }
    entries.push(e)
  }
  return {
    value: {
      schemaVersion: CURRENT_VERSION,
      date: String(d.date || ""),
      entries: entries
    },
    droppedEntries: droppedEntries,
    droppedContentFields: droppedContentFields
  }
}

function generateId() {
  var t = Date.now()
  var r = Math.floor(Math.random() * 10000)
  return "je-" + t.toString(36) + "-" + r.toString(36)
}

function createEntry(lessonId, subject) {
  var now = Date.now()
  return {
    id: generateId(),
    lessonId: String(lessonId || ""),
    subject: String(subject || ""),
    createdAt: now,
    modifiedAt: now,
    mode: "full",
    content: emptyContent()
  }
}

function emptyContent() {
  return {
    theme: "",
    summary: "",
    whatWasDone: "",
    individualWork: "",
    groupWork: "",
    classTest: "",
    whatLearned: "",
    whatWasNew: "",
    skillsApplied: "",
    skillsImproved: "",
    wantToUnderstand: "",
    openQuestions: "",
    participation: "",
    concentration: "",
    timeManagement: "",
    whatWentWell: "",
    whatWasDifficult: "",
    whatCanBeImproved: "",
    collaboration: "",
    groupWorkBehavior: "",
    socialWhatWorked: "",
    socialWhatDidnt: "",
    socialCanBeImproved: "",
    socialLearned: "",
    personalReflection: ""
  }
}

function normalizeEntry(raw) {
  if (!raw || typeof raw !== "object") return null
  var id = String(raw.id || "")
  if (!id) return null
  var content = raw.content && typeof raw.content === "object" ? raw.content : {}
  var normalized = emptyContent()
  for (var k in normalized) {
    if (content[k] !== undefined) normalized[k] = String(content[k] || "")
  }
  return {
    id: id,
    lessonId: String(raw.lessonId || ""),
    subject: String(raw.subject || ""),
    createdAt: Number(raw.createdAt) || 0,
    modifiedAt: Number(raw.modifiedAt) || 0,
    mode: String(raw.mode || "full"),
    content: normalized
  }
}

function quickContent(theme, whatWasDone, result, whatLearned, reflection) {
  return {
    theme: String(theme || ""),
    whatWasDone: String(whatWasDone || ""),
    summary: String(result || ""),
    whatLearned: String(whatLearned || ""),
    personalReflection: String(reflection || "")
  }
}

function isComplete(entry) {
  if (!entry || !entry.content) return false
  var c = entry.content
  return String(c.theme || "").trim() !== ""
    || String(c.whatWasDone || "").trim() !== ""
    || String(c.summary || "").trim() !== ""
}

function hasContent(entry) {
  if (!entry || !entry.content) return false
  var c = entry.content
  var keys = emptyContent()
  for (var key in keys) {
    if (String(c[key] || "").trim() !== "") return true
  }
  return false
}

function mergeEntry(dayJournal, journalEntry) {
  var next = normalize(dayJournal)
  var found = false
  for (var i = 0; i < next.entries.length; i++) {
    if (next.entries[i].lessonId === journalEntry.lessonId) {
      next.entries[i] = normalizeEntry(journalEntry) || next.entries[i]
      next.entries[i].modifiedAt = Date.now()
      found = true
      break
    }
  }
  if (!found) {
    var e = normalizeEntry(journalEntry)
    if (e) next.entries.push(e)
  }
  return next
}

function findForLesson(dayJournal, lessonId) {
  var j = normalize(dayJournal)
  for (var i = 0; i < j.entries.length; i++) {
    if (j.entries[i].lessonId === lessonId) return j.entries[i]
  }
  return null
}

function hasQuickFields(c) {
  if (!c) return false
  return String(c.theme || "").trim() !== ""
    || String(c.whatWasDone || "").trim() !== ""
    || String(c.summary || "").trim() !== ""
    || String(c.whatLearned || "").trim() !== ""
    || String(c.personalReflection || "").trim() !== ""
}

function hasFullFields(c) {
  if (!c) return false
  return hasQuickFields(c)
    || String(c.individualWork || "").trim() !== ""
    || String(c.groupWork || "").trim() !== ""
    || String(c.participation || "").trim() !== ""
    || String(c.collaboration || "").trim() !== ""
    || String(c.openQuestions || "").trim() !== ""
}

function countComplete(dayJournal) {
  var j = normalize(dayJournal)
  var count = 0
  for (var i = 0; i < j.entries.length; i++) {
    if (isComplete(j.entries[i])) count++
  }
  return count
}

function countTotal(dayJournal) {
  var j = normalize(dayJournal)
  return j.entries.length
}
