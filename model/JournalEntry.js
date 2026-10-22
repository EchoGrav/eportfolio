// model/JournalEntry.js — Full ePortfolio journal entry content.
// Each lesson can have an associated journal entry with detailed fields.
// Pure functions: no imports, no side effects.

.pragma library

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
  if (!data || typeof data !== "object") return defaults()
  var v = Number(data.schemaVersion) || 0
  if (v > CURRENT_VERSION) return null
  return normalize(data)
}

function normalize(raw) {
  var d = raw && typeof raw === "object" ? raw : {}
  var list = Array.isArray(d.entries) ? d.entries : []
  var entries = []
  for (var i = 0; i < list.length; i++) {
    var e = normalizeEntry(list[i])
    if (e) entries.push(e)
  }
  return {
    schemaVersion: CURRENT_VERSION,
    date: String(d.date || ""),
    entries: entries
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
  var keys = ["theme", "summary", "whatWasDone", "whatLearned", "personalReflection"]
  for (var i = 0; i < keys.length; i++) {
    if (String(c[keys[i]] || "").trim() !== "") return true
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
