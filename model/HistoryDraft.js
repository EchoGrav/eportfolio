// Pure dirty/snapshot helpers for the history editor. Keeping the signature
// calculation here makes the save/discard rules testable without Quickshell.

function canonical(value) {
  if (Array.isArray(value)) {
    var list = []
    for (var i = 0; i < value.length; i++) list.push(canonical(value[i]))
    return list
  }
  if (value && Object.prototype.toString.call(value) === "[object Object]") {
    var out = Object.create(null)
    var keys = Object.keys(value).sort()
    for (var k = 0; k < keys.length; k++) out[keys[k]] = canonical(value[keys[k]])
    return out
  }
  return value
}

function signature(day, journal) {
  if (!day && !journal) return ""
  return JSON.stringify(canonical([day, journal]))
}

function isDirty(snapshot, day, journal) {
  var base = String(snapshot == null ? "" : snapshot)
  if (base === "") return false
  return signature(day, journal) !== base
}

function matches(snapshot, day, journal) {
  return signature(day, journal) === String(snapshot == null ? "" : snapshot)
}

function submittedUnchanged(submitted, day, journal) {
  var base = String(submitted == null ? "" : submitted)
  if (base === "") return false
  return signature(day, journal) === base
}
